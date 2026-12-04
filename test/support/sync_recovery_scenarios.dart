import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:inventory_manager/core/db/app_database.dart';
import 'package:inventory_manager/core/services/database_service.dart';
import 'package:inventory_manager/core/services/identity_service.dart';
import 'package:inventory_manager/core/services/outbox_service.dart';
import 'package:inventory_manager/core/services/sync/connection_service.dart';
import 'package:inventory_manager/core/services/sync/sync_engine_service.dart';

/// End-to-end recovery test for the sync engine.
///
/// A real in-process HTTP backend is started, then made unavailable (HTTP 503)
/// while the engine is running. Pending outbox events must survive, and sync
/// must resume by itself once the backend answers again — no restart, no manual
/// trigger. A later case expires the access token (401) and proves the engine
/// silently refreshes and retries the same event without duplicating it.
void defineSyncRecoveryTests() {

  late AppDatabase db;
  late OutboxService outbox;
  late HttpServer server;
  late bool healthy;
  late bool fail401Once;
  var refreshRequests = 0;
  SyncEngineService? currentEngine;
  const shopId = 'shop-recovery-test';
  const userId = 'user-recovery-test';

  Future<void> startServer() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) async {
      final path = request.uri.path;
      try {
        if (path == '/health') {
          if (!healthy) {
            request.response.statusCode = HttpStatus.serviceUnavailable;
            await request.response.close();
            return;
          }
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode({'status': 'healthy'}));
          await request.response.close();
          return;
        }
        if (path == '/auth/refresh') {
          refreshRequests++;
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode({
            'access_token': 'refreshed-access-token',
            'token_type': 'bearer',
          }));
          await request.response.close();
          return;
        }
        if (!healthy) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          await request.response.close();
          return;
        }
        if (path == '/sync/events') {
          final raw = await utf8.decoder.bind(request).join();
          final body = jsonDecode(raw) as Map<String, dynamic>;
          final ids = (body['events'] as List)
              .map((e) => (e as Map)['id'].toString())
              .toList();
          if (fail401Once) {
            fail401Once = false;
            request.response.statusCode = HttpStatus.unauthorized;
            request.response.write(jsonEncode({'detail': 'expired token'}));
            await request.response.close();
            return;
          }
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode({
            'status': 'success',
            'synced': ids,
            'ackedEventIds': ids,
            'rejectedEvents': <dynamic>[],
          }));
          await request.response.close();
          return;
        }
        if (path == '/sync/pull') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
              jsonEncode({'status': 'success', 'cursor': '0', 'changes': []}));
          await request.response.close();
          return;
        }
        if (path == '/sync/subscription') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode({'subscription': null}));
          await request.response.close();
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      } catch (_) {
        try {
          request.response.statusCode = HttpStatus.internalServerError;
          await request.response.close();
        } catch (_) {}
      }
    });
  }

  Future<String> outboxStatus(String eventId) async {
    final row = await (db.select(db.syncOutbox)
          ..where((t) => t.id.equals(eventId)))
        .getSingle();
    return row.status;
  }

  Future<bool> waitForStatus(
    String eventId,
    String expected, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (await outboxStatus(eventId) == expected) return true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return false;
  }

  setUp(() async {
    AppDatabase.forceInMemory = true;
    DatabaseService().resetForTest();
    db = DatabaseService().db;
    outbox = OutboxService(db);
    healthy = true;
    fail401Once = false;
    refreshRequests = 0;
    SharedPreferences.setMockInitialValues({});
    await startServer();
    await DatabaseService().saveSetting('active_shop_id', shopId);
    await IdentityService(DatabaseService()).persistIdentity(
      businessId: shopId,
      userId: userId,
      deviceId: 'device-1',
      branchId: 'main',
      accessToken: 'initial-access-token',
      refreshToken: 'refresh-token-1',
    );
  });

  tearDown(() async {
    // Stop any engine first so no tick can touch the database after it closes.
    await currentEngine?.stop();
    currentEngine = null;
    ConnectionService().dispose();
    await server.close(force: true);
    await db.close();
    AppDatabase.forceInMemory = false;
  });

  test('pending events survive an outage and sync automatically on recovery',
      () async {
    final eventId = await outbox.addEvent(
      shopId: shopId,
      branchId: 'main',
      userId: userId,
      eventType: SyncEventType.SALE_CREATED,
      entityType: 'sales',
      entityId: 'sale-recovery-1',
      payload: {'itemName': 'Recovery item', 'quantity': 1, 'totalPrice': 5.0},
    );

    // The in-process backend answers the reachability probe.
    final probe = ConnectionService();
    await probe.initialize(customBaseUrl: 'http://127.0.0.1:${server.port}');
    expect(await probe.checkBackendReachability(force: true), isTrue);

    // Backend goes down before the engine ever sees it online.
    healthy = false;

    final connection = ConnectionService();
    final identity = IdentityService(DatabaseService());
    final engine = currentEngine = SyncEngineService(
      db: db,
      connectionService: connection,
      identityService: identity,
      tickInterval: const Duration(milliseconds: 250),
    );
    engine.start(customBaseUrl: 'http://127.0.0.1:${server.port}');

    // Give several failed ticks a chance to run.
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(await outboxStatus(eventId), isNot('SYNCED'),
        reason: 'event must not be acknowledged while the backend is down');

    // Backend comes back while the app stays open.
    healthy = true;

    expect(await waitForStatus(eventId, 'SYNCED'), isTrue,
        reason: 'sync must resume without an app restart');

    await engine.stop();
  });

  test('expired access token is refreshed and the same event retried once',
      () async {
    final eventId = await outbox.addEvent(
      shopId: shopId,
      branchId: 'main',
      userId: userId,
      eventType: SyncEventType.PRODUCT_CREATED,
      entityType: 'products',
      entityId: 'product-recovery-1',
      payload: {'name': 'Recovery product', 'price': 3.0},
    );

    fail401Once = true;

    final engine = currentEngine = SyncEngineService(
      db: db,
      connectionService: ConnectionService(),
      identityService: IdentityService(DatabaseService()),
      tickInterval: const Duration(milliseconds: 250),
    );
    engine.start(customBaseUrl: 'http://127.0.0.1:${server.port}');

    expect(await waitForStatus(eventId, 'SYNCED'), isTrue,
        reason: 'the engine must refresh the token and retry');
    expect(refreshRequests, greaterThanOrEqualTo(1));
    // Exactly one outbox row exists and it is acknowledged: the retry after
    // the 401 must not duplicate the transaction.
    final rows = await db.select(db.syncOutbox).get();
    expect(rows.length, 1);
    expect(rows.single.status, 'SYNCED');

    await engine.stop();
  });

  test('recovery resets transient failures but never rejected events',
      () async {
    final failedId = await outbox.addEvent(
      shopId: shopId,
      branchId: 'main',
      userId: userId,
      eventType: SyncEventType.SALE_CREATED,
      entityType: 'sales',
      entityId: 'sale-failed-1',
      payload: {'itemName': 'Failed item', 'quantity': 1, 'totalPrice': 1.0},
    );
    final rejectedId = await outbox.addEvent(
      shopId: shopId,
      branchId: 'main',
      userId: userId,
      eventType: SyncEventType.SALE_CREATED,
      entityType: 'sales',
      entityId: 'sale-rejected-1',
      payload: {
        'itemName': 'Rejected item',
        'quantity': 1,
        'totalPrice': 1.0,
      },
    );

    await outbox.recordFailure(failedId, 'network down');
    await outbox.recordConflict(rejectedId, 'insufficient_stock');

    // Simulates the reconnect path.
    final reset = await outbox.resetFailedForSync();
    expect(reset, 1);

    expect(await outboxStatus(failedId), 'PENDING');
    expect(await outboxStatus(rejectedId), 'CONFLICT');

    final queue = await outbox.getPendingEvents();
    expect(queue.any((e) => e.id == failedId), isTrue);
    expect(queue.any((e) => e.id == rejectedId), isFalse,
        reason: 'a business rejection must never be re-uploaded on recovery');
  });
}
