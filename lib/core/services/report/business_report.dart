import 'dart:math' as math;
import 'dart:typed_data';

import 'package:intl/intl.dart';

/// Product performance row used by both the PDF and Excel reports.
class ReportProduct {
  const ReportProduct({
    required this.name,
    required this.unit,
    required this.sku,
    required this.quantity,
    required this.revenue,
    required this.profit,
    required this.averagePrice,
    required this.revenueContribution,
  });

  final String name;
  final String unit;
  final String sku;
  final double quantity;
  final double revenue;
  final double profit;
  final double averagePrice;

  /// Share of total revenue, 0–100.
  final double revenueContribution;

  double get margin => revenue > 0 ? (profit / revenue) * 100.0 : 0.0;
}

/// One sale line, normalised for the Sales Details worksheet.
class ReportSale {
  const ReportSale({
    required this.timestamp,
    required this.product,
    required this.sku,
    required this.unit,
    required this.quantity,
    required this.unitPrice,
    required this.revenue,
    required this.cost,
    required this.profit,
    required this.customer,
    required this.paymentMethod,
    required this.branch,
    required this.cashier,
  });

  final DateTime? timestamp;
  final String product;
  final String sku;
  final String unit;
  final double quantity;
  final double unitPrice;
  final double revenue;
  final double cost;
  final double profit;
  final String customer;
  final String paymentMethod;
  final String branch;
  final String cashier;
}

/// One point of the revenue trend (a day, or a week for long periods).
/// One disposed-refund line: units that left the shelf for good.
class ReportDisposal {
  const ReportDisposal({
    required this.timestamp,
    required this.product,
    required this.sku,
    required this.unit,
    required this.quantity,
    required this.unitCost,
    required this.loss,
    required this.customer,
  });

  final DateTime? timestamp;
  final String product;
  final String sku;
  final String unit;
  final double quantity;
  final double unitCost;

  /// Cost of the written-off units (what the stock was worth).
  final double loss;
  final String customer;
}

class ReportDay {
  const ReportDay({
    required this.label,
    required this.start,
    required this.revenue,
    required this.profit,
    required this.orders,
  });

  final String label;
  final DateTime start;
  final double revenue;
  final double profit;
  final int orders;
}

enum ReportAlertType { expired, expiringSoon, outOfStock, lowStock }

extension ReportAlertTypeX on ReportAlertType {
  String get label => switch (this) {
        ReportAlertType.expired => 'Expired',
        ReportAlertType.expiringSoon => 'Expiring Soon',
        ReportAlertType.outOfStock => 'Out of Stock',
        ReportAlertType.lowStock => 'Low Stock',
      };

  String get action => switch (this) {
        ReportAlertType.expired => 'Remove from sale and dispose',
        ReportAlertType.expiringSoon => 'Sell, discount or return before expiry',
        ReportAlertType.outOfStock => 'Restock now',
        ReportAlertType.lowStock => 'Reorder soon',
      };

  int get priority => switch (this) {
        ReportAlertType.expired => 0,
        ReportAlertType.expiringSoon => 1,
        ReportAlertType.outOfStock => 2,
        ReportAlertType.lowStock => 3,
      };
}

/// A single actionable inventory alert.
class ReportAlert {
  const ReportAlert({
    required this.type,
    required this.name,
    required this.sku,
    required this.unit,
    required this.batch,
    required this.stock,
    this.expiryDate,
    this.daysUntilExpiry,
  });

  final ReportAlertType type;
  final String name;
  final String sku;
  final String unit;
  final String batch;
  final double stock;
  final String? expiryDate;

  /// Negative when the batch already expired.
  final int? daysUntilExpiry;

  String get action => type.action;

  /// Compact wording for the PDF table, where horizontal space is limited.
  String get shortAction => switch (type) {
        ReportAlertType.expired => 'Dispose',
        ReportAlertType.expiringSoon => 'Sell or return',
        ReportAlertType.outOfStock => 'Restock now',
        ReportAlertType.lowStock => 'Reorder soon',
      };

  String get daysLabel {
    final d = daysUntilExpiry;
    if (d == null) return '—';
    if (type == ReportAlertType.expired) return '${d.abs()} days past';
    if (type == ReportAlertType.expiringSoon) {
      return d == 0 ? 'Expires today' : '$d days left';
    }
    return '—';
  }
}

/// Normalised, presentation-ready business report.
///
/// Both exporters read from this object so the PDF and Excel reports always
/// agree on totals, rankings and alerts. It is intentionally free of Flutter
/// and file-system dependencies so it can be unit tested.
class BusinessReport {
  BusinessReport({
    required this.businessName,
    required this.companyPhone,
    required this.branchName,
    required this.periodLabel,
    required this.filtersApplied,
    required this.currency,
    required this.generatedBy,
    required this.generatedAt,
    required this.reference,
    required this.revenue,
    required this.grossProfit,
    required this.netProfit,
    required this.netProfitNote,
    required this.posSales,
    required this.outstandingDebt,
    required this.inventoryPurchases,
    required this.daily,
    required this.sales,
    required this.disposals,
    required this.disposedUnits,
    required this.disposedLoss,
    required this.granularity,
    required this.topProducts,
    required this.leastProducts,
    required this.leastProductsNote,
    required this.alerts,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.expiredCount,
    required this.expiringSoonCount,
    required this.logoBytes,
  });

  final String businessName;
  final String companyPhone;
  final String branchName;
  final String periodLabel;
  final String filtersApplied;
  final String currency;
  final String generatedBy;
  final DateTime generatedAt;
  final String reference;

  final double revenue;
  final double grossProfit;

  /// Null when period purchase data is unavailable, so we never present a
  /// made-up "net profit".
  final double? netProfit;
  final String netProfitNote;

  final int posSales;
  final double outstandingDebt;
  final double inventoryPurchases;

  final List<ReportDay> daily;

  /// Refund-adjusted sale lines for the Sales Details worksheet.
  final List<ReportSale> sales;

  /// Disposed (written-off) units, newest first. Never restocked.
  final List<ReportDisposal> disposals;
  final double disposedUnits;
  final double disposedLoss;

  bool get hasDisposals => disposals.isNotEmpty;

  /// "Daily" or "Weekly" — the interval actually plotted.
  final String granularity;

  final List<ReportProduct> topProducts;
  final List<ReportProduct> leastProducts;
  final String? leastProductsNote;

  final List<ReportAlert> alerts;
  final int lowStockCount;
  final int outOfStockCount;
  final int expiredCount;
  final int expiringSoonCount;

  final Uint8List? logoBytes;

  double get grossMargin => revenue > 0 ? (grossProfit / revenue) * 100.0 : 0.0;

  bool get hasSales => posSales > 0 || revenue != 0;

  bool get hasTrend => daily.length >= 2;

  ReportDay? get bestDay {
    if (daily.isEmpty) return null;
    var best = daily.first;
    for (final d in daily) {
      if (d.revenue > best.revenue) best = d;
    }
    return best;
  }

  double get averageDailyRevenue {
    if (daily.isEmpty) return 0;
    final total = daily.fold<double>(0, (sum, d) => sum + d.revenue);
    return total / daily.length;
  }

  int get totalAlertCount => alerts.length;

  String get currencySymbol => currency;

  String money(double value, {bool withSymbol = true}) {
    final fmt = NumberFormat('#,##0.00');
    return withSymbol ? '$currency ${fmt.format(value)}' : fmt.format(value);
  }

  /// Builds the report from the payload assembled by the reports screen.
  factory BusinessReport.fromPayload(
    Map<String, dynamic> data, {
    DateTime? generatedAt,
    String? reference,
  }) {
    final now = generatedAt ?? DateTime.now();
    final currency = _text(data['currency'], 'ETB');
    final sales = _mapList(data['sales']);
    final products = <String, _ProductAcc>{};
    final dayTotals = <String, _DayAcc>{};
    final saleLines = <ReportSale>[];

    double revenue = 0;
    double profit = 0;
    double debt = 0;
    double disposedUnits = 0;
    double disposedLoss = 0;
    final disposals = <ReportDisposal>[];

    for (final sale in sales) {
      final origQty = _num(sale['quantity']);
      final refunded = _num(sale['refundedQuantity']);
      final netQty = (origQty - refunded).clamp(0.0, double.infinity);
      final grossRevenue = _num(sale['totalPrice']);
      final grossProfit = _num(sale['profit']);

      // Refund-aware revenue/profit, matching the app's sales calculations.
      final ratio = origQty > 0 ? netQty / origQty : 0.0;
      final saleRevenue = grossRevenue * ratio;
      final saleProfit = grossProfit * ratio;

      revenue += saleRevenue;
      profit += saleProfit;

      // Disposed refunds are a stock loss: the units were sold, refunded and
      // thrown away, so they never come back on the shelf.
      final disposedQty = _num(sale['disposedQuantity'] ?? sale['disposed_quantity']);
      if (disposedQty > 0.0001) {
        final totalCost = math.max(0.0, grossRevenue - grossProfit);
        final unitCost = origQty > 0
            ? totalCost / origQty
            : (netQty > 0 ? saleRevenue / netQty : 0.0);
        final lineLoss = unitCost * disposedQty;
        // The disposal loss is a real cost: take it out of profit.
        profit -= lineLoss;
        disposals.add(ReportDisposal(
          timestamp: _dateTime(sale['timestamp']),
          product: _text(sale['itemName'], 'Unknown product'),
          sku: _text(sale['barcode'] ?? sale['sku'], ''),
          unit: _text(
              sale['unit'] ?? sale['unitType'] ?? sale['packageUnit'], ''),
          quantity: disposedQty,
          unitCost: unitCost,
          loss: lineLoss,
          customer:
              _text(sale['customerName'] ?? sale['customer'], 'Walk-in customer'),
        ));
        disposedUnits += disposedQty;
        disposedLoss += lineLoss;
      }

      if (sale['isDebt'] == true) {
        debt += _num(sale['debtRemaining'] ?? sale['totalPrice']);
      }

      final name = _text(sale['itemName'], 'Unknown product');
      final unit = _text(
        sale['unit'] ?? sale['unitType'] ?? sale['packageUnit'],
        '',
      );
      final sku = _text(sale['barcode'] ?? sale['sku'], '');
      final customer =
          _text(sale['customerName'] ?? sale['customer'], 'Walk-in customer');
      final paymentMethod = sale['isDebt'] == true
          ? 'Credit (debt)'
          : _text(sale['paymentMethod'] ?? sale['payment'], 'Cash');
      final saleTimestamp = _dateTime(sale['timestamp']);
      final cost = math.max(0.0, saleRevenue - saleProfit);
      saleLines.add(ReportSale(
        timestamp: saleTimestamp,
        product: name,
        sku: sku.isEmpty ? '—' : sku,
        unit: unit,
        quantity: netQty,
        unitPrice: netQty > 0
            ? saleRevenue / netQty
            : (origQty > 0 ? saleRevenue / origQty : 0),
        revenue: saleRevenue,
        cost: cost,
        profit: saleProfit,
        customer: customer,
        paymentMethod: paymentMethod,
        branch: _text(sale['branchName'] ?? sale['branchId'], ''),
        cashier: _text(
          sale['cashierName'] ?? sale['username'] ?? sale['cashier'],
          '',
        ),
      ));

      final acc = products.putIfAbsent(name, () => _ProductAcc(name, unit, sku));
      acc.quantity += netQty;
      acc.revenue += saleRevenue;
      acc.profit += saleProfit;
      if (acc.unit.isEmpty && unit.isNotEmpty) acc.unit = unit;
      if (acc.sku.isEmpty && sku.isNotEmpty) acc.sku = sku;

      final ts = saleTimestamp;
      if (ts != null) {
        final key = DateFormat('yyyy-MM-dd').format(ts);
        final day = dayTotals.putIfAbsent(
          key,
          () => _DayAcc(DateTime(ts.year, ts.month, ts.day)),
        );
        day.revenue += saleRevenue;
        day.profit += saleProfit;
        day.orders += 1;
      }
    }

    final hasSaleRows = sales.isNotEmpty;
    if (!hasSaleRows) {
      revenue = _num(data['revenue']);
      profit = _num(data['profit']);
      debt = _num(data['debt']);
    }

    final purchaseValue = _num(data['purchases']);
    final hasPurchases = purchaseValue > 0;

    // A product only belongs in one ranking. Top performers are ranked by
    // revenue (the clearest business signal) and least performers by revenue
    // among the products that are *not* in the top list.
    var productList = products.values.map((p) {
      final avg = p.quantity > 0 ? p.revenue / p.quantity : 0.0;
      final contribution = revenue > 0 ? (p.revenue / revenue) * 100.0 : 0.0;
      return ReportProduct(
        name: p.name,
        unit: p.unit,
        sku: p.sku,
        quantity: p.quantity,
        revenue: p.revenue,
        profit: p.profit,
        averagePrice: avg,
        revenueContribution: contribution,
      );
    }).where((p) => p.quantity > 0 || p.revenue != 0).toList();

    if (productList.isEmpty) {
      productList = _productsFromPayload(data['topProducts'], revenue);
    }

    productList.sort((a, b) {
      final byRevenue = b.revenue.compareTo(a.revenue);
      if (byRevenue != 0) return byRevenue;
      return b.quantity.compareTo(a.quantity);
    });

    final top = productList.take(10).toList();
    final topNames = top.map((p) => p.name).toSet();
    final remaining = productList
        .where((p) => !topNames.contains(p.name) && p.quantity > 0)
        .toList()
      ..sort((a, b) {
        final byRevenue = a.revenue.compareTo(b.revenue);
        return byRevenue != 0 ? byRevenue : a.quantity.compareTo(b.quantity);
      });

    final least = remaining.length >= 3 ? remaining.take(5).toList() : <ReportProduct>[];
    String? leastNote;
    if (least.isEmpty) {
      if (productList.length <= 5) {
        leastNote =
            'Only ${productList.length} product${productList.length == 1 ? '' : 's'} '
            'sold in this period — not enough history to rank least performers '
            'without repeating the top list.';
      } else {
        leastNote =
            'Every product sold in this period also appears in the top list, '
            'so there is no separate least-performing ranking.';
      }
    }

    final daily = _buildDaily(
      hasSaleRows ? dayTotals : null,
      fallback: data['dailySales'],
      rangeStart: _dateTime(data['startDate']),
      rangeEnd: _dateTime(data['endDate']),
    );

    final alerts = _buildAlerts(data);
    int countOf(ReportAlertType type, String countKey) {
      final listed = alerts.where((a) => a.type == type).length;
      return listed > 0 ? listed : _int(data[countKey]);
    }

    return BusinessReport(
      businessName: _text(data['companyName'], 'GM Inventory'),
      companyPhone: _text(data['companyPhone'], ''),
      branchName: _text(data['branchName'], 'All Branches'),
      periodLabel: _text(data['period'], 'Selected period'),
      filtersApplied: _text(data['filtersApplied'], 'None'),
      currency: currency,
      generatedBy: _text(data['generatedBy'], 'System'),
      generatedAt: now,
      reference: reference ??
          _text(
            data['reference'],
            'REF-${DateFormat('yyyyMMdd-HHmmss').format(now)}',
          ),
      revenue: revenue,
      grossProfit: profit,
      netProfit: hasPurchases ? profit - purchaseValue : null,
      netProfitNote: hasPurchases
          ? 'Gross profit less inventory purchases recorded in this period.'
          : 'No inventory purchases were recorded in this period.',
      posSales: hasSaleRows ? sales.length : _int(data['orders']),
      outstandingDebt: debt,
      inventoryPurchases: purchaseValue,
      daily: daily,
      sales: saleLines,
      disposals: disposals
        ..sort((a, b) {
          final at = a.timestamp?.millisecondsSinceEpoch ?? 0;
          final bt = b.timestamp?.millisecondsSinceEpoch ?? 0;
          return bt.compareTo(at);
        }),
      disposedUnits: disposedUnits,
      disposedLoss: disposedLoss,
      granularity: _granularityOf(daily),
      topProducts: top,
      leastProducts: least,
      leastProductsNote: leastNote,
      alerts: alerts,
      lowStockCount: countOf(ReportAlertType.lowStock, 'lowStockCount'),
      outOfStockCount: countOf(ReportAlertType.outOfStock, 'outStockCount'),
      expiredCount: countOf(ReportAlertType.expired, 'expiredCount'),
      expiringSoonCount:
          countOf(ReportAlertType.expiringSoon, 'soonCount'),
      logoBytes: _asBytes(data['logoBytes']),
    );
  }
}

// ── Internal aggregation helpers ─────────────────────────────────────────────

class _ProductAcc {
  _ProductAcc(this.name, this.unit, this.sku);
  final String name;
  String unit;
  String sku;
  double quantity = 0;
  double revenue = 0;
  double profit = 0;
}

class _DayAcc {
  _DayAcc(this.start);
  final DateTime start;
  double revenue = 0;
  double profit = 0;
  int orders = 0;
}

String _granularityOf(List<ReportDay> days) {
  if (days.length < 2) return 'Daily';
  final gap = days[1].start.difference(days[0].start).inDays.abs();
  return gap >= 6 ? 'Weekly' : 'Daily';
}

List<ReportDay> _buildDaily(
  Map<String, _DayAcc>? dayTotals, {
  dynamic fallback,
  DateTime? rangeStart,
  DateTime? rangeEnd,
}) {
  final points = <ReportDay>[];

  if (dayTotals != null && dayTotals.isNotEmpty) {
    final range = _dateRange(dayTotals.values.map((d) => d.start));
    final start = rangeStart ?? range.$1;
    final end = rangeEnd ?? range.$2;
    final totalDays = end.difference(start).inDays + 1;

    if (totalDays > 0 && totalDays <= 186) {
      // Fill the selected window so gaps read as zero-sale days, not as
      // missing data. Then weekly buckets keep long periods legible.
      final weekly = totalDays > 31;
      var bucketStart = start;
      var bucketRevenue = 0.0;
      var bucketProfit = 0.0;
      var bucketOrders = 0;
      for (var i = 0; i < totalDays; i++) {
        final day = DateTime(start.year, start.month, start.day)
            .add(Duration(days: i));
        final acc = dayTotals[DateFormat('yyyy-MM-dd').format(day)];
        bucketRevenue += acc?.revenue ?? 0;
        bucketProfit += acc?.profit ?? 0;
        bucketOrders += acc?.orders ?? 0;
        final isLast = i == totalDays - 1;
        if (!weekly || day.weekday == DateTime.sunday || isLast) {
          points.add(ReportDay(
            label: DateFormat('dd MMM').format(bucketStart),
            start: bucketStart,
            revenue: bucketRevenue,
            profit: bucketProfit,
            orders: bucketOrders,
          ));
          bucketStart = day.add(const Duration(days: 1));
          bucketRevenue = 0;
          bucketProfit = 0;
          bucketOrders = 0;
        }
      }
    } else {
      final sorted = dayTotals.values.toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      points.addAll(sorted.map((d) => ReportDay(
            label: DateFormat('dd MMM').format(d.start),
            start: d.start,
            revenue: d.revenue,
            profit: d.profit,
            orders: d.orders,
          )));
    }
  } else if (fallback is List && fallback.isNotEmpty) {
    for (final row in fallback) {
      if (row is! Map) continue;
      final label = _text(row['date'], '');
      final parsed = _dateTime(row['date']) ?? DateTime(2000, 1, 1);
      points.add(ReportDay(
        label: label,
        start: parsed,
        revenue: _num(row['revenue']),
        profit: _num(row['profit']),
        orders: _int(row['orders']),
      ));
    }
  }
  return points;
}

(DateTime, DateTime) _dateRange(Iterable<DateTime> dates) {
  var min = dates.first;
  var max = dates.first;
  for (final d in dates) {
    if (d.isBefore(min)) min = d;
    if (d.isAfter(max)) max = d;
  }
  return (min, max);
}

List<ReportProduct> _productsFromPayload(dynamic raw, double totalRevenue) {
  final rows = _mapList(raw);
  return rows.map((p) {
    final qty = _num(p['qty']);
    final revenue = _num(p['rev']);
    return ReportProduct(
      name: _text(p['name'], 'Unknown product'),
      unit: _text(p['unit'], ''),
      sku: _text(p['sku'], ''),
      quantity: qty,
      revenue: revenue,
      profit: _num(p['profit']),
      averagePrice: p['avgPrice'] != null
          ? _num(p['avgPrice'])
          : (qty > 0 ? revenue / qty : 0),
      revenueContribution:
          totalRevenue > 0 ? (revenue / totalRevenue) * 100.0 : 0.0,
    );
  }).toList();
}

List<ReportAlert> _buildAlerts(Map<String, dynamic> data) {
  final alerts = <String, ReportAlert>{};

  void add(
    dynamic raw,
    ReportAlertType type, {
    bool expired = false,
  }) {
    for (final item in _mapList(raw)) {
      final name = _text(item['name'], 'Unknown product');
      final batch = _text(item['batch'], '—');
      final expiry = _text(item['expiryDate'], '');
      final key = '${type.name}|$name|$batch|$expiry';
      final rawDays = item['daysDiff'];
      final days = rawDays == null ? null : _int(rawDays);
      alerts.putIfAbsent(
        key,
        () => ReportAlert(
          type: type,
          name: name,
          sku: _text(item['sku'], '—'),
          unit: _text(item['unit'], ''),
          batch: batch,
          stock: _num(item['qty'] ??
              item['quantity'] ??
              (type == ReportAlertType.outOfStock ? 0 : 0)),
          expiryDate: expiry.isEmpty ? null : expiry,
          daysUntilExpiry:
              days == null ? null : (expired ? -days.abs() : days),
        ),
      );
    }
  }

  add(data['expiredItems'], ReportAlertType.expired, expired: true);
  add(data['expiringSoonItems'], ReportAlertType.expiringSoon);
  add(data['outOfStockItems'], ReportAlertType.outOfStock);
  add(data['lowStockItems'], ReportAlertType.lowStock);

  final list = alerts.values.toList()
    ..sort((a, b) {
      final byPriority = a.type.priority.compareTo(b.type.priority);
      if (byPriority != 0) return byPriority;
      final ad = a.daysUntilExpiry ?? 9999;
      final bd = b.daysUntilExpiry ?? 9999;
      if (ad != bd) return ad.compareTo(bd);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return list;
}

// ── Parsing helpers ──────────────────────────────────────────────────────────

String _text(dynamic value, String fallback) {
  final s = value?.toString().trim() ?? '';
  return s.isEmpty ? fallback : s;
}

double _num(dynamic value) {
  if (value is num) return value.toDouble();
  if (value == null) return 0;
  return double.tryParse(value.toString()) ?? 0;
}

int _int(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

DateTime? _dateTime(dynamic value) {
  if (value is DateTime) return value;
  if (value == null) return null;
  return DateTime.tryParse(value.toString());
}

List<Map<String, dynamic>> _mapList(dynamic value) {
  if (value is! List) return const [];
  return value
      .whereType<Map>()
      .map((m) => Map<String, dynamic>.from(m))
      .toList();
}

Uint8List? _asBytes(dynamic value) {
  if (value is Uint8List) return value;
  if (value is List<int>) return Uint8List.fromList(value);
  return null;
}
