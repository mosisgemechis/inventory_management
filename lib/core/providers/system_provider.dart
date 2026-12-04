import 'dart:async';
import 'package:flutter/material.dart';
import '../services/database_service.dart';
import '../services/sync/sync_engine_service.dart';
import '../services/sync/connection_service.dart';
import '../services/notification_service.dart';
import '../services/auth_service.dart';
import '../services/identity_service.dart';
import '../services/subscription_service.dart';
import '../models/models.dart';
import '../utils/perf_logger.dart';

class SystemProvider with ChangeNotifier, WidgetsBindingObserver {
  bool _isDbReady = false;
  bool get isDbReady => _isDbReady;

  SyncEngineService? _syncEngine;
  SyncEngineService? get syncEngine => _syncEngine;

  ConnectionService? _connection;
  ConnectionService? get connection => _connection;

  NotificationService? _notifications;
  NotificationService? get notifications => _notifications;

  IdentityService? _identity;
  IdentityService? get identity => _identity;

  Future<void> initialize() async {
    final sw = Stopwatch()..start();
    _isDbReady = true;

    // Observe app resume so sync recovers after the OS froze timers/sockets
    // (Windows sleep, Android backgrounding) without an app restart.
    WidgetsBinding.instance.addObserver(this);

    // 2. Identity Service (app_settings key/value)
    _identity = IdentityService(DatabaseService());

    // 3. Connection Service (monitors network + backend reachability)
    final connectionSw = Stopwatch()..start();
    _connection = ConnectionService();
    await _connection!.initialize();
    PerfLogger.logPerformance('SystemProvider connection init', connectionSw.elapsedMilliseconds);

    // 4. Background Sync Engine
    final syncSw = Stopwatch()..start();
    _syncEngine = SyncEngineService(
      db: DatabaseService().db,
      connectionService: _connection,
      identityService: _identity,
    )..start();
    PerfLogger.logPerformance('SystemProvider sync start', syncSw.elapsedMilliseconds);

    // 5. Startup flow: check connectivity & perform initial sync if online
    _connection!.checkBackendReachability().then((isOnline) async {
      if (isOnline && _identity != null) {
        final isAuthenticated = await _identity!.isAuthenticated;
        if (isAuthenticated) {
          debugPrint('[SystemProvider] Startup: Online & Authenticated. Running initial data pull...');
          await _syncEngine?.pullInitialData();
        }
      } else {
        debugPrint('[SystemProvider] Startup: Operating in Local Offline Mode.');
      }
    });

    // 6. OS Notifications driven by local Drift rows
    _notifications = NotificationService(DatabaseService());
    unawaited(() async {
      final notifSw = Stopwatch()..start();
      await _notifications!.initialize();
      PerfLogger.logPerformance('SystemProvider notification init', notifSw.elapsedMilliseconds);
    }());

    // Bind to shop once auth session is loaded
    final auth = AuthService();
    auth.initialization.then((_) async {
      final user = auth.user;
      final shopId = user?.shopId;
      if (shopId != null && shopId.isNotEmpty) {
        if (user!.hasPermission(AppUser.pViewNotifications)) {
          // ignore: unawaited_futures
          _notifications?.startForShop(shopId);
        }
        await refreshSubscription();
      }
    });

    notifyListeners();
    PerfLogger.logPerformance('SystemProvider initialize total', sw.elapsedMilliseconds);
  }

  /// Loads (or refreshes) the authoritative subscription for the signed-in
  /// shop. Called after login, on startup, on resume and after reconnecting so
  /// plans, add-ons and expiry never stay stale in a long-running session.
  Future<void> refreshSubscription() async {
    final shopId = AuthService().user?.shopId;
    if (shopId == null || shopId.isEmpty) return;
    try {
      await subscriptionService.initialize(shopId);
    } catch (e) {
      debugPrint('[SystemProvider] subscription refresh failed: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    debugPrint('[SystemProvider] App resumed — probing backend and resuming sync');
    unawaited(_resumeAfterBackground());
  }

  Future<void> _resumeAfterBackground() async {
    try {
      await _connection?.refreshConnectivity(force: true);
    } catch (e) {
      debugPrint('[SystemProvider] resume connectivity probe failed: $e');
    }
    // A token may have expired while the device slept.
    _syncEngine?.resetAuthFailed();
    await _syncEngine?.syncNow();
    await refreshSubscription();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncEngine?.dispose();
    _connection?.dispose();
    _notifications?.dispose();
    super.dispose();
  }

  /// Awaits any in-flight sync tick, then stops the engine.
  Future<void> pauseSync() async {
    debugPrint('[SYNC] SystemProvider.pauseSync() called');
    await _syncEngine?.stop();
  }

  /// Restarts the sync engine (e.g. after a new login/signup) and triggers initial pull + sync.
  void resumeSync() {
    debugPrint('[SYNC] SystemProvider.resumeSync() called');
    _syncEngine?.resetAuthFailed();
    _syncEngine?.start();
    unawaited(_syncEngine?.pullInitialData());
    _syncEngine?.syncNow();
    unawaited(refreshSubscription());
  }
}
