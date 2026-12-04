import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/db/app_database.dart';
import 'package:inventory_manager/core/models/models.dart';
import 'package:inventory_manager/core/repositories/inventory_repository.dart';
import 'package:inventory_manager/core/services/database_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Regression coverage for "the expiring soon badge is gone after a restart".
///
/// The badge reads the soonest open batch expiry via `watchProducts`. A product
/// whose cached `expiry_date` was never written (older builds, branch-scoped
/// writes) must still surface its badge, and a startup repair must rebuild that
/// cache so it survives later reads and restarts.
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

  DateTime soon() => DateTime.now().add(const Duration(days: 6));

  AppUser admin(String shopId) => AppUser(
        id: 'user_$shopId',
        email: 'admin@$shopId.test',
        username: 'admin_$shopId',
        fullName: 'Admin',
        roles: [UserRole.admin],
        shopId: shopId,
        branchId: 'main',
        branchName: 'Main',
        isActive: true,
      );

  test('product with a missing expiry cache still shows its badge', () async {
    const shopId = 'restart_missing_cache';
    final expiry = soon();

    await db.saveProduct({
      'id': 'p_cold',
      'shopId': shopId,
      'branchId': 'main',
      'name': 'Cold Cache Product',
      'barcode': 'COLD1',
      'quantity': 4,
      'buyingPrice': 2.0,
      'sellingPrice': 4.0,
      'lowStockThreshold': 5,
      // No expiry on the product row: this is the state left behind by the
      // old buggy write.
    });
    await db.saveBatchRecord({
      'id': 'b_cold',
      'shopId': shopId,
      'itemId': 'p_cold',
      'branchId': 'main',
      'quantity': 4,
      'buyingPrice': 2.0,
      'sellingPrice': 4.0,
      'expiry': expiry,
    });

    final rows = await first(db.watchProducts(shopId, branchId: 'main'));
    expect(rows, hasLength(1));
    final expiryValue = parseDT(rows.single['expiry']);
    expect(expiryValue, isNotNull,
        reason: 'Badge must come from the open batch even with no cache');
    expect(expiryValue!.difference(DateTime.now()).inDays,
        lessThanOrEqualTo(30));
  });

  test('batch stored under another branch id does not hide the badge',
      () async {
    const shopId = 'restart_branch_mismatch';

    await db.saveProduct({
      'id': 'p_mismatch',
      'shopId': shopId,
      'branchId': 'main',
      'name': 'Mismatch Branch Product',
      'barcode': 'MIS1',
      'quantity': 3,
      'buyingPrice': 2.0,
      'sellingPrice': 4.0,
      'lowStockThreshold': 5,
    });
    // Legacy/imported batch whose branch bookkeeping does not match the row.
    await db.saveBatchRecord({
      'id': 'b_mismatch',
      'shopId': shopId,
      'itemId': 'p_mismatch',
      'branchId': 'store_front',
      'quantity': 3,
      'buyingPrice': 2.0,
      'sellingPrice': 4.0,
      'expiry': soon(),
    });

    final rows = await first(db.watchProducts(shopId, branchId: 'main'));
    expect(rows, hasLength(1));
    expect(parseDT(rows.single['expiry']), isNotNull);
  });

  test('Product Info expiry survives a restock whose batch has no expiry',
      () async {
    const shopId = 'restart_info_expiry';
    final user = admin(shopId);

    await repo.registerItem(user, {
      'id': 'p_info',
      'name': 'Info Expiry Product',
      'barcode': 'INFO1',
      'branchId': 'main',
      'quantity': 0,
      'buyingPrice': 2.0,
      'sellingPrice': 4.0,
      'expiryDate': soon(),
    });

    var rows = await first(db.watchProducts(shopId, branchId: 'main'));
    expect(parseDT(rows.single['expiry']), isNotNull,
        reason: 'Registering without stock must keep the Product Info expiry');

    // The step-by-step restock carries only the required fields (no expiry).
    await repo.recordRestock(user, {
      'shopId': shopId,
      'itemId': 'p_info',
      'itemName': 'Info Expiry Product',
      'addedQuantity': 5,
      'buyingPrice': 2.0,
      'sellingPrice': 4.0,
      'branchId': 'main',
    });

    rows = await first(db.watchProducts(shopId, branchId: 'main'));
    expect(parseDT(rows.single['expiry']), isNotNull,
        reason: 'An expiry-less batch must not erase the known expiry');
  });

  test('startup repair rebuilds the cache and re-raises the alert', () async {
    const shopId = 'restart_repair';

    await db.saveProduct({
      'id': 'p_repair',
      'shopId': shopId,
      'branchId': 'main',
      'name': 'Repaired Product',
      'barcode': 'REP1',
      'quantity': 9,
      'buyingPrice': 1.0,
      'sellingPrice': 2.0,
      'lowStockThreshold': 5,
    });
    await db.saveBatchRecord({
      'id': 'b_repair',
      'shopId': shopId,
      'itemId': 'p_repair',
      'branchId': 'main',
      'quantity': 9,
      'buyingPrice': 1.0,
      'sellingPrice': 2.0,
      'expiry': soon(),
    });

    final repaired = await db.repairExpiryCache(shopId);
    expect(repaired, greaterThan(0));

    final product =
        await db.query('products', where: 'id = ?', whereArgs: ['p_repair']);
    expect(product, hasLength(1));
    expect(parseDT(product.single['expiry']), isNotNull,
        reason: 'Repair must persist the expiry on the product row');
    expect(await db.repairExpiryCache(shopId), 0, reason: 'idempotent');

    await repo.refreshShopExpiryAlerts(shopId);
    final notifications = await first(db.watchNotifications(shopId));
    expect(
      notifications.any((n) => n['type'] == 'expiring_soon'),
      isTrue,
      reason: 'Restart must re-raise the expiring soon alert',
    );
  });
}
