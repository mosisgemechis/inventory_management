import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/db/app_database.dart';
import 'package:inventory_manager/core/models/models.dart';
import 'package:inventory_manager/core/repositories/inventory_repository.dart';
import 'package:inventory_manager/core/services/database_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Regression coverage for the "expiring soon badge never shows for new
/// products / restocks" bug.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  AppDatabase.forceInMemory = true;

  late DatabaseService db;
  late InventoryRepository repo;

  setUp(() async {
    db = DatabaseService();
    await db.ensureInitialized();
    repo = InventoryRepository();
  });

  AppUser admin(String shopId, {String? branchId}) => AppUser(
        id: 'user_$shopId',
        email: 'admin@$shopId.test',
        username: 'admin_$shopId',
        fullName: 'Admin',
        roles: [UserRole.admin],
        shopId: shopId,
        branchId: branchId ?? 'main',
        branchName: 'Main',
        isActive: true,
      );

  Future<List<Map<String, dynamic>>> first(
      Stream<List<Map<String, dynamic>>> s) {
    final c = Completer<List<Map<String, dynamic>>>();
    late final StreamSubscription sub;
    sub = s.listen((v) {
      if (!c.isCompleted) c.complete(v);
      sub.cancel();
    });
    return c.future.timeout(const Duration(seconds: 5));
  }

  DateTime soon() => DateTime.now().add(const Duration(days: 5));

  test('new product with soon expiry exposes expiry in every branch view',
      () async {
    const shopId = 'badge_new';
    final user = admin(shopId);
    final expiry = soon();

    await repo.registerItem(user, {
      'id': 'p1',
      'name': 'Badge New Product',
      'barcode': 'BADGE1',
      'branchId': 'main',
      'quantity': 12,
      'buyingPrice': 3.0,
      'sellingPrice': 6.0,
      'lowStockThreshold': 5,
      'expiryDate': expiry,
    });

    for (final branch in ['main', null]) {
      final rows = await first(db.watchProducts(shopId, branchId: branch));
      expect(rows, hasLength(1));
      final ed = rows.single['expiry'] ??
          rows.single['exp'] ??
          rows.single['expiryDate'];
      expect(ed, isNotNull,
          reason: 'Badge needs an expiry in branch view "$branch"');
      final parsed = parseDT(ed)!;
      expect(parsed.difference(DateTime.now()).inDays, lessThanOrEqualTo(30));
    }

    // The expiring_soon notification must exist for the new product too.
    final notifications = await first(db.watchNotifications(shopId));
    expect(
      notifications.any((n) => n['type'] == 'expiring_soon'),
      isTrue,
      reason: 'New products must raise an expiring_soon notification',
    );
  });

  test('restock onto a differently branched product still exposes expiry',
      () async {
    const shopId = 'badge_restock';
    final user = admin(shopId, branchId: 'br_main');

    // Product lives in br_main.
    await repo.registerItem(user, {
      'id': 'p2',
      'name': 'Badge Restock Product',
      'barcode': 'BADGE2',
      'branchId': 'br_main',
      'quantity': 2,
      'buyingPrice': 1.0,
      'sellingPrice': 2.0,
      'lowStockThreshold': 5,
    });

    // Restock recorded against a different branch than the product row (the
    // shape that used to silently drop the product-level expiry cache).
    await repo.recordRestock(user, {
      'itemId': 'p2',
      'itemName': 'Badge Restock Product',
      'addedQuantity': 8,
      'buyingPrice': 1.5,
      'sellingPrice': 2.5,
      'expiry': soon(),
      'branchId': 'store_front',
    });

    final rows = await first(db.watchProducts(shopId, branchId: 'br_main'));
    expect(rows, hasLength(1));
    final ed = rows.single['expiry'] ??
        rows.single['exp'] ??
        rows.single['expiryDate'];
    expect(ed, isNotNull,
        reason: 'Restock expiry must reach the badge for the product branch');

    final products =
        await db.query('products', where: 'shop_id = ?', whereArgs: [shopId]);
    expect(products.first['expiryDate'], isNotNull);
    expect(products.first['branchId'], 'br_main',
        reason: 'recalculate must never repoint the product branch');

    final notifications = await first(db.watchNotifications(shopId));
    expect(notifications.any((n) => n['type'] == 'expiring_soon'), isTrue);
  });

  test('alerts fall back to open batches when the product cache is empty',
      () async {
    const shopId = 'badge_fallback';
    final user = admin(shopId);

    await repo.registerItem(user, {
      'id': 'p3',
      'name': 'Cache Miss Product',
      'barcode': 'BADGE3',
      'branchId': 'main',
      'quantity': 4,
      'buyingPrice': 1.0,
      'sellingPrice': 3.0,
      'expiryDate': soon(),
    });

    // Simulate a stale product-level cache (older DB / partial sync).
    await db.db.update(db.db.products).write(const ProductsCompanion(
      expiryDate: Value(null),
    ));

    await repo.refreshExpiryAlerts(shopId: shopId, itemId: 'p3', branchId: 'main');

    final notifications = await first(db.watchNotifications(shopId));
    expect(
      notifications.any((n) => n['type'] == 'expiring_soon'),
      isTrue,
      reason: 'Open batch expiry must still raise an alert',
    );
  });
}
