import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:uuid/uuid.dart';
import '../services/database_service.dart';
import '../services/validation_service.dart';
import '../models/models.dart';
import '../db/app_database.dart';
import 'package:drift/drift.dart';

class InventoryRepository {
  final DatabaseService _local = DatabaseService();
  final ValidationService _validator = ValidationService();
  final _uuid = Uuid();

  DateTime? _parseDate(dynamic val) => parseDT(val);

  /// Generates a human-readable batch label for a new batch.
  ///
  /// Batch numbers are internal bookkeeping only: users never type one. The
  /// batch's true identity remains its UUID [id]; this label keeps batch
  /// history readable in audit trails and reports.
  String _generateBatchNumber() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final suffix = _uuid.v4().replaceAll('-', '').substring(0, 4).toUpperCase();
    return 'B-$stamp-$suffix';
  }

  double _parseAmount(dynamic val, {double fallback = 0.0}) {
    if (val == null) return fallback;
    if (val is num) return val.toDouble();
    return double.tryParse(val.toString().trim()) ?? fallback;
  }

  /// First strictly-positive candidate, or 0.0 when every candidate is
  /// missing/zero. Used so a price is never replaced by 0 when a real one is
  /// already known (a restock form with a blank price field, a remote snapshot
  /// without prices, etc.).
  double _firstPositivePrice(List<double?> candidates) {
    for (final c in candidates) {
      if (c != null && c > 0) return c;
    }
    return 0.0;
  }

  Future<String> registerItem(AppUser user, Map<String, dynamic> data,
      {bool forceNew = false}) async {
    if (!user.hasPermission(AppUser.pAddEditProducts)) {
      throw Exception('Permission denied: cannot add products.');
    }
    final initialQty = _parseAmount(data['quantity']);
    final branchId = data['branchId'] ?? user.branchId;

    // If data comes with a pre-assigned ID this is NOT a brand-new product
    // (e.g. called from recordPurchase with forceNew:true for a freshly-minted UUID).
    // Pass that ID to the validator so it skips the barcode / batch-number duplicate
    // guards — those checks are only meaningful for truly new definitions.
    final existingId = (data['id'] ?? data['uniqueId'])?.toString();
    await _validator.validateProduct(
      user.shopId,
      data['name'] ?? '',
      data['barcode'] ?? '',
      batchNumber: data['batchNumber'],
      branchId: branchId,
      currentItemId: existingId, // null → new; non-null → skip dup checks
    );

    // ── Duplicate / merge check (only when not force-creating a new slot) ──
    if (!forceNew) {
      final name = data['name']?.toString() ?? '';
      final barcode = data['barcode']?.toString() ?? '';
      final cleanName = name.trim();
      final cleanBarcode = barcode.trim();

      String queryWhere =
          'shop_id = ? AND (branch_id = ? OR (branch_id IS NULL AND ? = "main")) AND sync_status <> ?';
      List<dynamic> queryArgs = [
        user.shopId,
        branchId,
        branchId,
        'pendingDelete'
      ];

      if (cleanBarcode.isNotEmpty) {
        queryWhere += ' AND (LOWER(barcode) = ? OR LOWER(name) = ?)';
        queryArgs.addAll([cleanBarcode.toLowerCase(), cleanName.toLowerCase()]);
      } else if (cleanName.isNotEmpty) {
        queryWhere += ' AND LOWER(name) = ?';
        queryArgs.add(cleanName.toLowerCase());
      }

      // Only run the merge-into-existing path when the caller hasn't provided
      // a specific item ID (i.e. truly new registration, not an edit).
      final incomingId = (data['id'] ?? data['uniqueId'])?.toString() ?? '';
      if (incomingId.isEmpty) {
        final existing = await _local.query('products',
            where: queryWhere, whereArgs: queryArgs);

        if (existing.isNotEmpty) {
          final existingItem = existing.first;
          final existingItemId = existingItem['id'];
          final incomingQty = _parseAmount(data['quantity']);

          if (incomingQty > 0) {
            await recordRestock(user, {
              'shopId': user.shopId,
              'itemId': existingItemId,
              'itemName': existingItem['name'],
              'addedQuantity': incomingQty,
              'buyingPrice': data['buyingPrice'] ?? existingItem['buyingPrice'],
              'sellingPrice':
                  data['sellingPrice'] ?? existingItem['sellingPrice'],
              'expiry': data['expiry'] ?? data['expiryDate'] ?? data['exp'],
              'supplierName': data['supplierName'] ?? 'Unknown',
              'branchId': branchId,
            });
          }
          return existingItemId;
        }
      }
    }

    // ── Create new product definition ─────────────────────────────────────
    final id = data['uniqueId'] ?? data['id'] ?? _uuid.v4();
    final sellingPrice = _parseAmount(data['sellingPrice']);

    final finalData = {
      ...data,
      'id': id,
      'shopId': user.shopId,
      'quantity': initialQty,
      'syncStatus': 0,
      'lastUpdated': DateTime.now().toIso8601String(),
    };

    await _local.saveProduct(finalData);

    if (sellingPrice <= 0.01 && !user.hasPermission(AppUser.pSetSellingPrice)) {
      await _local.addNotification({
        'id': _uuid.v4(),
        'shopId': user.shopId,
        'branchId': branchId,
        'title': 'Item requires pricing',
        'message': 'Item "${data['name']}" requires a selling price.',
        'type': 'pricing_alert',
        'priority': 'high',
        'targetRole': 'admin',
        'itemId': id,
        'relatedEntityId': id,
        'createdBy': user.username,
        'route': 'edit_product',
      });
    }

    if (initialQty > 0) {
      await recordRestock(
          user,
          {
            'shopId': user.shopId,
            'itemId': id,
            'itemName': data['name'],
            'addedQuantity': initialQty,
            'buyingPrice': data['buyingPrice'],
            'sellingPrice': sellingPrice,
            'expiryDate':
                _parseDate(data['expiryDate'])?.toUtc().toIso8601String(),
            'supplierName': data['supplierName'],
            'branchId': branchId,
            'type': 'initial',
          },
          silent: true);
    } else {
      await _recalculateItemStock(user.shopId, id, branchId: branchId);
    }

    // A brand-new product still needs its expiry alert: the restock above is
    // silent, so the stock triggers never ran for it.
    final created = await _local.query('products',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (created.isNotEmpty) {
      await _refreshExpiryAlert(user.shopId, created.first, branchId: branchId);
    }

    await recordAuditLog(user.shopId, user.username, 'ADD_PRODUCT',
        'Added Product: ${data['name']}',
        branchId: branchId);
    return id;
  }

  Future<void> _checkStockTriggers(AppUser user, Map<String, dynamic> product,
      {String? branchId}) async {
    final effectiveBranchId = branchId ?? product['branchId'] ?? 'main';
    final qty =
        await _getBranchStock(user.shopId, product['id'], effectiveBranchId);
    final lt = (product['lowStockThreshold'] ?? 5) as num;
    final name = product['name'];
    final id = product['id'];

    if (qty <= 0) {
      // Clear any stale low_stock first so we only have one active out_of_stock.
      await _local.clearProductNotifications(user.shopId, id, 'low_stock',
          branchId: effectiveBranchId);
      await _local.addNotification({
        'id': _uuid.v4(),
        'shopId': user.shopId,
        'branchId': effectiveBranchId,
        'title': 'OUT OF STOCK',
        'message': '$name is completely out of stock in $effectiveBranchId!',
        'type': 'out_of_stock',
        'targetRole': 'all',
        'itemId': id,
        'route': 'inventory',
      });
    } else if (qty <= lt) {
      // Clear out of stock as we now have some
      await _local.clearProductNotifications(user.shopId, id, 'out_of_stock',
          branchId: effectiveBranchId);
      await _local.addNotification({
        'id': _uuid.v4(),
        'shopId': user.shopId,
        'branchId': effectiveBranchId,
        'title': 'Low Stock Alert',
        'message': '$name is low on stock in $effectiveBranchId ($qty left).',
        'type': 'low_stock',
        'targetRole': 'all',
        'itemId': id,
        'route': 'inventory',
      });
    } else {
      // Healthy stock - clear both
      await _local.clearProductNotifications(user.shopId, id, 'out_of_stock',
          branchId: effectiveBranchId);
      await _local.clearProductNotifications(user.shopId, id, 'low_stock',
          branchId: effectiveBranchId);
    }

    await _refreshExpiryAlert(user.shopId, product,
        branchId: effectiveBranchId);
  }

  /// Adds, refreshes or clears the expiry alerts for one product.
  ///
  /// The product's cached expiry is the soonest active batch expiry (maintained
  /// by [_recalculateItemStock]), so this stays correct after restocks and
  /// product-level expiry edits.
  Future<void> _refreshExpiryAlert(String shopId, Map<String, dynamic> product,
      {String? branchId}) async {
    final effectiveBranchId =
        branchId ?? product['branchId']?.toString() ?? 'main';
    final id = product['id'];
    final name = product['name'];

    // The soonest OPEN batch expiry is the source of truth: the product-level
    // cache can be stale (e.g. right after the expiring batch was sold out),
    // which used to leave the "Expiring soon" warning on screen with no such
    // stock left. Reading the ledger here clears the warning on the sale itself.
    final db = _local.db;
    final openBatches = await (db.select(db.batches)
          ..where((t) =>
              t.shopId.equals(shopId) &
              t.itemId.equals(id.toString()) &
              t.quantity.isBiggerThanValue(0)))
        .get();
    DateTime? exp;
    for (final b in openBatches) {
      final batchExpiry = b.expiryDate;
      if (batchExpiry == null) continue;
      final local = batchExpiry.toLocal();
      if (exp == null || local.isBefore(exp!)) exp = local;
    }
    // Fall back to the product's cached expiry: it is maintained from this
    // same ledger by _recalculateItemStock, and covers the Product Info case
    // where no batch ever carried an expiry date.
    if (exp == null) {
      exp = _parseDate(
          product['expiryDate'] ?? product['expiry'] ?? product['exp']);
    }

    // Clear every stale expiry alert first — both the stock-trigger types and
    // the legacy scan types — then re-raise the one that still applies below,
    // so no warning survives the stock that caused it.
    for (final staleType in const [
      'expired',
      'expiring_soon',
      'expired_product',
      'expiry_warning',
    ]) {
      await _local.clearProductNotifications(shopId, id, staleType,
          branchId: effectiveBranchId);
    }

    if (exp == null) {
      await _local.clearProductNotifications(shopId, id, 'expired',
          branchId: effectiveBranchId);
      await _local.clearProductNotifications(shopId, id, 'expiring_soon',
          branchId: effectiveBranchId);
      return;
    }

    final now = DateTime.now();
    if (expiryDaysLeft(exp, now: now) < 0) {
      await _local.addNotification({
        'id': _uuid.v4(),
        'shopId': shopId,
        'branchId': effectiveBranchId,
        'title': 'EXPIRED',
        'message': '$name has reached its expiration date.',
        'type': 'expired',
        'targetRole': 'all',
        'itemId': id,
        'route': 'inventory',
      });
      return;
    }

    await _local.clearProductNotifications(shopId, id, 'expired',
        branchId: effectiveBranchId);
    final days = expiryDaysLeft(exp, now: now);
    if (days <= 30) {
      await _local.addNotification({
        'id': _uuid.v4(),
        'shopId': shopId,
        'branchId': effectiveBranchId,
        'title': 'EXPIRING SOON',
        'message': '$name will expire ${days == 0 ? 'today' : 'in $days days'}.',
        'type': 'expiring_soon',
        'targetRole': 'all',
        'itemId': id,
        'route': 'inventory',
      });
    } else {
      await _local.clearProductNotifications(shopId, id, 'expiring_soon',
          branchId: effectiveBranchId);
    }
  }

  /// Re-runs the expiry alert for a product after its dates were edited.
  Future<void> refreshExpiryAlerts({
    required String shopId,
    required String itemId,
    required String branchId,
  }) async {
    final rows = await _local.query('products',
        where: 'id = ?', whereArgs: [itemId], limit: 1);
    if (rows.isEmpty) return;
    if (rows.first['shopId']?.toString() != shopId) return;
    await _refreshExpiryAlert(shopId, rows.first, branchId: branchId);
  }

  /// Re-raises the expiry alerts for every product whose expiry is within the
  /// alert window. Run after a restart so alerts that were cleared while the
  /// product's expiry cache was stale come back with the badge.
  Future<void> refreshShopExpiryAlerts(String shopId) async {
    final rows = await _local.query('products',
        where: 'shop_id = ?', whereArgs: [shopId]);
    final now = DateTime.now();
    for (final product in rows) {
      final exp = _parseDate(
          product['expiryDate'] ?? product['expiry'] ?? product['exp']);
      if (exp == null) continue;
      if (expiryDaysLeft(exp, now: now) > 30) continue;
      await _refreshExpiryAlert(shopId, product,
          branchId: product['branchId']?.toString());
    }
  }

  Future<void> requestDeletion(
      AppUser user, String productId, String productName) async {
    await _local.addNotification({
      'id': _uuid.v4(),
      'shopId': user.shopId,
      'title': 'Deletion Request',
      'message': 'Request to delete "$productName" by ${user.username}.',
      'type': 'deletion_request',
      'targetRole': 'admin',
      'itemId': productId,
      'route': 'approve_deletion',
      'payloadJson': jsonEncode({'userId': user.id, 'productId': productId}),
    });
    await recordAuditLog(user.shopId, user.username, 'DELETE_REQUEST',
        'Requested deletion for $productName');
  }

  Future<double> _getBranchStock(
      String shopId, String productId, String branchId) async {
    final rows = await _local.query(
      'product_stocks',
      where: 'shop_id = ? AND product_id = ? AND branch_id = ?',
      whereArgs: [shopId, productId, branchId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final q = rows.first['quantity'];
      if (q is num) return q.toDouble();
    }
    return 0.0;
  }

  Future<void> updateProduct(
    AppUser user,
    String productId, {
    required String branchId,
    required Map<String, dynamic> updates,
    double? newExactStockQty,
  }) async {
    if (!user.hasPermission(AppUser.pAddEditProducts)) {
      throw Exception('Permission denied: cannot edit products.');
    }

    final existing = await _local.query('products',
        where: 'id = ?', whereArgs: [productId], limit: 1);
    if (existing.isEmpty) throw Exception('Product not found.');
    final before = existing.first;

    // 1) Definition updates (Drift-first).
    final defUpdates = <String, dynamic>{
      ...updates,
      'shopId': user.shopId,
      'branchId': branchId,
      'lastUpdated': DateTime.now().toIso8601String(),
    }..remove('quantity'); // stock is handled via batches/product_stocks.

    if (defUpdates.containsKey('sellingPrice')) {
      final canPrice = user.hasPermission(AppUser.pSetSellingPrice);
      if (!canPrice)
        throw Exception('Permission denied: cannot set selling price.');
    }

    await _local.update('products', productId, defUpdates);

    // 2) Stock exact-set (if requested).
    if (newExactStockQty != null) {
      if (!user.hasPermission(AppUser.pEditInventory)) {
        throw Exception('Permission denied: cannot adjust stock.');
      }
      await setProductStockExact(
        user: user,
        productId: productId,
        branchId: branchId,
        newQuantity: newExactStockQty,
      );
    }

    // 3) Audit logging (structured JSON in details).
    final after = (await _local.query('products',
            where: 'id = ?', whereArgs: [productId], limit: 1))
        .first;
    final oldBarcode = (before['barcode'] ?? '').toString();
    final newBarcode = (after['barcode'] ?? '').toString();
    if (oldBarcode != newBarcode) {
      await recordAuditLog(
        user.shopId,
        user.username,
        'BARCODE_EDIT',
        jsonEncode({
          'productId': productId,
          'product': after['name'],
          'oldBarcode': oldBarcode,
          'newBarcode': newBarcode,
          'branch': branchId,
          'user': user.username,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
        }),
        branchId: branchId,
      );
    }

    final oldSell = (before['sellingPrice'] ?? 0.0).toDouble();
    final newSell = (after['sellingPrice'] ?? 0.0).toDouble();
    if ((oldSell - newSell).abs() > 0.0001) {
      await recordAuditLog(
        user.shopId,
        user.username,
        'PRICE_CHANGE',
        jsonEncode({
          'productId': productId,
          'product': after['name'],
          'oldSellingPrice': oldSell,
          'newSellingPrice': newSell,
          'branch': branchId,
          'user': user.username,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
        }),
        branchId: branchId,
      );
    }

    await recordAuditLog(
      user.shopId,
      user.username,
      'EDIT_PRODUCT',
      jsonEncode({
        'productId': productId,
        'product': after['name'],
        'branch': branchId,
        'user': user.username,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
      }),
      branchId: branchId,
    );
  }

  Future<void> setProductStockExact({
    required AppUser user,
    required String productId,
    required String branchId,
    required double newQuantity,
  }) async {
    if (!user.hasPermission(AppUser.pEditInventory)) {
      throw Exception('Permission denied: cannot adjust stock.');
    }
    if (newQuantity < 0) throw Exception('Stock cannot be negative.');

    final productRaw = await _local.query('products',
        where: 'id = ?', whereArgs: [productId], limit: 1);
    if (productRaw.isEmpty) throw Exception('Product not found.');
    final product = productRaw.first;
    final name = product['name'] ?? '';

    // Use product_stocks as the current authoritative per-branch quantity cache.
    final oldQuantity = await _getBranchStock(user.shopId, productId, branchId);
    final delta = newQuantity - oldQuantity;
    if (delta.abs() < 0.0001) return;

    await _local.runTransaction(() async {
      if (delta > 0) {
        // Increase stock by adding an adjustment batch (traceable).
        await recordRestock(
          user,
          {
            'shopId': user.shopId,
            'itemId': productId,
            'itemName': name,
            'addedQuantity': delta,
            'buyingPrice': product['buyingPrice'] ?? 0.0,
            'sellingPrice': product['sellingPrice'] ?? 0.0,
            'expiryDate': null,
            'supplierName': 'Adjustment',
            'branchId': branchId,
          },
          silent: true,
        );
      } else {
        // Decrease stock by deducting from existing batches FEFO (no sale record).
        double remaining = (-delta);
        List<Map<String, dynamic>> batchesRaw = await _local.query(
          'batches',
          where:
              'shop_id = ? AND item_id = ? AND (branch_id = ? OR (branch_id IS NULL AND ? = \"main\")) AND quantity > 0',
          whereArgs: [user.shopId, productId, branchId, branchId],
        );
        if (batchesRaw.isEmpty && branchId != 'main') {
          batchesRaw = await _local.query(
            'batches',
            where:
                'shop_id = ? AND item_id = ? AND (branch_id = ? OR (branch_id IS NULL AND ? = \"main\")) AND quantity > 0',
            whereArgs: [user.shopId, productId, 'main', 'main'],
          );
        }
        if (batchesRaw.isEmpty)
          throw Exception('No stock available to deduct.');

        final mutable =
            batchesRaw.map((e) => Map<String, dynamic>.from(e)).toList();
        mutable.sort((a, b) {
          final tA = _parseDate(a['expiryDate']) ?? DateTime(2100);
          final tB = _parseDate(b['expiryDate']) ?? DateTime(2100);
          return tA.compareTo(tB);
        });

        for (final b in mutable) {
          if (remaining <= 0) break;
          final bQty = (b['quantity'] ?? 0.0).toDouble();
          if (bQty <= 0) continue;
          final deduct = bQty > remaining ? remaining : bQty;
          await _local.update('batches', b['id'], {'quantity': bQty - deduct});
          remaining -= deduct;
        }

        if (remaining > 0.0001) {
          throw Exception('Insufficient stock to set exact quantity.');
        }

        await _recalculateItemStock(user.shopId, productId, branchId: branchId);
      }

      await recordAuditLog(
        user.shopId,
        user.username,
        'QUANTITY_EDIT',
        jsonEncode({
          'productId': productId,
          'product': name,
          'oldQuantity': oldQuantity,
          'newQuantity': newQuantity,
          'delta': delta,
          'branch': branchId,
          'user': user.username,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
        }),
        branchId: branchId,
      );
    });
  }

  /// THE BATCH ENGINE: Direct/Global Restock Logic
  /// Every restock appends an independent, traceable batch record.
  Future<void> recordRestock(AppUser user, Map<String, dynamic> restockData,
      {bool isPurchase = false,
      bool silent = false,
      String? customAction}) async {
    if (!user.hasPermission(AppUser.pRestockInventory) && !isPurchase) {
      throw Exception('Permission denied: cannot restock/adjust stock.');
    }
    // Requires: itemId, itemName, addedQuantity, buyingPrice, expiryDate
    // NO duplicate detector constraint here because it operates on existing items.

    final String? itemId = restockData['itemId'];
    if (itemId == null)
      throw Exception("System Error: Item Identity is missing for restock.");
    final double incomingQty = _parseAmount(restockData['addedQuantity']);
    if (incomingQty <= 0)
      throw Exception("Restock quantity must be greater than zero.");

    // UTC Midnight Formatting strictly enforced for database consistency
    String? incomingExpiryStr;
    final dr = _parseDate(restockData['expiry'] ??
        restockData['expiryDate'] ??
        restockData['exp']);

    if (dr != null) {
      // Standardize to UTC Midnight string for reliable comparison
      final utc = DateTime.utc(dr.year, dr.month, dr.day);
      incomingExpiryStr = utc.toIso8601String();
    }

    final branchId = restockData['branchId'] ?? user.branchId;

    // ZERO-PRICE GUARD: a restock that leaves a price field blank must never
    // write 0 into the new batch (and from there into the product cache). Fall
    // back to the price already recorded on the product.
    final existingRows = await _local.query('products',
        where: 'id = ?', whereArgs: [itemId], limit: 1);
    final existingProduct =
        existingRows.isNotEmpty ? existingRows.first : null;
    final effectiveBuyingPrice = _firstPositivePrice([
      _parseAmount(restockData['buyingPrice']),
      existingProduct == null ? null : _parseAmount(existingProduct['buyingPrice']),
    ]);
    final effectiveSellingPrice = _firstPositivePrice([
      _parseAmount(restockData['sellingPrice']),
      existingProduct == null ? null : _parseAmount(existingProduct['sellingPrice']),
    ]);

    // Every restock creates its own batch: batches are never merged or reused,
    // so historical quantities and batch numbers stay intact.
    final String activeBatchId = _uuid.v4();

    final batchData = {
      'id': activeBatchId,
      'shopId': user.shopId,
      'itemId': itemId,
      'quantity': incomingQty,
      'buyingPrice': effectiveBuyingPrice,
      'sellingPrice': effectiveSellingPrice,
      'expiry': incomingExpiryStr,
      // Batch labels are generated automatically; a legacy/imported value is
      // preserved when present so historical records keep their numbering.
      'batchNumber': _resolvedBatchNumber(restockData['batchNumber']),
      'timestamp': DateTime.now().toIso8601String(),
      'syncStatus': 0,
      'branchId': restockData['branchId'] ?? user.branchId,
      'type': restockData['type'] ?? (isPurchase ? 'purchase' : 'restock'),
    };

    await _local.saveBatchRecord(batchData);

    // ── Update Product Threshold if specified ─────────────────────────────
    if (restockData.containsKey('lowStockThreshold')) {
      final lt = int.tryParse(restockData['lowStockThreshold'].toString());
      if (lt != null) {
        await _local.update('products', itemId, {
          'shopId': user.shopId,
          'branchId': branchId,
          'lowStockThreshold': lt,
        });
      }
    }

    await _recalculateItemStock(user.shopId, itemId,
        branchId: branchId,
        overrideBuyingPrice: effectiveBuyingPrice > 0 ? effectiveBuyingPrice : null,
        overrideSellingPrice:
            effectiveSellingPrice > 0 ? effectiveSellingPrice : null);

    // 4. Background Sync Removed

    if (!silent) {
      final action = customAction ?? (isPurchase ? 'PURCHASE' : 'RESTOCK');
      final detailMsg = customAction != null
          ? 'Restoration ($customAction) ${restockData['itemName']}: +$incomingQty units'
          : isPurchase
              ? 'Purchased ${restockData['itemName']}: +$incomingQty units'
              : 'Inventory Restocked ${restockData['itemName']}: +$incomingQty units';
      await recordAuditLog(user.shopId, user.username, action, detailMsg,
          branchId: branchId);
      // No routine 'restock_completed' notification — only critical stock alerts raised by _checkStockTriggers.

      // Stock trigger check only on intentional restocks (never on silent product-creation calls)
      final updated =
          await _local.query('products', where: 'id = ?', whereArgs: [itemId]);
      if (updated.isNotEmpty)
        await _checkStockTriggers(user, updated.first, branchId: branchId);
    }
  }

  String _resolvedBatchNumber(dynamic provided) {
    final existing = provided?.toString().trim() ?? '';
    return existing.isNotEmpty ? existing : _generateBatchNumber();
  }

  double _getRawBuyingPrice(Map<String, dynamic> b) {
    final val = b['buyingPrice'] ??
        b['buying_price'] ??
        b['buy_price'] ??
        b['unitCost'] ??
        b['unit_cost'];
    return (val as num?)?.toDouble() ?? 0.0;
  }

  double _getRawSellingPrice(Map<String, dynamic> b) {
    final val = b['sellingPrice'] ??
        b['selling_price'] ??
        b['sell_price'] ??
        b['unitPrice'] ??
        b['unit_price'] ??
        b['price'];
    return (val as num?)?.toDouble() ?? 0.0;
  }

  DateTime? _getRawExpiryDate(Map<String, dynamic> b) {
    final val = b['expiryDate'] ?? b['expiry_date'] ?? b['expiry'] ?? b['exp'];
    return _parseDate(val);
  }

  Future<void> forceRecalculate(String shopId, String itemId,
      {String? branchId}) async {
    await _recalculateItemStock(shopId, itemId, branchId: branchId);
  }

  /// Aligns open batch expiry dates with a product-level expiry edit.
  ///
  /// Only batches that carry the previous product expiry are updated, so stock
  /// purchased with a different expiry keeps its own date. Batch numbers and
  /// batch identities are never touched.
  Future<void> propagateProductExpiry({
    required String shopId,
    required String itemId,
    required String branchId,
    required DateTime? previousExpiry,
    required DateTime? newExpiry,
  }) async {
    bool sameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;
    if (previousExpiry == null && newExpiry == null) return;
    if (previousExpiry != null &&
        newExpiry != null &&
        sameDay(previousExpiry, newExpiry)) {
      return;
    }

    final batches = await _local.query(
      'batches',
      where:
          'shop_id = ? AND item_id = ? AND (branch_id = ? OR (branch_id IS NULL AND ? = "main"))',
      whereArgs: [shopId, itemId, branchId, branchId],
    );
    final normalizedExpiry = newExpiry == null
        ? null
        : DateTime.utc(newExpiry.year, newExpiry.month, newExpiry.day)
            .toIso8601String();

    for (final batch in batches) {
      // Never rewrite history: batches whose stock is already sold/consumed
      // keep the expiry they were received with.
      final qty = (batch['quantity'] as num?)?.toDouble() ?? 0.0;
      if (qty <= 0) continue;

      final batchExpiry =
          _parseDate(batch['expiry'] ?? batch['expiryDate'] ?? batch['exp']);
      final matchesPrevious = previousExpiry == null
          ? batchExpiry == null
          : (batchExpiry != null && sameDay(batchExpiry, previousExpiry));
      if (!matchesPrevious) continue;

      // Send an explicit, complete payload: an expiry-only partial payload
      // would let the server zero the batch quantity or prices.
      await _local.update('batches', batch['id'].toString(), {
        'id': batch['id'],
        'shopId': shopId,
        'branchId': batch['branchId'] ?? branchId,
        'itemId': itemId,
        'quantity': qty,
        'buyingPrice': _getRawBuyingPrice(batch),
        'sellingPrice': _getRawSellingPrice(batch),
        'batchNumber': batch['batchNumber'] ?? batch['batch_number'],
        'timestamp': batch['timestamp'],
        'type': batch['type'],
        'expiry': normalizedExpiry,
      });
    }

    await _recalculateItemStock(shopId, itemId, branchId: branchId);
    await refreshExpiryAlerts(
      shopId: shopId,
      itemId: itemId,
      branchId: branchId,
    );
  }

  /// Recalculates and writes the branch-scoped stock cache for [itemId].
  ///
  /// Pricing rule (source-of-truth):
  ///   1. Use the FIFO/FEFO price from active batch rows (highest priority).
  ///   2. Fall back to [overrideBuyingPrice]/[overrideSellingPrice] only when
  ///      no active batch provides a price (e.g. initial empty-stock registration).
  ///
  /// This guarantees that `products.buying_price` always matches the batch the
  /// system will draw stock from next, keeping every screen in sync.
  Future<Map<String, dynamic>> _recalculateItemStock(
    String shopId,
    String itemId, {
    double? overrideBuyingPrice,
    double? overrideSellingPrice,
    String? branchId,
    bool queueDerivedSync = false,
  }) async {
    // The product row owns the branch identity. When a caller does not pass a
    // branch (or passes one that differs from the row), fall back to the row's
    // own branch so batches, stock and the expiry cache all stay aligned.
    // products is keyed by (id, branch_id): the same product can exist in more
    // than one branch after a transfer, so pick the row for the branch being
    // recalculated instead of an arbitrary match.
    final itemRows = await _local.query('products',
        where: 'id = ?', whereArgs: [itemId]);
    final requestedBranch = (branchId ?? '').toString().trim();
    Map<String, dynamic>? itemRow;
    if (requestedBranch.isNotEmpty) {
      for (final row in itemRows) {
        if ((row['branchId'] ?? '').toString().trim() == requestedBranch) {
          itemRow = row;
          break;
        }
      }
    }
    itemRow ??= itemRows.isNotEmpty ? itemRows.first : null;
    final productBranchId =
        itemRow != null ? (itemRow['branchId']?.toString().trim() ?? '') : '';
    // Last-resort price fallback: what the product row already holds, so a
    // recalculate can never turn a real price into 0.
    final existingProductBuyingPrice =
        itemRow != null ? _getRawBuyingPrice(itemRow) : 0.0;
    final existingProductSellingPrice =
        itemRow != null ? _getRawSellingPrice(itemRow) : 0.0;
    final effectiveBranchId = requestedBranch.isNotEmpty
        ? requestedBranch
        : (productBranchId.isNotEmpty ? productBranchId : 'main');

    final List<Map<String, dynamic>> batches = await _local.query(
      'batches',
      where: 'shop_id = ? AND item_id = ? AND branch_id = ?',
      whereArgs: [shopId, itemId, effectiveBranchId],
    );

    // HYBRID SORTING — FEFO for expiry-carrying batches, FIFO for the rest.
    final mutableBatches =
        batches.map((e) => Map<String, dynamic>.from(e)).toList();
    mutableBatches.sort((a, b) {
      final tA = _getRawExpiryDate(a);
      final tB = _getRawExpiryDate(b);
      if (tA != null && tB != null) return tA.compareTo(tB);
      if (tA != null) return -1;
      if (tB != null) return 1;
      final tsA = DateTime.tryParse(a['timestamp'] ?? '') ?? DateTime(2000);
      final tsB = DateTime.tryParse(b['timestamp'] ?? '') ?? DateTime(2000);
      return tsA.compareTo(tsB);
    });

    double activeStock = 0.0;
    double expiredStock = 0.0; // tracked separately so UI shows real qty
    // Soonest expiry carried by ANY batch that still has stock, expired ones
    // included. This is the value cached on the product row: a product that
    // still holds expired stock must read EXPIRED, not "Expiring soon".
    DateTime? closestOpenExpiry;
    // Prices derived from the FIRST (oldest/soonest-expiring) active batch.
    double? fifoeBuyPrice;
    double? fifoeSellingPrice;
    // Fallback prices from the most recent expired batch (used when ALL batches
    // are expired, to prevent price data from being zeroed out — Req #3).
    double? expiredFallbackBuyPrice;
    double? expiredFallbackSellPrice;

    final now = DateTime.now();
    final todayMidnight = DateTime(now.year, now.month, now.day);

    for (final b in mutableBatches) {
      final qty = (b['quantity'] ?? 0.0).toDouble();
      if (qty <= 0) continue;

      final exp = _getRawExpiryDate(b);
      bool isExpired = false;

      if (exp != null) {
        if (closestOpenExpiry == null || exp.isBefore(closestOpenExpiry!)) {
          closestOpenExpiry = exp;
        }
        final expiryDay = DateTime(exp.year, exp.month, exp.day);
        if (expiryDay.isBefore(todayMidnight)) {
          isExpired = true;
          // Capture fallback pricing from the last expired batch we encounter.
          // mutableBatches is FEFO-sorted so the last expired entry will be
          // the most recently-expired batch — best guess for historical price.
          expiredFallbackBuyPrice = _getRawBuyingPrice(b);
          expiredFallbackSellPrice = _getRawSellingPrice(b);
        }
      }

      if (!isExpired) {
        activeStock += qty;
        // Capture pricing from the FIRST active batch only (FIFO/FEFO).
        if (fifoeBuyPrice == null || fifoeBuyPrice == 0.0) {
          fifoeBuyPrice = _getRawBuyingPrice(b);
        }
        if (fifoeSellingPrice == null || fifoeSellingPrice == 0.0) {
          fifoeSellingPrice = _getRawSellingPrice(b);
        }
      } else {
        // Accumulate expired stock so the inventory display shows the real
        // physical quantity. POS is unaffected — it draws from product_stocks
        // which only contains activeStock.
        expiredStock += qty;
      }
    }

    // Resolve final prices:
    //   1. Active FIFO/FEFO batch price (primary).
    //   2. Caller-supplied override (secondary, for new-stock operations).
    //   3. Expired batch fallback — preserves historical price when ALL stock
    //      has expired, so expired products never show 0 prices (Req #3).
    final finalBuyPrice = _firstPositivePrice([
      fifoeBuyPrice,
      overrideBuyingPrice,
      expiredFallbackBuyPrice,
      existingProductBuyingPrice,
    ]);
    final finalSellPrice = _firstPositivePrice([
      fifoeSellingPrice,
      overrideSellingPrice,
      expiredFallbackSellPrice,
      existingProductSellingPrice,
    ]);

    final now2 = DateTime.now().toIso8601String();
    // Total physical quantity = active (sellable) + expired (unsellable but real).
    // • product_stocks → activeStock only  (used by POS & low-stock logic)
    // • products.quantity → totalStock      (used by Inventory UI display)
    final totalStock = activeStock + expiredStock;

    // 1. Write branch-scoped ACTIVE quantity into product_stocks (POS authoritative cache).
    await _local.saveProductStock(
      shopId: shopId,
      productId: itemId,
      branchId: effectiveBranchId,
      quantity: activeStock,
      queueSync: queueDerivedSync,
    );

    // 2. Write TOTAL quantity (active + expired) back to products row so
    //    the Inventory screen shows the real physical count, not zero.
    final productsUpdate = <String, dynamic>{
      'quantity': totalStock,
      // The product-level expiry caches the soonest expiry of the stock that
      // is still on hand, expired stock included — so a product holding expired
      // batches reads EXPIRED instead of "Expiring soon":
      //   • any batch still on hand carries a date -> cache the soonest one;
      //   • every batch that carried a date was sold out -> CLEAR it, otherwise
      //     the "Expiring soon" badge and its warning outlive the stock;
      //   • no batch ever carried a date -> keep the expiry captured in
      //     Product Info.
      if (closestOpenExpiry != null)
        'expiry': closestOpenExpiry.toIso8601String()
      else if (batches.any((b) => _getRawExpiryDate(b) != null))
        'expiry': null,
      'buyingPrice': finalBuyPrice,
      'sellingPrice': finalSellPrice,
      'shopId': shopId,
      // Preserve the product row's own branch (never repoint it at the restock
      // branch); it is only carried for the outbox payload.
      'branchId':
          productBranchId.isNotEmpty ? productBranchId : effectiveBranchId,
      'lastUpdated': now2,
    };
    // syncStock:false — product_stocks already holds the ACTIVE quantity written
    // above; letting update() mirror products.quantity would make expired stock
    // sellable again.
    await _local.update(
      'products',
      itemId,
      productsUpdate,
      queueSync: queueDerivedSync,
      syncStock: false,
    );

    return {
      'quantity': totalStock,
      'expiry': closestOpenExpiry?.toIso8601String(),
      'buyingPrice': finalBuyPrice,
      'sellingPrice': finalSellPrice,
    };
  }

  /// Processes a refund for a sale, with configurable stock disposition.
  ///
  /// [returnToInventory] — if true, restores refunded quantity back to the
  /// original FEFO/FIFO batch. If false, the products are disposed (damaged /
  /// unsellable) and no stock is restored; only the financial refund is recorded.
  ///
  /// Batch restoration strategy (when [returnToInventory] is true):
  ///   1. PRIMARY: Use `saleData['batchId']` to restore directly to the exact
  ///      batch that was consumed during the sale (guaranteed FEFO/FIFO integrity).
  ///   2. FALLBACK: If batchId is absent (legacy sale records), sort remaining
  ///      batches using the same FEFO/FIFO comparator as `recordSale` — soonest
  ///      expiry first, then oldest timestamp — and restore to the first matching
  ///      batch(es) until the refund quantity is satisfied.
  ///   3. LAST-RESORT: If all batches were deleted post-sale, create a restoration
  ///      batch preserving the original expiry and pricing metadata.
  Future<void> processRefund(
    AppUser user,
    Map<String, dynamic> saleData,
    double refundQty, {
    bool returnToInventory = true,
  }) async {
    if (!user.hasPermission(AppUser.pRefundSales)) {
      throw Exception('Permission denied: cannot refund sales.');
    }

    if (refundQty <= 0)
      throw Exception("Refund quantity must be greater than zero.");

    final saleId = saleData['id']?.toString() ?? '';
    final shopId = saleData['shopId']?.toString() ?? user.shopId;
    final branchId =
        saleData['branchId']?.toString() ?? user.branchId ?? 'main';
    final saleQty = (saleData['quantity'] ?? 0.0).toDouble();
    final prevRefunded = (saleData['refundedQuantity'] ?? 0.0).toDouble();
    final prevDisposed = (saleData['disposedQuantity'] ?? 0.0).toDouble();
    final itemId = saleData['itemId']?.toString() ?? '';
    final itemName = saleData['itemName']?.toString() ?? '';
    final rawBatchId = saleData['batchId']?.toString();
    final rawAllocations =
        saleData['batchAllocations'] ?? saleData['batch_allocations'];

    if (prevRefunded + refundQty > saleQty + 0.001) {
      throw Exception("Cannot refund more than the sold quantity.");
    }

    await _local.runTransaction(() async {
      // ── Step 1: Mark the sale record as (partially/fully) refunded ──────────
      // Include full batch allocation data so the sync engine on secondary devices
      // can restore the EXACT original batch without guessing.
      final newRefunded = prevRefunded + refundQty;
      await _local.update('sales', saleId, {
        'refundedQuantity': newRefunded,
        'shopId': shopId,
        'branchId': branchId,
        if (rawBatchId != null && rawBatchId.isNotEmpty) 'batchId': rawBatchId,
        if (rawAllocations != null) 'batchAllocations': rawAllocations,
        if (rawAllocations != null) 'batch_allocations': rawAllocations,
        'itemId': itemId,
        'itemName': itemName,
        'quantity': saleQty,
        // The disposition travels with the refund so the server never restocks
        // an item the user marked as disposed/damaged (financial refund only).
        'returnToInventory': returnToInventory,
        // Disposed units are a stock loss: recorded so reports can show what
        // was written off, while the stock itself is left untouched.
        if (!returnToInventory) 'disposedQuantity': prevDisposed + refundQty,
      });

      // ── Step 2: Stock restoration (restores directly to original batch allocations) ─
      if (returnToInventory) {
        final allocations =
            parseBatchAllocations(rawBatchId, rawAllocations, saleQty);

        if (allocations.isNotEmpty) {
          double remainingRefund = refundQty;
          double alreadyRefundedCount = prevRefunded;

          for (final alloc in allocations) {
            if (remainingRefund <= 0.001) break;
            final allocBatchId = alloc['batchId']?.toString() ?? '';
            final allocQty = (alloc['quantity'] as num?)?.toDouble() ?? 0.0;
            if (allocBatchId.isEmpty || allocQty <= 0) continue;

            if (alreadyRefundedCount >= allocQty) {
              alreadyRefundedCount -= allocQty;
              continue;
            }

            final availInAlloc = allocQty - alreadyRefundedCount;
            alreadyRefundedCount = 0;

            final restoreForThisAlloc =
                remainingRefund > availInAlloc ? availInAlloc : remainingRefund;
            if (restoreForThisAlloc <= 0) continue;

            // CRITICAL: do NOT use _local.query('batches', where:'id = ?', ...) here.
            // That wrapper's WHERE builder always applies whereArgs[0] as shopId first,
            // so a single-arg id-only lookup will never match and falls into the 'create
            // new batch' branch every time. Use the Drift DB directly.
            final db = DatabaseService().db;
            final batchRow = await (db.select(db.batches)
                  ..where((t) => t.id.equals(allocBatchId)))
                .getSingleOrNull();

            if (batchRow != null) {
              final currentQty = batchRow.quantity;
              final newQty = currentQty + restoreForThisAlloc;
              await (db.update(db.batches)
                    ..where((t) => t.id.equals(allocBatchId)))
                  .write(
                BatchesCompanion(
                  quantity: Value(newQty),
                  lastModified: Value(DateTime.now().toUtc()),
                  syncStatus: const Value('pendingUpload'),
                ),
              );
              // Also enqueue the batch update outbox event so secondary devices sync.
              await _local.update('batches', allocBatchId, {
                'id': allocBatchId,
                'quantity': newQty,
                'shopId': shopId,
                'branchId': batchRow.branchId ?? branchId,
                'itemId': batchRow.itemId,
                'buyingPrice': batchRow.buyingPrice,
                'sellingPrice': batchRow.sellingPrice,
                'expiryDate': batchRow.expiryDate?.toIso8601String(),
                'batchNumber': batchRow.batchNumber,
              });
              debugPrint(
                  '[REFUND RESTORE] Restored $restoreForThisAlloc units to batch $allocBatchId (was $currentQty → $newQty)');
            } else {
              debugPrint(
                  '[REFUND RESTORE] Original batch $allocBatchId not found — recreating record with original batch identity');
              final expVal = saleData['expiryDate'] ?? saleData['exp'];
              await _local.saveBatchRecord({
                'id': allocBatchId,
                'shopId': shopId,
                'branchId': branchId,
                'itemId': itemId,
                'itemName': itemName,
                'quantity': restoreForThisAlloc,
                'buyingPrice': saleData['buyingPrice'] ?? 0.0,
                'sellingPrice': saleData['sellingPrice'] ?? 0.0,
                'expiryDate': expVal,
                'batchNumber': 'RESTORED-$allocBatchId',
                'timestamp': DateTime.now().toIso8601String(),
              });
            }

            remainingRefund -= restoreForThisAlloc;
          }
        } else {
          // Legacy Fallback if no batchId or allocations exist
          List<Map<String, dynamic>> allBatches = await _local.query(
            'batches',
            where: 'shop_id = ? AND item_id = ? AND branch_id = ?',
            whereArgs: [shopId, itemId, branchId],
          );
          if (allBatches.isNotEmpty) {
            final b = allBatches.first;
            final currentQty = (b['quantity'] ?? 0.0).toDouble();
            await _local.update('batches', b['id'], {
              'id': b['id'],
              'quantity': currentQty + refundQty,
              'shopId': shopId,
              'branchId': branchId,
              'itemId': itemId,
              'buyingPrice': _getRawBuyingPrice(b),
              'sellingPrice': _getRawSellingPrice(b),
              'expiryDate': _getRawExpiryDate(b)?.toIso8601String(),
              'batchNumber': b['batchNumber'] ?? b['batch_number'],
            });
          }
        }

        // ── Step 3: Recalculate authoritative product stock cache ────────────
        await _recalculateItemStock(shopId, itemId, branchId: branchId);
      }

      // ── Step 4: Audit Log ─────────────────────────────────────────────────────
      final disposition = returnToInventory
          ? 'returned to original batch'
          : 'disposed (not restocked)';
      await _local.recordAuditLog(
        shopId,
        user.username,
        'REFUND',
        'Refunded $refundQty units of $itemName (Sale ID: $saleId) — $disposition.',
        branchId: branchId,
      );
    });
  }

  static List<Map<String, dynamic>> parseBatchAllocations(
      dynamic rawBatchId, dynamic rawAllocations, double saleQty) {
    if (rawAllocations is List && rawAllocations.isNotEmpty) {
      final res = <Map<String, dynamic>>[];
      for (final e in rawAllocations) {
        if (e is Map) {
          final bId = e['batchId']?.toString() ??
              e['batch_id']?.toString() ??
              e['b']?.toString() ??
              '';
          final q = (e['quantity'] as num?)?.toDouble() ??
              (e['q'] as num?)?.toDouble() ??
              0.0;
          if (bId.isNotEmpty && q > 0) {
            res.add({'batchId': bId, 'quantity': q});
          }
        }
      }
      if (res.isNotEmpty) return res;
    }

    final bStr = rawBatchId?.toString() ?? '';
    if (bStr.isEmpty) return [];

    if (bStr.startsWith('[') && bStr.endsWith(']')) {
      try {
        final parsed = jsonDecode(bStr);
        if (parsed is List) {
          final res = <Map<String, dynamic>>[];
          for (final e in parsed) {
            if (e is Map) {
              final bId = e['batchId']?.toString() ??
                  e['batch_id']?.toString() ??
                  e['b']?.toString() ??
                  '';
              final q = (e['quantity'] as num?)?.toDouble() ??
                  (e['q'] as num?)?.toDouble() ??
                  0.0;
              if (bId.isNotEmpty && q > 0) {
                res.add({'batchId': bId, 'quantity': q});
              }
            }
          }
          if (res.isNotEmpty) return res;
        }
      } catch (_) {}
    }

    return [
      {'batchId': bStr, 'quantity': saleQty}
    ];
  }

  Future<void> recordSale(AppUser user, Map<String, dynamic> saleData) async {
    if (!user.hasPermission(AppUser.pAccessPOS)) {
      throw Exception('Permission denied: cannot access POS.');
    }
    final double totalQuantity = _parseAmount(saleData['quantity']);
    if (totalQuantity <= 0)
      throw Exception('Quantity must be greater than zero.');

    final itemId = saleData['itemId'];
    final totalPrice = (saleData['totalPrice'] ?? 0.0).toDouble();

    if (saleData['itemName'] == null ||
        saleData['itemName'].toString().trim().isEmpty ||
        saleData['itemName'] == 'Unknown Item') {
      final p = await _local.query('products',
          where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (p.isNotEmpty &&
          p.first['name'] != null &&
          p.first['name'].toString().trim().isNotEmpty) {
        saleData['itemName'] = p.first['name'];
      }
    }

    await _local.runTransaction(() async {
      // 1. Fetch existing batches for the product IN THIS BRANCH
      final branchId = saleData['branchId']?.toString() ?? user.branchId;
      final queryBranchId = (branchId == 'all') ? user.branchId : branchId;

      List<Map<String, dynamic>> batchesRaw = await _local.query('batches',
          where: 'shop_id = ? AND item_id = ? AND branch_id = ?',
          whereArgs: [user.shopId, itemId, queryBranchId]);

      if (batchesRaw.isEmpty) {
        throw Exception(
            "Out of stock: No batches found for this product in this branch. Please restock first.");
      }

      List<Map<String, dynamic>> mutableBatches =
          batchesRaw.map((e) => Map<String, dynamic>.from(e)).toList();

      // 2. FEFO (First Expiry First Out) Sorting + EXPIRED FILTERING
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      mutableBatches.sort((a, b) {
        final tA = _parseDate(a['expiry'] ?? a['exp'] ?? a['expiryDate']);
        final tB = _parseDate(b['expiry'] ?? b['exp'] ?? b['expiryDate']);

        // 1. If both have expiries -> FEFO
        if (tA != null && tB != null) return tA.compareTo(tB);

        // 2. Expiring batches always go BEFORE non-expiring batches
        if (tA != null) return -1;
        if (tB != null) return 1;

        // 3. Both have no expiry -> FIFO (By timestamp)
        final tsA = DateTime.tryParse(a['timestamp'] ?? '') ?? DateTime(2000);
        final tsB = DateTime.tryParse(b['timestamp'] ?? '') ?? DateTime(2000);
        return tsA.compareTo(tsB);
      });

      // Filter out explicitly expired batches (Strict local date comparison)
      final activeBatches = mutableBatches.where((b) {
        final exp = _parseDate(b['expiry'] ?? b['exp'] ?? b['expiryDate']);
        if (exp == null) return true; // No expiry = never expires
        final expiryDay = DateTime(exp.year, exp.month, exp.day);
        return !expiryDay.isBefore(today);
      }).toList();

      if (activeBatches.isEmpty) {
        throw Exception(
            "Out of stock: All available batches for this product have EXPIRED.");
      }

      double remainingToDeduct = totalQuantity;
      double totalSaleProfit = 0;
      double totalSaleAmount = 0;
      // Track the FEFO/FIFO primary batch for refund restoration.
      String? primaryBatchId;
      final List<Map<String, dynamic>> batchAllocations = [];

      // 3. Atomically Deduct from Active Batches
      for (var b in activeBatches) {
        if (remainingToDeduct <= 0) break;

        final double batchQty = (b['quantity'] ?? 0.0).toDouble();
        if (batchQty <= 0) continue;

        final deduction =
            batchQty > remainingToDeduct ? remainingToDeduct : batchQty;
        final double batchBuyingPrice = (b['buyingPrice'] ?? 0.0).toDouble();
        final double batchSellingPrice = (b['sellingPrice'] ??
                (saleData['sellingPrice'] as num?)?.toDouble()) ??
            0.0;

        // Record the first (FEFO/FIFO) batch consumed as the authoritative batch ID.
        primaryBatchId ??= b['id']?.toString();
        batchAllocations.add({
          'batchId': b['id']?.toString(),
          'quantity': deduction,
        });

        // Dynamic Pricing: Total amount is the sum of prices from batches consumed
        totalSaleAmount += batchSellingPrice * deduction;

        // Calculate profit based on the actual buying price of this specific batch
        totalSaleProfit += (batchSellingPrice - batchBuyingPrice) * deduction;

        // UPDATE BATCH QUANTITY correctly — preserve full batch payload with itemId
        final newBatchQty = batchQty - deduction;
        final buyP = _getRawBuyingPrice(b);
        final sellP = _getRawSellingPrice(b);
        final expVal = _getRawExpiryDate(b)?.toIso8601String() ??
            b['expiryDate'] ??
            b['expiry_date'];
        final batchNum = b['batchNumber'] ?? b['batch_number'];

        await _local.update(
            'batches',
            b['id'],
            {
              'id': b['id'],
              'quantity': newBatchQty,
              'shopId': user.shopId,
              'branchId': queryBranchId,
              'itemId': itemId,
              'buyingPrice': buyP,
              'sellingPrice': sellP,
              'expiryDate': expVal,
              'batchNumber': batchNum,
            },
            queueSync: false);

        remainingToDeduct -= deduction;
      }

      if (remainingToDeduct > 0.001) {
        throw Exception(
            "Insufficient UNEXPIRED stock to complete sale. Missing $remainingToDeduct units.");
      }

      // 4. Record the Sale Transaction record
      final saleId = _uuid.v4();
      final String batchIdVal = batchAllocations.length > 1
          ? jsonEncode(batchAllocations)
          : (primaryBatchId ?? '');

      final finalSale = {
        ...saleData,
        'id': saleId,
        'totalPrice': totalSaleAmount,
        'profit': totalSaleProfit,
        'sellingPrice': totalQuantity > 0
            ? totalSaleAmount / totalQuantity
            : (saleData['sellingPrice'] ?? 0.0),
        'batchId': batchIdVal,
        'batchAllocations': batchAllocations,
        'batch_allocations': batchAllocations,
        'syncStatus': 0,
        'timestamp': DateTime.now().toIso8601String(),
        'branchId': saleData['branchId'] ?? user.branchId,
        // Always stamp the authenticated user so the transaction history
        // shows the correct performer on every device.
        'userId': saleData['userId']?.toString().isNotEmpty == true
            ? saleData['userId']
            : user.id,
        'username': (saleData['username']?.toString().isNotEmpty == true &&
                saleData['username'] != 'unknown')
            ? saleData['username']
            : user.username,
        'shopId': saleData['shopId']?.toString().isNotEmpty == true
            ? saleData['shopId']
            : user.shopId,
      };

      await _local.saveSale(finalSale);

      // 5. Trigger flat stock recalculation cache
      await _recalculateItemStock(user.shopId, itemId, branchId: branchId);

      // Check triggers for current branch
      final productRaw = await _local.query('products',
          where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (productRaw.isNotEmpty) {
        await _checkStockTriggers(user, productRaw.first, branchId: branchId);
      }

      // 6. Audit Log
      final itemName = saleData['itemName'] ?? 'Unknown Item';
      final isDebtSale = saleData['isDebt'] == true || saleData['isDebt'] == 1;
      final actionType = isDebtSale ? 'DEBT_PAYMENT' : 'SALE';

      String detailsStr =
          '[Sale: $saleId] Attempted sale: $totalQuantity units of $itemName. Attempted Amount: ${totalSaleAmount.toStringAsFixed(2)}, Profit: ${totalSaleProfit.toStringAsFixed(2)} — Status: Pending synchronization.';

      if (isDebtSale) {
        final advanced = (saleData['advancedPaid'] ?? 0.0).toDouble();
        final remaining = (saleData['debtRemaining'] ?? 0.0).toDouble();
        final customerName = saleData['customerName'] ?? 'Unknown Customer';
        detailsStr =
            '[Sale: $saleId] Attempted debt sale to $customerName: $totalQuantity units of $itemName. Adv: ${advanced.toStringAsFixed(2)}, Rem: ${remaining.toStringAsFixed(2)}. Attempted Total: ${totalSaleAmount.toStringAsFixed(2)} — Status: Pending synchronization.';
      }

      await recordAuditLog(user.shopId, user.username, actionType, detailsStr,
          branchId: branchId, logId: 'audit_sale_$saleId');
    });

    // No routine 'sale_completed' notification — sales are visible in the sales report/audit log.
  }

  Future<void> processBulkCheckoutSync(List<Map<String, dynamic>> items) async {
    // Standard validation
    for (var i in items) {
      final qty = (i['quantity'] ?? 0).toDouble();
      if (qty <= 0) throw Exception("Quantity must be greater than zero.");
    }

    // Process each locally (which inherently handles background syncing)
    final user = AppUser(
      id: items.first['userId'],
      username: items.first['username'],
      email: '',
      roles: [],
      shopId: items.first['shopId'],
    );

    for (var i in items) {
      await recordSale(user, i);
    }
  }

  Future<void> updatePurchase(
      AppUser user, String purchaseId, Map<String, dynamic> data) async {
    if (!user.hasPermission(AppUser.pManagePurchases)) {
      throw Exception('Permission denied: cannot edit purchases.');
    }
    // Only supplierName and price allowed for editing in logs as per request
    final cleanData = {
      if (data.containsKey('supplierName'))
        'supplierName': data['supplierName'],
      if (data.containsKey('unitCost')) 'unitCost': data['unitCost'],
      if (data.containsKey('totalCost')) 'totalCost': data['totalCost'],
      'syncStatus': 0,
    };

    await _local.update('purchases', purchaseId, cleanData);
  }

  Future<void> recordPurchase(AppUser user, Map<String, dynamic> purchaseData,
      {bool forceNew = false}) async {
    if (!user.hasPermission(AppUser.pManagePurchases)) {
      throw Exception('Permission denied: cannot add purchases.');
    }
    final id = _uuid.v4();
    final finalPurchase = {
      ...purchaseData,
      'id': id,
      'syncStatus': 0,
      'timestamp': DateTime.now().toIso8601String(),
    };

    // 1. Automated Inventory Integration & Precise Matching
    String? actualItemId = finalPurchase['itemId'];
    final barcode = finalPurchase['barcode']?.toString() ?? '';
    final itemName = finalPurchase['itemName']?.toString() ?? '';
    final branchId = purchaseData['branchId'] ?? user.branchId;

    if (!forceNew) {
      // Logic: Barcode check first (if available)
      if (barcode.isNotEmpty) {
        final barcodeMatches = await _local.query('products',
            where:
                'shop_id = ? AND barcode = ? AND (branch_id = ? OR (branch_id IS NULL AND ? = "main"))',
            whereArgs: [user.shopId, barcode, branchId, branchId]);
        if (barcodeMatches.isNotEmpty) {
          final existing = barcodeMatches.first;
          if (existing['name'].toString().toLowerCase() !=
              itemName.toLowerCase()) {
            throw Exception(
                "Barcode Mismatch: Barcode '$barcode' is already assigned to '${existing['name']}'.");
          }
          actualItemId = existing['id'];
        }
      }

      // Name fallback ONLY if no ID found yet
      if (actualItemId == null || actualItemId!.isEmpty) {
        final nameMatches = await _local.query('products',
            where:
                'shop_id = ? AND name = ? AND (branch_id = ? OR (branch_id IS NULL AND ? = "main"))',
            whereArgs: [user.shopId, itemName, branchId, branchId]);
        if (nameMatches.isNotEmpty) {
          actualItemId = nameMatches.first['id'];
        }
      }
    }

    await _local.runTransaction(() async {
      if (actualItemId == null || actualItemId!.isEmpty) {
        final newItemId = _uuid.v4();
        actualItemId = newItemId;

        await registerItem(
            user,
            {
              'id': newItemId,
              'name': itemName,
              'barcode': barcode,
              'branchId': branchId,
              'sellingPrice': finalPurchase['sellingPrice'] ??
                  (finalPurchase['unitCost'] ?? 0.0) * 1.25,
              'buyingPrice': finalPurchase['unitCost'],
              'lowStockThreshold': finalPurchase['lowStockThreshold'] ?? 5,
              'expiry': finalPurchase['expiry'] ??
                  finalPurchase['expiryDate'] ??
                  finalPurchase['exp'],
              'supplierName': finalPurchase['supplierName'],
              'quantity': 0,
            },
            forceNew: true);
      }

      finalPurchase['itemId'] = actualItemId;

      // 2. Instant Local Save
      await _local.savePurchase(finalPurchase);

      // 2b. Register stock as a traceable batch movement
      await recordRestock(
          user,
          {
            'shopId': user.shopId,
            'itemId': actualItemId,
            'itemName': finalPurchase['itemName'],
            'addedQuantity': finalPurchase['quantity'],
            'buyingPrice': finalPurchase['unitCost'],
            // Carry the selling price entered by the user so the batch — and the
            // product cache written by _recalculateItemStock — stores a non-zero price.
            'sellingPrice': finalPurchase['sellingPrice'] ?? 0.0,
            'expiry': finalPurchase['expiry'] ??
                finalPurchase['expiryDate'] ??
                finalPurchase['exp'],
            'supplierName': finalPurchase['supplierName'],
            'batchNumber': finalPurchase['batchNumber'],
            'branchId': branchId,
          },
          isPurchase: true);
    });

    // 3. Sync Removed
  }

  Future<String?> findItemByNameOrBarcode(
      String shopId, String name, String barcode,
      {String? branchId}) async {
    final results =
        await _local.searchItems(shopId, name, barcode, branchId: branchId);
    if (results.isNotEmpty) {
      return results.first['id'];
    }
    return null;
  }

  static bool isRawIdOrSerialized(String text) {
    final t = text.trim();
    if (t.isEmpty) return true;
    if (t.startsWith('{') || t.startsWith('[') || t.startsWith('Instance of')) {
      return true;
    }
    if (RegExp(
            r'^(product_)?[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(t)) {
      return true;
    }
    if (RegExp(r'^(prod-)?[0-9a-fA-F-]{20,}$').hasMatch(t)) {
      return true;
    }
    return false;
  }

  Future<void> deleteItem(AppUser user, String productId,
      {String? productName}) async {
    if (!user.hasPermission(AppUser.pAddEditProducts)) {
      throw Exception('Permission denied: cannot delete products.');
    }

    // Snapshot the product identifying information BEFORE deletion so the audit log is permanently human-readable.
    String resolvedName = productName?.trim() ?? '';
    String? barcode;

    // Always attempt to fetch the local row before deletion to ensure we have the authoritative name and barcode
    final rows = await _local.query('products',
        where: 'id = ?', whereArgs: [productId], limit: 1);
    if (rows.isNotEmpty) {
      final row = rows.first;
      final dbName = row['name']?.toString().trim() ?? '';
      if (dbName.isNotEmpty && !isRawIdOrSerialized(dbName)) {
        resolvedName = dbName;
      }
      barcode = row['barcode']?.toString().trim();
    }

    // If resolvedName is STILL empty, serialized map/json, instance of, or raw ID, try parsing out a name
    if (resolvedName.isEmpty || isRawIdOrSerialized(resolvedName)) {
      if (productName != null && productName.contains('name:')) {
        final match = RegExp(r'name:\s*([^,}]+)').firstMatch(productName);
        if (match != null && match.group(1) != null) {
          resolvedName = match.group(1)!.trim();
        }
      }
    }

    if (resolvedName.isEmpty || isRawIdOrSerialized(resolvedName)) {
      resolvedName = 'Unknown product';
    }

    final barcodePart =
        (barcode != null && barcode.isNotEmpty) ? ' | Barcode: $barcode' : '';
    final auditLabel =
        'Deleted product: $resolvedName | ID: $productId$barcodePart | Action: Deleted';

    await _local.delete('products', productId);
    await recordAuditLog(user.shopId, user.username, 'DELETE_ITEM', auditLabel,
        branchId: user.branchId);
  }

  Future<void> deleteUser(AppUser admin, String userId) async {
    await recordAuditLog(admin.shopId, admin.username, 'DELETE_USER',
        'Deleted user account $userId',
        branchId: admin.branchId);
  }

  Future<void> factoryReset(String shopId) async {
    await _local.factoryReset(shopId);
  }

  Future<void> transferStock({
    required AppUser admin,
    required String itemId,
    required String itemName,
    required String fromBranchId,
    required String toBranchId,
    required double quantity,
    String? batchId,
  }) async {
    if (!admin.hasPermission(AppUser.pTransferStock)) {
      throw Exception('Permission denied: cannot transfer stock.');
    }
    if (fromBranchId == toBranchId)
      throw Exception("Source and destination branches must be different.");
    if (quantity <= 0) throw Exception("Quantity must be greater than zero.");

    await _local.runTransaction(() async {
      // 1. Direct Branch Stock Adjustment (Primary Success Path)
      final sourceStockRow = await _local.query('product_stocks',
          where: 'shopId = ? AND productId = ? AND branchId = ?',
          whereArgs: [admin.shopId, itemId, fromBranchId]);
      final destStockRow = await _local.query('product_stocks',
          where: 'shopId = ? AND productId = ? AND branchId = ?',
          whereArgs: [admin.shopId, itemId, toBranchId]);

      final double prevSourceQty = sourceStockRow.isNotEmpty
          ? (sourceStockRow.first['quantity'] ?? 0.0).toDouble()
          : 0.0;
      final double prevDestQty = destStockRow.isNotEmpty
          ? (destStockRow.first['quantity'] ?? 0.0).toDouble()
          : 0.0;

      if (prevSourceQty < quantity) {
        throw Exception(
            "Insufficient total stock in source branch. Available: $prevSourceQty, Requested: $quantity");
      }

      await _local.saveProductStock(
        shopId: admin.shopId,
        productId: itemId,
        branchId: fromBranchId,
        quantity: prevSourceQty - quantity,
      );

      await _local.saveProductStock(
        shopId: admin.shopId,
        productId: itemId,
        branchId: toBranchId,
        quantity: prevDestQty + quantity,
      );

      // 1.5 Ensure Product Definition exists in destination branch.
      // NOTE: Include shop_id in the WHERE clause so the dynamic query mapper
      // also applies the branch_id filter (the 'id = ?' shortcut ignores it).
      final destProductRow = await _local.query('products',
          where: 'shop_id = ? AND id = ? AND branch_id = ?',
          whereArgs: [admin.shopId, itemId, toBranchId]);

      if (destProductRow.isEmpty) {
        final sourceProduct = await _local.query('products',
            where: 'id = ? AND name != "" AND name != "Unnamed Product"',
            whereArgs: [itemId]);
        final fallbackProduct = sourceProduct.isNotEmpty
            ? sourceProduct.first
            : (await _local
                    .query('products', where: 'id = ?', whereArgs: [itemId]))
                .firstOrNull;

        final String validName;
        if (itemName.trim().isNotEmpty &&
            itemName.trim() != 'Unnamed Product') {
          validName = itemName.trim();
        } else if (fallbackProduct != null &&
            fallbackProduct['name']?.toString().trim().isNotEmpty == true &&
            fallbackProduct['name'] != 'Unnamed Product') {
          validName = fallbackProduct['name'].toString().trim();
        } else {
          validName = (fallbackProduct != null &&
                  fallbackProduct['name']?.toString().trim().isNotEmpty == true)
              ? fallbackProduct['name'].toString().trim()
              : (itemName.trim().isNotEmpty ? itemName.trim() : 'Item');
        }

        final basePayload = fallbackProduct != null
            ? Map<String, dynamic>.from(fallbackProduct)
            : <String, dynamic>{};
        final sourceSellingPrice = _getRawSellingPrice(basePayload);
        final sourceBuyingPrice = _getRawBuyingPrice(basePayload);

        await _local.saveProduct({
          ...basePayload,
          'id': itemId,
          'shopId': admin.shopId,
          'branchId': toBranchId,
          'name': validName,
          if (sourceSellingPrice > 0) 'sellingPrice': sourceSellingPrice,
          if (sourceBuyingPrice > 0) 'buyingPrice': sourceBuyingPrice,
        });
      }

      // 2. Automated Batch Adjustment (with exact batch identity preservation)
      final sourceBatchesRaw = await _local.query('batches',
          where:
              'shop_id = ? AND item_id = ? AND branch_id = ? AND quantity > 0',
          whereArgs: [admin.shopId, itemId, fromBranchId]);

      double remaining = quantity;
      List<Map<String, dynamic>> sourceBatches;

      if (batchId != null && batchId.trim().isNotEmpty) {
        final targetId = batchId.trim();
        sourceBatches = sourceBatchesRaw
            .where((b) =>
                b['id']?.toString() == targetId ||
                b['batch_id']?.toString() == targetId)
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (sourceBatches.isEmpty) {
          throw Exception(
              "Selected batch $batchId was not found or has zero quantity in source branch.");
        }
      } else {
        sourceBatches =
            sourceBatchesRaw.map((e) => Map<String, dynamic>.from(e)).toList();
        // FEFO sort for auto-selected transfers
        sourceBatches.sort((a, b) {
          final expA = _getRawExpiryDate(a);
          final expB = _getRawExpiryDate(b);
          if (expA != null && expB != null) return expA.compareTo(expB);
          if (expA != null) return -1;
          if (expB != null) return 1;
          return 0;
        });
      }

      for (var b in sourceBatches) {
        if (remaining <= 0) break;
        final bQty = (b['quantity'] ?? 0.0).toDouble();
        final deduct = bQty > remaining ? remaining : bQty;

        final expVal = _getRawExpiryDate(b)?.toIso8601String() ??
            b['expiryDate'] ??
            b['expiry_date'];
        final batchNum = b['batchNumber'] ??
            b['batch_number'] ??
            'BATCH-${DateTime.now().millisecondsSinceEpoch}';
        final buyP = _getRawBuyingPrice(b);
        final sellP = _getRawSellingPrice(b);

        // Update source batch — ensure itemId is present so sync payload is complete
        await _local.update('batches', b['id'], {
          'id': b['id'],
          'quantity': bQty - deduct,
          'shopId': admin.shopId,
          'branchId': fromBranchId,
          'itemId': itemId,
          'buyingPrice': buyP,
          'sellingPrice': sellP,
          'expiryDate': expVal,
          'batchNumber': batchNum,
        });

        // Update destination batch — Deterministic Batch Identity Preservation
        final srcBatchId = b['id'].toString();
        final destBatchId = '${srcBatchId}@$toBranchId';

        // Query Drift directly: the dynamic wrapper always treats whereArgs[0]
        // as shopId, so the old id-first lookup matched nothing and every
        // repeat transfer overwrote the destination batch instead of adding to
        // it.
        final destDb = DatabaseService().db;
        final destRows = await (destDb.select(destDb.batches)
              ..where((t) =>
                  t.itemId.equals(itemId) &
                  t.branchId.equals(toBranchId) &
                  t.id.isIn([destBatchId, srcBatchId])))
            .get();
        final existingDestBatch = destRows
            .map((r) => <String, dynamic>{
                  'id': r.id,
                  'quantity': r.quantity,
                  'buyingPrice': r.buyingPrice,
                  'sellingPrice': r.sellingPrice,
                })
            .toList();

        if (existingDestBatch.isNotEmpty) {
          final db = existingDestBatch.first;
          final dbBuyP = buyP > 0 ? buyP : _getRawBuyingPrice(db);
          final dbSellP = sellP > 0 ? sellP : _getRawSellingPrice(db);
          await _local.update('batches', db['id'], {
            'id': db['id'],
            'quantity': (db['quantity'] ?? 0.0) + deduct,
            'shopId': admin.shopId,
            'branchId': toBranchId,
            'itemId': itemId,
            if (dbBuyP > 0) 'buyingPrice': dbBuyP,
            if (dbSellP > 0) 'sellingPrice': dbSellP,
            'expiryDate': expVal,
            'batchNumber': batchNum,
          });
        } else {
          await _local.saveBatchRecord({
            'id': destBatchId,
            'shopId': admin.shopId,
            'branchId': toBranchId,
            'itemId': itemId,
            'itemName': itemName,
            'quantity': deduct,
            'buyingPrice': buyP,
            'sellingPrice': sellP,
            'expiryDate': expVal,
            'batchNumber': batchNum,
            'timestamp': DateTime.now().toIso8601String(),
          });
        }
        remaining -= deduct;
      }

      // If batches were exhausted but we still have remaining, throw if batchId was explicitly requested
      if (remaining > 0) {
        if (batchId != null && batchId.trim().isNotEmpty) {
          throw Exception(
              "Insufficient quantity in selected batch $batchId. Requested: $quantity");
        }
        final fallbackBuyP = sourceBatches.isNotEmpty
            ? _getRawBuyingPrice(sourceBatches.first)
            : 0.0;
        final fallbackSellP = sourceBatches.isNotEmpty
            ? _getRawSellingPrice(sourceBatches.first)
            : 0.0;
        await _local.saveBatchRecord({
          'id': 'TF-BAL-${itemId}@$toBranchId',
          'shopId': admin.shopId,
          'branchId': toBranchId,
          'itemId': itemId,
          'itemName': itemName,
          'quantity': remaining,
          'buyingPrice': fallbackBuyP,
          'sellingPrice': fallbackSellP,
          'expiryDate': null,
          'batchNumber': 'TF-BALANCE',
        });
      }

      await _local.update('products', itemId, {
        'quantity': prevSourceQty - quantity,
        'shopId': admin.shopId,
        'branchId': fromBranchId,
      });

      // Recalculate stock, active pricing, and expiry caches for both branches
      await _recalculateItemStock(admin.shopId, itemId, branchId: fromBranchId);
      await _recalculateItemStock(admin.shopId, itemId, branchId: toBranchId);

      final double newSourceQty = prevSourceQty - quantity;
      final double newDestQty = prevDestQty + quantity;

      await recordAuditLog(
          admin.shopId,
          admin.username,
          'BRANCH_TRANSFER',
          'Transferred $quantity units of $itemName from $fromBranchId to $toBranchId. '
              'Source: ${prevSourceQty.toStringAsFixed(0)} -> ${newSourceQty.toStringAsFixed(0)}, '
              'Dest: ${prevDestQty.toStringAsFixed(0)} -> ${newDestQty.toStringAsFixed(0)}',
          branchId: fromBranchId);
    });

    // No routine 'transfer_completed' notification — transfers appear in the audit log.
  }

  Future<void> updateDebtPayments(AppUser user,
      List<Map<String, dynamic>> items, double totalAmount) async {
    String customerName = 'Unknown Customer';
    if (items.isNotEmpty && items.first['customerName'] != null) {
      customerName = items.first['customerName'];
    }
    double totalRemainingBefore = items.fold(
        0.0, (sum, m) => sum + (m['debtRemaining'] ?? 0.0).toDouble());

    if (totalAmount <= 0) {
      throw Exception('Payment amount must be greater than zero.');
    }
    if (totalAmount > totalRemainingBefore + 0.001) {
      throw Exception(
          'Payment exceeds outstanding debt. Maximum payable is ${totalRemainingBefore.toStringAsFixed(2)}.');
    }

    await _local.runTransaction(() async {
      double paymentLeft = totalAmount;
      for (var m in items) {
        if (paymentLeft <= 0) break;
        final docRemaining = (m['debtRemaining'] ?? 0.0).toDouble();
        if (docRemaining <= 0) continue;

        final payToDoc =
            docRemaining > paymentLeft ? paymentLeft : docRemaining;
        final newRem = docRemaining - payToDoc;
        final currentPaid = (m['amountPaid'] ?? 0.0).toDouble();

        await _local.update('sales', m['id'], {
          'debtRemaining': newRem < 0 ? 0 : newRem,
          'isDebt': newRem > 0.1 ? 1 : 0,
          'amountPaid': currentPaid + payToDoc,
          'syncStatus': 0,
        });

        paymentLeft -= payToDoc;
      }
    });

    double remainingAfter = totalRemainingBefore - totalAmount;
    if (remainingAfter < 0) remainingAfter = 0;

    String detailsStr =
        'Payment from $customerName of ${totalAmount.toStringAsFixed(2)}. Remainder: ${remainingAfter.toStringAsFixed(2)}';
    await recordAuditLog(user.shopId, user.username, 'DEBT_PAYMENT', detailsStr,
        branchId: user.branchId);
  }

  Future<void> recordAuditLog(
      String shopId, String username, String action, String details,
      {String branchId = 'main', String? logId}) async {
    final effectiveId = logId ?? _uuid.v4();
    final log = {
      'id': effectiveId,
      'shopId': shopId,
      'username': username,
      'action': action,
      'details': details,
      'timestamp': DateTime.now().toIso8601String(),
      'syncStatus': 0,
      'branchId': branchId,
    };

    try {
      await _local.recordAuditLog(shopId, username, action, details,
          branchId: branchId, id: effectiveId);
    } catch (e) {
      debugPrint("Local Audit Log Error: $e");
    }
  }
}
