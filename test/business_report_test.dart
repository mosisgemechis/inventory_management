import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/services/report/business_report.dart';

Map<String, dynamic> _sale({
  required String name,
  required String date,
  required double qty,
  required double total,
  required double profit,
  double refunded = 0,
  bool debt = false,
  double? debtRemaining,
}) =>
    {
      'itemName': name,
      'timestamp': date,
      'quantity': qty,
      'refundedQuantity': refunded,
      'totalPrice': total,
      'profit': profit,
      'isDebt': debt,
      'debtRemaining': debtRemaining,
      'customerName': debt ? 'Abebe' : null,
    };

Map<String, dynamic> _payload({
  List<Map<String, dynamic>>? sales,
  double purchases = 0,
  List<Map<String, dynamic>> alerts = const [],
  Map<String, dynamic> extra = const {},
}) =>
    {
      'currency': 'ETB',
      'companyName': 'GM Test Shop',
      'branchName': 'Main Branch',
      'period': '01 Nov 2026 – 03 Nov 2026',
      'generatedBy': 'Owner',
      'purchases': purchases,
      'sales': sales ?? const [],
      'expiredItems': alerts,
      ...extra,
    };

void main() {
  group('KPIs', () {
    final report = BusinessReport.fromPayload(_payload(
      sales: [
        _sale(name: 'Paracetamol', date: '2026-11-01T09:00:00', qty: 10, total: 1000, profit: 300),
        _sale(name: 'Bandage', date: '2026-11-01T10:00:00', qty: 1, total: 50, profit: 10),
        _sale(name: 'Syrup', date: '2026-11-02T11:00:00', qty: 2, total: 400, profit: 80, refunded: 1),
        _sale(name: 'Mask', date: '2026-11-02T12:00:00', qty: 3, total: 300, profit: 60, debt: true, debtRemaining: 120),
      ],
      purchases: 100,
      extra: {'startDate': '2026-11-01', 'endDate': '2026-11-03'},
    ));

    test('revenue and profit are refund-adjusted', () {
      expect(report.revenue, closeTo(1550, 0.01));
      expect(report.grossProfit, closeTo(410, 0.01));
      expect(report.posSales, 4);
    });

    test('outstanding debt only counts remaining debt', () {
      expect(report.outstandingDebt, 120);
    });

    test('net profit is gross profit less recorded purchases', () {
      expect(report.netProfit, closeTo(310, 0.01));
      expect(report.grossMargin, closeTo(410 / 1550 * 100, 0.01));
    });

    test('net profit is not invented when no purchases were recorded', () {
      final noPurchases = BusinessReport.fromPayload(_payload(
        sales: [
          _sale(name: 'Soap', date: '2026-11-01T09:00:00', qty: 1, total: 100, profit: 20),
        ],
      ));
      expect(noPurchases.netProfit, isNull);
      expect(noPurchases.netProfitNote, contains('No inventory purchases'));
    });

    test('days in the selected window with no sales are shown as zero', () {
      expect(report.daily.length, 3);
      // 01 and 02 Nov have sales; 03 Nov is inside the window but empty.
      expect(report.daily.last.revenue, 0);
      expect(report.daily.last.orders, 0);
      expect(report.granularity, 'Daily');
    });
  });

  group('Product rankings', () {
    // 13 products so the top 10 always leave a distinct least group.
    List<Map<String, dynamic>> eightProducts() => List.generate(13, (i) {
          final revenue = (13 - i) * 100.0;
          return _sale(
            name: 'Product $i',
            date: '2026-11-01T09:00:00',
            qty: 1,
            total: revenue,
            profit: revenue * 0.2,
          );
        });

    test('top and least lists never contain the same product', () {
      final report = BusinessReport.fromPayload(_payload(sales: eightProducts()));
      final topNames = report.topProducts.map((p) => p.name).toSet();
      final leastNames = report.leastProducts.map((p) => p.name).toSet();
      expect(topNames.intersection(leastNames), isEmpty);
      expect(report.leastProducts, isNotEmpty);
      expect(report.leastProducts.length, lessThanOrEqualTo(5));
    });

    test('least performers are ordered by lowest revenue first', () {
      final report = BusinessReport.fromPayload(_payload(sales: eightProducts()));
      final revenues = report.leastProducts.map((p) => p.revenue).toList();
      final sorted = [...revenues]..sort();
      expect(revenues, sorted);
    });

    test('top performers are ordered by revenue', () {
      final report = BusinessReport.fromPayload(_payload(sales: eightProducts()));
      expect(report.topProducts.first.name, 'Product 0');
      final revenues = report.topProducts.map((p) => p.revenue).toList();
      final sorted = [...revenues]..sort((a, b) => b.compareTo(a));
      expect(revenues, sorted);
    });

    test('insufficient product data produces an honest note, not duplicates', () {
      final report = BusinessReport.fromPayload(_payload(sales: [
        _sale(name: 'Only A', date: '2026-11-01T09:00:00', qty: 1, total: 100, profit: 10),
        _sale(name: 'Only B', date: '2026-11-01T10:00:00', qty: 1, total: 80, profit: 8),
      ]));
      expect(report.leastProducts, isEmpty);
      expect(report.leastProductsNote, contains('not enough history'));
    });

    test('refunded quantity reduces units sold', () {
      final report = BusinessReport.fromPayload(_payload(sales: [
        _sale(name: 'Syrup', date: '2026-11-01T09:00:00', qty: 4, total: 400, profit: 80, refunded: 1),
      ]));
      expect(report.topProducts.single.quantity, closeTo(3, 0.001));
    });
  });

  group('Inventory alerts', () {
    final report = BusinessReport.fromPayload(_payload(sales: const [], extra: {
      'expiredItems': [
        {'name': 'Old Syrup', 'batch': 'B1', 'expiryDate': '01 Oct 2026', 'daysDiff': 20, 'qty': 4},
      ],
      'expiringSoonItems': [
        {'name': 'Soon Cream', 'batch': 'B2', 'expiryDate': '10 Dec 2026', 'daysDiff': 9, 'qty': 5},
      ],
      'outOfStockItems': [
        {'name': 'Gone Mask', 'batch': 'B3', 'qty': 0},
      ],
      'lowStockItems': [
        {'name': 'Low Gloves', 'batch': 'B4', 'qty': 2, 'threshold': 5},
      ],
    }));

    test('counts come from the actual alert rows', () {
      expect(report.expiredCount, 1);
      expect(report.expiringSoonCount, 1);
      expect(report.outOfStockCount, 1);
      expect(report.lowStockCount, 1);
      expect(report.totalAlertCount, 4);
    });

    test('alerts are ordered by severity', () {
      expect(report.alerts.map((a) => a.type).toList(), [
        ReportAlertType.expired,
        ReportAlertType.expiringSoon,
        ReportAlertType.outOfStock,
        ReportAlertType.lowStock,
      ]);
    });

    test('recommended actions are specific per alert type', () {
      expect(report.alerts.first.action, contains('dispose'));
      expect(
        report.alerts
            .firstWhere((a) => a.type == ReportAlertType.outOfStock)
            .action,
        contains('Restock'),
      );
    });
  });

  test('duplicate alerts are not repeated', () {
    final report = BusinessReport.fromPayload(_payload(extra: {
      'expiredItems': [
        {'name': 'Old Syrup', 'batch': 'B1', 'expiryDate': '01 Oct 2026', 'qty': 4},
        {'name': 'Old Syrup', 'batch': 'B1', 'expiryDate': '01 Oct 2026', 'qty': 4},
      ],
    }));
    expect(report.alerts.length, 1);
  });
}
