import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/db/app_database.dart';
import 'package:inventory_manager/core/models/models.dart';
import 'package:inventory_manager/core/repositories/inventory_repository.dart';
import 'package:inventory_manager/core/services/database_service.dart';
import 'package:inventory_manager/core/services/sync/sync_engine_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  AppUser admin(String shopId, {String branchId = 'main'}) => AppUser(
        id: 'user_$shopId',
        email: 'admin@$shopId.test',
        username: 'admin_$shopId',
        fullName: 'Admin',
        roles: [UserRole.admin],
        shopId: shopId,
        branchId: branchId,
        branchName: 'Main',
        isActive: true,
      );

  Future<void> cleanShop(String shopId) async {
    await db.db.transaction(() async {
      await (db.db.delete(db.db.products)
            ..where((t) => t.shopId.equals(shopId)))
          .go();
      await (db.db.delete(db.db.batches)
            ..where((t) => t.shopId.equals(shopId)))
          .go();
      await (db.db.delete(db.db.productStocks)
            ..where((t) => t.shopId.equals(shopId)))
          .go();
      await (db.db.delete(db.db.purchases)
            ..where((t) => t.shopId.equals(shopId)))
          .go();
      await (db.db.delete(db.db.sales)..where((t) => t.shopId.equals(shopId)))
          .go();
      await (db.db.delete(db.db.syncOutbox)
            ..where((t) => t.shopId.equals(shopId)))
          .go();
    });
  }

  DateTime? batchExpiry(Map<String, dynamic> batch) =>
      parseDT(batch['expiry'] ?? batch['expiryDate'] ?? batch['exp']);

  group('Automatic batch management (no manual batch numbers)', () {
    test('product creation generates a batch label and keeps expiry', () async {
      const shopId = 'auto_batch_create';
      await cleanShop(shopId);
      final user = admin(shopId);

      await repo.registerItem(user, {
        'id': 'prod_create',
        'name': 'Amoxicillin 500mg',
        'barcode': 'AMX-500',
        'branchId': 'main',
        'quantity': 40,
        'buyingPrice': 4.0,
        'sellingPrice': 8.0,
        'lowStockThreshold': 5,
        'expiryDate': DateTime.utc(2030, 5, 1).toIso8601String(),
      });

      final batches = await db.query(
        'batches',
        where: 'shop_id = ? AND item_id = ?',
        whereArgs: [shopId, 'prod_create'],
      );
      expect(batches, hasLength(1));
      final label = batches.first['batchNumber']?.toString() ?? '';
      expect(label.trim(), isNotEmpty,
          reason: 'Batch label must be generated automatically');
      expect(label, startsWith('B-'));

      final expiry = batchExpiry(batches.first);
      expect(expiry, isNotNull);
      expect(expiry!.toUtc().year, 2030);
      expect(expiry.toUtc().month, 5);
      expect(expiry.toUtc().day, 1);

      final product = (await db.query(
        'products',
        where: 'id = ?',
        whereArgs: ['prod_create'],
      ))
          .single;
      expect(product['expiryDate'], isNotNull);

      // The expiry and generated batch label reach the sync outbox, so other
      // devices receive identical product and batch records.
      final outbox = await db.db.select(db.db.syncOutbox).get();
      final productEvent = outbox.firstWhere((e) =>
          e.shopId == shopId &&
          e.entityTable == 'products' &&
          e.recordId == 'prod_create');
      final productPayload =
          jsonDecode(productEvent.payloadJson!) as Map<String, dynamic>;
      expect(productPayload['expiryDate'], isNotNull);

      final batchEvent = outbox.firstWhere(
          (e) => e.shopId == shopId && e.entityTable == 'batches');
      final batchPayload =
          jsonDecode(batchEvent.payloadJson!) as Map<String, dynamic>;
      expect(batchPayload['batchNumber']?.toString().trim(), isNotEmpty);
      expect(batchPayload['expiryDate'] ?? batchPayload['expiry'], isNotNull);
    });

    test('restock and purchase create labelled batches without user input',
        () async {
      const shopId = 'auto_batch_restock';
      await cleanShop(shopId);
      final user = admin(shopId);

      await repo.registerItem(user, {
        'id': 'prod_restock',
        'name': 'Paracetamol 500mg',
        'barcode': 'PCM-500',
        'branchId': 'main',
        'quantity': 10,
        'buyingPrice': 4.0,
        'sellingPrice': 8.0,
        'lowStockThreshold': 5,
        'expiryDate': DateTime.utc(2030, 5, 1).toIso8601String(),
      });

      // No 'batchNumber' key anywhere in these payloads.
      await repo.recordRestock(user, {
        'shopId': shopId,
        'itemId': 'prod_restock',
        'itemName': 'Paracetamol 500mg',
        'addedQuantity': 5.0,
        'buyingPrice': 6.0,
        'sellingPrice': 9.0,
        'expiry': DateTime.utc(2031, 1, 1).toIso8601String(),
        'branchId': 'main',
      });

      await repo.recordPurchase(user, {
        'shopId': shopId,
        'branchId': 'main',
        'supplierName': 'Acme Pharma',
        'itemId': 'prod_restock',
        'itemName': 'Paracetamol 500mg',
        'barcode': 'PCM-500',
        'quantity': 7.0,
        'unitCost': 3.0,
        'sellingPrice': 7.0,
        'totalCost': 21.0,
        'expiry': DateTime.utc(2029, 1, 1).toIso8601String(),
      });

      final batches = await db.query(
        'batches',
        where: 'shop_id = ? AND item_id = ?',
        whereArgs: [shopId, 'prod_restock'],
      );
      expect(batches, hasLength(3));
      expect(batches.map((b) => b['id']).toSet(), hasLength(3));

      final labels =
          batches.map((b) => b['batchNumber']?.toString() ?? '').toList();
      expect(labels.every((l) => l.startsWith('B-')), isTrue);
      expect(labels.toSet(), hasLength(3),
          reason: 'Each batch must keep its own generated label');

      final product = (await db.query(
        'products',
        where: 'id = ?',
        whereArgs: ['prod_restock'],
      ))
          .single;
      expect((product['quantity'] as num).toDouble(), 22.0);
      // FEFO price derives from the earliest-expiring open batch (2029, cost 3).
      expect((product['buyingPrice'] as num).toDouble(), 3.0);

      // Automatic batch rows keep flowing into the sync outbox.
      final outbox = await db.db.select(db.db.syncOutbox).get();
      final batchEvents = outbox
          .where((e) =>
              e.shopId == shopId &&
              e.entityTable == 'batches' &&
              e.payloadJson != null)
          .toList();
      expect(batchEvents, isNotEmpty);
      for (final event in batchEvents) {
        final payload = jsonDecode(event.payloadJson!) as Map<String, dynamic>;
        final label = payload['batchNumber']?.toString() ?? '';
        expect(label.trim(), isNotEmpty,
            reason: 'Sync payload must carry the generated batch label');
      }
    });

    test('FEFO sale consumes the earliest-expiring batch first', () async {
      const shopId = 'auto_batch_fefo';
      await cleanShop(shopId);
      final user = admin(shopId);

      await repo.registerItem(user, {
        'id': 'prod_fefo',
        'name': 'Ibuprofen 400mg',
        'barcode': 'IBU-400',
        'branchId': 'main',
        'quantity': 10,
        'buyingPrice': 4.0,
        'sellingPrice': 8.0,
        'lowStockThreshold': 5,
        'expiryDate': DateTime.utc(2030, 5, 1).toIso8601String(),
      });

      await repo.recordRestock(user, {
        'shopId': shopId,
        'itemId': 'prod_fefo',
        'itemName': 'Ibuprofen 400mg',
        'addedQuantity': 5.0,
        'buyingPrice': 6.0,
        'sellingPrice': 9.0,
        'expiry': DateTime.utc(2031, 1, 1).toIso8601String(),
        'branchId': 'main',
      });

      await repo.recordPurchase(user, {
        'shopId': shopId,
        'branchId': 'main',
        'supplierName': 'Acme Pharma',
        'itemId': 'prod_fefo',
        'itemName': 'Ibuprofen 400mg',
        'barcode': 'IBU-400',
        'quantity': 7.0,
        'unitCost': 3.0,
        'sellingPrice': 7.0,
        'totalCost': 21.0,
        'expiry': DateTime.utc(2029, 1, 1).toIso8601String(),
      });

      await repo.recordSale(user, {
        'shopId': shopId,
        'branchId': 'main',
        'itemId': 'prod_fefo',
        'itemName': 'Ibuprofen 400mg',
        'customerName': 'Walk-in',
        'isDebt': false,
        'amountPaid': 84.0,
        'totalPrice': 84.0,
        'sellingPrice': 7.0,
        'quantity': 12.0,
      });

      final batches = await db.query(
        'batches',
        where: 'shop_id = ? AND item_id = ?',
        whereArgs: [shopId, 'prod_fefo'],
      );
      final byExpiry = <int, double>{};
      for (final b in batches) {
        final exp = batchExpiry(b);
        byExpiry[exp!.toUtc().year] = (b['quantity'] as num).toDouble();
      }
      expect(byExpiry[2029], 0.0,
          reason: 'Earliest-expiring batch is consumed first');
      expect(byExpiry[2030], 5.0);
      expect(byExpiry[2031], 5.0);

      final product = (await db.query(
        'products',
        where: 'id = ?',
        whereArgs: ['prod_fefo'],
      ))
          .single;
      expect((product['quantity'] as num).toDouble(), 10.0);
    });
  });

  test('generated batch labels and expiry survive device-to-device pull',
      () async {
    const shopId = 'auto_batch_sync_pull';
    await cleanShop(shopId);
    final user = admin(shopId);

    await repo.registerItem(user, {
      'id': 'prod_pull',
      'name': 'Metformin 500mg',
      'barcode': 'MET-500',
      'branchId': 'main',
      'quantity': 12,
      'buyingPrice': 5.0,
      'sellingPrice': 9.0,
      'lowStockThreshold': 5,
      'expiryDate': DateTime.utc(2033, 4, 20).toIso8601String(),
    });

    final outbox = await db.db.select(db.db.syncOutbox).get();
    final productEvent = outbox.firstWhere((e) =>
        e.shopId == shopId &&
        e.entityTable == 'products' &&
        e.recordId == 'prod_pull');
    final batchEvent = outbox.firstWhere(
        (e) => e.shopId == shopId && e.entityTable == 'batches');
    final productPayload =
        jsonDecode(productEvent.payloadJson!) as Map<String, dynamic>;
    final batchPayload =
        jsonDecode(batchEvent.payloadJson!) as Map<String, dynamic>;
    final expectedLabel = batchPayload['batchNumber']?.toString();

    await cleanShop(shopId);

    final engine = SyncEngineService(db: db.db);
    await engine.applyRemoteUpsertForTest(
        'products', 'prod_pull', productPayload);
    await engine.applyRemoteUpsertForTest(
        'batches', batchEvent.recordId, batchPayload);

    final batches = await db.query(
      'batches',
      where: 'shop_id = ? AND item_id = ?',
      whereArgs: [shopId, 'prod_pull'],
    );
    expect(batches, hasLength(1),
        reason: 'A pulled batch must be stored on the second device');
    expect(batches.first['batchNumber'], expectedLabel);
    expect(batchExpiry(batches.first)!.toUtc().year, 2033);
    expect((batches.first['quantity'] as num).toDouble(), 12.0);
  });

  group('Product expiry edits keep batch-level expiry accurate', () {
    test('changing product expiry only updates batches with the old expiry',
        () async {
      const shopId = 'expiry_propagation';
      await cleanShop(shopId);
      final user = admin(shopId);

      await repo.registerItem(user, {
        'id': 'prod_expiry',
        'name': 'Cetirizine 10mg',
        'barcode': 'CTZ-10',
        'branchId': 'main',
        'quantity': 10,
        'buyingPrice': 2.0,
        'sellingPrice': 5.0,
        'lowStockThreshold': 5,
        'expiryDate': DateTime.utc(2030, 5, 1).toIso8601String(),
      });
      await repo.recordRestock(user, {
        'shopId': shopId,
        'itemId': 'prod_expiry',
        'itemName': 'Cetirizine 10mg',
        'addedQuantity': 5.0,
        'buyingPrice': 2.5,
        'sellingPrice': 5.0,
        'expiry': DateTime.utc(2031, 1, 1).toIso8601String(),
        'branchId': 'main',
      });

      final before = await db.query(
        'batches',
        where: 'shop_id = ? AND item_id = ?',
        whereArgs: [shopId, 'prod_expiry'],
      );
      final firstLabel = before
          .firstWhere((b) => batchExpiry(b)!.toUtc().year == 2030)['batchNumber'];

      await repo.propagateProductExpiry(
        shopId: shopId,
        itemId: 'prod_expiry',
        branchId: 'main',
        previousExpiry: DateTime.utc(2030, 5, 1),
        newExpiry: DateTime.utc(2030, 9, 9),
      );

      var batches = await db.query(
        'batches',
        where: 'shop_id = ? AND item_id = ?',
        whereArgs: [shopId, 'prod_expiry'],
      );
      final updated = batches
          .firstWhere((b) => batchExpiry(b)!.toUtc().year == 2030);
      expect(batchExpiry(updated)!.toUtc().month, 9);
      expect(batchExpiry(updated)!.toUtc().day, 9);
      expect(updated['batchNumber'], firstLabel,
          reason: 'Batch labels must not be rewritten');
      expect((updated['quantity'] as num).toDouble(), 10.0);

      final untouched = batches
          .firstWhere((b) => batchExpiry(b)!.toUtc().year == 2031);
      expect((untouched['quantity'] as num).toDouble(), 5.0);

      // Clearing the expiry must not delete the batch or its label/quantity.
      await repo.propagateProductExpiry(
        shopId: shopId,
        itemId: 'prod_expiry',
        branchId: 'main',
        previousExpiry: DateTime.utc(2030, 9, 9),
        newExpiry: null,
      );
      batches = await db.query(
        'batches',
        where: 'shop_id = ? AND item_id = ?',
        whereArgs: [shopId, 'prod_expiry'],
      );
      final cleared = batches.firstWhere(
        (b) => b['id'].toString() == updated['id'].toString(),
      );
      expect(batchExpiry(cleared), isNull);
      expect(cleared['batchNumber'], firstLabel);
      expect((cleared['quantity'] as num).toDouble(), 10.0);
    });

    test('unrelated product edits preserve the existing expiry', () async {
      const shopId = 'expiry_preserved';
      await cleanShop(shopId);
      final user = admin(shopId);

      await repo.registerItem(user, {
        'id': 'prod_keep_expiry',
        'name': 'Vitamin C',
        'barcode': 'VTC-1',
        'branchId': 'main',
        'quantity': 6,
        'buyingPrice': 3.0,
        'sellingPrice': 6.0,
        'lowStockThreshold': 5,
        'expiryDate': DateTime.utc(2032, 3, 15).toIso8601String(),
      });

      // Simulate editing unrelated fields through the product update path.
      await db.update('products', 'prod_keep_expiry', {
        'shopId': shopId,
        'branchId': 'main',
        'name': 'Vitamin C 1000mg',
        'sellingPrice': 7.0,
      });

      final product = (await db.query(
        'products',
        where: 'id = ?',
        whereArgs: ['prod_keep_expiry'],
      ))
          .single;
      expect(product['name'], 'Vitamin C 1000mg');
      expect(product['expiryDate'], isNotNull);
      final stored = parseDT(product['expiryDate'])!.toUtc();
      expect(stored.year, 2032);
      expect(stored.month, 3);
      expect(stored.day, 15);
    });

    test('expiry edits keep the synced batch payload complete', () async {
      const shopId = 'expiry_payload_intact';
      await cleanShop(shopId);
      final user = admin(shopId);

      await repo.registerItem(user, {
        'id': 'prod_payload',
        'name': 'Omeprazole 20mg',
        'barcode': 'OMP-20',
        'branchId': 'main',
        'quantity': 14,
        'buyingPrice': 3.5,
        'sellingPrice': 7.5,
        'lowStockThreshold': 5,
        'expiryDate': DateTime.utc(2030, 6, 1).toIso8601String(),
      });

      final before = (await db.query('batches',
              where: 'shop_id = ? AND item_id = ?',
              whereArgs: [shopId, 'prod_payload']))
          .single;

      await repo.propagateProductExpiry(
        shopId: shopId,
        itemId: 'prod_payload',
        branchId: 'main',
        previousExpiry: DateTime.utc(2030, 6, 1),
        newExpiry: DateTime.utc(2030, 12, 24),
      );

      final after = (await db.query('batches',
              where: 'shop_id = ? AND item_id = ?',
              whereArgs: [shopId, 'prod_payload']))
          .single;
      expect(after['id'], before['id'], reason: 'Batch identity is stable');
      expect(after['batchNumber'], before['batchNumber'],
          reason: 'Batch labels are never rewritten');
      expect((after['quantity'] as num).toDouble(), 14.0);
      expect((after['buyingPrice'] as num).toDouble(), 3.5);
      expect((after['sellingPrice'] as num).toDouble(), 7.5);
      expect(batchExpiry(after)!.toUtc().month, 12);

      // The outbox update must carry quantity and prices, so a server applying
      // only the expiry change can never zero the batch.
      final outbox = await db.db.select(db.db.syncOutbox).get();
      final updates = outbox
          .where((e) =>
              e.shopId == shopId &&
              e.entityTable == 'batches' &&
              e.operation == 'update')
          .toList();
      expect(updates, isNotEmpty);
      final payload =
          jsonDecode(updates.last.payloadJson!) as Map<String, dynamic>;
      expect(payload['id'], before['id']);
      expect((payload['quantity'] as num).toDouble(), 14.0);
      expect((payload['buyingPrice'] as num).toDouble(), 3.5);
      expect((payload['sellingPrice'] as num).toDouble(), 7.5);
      expect(payload['batchNumber'], before['batchNumber']);
      expect(parseDT(payload['expiry'])!.toUtc().month, 12);
    });

    test('expiry alerts appear for new products and restocks, and clear',
        () async {
      const shopId = 'expiry_alerts';
      await cleanShop(shopId);
      final user = admin(shopId);
      final soon = DateTime.now().add(const Duration(days: 12));

      await repo.registerItem(user, {
        'id': 'prod_alert',
        'name': 'Amlodipine 5mg',
        'barcode': 'AML-5',
        'branchId': 'main',
        'quantity': 20,
        'buyingPrice': 2.0,
        'sellingPrice': 5.0,
        'lowStockThreshold': 5,
        'expiryDate': soon,
      });

      var alerts = await db.watchNotifications(shopId).first;
      expect(alerts.map((n) => n['type']), contains('expiring_soon'),
          reason: 'A new product must raise its expiry alert immediately');

      await repo.recordRestock(user, {
        'shopId': shopId,
        'itemId': 'prod_alert',
        'itemName': 'Amlodipine 5mg',
        'addedQuantity': 5,
        'buyingPrice': 2.0,
        'sellingPrice': 5.0,
        // Later than the first batch, so the product-level (soonest) expiry
        // stays the 12-day one and the alert keeps firing after the restock.
        'expiry': DateTime.now().add(const Duration(days: 60)),
        'branchId': 'main',
      });

      alerts = await db.watchNotifications(shopId).first;
      expect(alerts.map((n) => n['type']), contains('expiring_soon'));

      // Moving the expiry far into the future clears the soon alert.
      await repo.propagateProductExpiry(
        shopId: shopId,
        itemId: 'prod_alert',
        branchId: 'main',
        previousExpiry: parseDT(
            (await db.query('products',
                    where: 'id = ?', whereArgs: ['prod_alert']))
                .single['expiryDate']),
        newExpiry: DateTime.now().add(const Duration(days: 400)),
      );

      alerts = await db.watchNotifications(shopId).first;
      expect(alerts.map((n) => n['type']), isNot(contains('expiring_soon')));
    });

    test('purchase records keep their expiry for the purchase view',
        () async {
      const shopId = 'purchase_expiry';
      await cleanShop(shopId);
      final user = admin(shopId);
      final expiry = DateTime.now().add(const Duration(days: 45));

      await repo.recordPurchase(user, {
        'shopId': shopId,
        'branchId': 'main',
        'supplierName': 'Acme Pharma',
        'itemName': 'Losartan 50mg',
        'barcode': 'LOS-50',
        'quantity': 9,
        'unitCost': 2.0,
        'sellingPrice': 5.0,
        'totalCost': 18.0,
        'expiry': expiry,
      });

      final purchase = (await db.query('purchases',
              where: 'shop_id = ? AND item_name = ?',
              whereArgs: [shopId, 'Losartan 50mg']))
          .single;
      expect(purchase['expiryDate'], isNotNull,
          reason: 'Purchases entered in the app store the expiry date');
      expect(parseDT(purchase['expiryDate'])!.toUtc().day, expiry.toUtc().day);
    });

    test('restock preserves a supplied batch number and keeps labels unique',
        () async {
      const shopId = 'batch_label_preserved';
      await cleanShop(shopId);
      final user = admin(shopId);

      await repo.registerItem(user, {
        'id': 'prod_legacy',
        'name': 'Ranitidine 150mg',
        'barcode': 'RAN-150',
        'branchId': 'main',
        'quantity': 5,
        'buyingPrice': 1.0,
        'sellingPrice': 3.0,
        'lowStockThreshold': 5,
        'expiryDate': DateTime.utc(2031, 1, 1).toIso8601String(),
      });

      Future<void> restock({String? batchNumber}) =>
          repo.recordRestock(user, {
            'shopId': shopId,
            'itemId': 'prod_legacy',
            'itemName': 'Ranitidine 150mg',
            'addedQuantity': 4,
            'buyingPrice': 1.0,
            'sellingPrice': 3.0,
            'expiry': DateTime.utc(2031, 6, 1).toIso8601String(),
            'branchId': 'main',
            if (batchNumber != null) 'batchNumber': batchNumber,
            if (batchNumber != null) 'lowStockThreshold': 9,
          });

      await restock(batchNumber: 'IMPORT-ABC-1');
      await restock();
      await restock();

      final batches = await db.query('batches',
          where: 'shop_id = ? AND item_id = ?',
          whereArgs: [shopId, 'prod_legacy']);
      expect(batches, hasLength(4));
      expect(
          batches.any((b) => b['batchNumber'] == 'IMPORT-ABC-1'), isTrue,
          reason: 'Imported/legacy batch numbers must not be rewritten');
      final generated = batches
          .where((b) => b['batchNumber'] != 'IMPORT-ABC-1')
          .map((b) => b['batchNumber']?.toString() ?? '')
          .toList();
      expect(generated.toSet(), hasLength(generated.length),
          reason: 'Generated labels must be unique per batch');

      final product = (await db.query('products',
              where: 'id = ?', whereArgs: ['prod_legacy']))
          .single;
      expect(product['lowStockThreshold'], 9,
          reason: 'Restock threshold edits must persist');
    });
  });
}
