import 'dart:math' as math;
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'business_report.dart';

/// Colours shared by the PDF document.
const _ink = PdfColor.fromInt(0xFF0F172A);
const _muted = PdfColor.fromInt(0xFF64748B);
const _line = PdfColor.fromInt(0xFFE2E8F0);
const _panel = PdfColor.fromInt(0xFFF8FAFC);
const _green = PdfColor.fromInt(0xFF059669);
const _indigo = PdfColor.fromInt(0xFF4F46E5);
const _amber = PdfColor.fromInt(0xFFB45309);
const _red = PdfColor.fromInt(0xFFB91C1C);

/// Builds the complete Business Performance PDF.
///
/// Set [allowNetworkFonts] to false in tests / offline environments; the
/// document then falls back to the bundled Helvetica faces.
Future<Uint8List> buildBusinessReportPdf(
  BusinessReport report, {
  bool allowNetworkFonts = true,
}) async {
  pw.Font base = pw.Font.helvetica();
  pw.Font bold = pw.Font.helveticaBold();
  pw.Font italic = pw.Font.helveticaOblique();
  pw.Font? ethiopic;
  pw.Font? arabic;

  if (allowNetworkFonts) {
    try {
      base = await PdfGoogleFonts.notoSansRegular();
      bold = await PdfGoogleFonts.notoSansBold();
      italic = await PdfGoogleFonts.notoSansItalic();
      ethiopic = await PdfGoogleFonts.notoSansEthiopicRegular();
      arabic = await PdfGoogleFonts.notoSansArabicRegular();
    } catch (_) {
      base = pw.Font.helvetica();
      bold = pw.Font.helveticaBold();
      italic = pw.Font.helveticaOblique();
      ethiopic = null;
      arabic = null;
    }
  }

  final theme = pw.ThemeData.withFont(
    base: base,
    bold: bold,
    italic: italic,
    fontFallback: [
      if (ethiopic != null) ethiopic,
      if (arabic != null) arabic,
    ],
  );

  final doc = pw.Document(theme: theme);
  final money = NumberFormat('#,##0.00');
  final dateFmt = DateFormat('dd MMM yyyy, HH:mm');

  // The bundled fallback font has no en-dash/bullet glyphs; normalise so an
  // offline export never shows empty boxes.
  String safe(String value) => value
      .replaceAll('\u2013', '-')
      .replaceAll('\u2014', '-')
      .replaceAll('\u2022', '|')
      .replaceAll('\u00b7', '|');

  final businessName = safe(report.businessName);
  final branchName = safe(report.branchName);
  final periodLabel = safe(report.periodLabel);
  final filtersApplied = safe(report.filtersApplied);
  final generatedBy = safe(report.generatedBy);

  String amount(double value) => '${report.currency} ${money.format(value)}';
  String pct(double value) => '${value.toStringAsFixed(1)}%';
  String qty(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : money.format(value);

  final generated = dateFmt.format(report.generatedAt);
  final logo = _safeImage(report.logoBytes);
  final initial = businessName.trim().isEmpty
      ? 'G'
      : businessName.trim().substring(0, 1).toUpperCase();

  pw.Widget sectionTitle(String number, String title) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Container(
              width: 18,
              height: 18,
              alignment: pw.Alignment.center,
              decoration: const pw.BoxDecoration(
                color: _ink,
                shape: pw.BoxShape.circle,
              ),
              child: pw.Text(
                number,
                style: pw.TextStyle(
                  font: bold,
                  fontSize: 7.5,
                  color: PdfColors.white,
                ),
              ),
            ),
            pw.SizedBox(width: 7),
            pw.Text(
              title,
              style: pw.TextStyle(font: bold, fontSize: 11.5, color: _ink),
            ),
          ],
        ),
      );

  pw.Widget kpiCard(
    String label,
    String value, {
    String? note,
    PdfColor accent = _indigo,
  }) =>
      pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: pw.BoxDecoration(
          color: _panel,
          border: pw.Border.all(color: _line, width: 0.6),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pw.Container(
              width: 16,
              height: 2.4,
              decoration: pw.BoxDecoration(
                color: accent,
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(2)),
              ),
            ),
            pw.SizedBox(height: 5),
            pw.Text(
              label.toUpperCase(),
              style: pw.TextStyle(
                font: bold,
                fontSize: 6,
                color: _muted,
                letterSpacing: 0.3,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              value,
              style: pw.TextStyle(font: bold, fontSize: 12, color: _ink),
            ),
            if (note != null) ...[
              pw.SizedBox(height: 1),
              pw.Text(
                note,
                style: const pw.TextStyle(fontSize: 5.8, color: _muted),
              ),
            ],
          ],
        ),
      );

  /// 4 columns × N rows of equal-width KPI cards.
  pw.Widget kpiGrid(List<pw.Widget> cards) {
    final rows = <pw.Widget>[];
    for (var i = 0; i < cards.length; i += 4) {
      final chunk = cards.sublist(i, math.min(i + 4, cards.length));
      final cells = <pw.Widget>[];
      for (var c = 0; c < 4; c++) {
        if (c < chunk.length) {
          cells.add(pw.Expanded(child: chunk[c]));
        } else {
          cells.add(pw.Expanded(child: pw.SizedBox()));
        }
        if (c < 3) cells.add(pw.SizedBox(width: 6));
      }
      rows.add(pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: cells,
      ));
      if (i + 4 < cards.length) rows.add(pw.SizedBox(height: 6));
    }
    return pw.Column(children: rows);
  }

  pw.Widget noteBox(String text, {PdfColor color = _amber}) => pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: PdfColor(color.red, color.green, color.blue, 0.08),
          border: pw.Border.all(
            color: PdfColor(color.red, color.green, color.blue, 0.3),
            width: 0.6,
          ),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(5)),
        ),
        child: pw.Text(
          text,
          style: pw.TextStyle(font: italic, fontSize: 7.5, color: _ink),
        ),
      );

  /// A readable revenue/profit chart with a compact axis summary.
  pw.Widget trendChart() {
    final points = report.daily;
    if (points.isEmpty) {
      return noteBox('No sales were recorded for this period.', color: _muted);
    }
    final maxRevenue = points.fold<double>(0, (m, p) => math.max(m, p.revenue));
    final maxProfit = points.fold<double>(0, (m, p) => math.max(m, p.profit));
    final maxValue = math.max(math.max(maxRevenue, maxProfit), 1);
    // Only label every n-th point so labels never collide.
    final labelEvery = math.max(1, (points.length / 8).ceil());

    return pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 6),
      decoration: pw.BoxDecoration(
        color: _panel,
        border: pw.Border.all(color: _line, width: 0.6),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                '${report.granularity} revenue (bars) and profit (green) — ${report.currency}',
                style: pw.TextStyle(font: bold, fontSize: 7.5, color: _ink),
              ),
              pw.Text(
                'Peak ${amount(maxRevenue)}   |   Avg ${amount(report.averageDailyRevenue)}',
                style: const pw.TextStyle(fontSize: 6.8, color: _muted),
              ),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.SizedBox(
            height: 108,
            child: pw.Column(
              children: [
                pw.Expanded(
                  child: pw.Container(
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(
                        bottom: pw.BorderSide(color: _line, width: 0.8),
                      ),
                    ),
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: points.map((p) {
                        final revenueHeight =
                            (p.revenue / maxValue) * 78.0;
                        final profitHeight = (p.profit.abs() / maxValue) * 78.0;
                        return pw.Expanded(
                          child: pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(
                              horizontal: 1.2,
                            ),
                            child: pw.Column(
                              mainAxisAlignment: pw.MainAxisAlignment.end,
                              children: [
                                if (points.length <= 12)
                                  pw.Text(
                                    p.revenue > 0
                                        ? '${(p.revenue / 1000).toStringAsFixed(1)}k'
                                        : '0',
                                    style: const pw.TextStyle(
                                      fontSize: 5,
                                      color: _muted,
                                    ),
                                  ),
                                pw.Row(
                                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                                  mainAxisAlignment: pw.MainAxisAlignment.center,
                                  children: [
                                    pw.Container(
                                      width: points.length > 16 ? 4 : 7,
                                      height: math.max(revenueHeight, 0.6),
                                      decoration: const pw.BoxDecoration(
                                        color: _indigo,
                                        borderRadius: pw.BorderRadius.vertical(
                                          top: pw.Radius.circular(1.5),
                                        ),
                                      ),
                                    ),
                                    pw.Container(
                                      width: 2,
                                      height: math.max(profitHeight, 0.4),
                                      margin:
                                          const pw.EdgeInsets.only(left: 1),
                                      color: _green,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Row(
                  children: List.generate(points.length, (i) {
                    return pw.Expanded(
                      child: pw.Text(
                        i % labelEvery == 0 ? points[i].label : '',
                        textAlign: pw.TextAlign.center,
                        style: const pw.TextStyle(fontSize: 5, color: _muted),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Chunked, zebra-striped table with a header that fits on one page.
  pw.Widget dataTable({
    required List<String> headers,
    required List<List<String>> rows,
    required Map<int, pw.Alignment> alignments,
    PdfColor headerColor = _ink,
    int rowsPerChunk = 13,
  }) {
    if (rows.isEmpty) {
      return pw.Text(
        'No records for this section.',
        style: pw.TextStyle(font: italic, fontSize: 7.5, color: _muted),
      );
    }
    final chunks = <pw.Widget>[];
    for (var start = 0; start < rows.length; start += rowsPerChunk) {
      final slice = rows.sublist(
        start,
        math.min(start + rowsPerChunk, rows.length),
      );
      // Explicit rows keep every column on the same baseline, even when one
      // cell wraps. A pw.Table grows rows unevenly and looks misaligned.
      pw.Widget buildRow(List<String> values,
          {required bool isHeader, required int rowIndex}) {
        final cells = <pw.Widget>[];
        for (var c = 0; c < headers.length; c++) {
          final value = c < values.length ? values[c] : '';
          cells.add(pw.Expanded(
            flex: c == 0 ? 24 : 12,
            child: pw.Padding(
              padding: pw.EdgeInsets.symmetric(
                horizontal: 4,
                vertical: isHeader ? 4 : 3.2,
              ),
              child: pw.Text(
                value,
                textAlign:
                    isHeader ? pw.TextAlign.left : _textAlign(alignments[c]),
                style: pw.TextStyle(
                  font: isHeader ? bold : null,
                  fontSize: 6.8,
                  color: isHeader ? PdfColors.white : _ink,
                ),
              ),
            ),
          ));
        }
        return pw.Container(
          decoration: pw.BoxDecoration(
            color: isHeader
                ? headerColor
                : (rowIndex.isEven ? PdfColors.white : _panel),
            border: isHeader
                ? null
                : const pw.Border(
                    bottom: pw.BorderSide(color: _line, width: 0.4),
                  ),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: cells,
          ),
        );
      }

      chunks.add(pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          buildRow(headers, isHeader: true, rowIndex: 0),
          for (var i = 0; i < slice.length; i++)
            buildRow(slice[i], isHeader: false, rowIndex: i),
        ],
      ));
    }
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < chunks.length; i++) ...[
          if (i > 0) pw.SizedBox(height: 4),
          if (i > 0)
            pw.Text(
              safe('${headers.first} (continued)'),
              style: pw.TextStyle(font: bold, fontSize: 6.5, color: _muted),
            ),
          chunks[i],
        ],
      ],
    );
  }

  final productAlignments = <int, pw.Alignment>{
    0: pw.Alignment.centerLeft,
    1: pw.Alignment.centerRight,
    2: pw.Alignment.centerRight,
    3: pw.Alignment.centerRight,
    4: pw.Alignment.centerRight,
    5: pw.Alignment.centerRight,
    6: pw.Alignment.centerRight,
  };

  // ── Header / footer ────────────────────────────────────────────────────────
  pw.Widget header(pw.Context ctx) {
    return pw.Column(
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (logo != null)
              pw.Container(
                width: 34,
                height: 34,
                padding: const pw.EdgeInsets.all(2),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _line, width: 0.6),
                  borderRadius:
                      const pw.BorderRadius.all(pw.Radius.circular(4)),
                ),
                child: pw.Image(logo, fit: pw.BoxFit.contain),
              )
            else
              pw.Container(
                width: 34,
                height: 34,
                alignment: pw.Alignment.center,
                decoration: const pw.BoxDecoration(
                  color: _ink,
                  shape: pw.BoxShape.circle,
                ),
                child: pw.Text(
                  initial,
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 15,
                    color: PdfColors.white,
                  ),
                ),
              ),
            pw.SizedBox(width: 9),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    businessName,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 14,
                      color: _ink,
                    ),
                  ),
                  pw.SizedBox(height: 1),
                  pw.Text(
                    [
                      'Branch: $branchName',
                      if (report.companyPhone.isNotEmpty)
                        'Contact: ${report.companyPhone}',
                    ].join('   |   '),
                    style: const pw.TextStyle(fontSize: 7.5, color: _muted),
                  ),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'BUSINESS PERFORMANCE REPORT',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 8,
                    letterSpacing: 0.4,
                    color: _indigo,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  periodLabel,
                  style: const pw.TextStyle(fontSize: 7.3, color: _muted),
                ),
                pw.Text(
                  'Generated $generated',
                  style: const pw.TextStyle(fontSize: 7.3, color: _muted),
                ),
                pw.Text(
                  report.reference,
                  style: pw.TextStyle(
                    font: italic,
                    fontSize: 6.8,
                    color: _muted,
                  ),
                ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 5),
        pw.Divider(color: _indigo, thickness: 1.2, height: 1),
      ],
    );
  }

  pw.Widget footer(pw.Context ctx) {
    return pw.Column(
      children: [
        pw.Divider(color: _line, thickness: 0.5, height: 1),
        pw.SizedBox(height: 3),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Generated by GM Inventory Everywhere  |  GM Softwares',
              style: const pw.TextStyle(fontSize: 6.5, color: _muted),
            ),
            pw.Text(
              '${report.reference}  |  Page ${ctx.pageNumber} of ${ctx.pagesCount}',
              style: pw.TextStyle(
                font: bold,
                fontSize: 6.5,
                color: _muted,
              ),
            ),
          ],
        ),
      ],
    );
  }

  final topRows = report.topProducts
      .asMap()
      .entries
      .map((e) => [
            safe('${e.key + 1}. ${e.value.name}'),
            qty(e.value.quantity),
            amount(e.value.revenue),
            amount(e.value.profit),
            amount(e.value.averagePrice),
            pct(e.value.revenueContribution),
          ])
      .toList();

  final leastRows = report.leastProducts
      .asMap()
      .entries
      .map((e) => [
            safe('${e.key + 1}. ${e.value.name}'),
            qty(e.value.quantity),
            amount(e.value.revenue),
            amount(e.value.profit),
            amount(e.value.averagePrice),
            pct(e.value.revenueContribution),
          ])
      .toList();

  final body = <pw.Widget>[
    // 1 — Executive summary
    sectionTitle('1', 'Executive Summary'),
    kpiGrid([
      kpiCard('Total Revenue', amount(report.revenue), accent: _green),
      kpiCard('Gross Profit', amount(report.grossProfit), accent: _indigo),
      kpiCard(
        'Net Profit',
        report.netProfit == null ? 'Not available' : amount(report.netProfit!),
        note: report.netProfit == null ? 'No purchases recorded' : 'After purchases',
        accent: report.netProfit == null ? _muted : _green,
      ),
      kpiCard('Gross Margin', pct(report.grossMargin), accent: _green),
      kpiCard('POS Sales', '${report.posSales}', note: 'transactions'),
      kpiCard(
        'Outstanding Debt',
        amount(report.outstandingDebt),
        accent: report.outstandingDebt > 0 ? _red : _green,
      ),
      kpiCard(
        'Inventory Purchases',
        amount(report.inventoryPurchases),
        accent: _amber,
      ),
      kpiCard(
        'Inventory Alerts',
        '${report.totalAlertCount}',
        note: '${report.expiredCount} expired',
        accent: report.totalAlertCount > 0 ? _amber : _green,
      ),
    ]),
    pw.SizedBox(height: 5),
    pw.Text(
      report.netProfit == null
          ? report.netProfitNote
          : 'Net profit is gross profit less inventory purchases in the period. '
              'Purchases add stock and are not the same as cost of goods sold.',
      style: const pw.TextStyle(fontSize: 6.5, color: _muted),
    ),

    // 2 — Revenue trend
    sectionTitle('2', 'Revenue & Financial Trend'),
    if (report.daily.isEmpty)
      noteBox(
        'No sales were recorded for this period, so no trend is shown.',
        color: _muted,
      )
    else ...[
      trendChart(),
      pw.SizedBox(height: 5),
      dataTable(
        headers: const [
          'Period',
          'Revenue',
          'Profit',
          'Margin',
          'Orders',
          'Share',
        ],
        rows: report.daily
            .map((d) => [
                  d.label,
                  money.format(d.revenue),
                  money.format(d.profit),
                  pct(d.revenue > 0 ? (d.profit / d.revenue) * 100 : 0),
                  '${d.orders}',
                  pct(report.revenue > 0
                      ? (d.revenue / report.revenue) * 100
                      : 0),
                ])
            .toList(),
        alignments: {
          0: pw.Alignment.centerLeft,
          1: pw.Alignment.centerRight,
          2: pw.Alignment.centerRight,
          3: pw.Alignment.centerRight,
          4: pw.Alignment.centerRight,
          5: pw.Alignment.centerRight,
        },
        rowsPerChunk: 14,
      ),
      pw.SizedBox(height: 3),
      pw.Text(
        'Amounts shown in ${report.currency}. ${report.granularity} buckets; '
        'days without sales are shown as zero, never estimated.',
        style: const pw.TextStyle(fontSize: 6.3, color: _muted),
      ),
    ],

    // 3 — Operational alerts. The heading, counts and first details stay
    // together so a section never opens on one page with an empty body.
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        sectionTitle('3', 'Operational & Inventory Health'),
        kpiGrid([
          kpiCard('Low Stock', '${report.lowStockCount}', accent: _amber),
          kpiCard('Out of Stock', '${report.outOfStockCount}', accent: _red),
          kpiCard('Expired', '${report.expiredCount}', accent: _red),
          kpiCard('Expiring in 30 days', '${report.expiringSoonCount}',
              accent: _amber),
        ]),
        pw.SizedBox(height: 6),
        if (report.alerts.isEmpty)
          pw.Text(
            'No stock or expiry alerts for this branch.',
            style: pw.TextStyle(font: italic, fontSize: 7.5, color: _muted),
          )
        else
          for (final group in const [
            (ReportAlertType.expired, 'Expired batches', _red),
            (ReportAlertType.expiringSoon, 'Expiring within 30 days', _amber),
            (ReportAlertType.outOfStock, 'Out of stock', _red),
            (ReportAlertType.lowStock, 'Low stock', _amber),
          ])
            if (report.alerts.any((a) => a.type == group.$1)) ...[
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 5, bottom: 3),
                child: pw.Text(
                  group.$2,
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 7.5,
                    color: group.$3,
                  ),
                ),
              ),
              dataTable(
                headers: group.$1 == ReportAlertType.expired ||
                        group.$1 == ReportAlertType.expiringSoon
                    ? const [
                        'Product',
                        'Batch',
                        'Expiry',
                        'Days',
                        'Stock',
                        'Action',
                      ]
                    : const ['Product', 'SKU', 'Stock', 'Action'],
                rows: report.alerts
                    .where((a) => a.type == group.$1)
                    .take(8)
                    .map((a) => group.$1 == ReportAlertType.expired ||
                            group.$1 == ReportAlertType.expiringSoon
                        ? [
                            safe(a.name),
                            safe(a.batch),
                            safe(a.expiryDate ?? '-'),
                            a.daysLabel,
                            qty(a.stock),
                            a.shortAction,
                          ]
                        : [
                            safe(a.name),
                            safe(a.sku),
                            qty(a.stock),
                            a.shortAction,
                          ])
                    .toList(),
                alignments: {
                  0: pw.Alignment.centerLeft,
                  1: pw.Alignment.centerLeft,
                  2: pw.Alignment.centerRight,
                  3: pw.Alignment.centerRight,
                  4: pw.Alignment.centerRight,
                  5: pw.Alignment.centerLeft,
                },
                headerColor: group.$3,
                rowsPerChunk: 8,
              ),
            ],
        if (report.alerts.length > 20)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Text(
              'Showing the 20 most urgent of ${report.alerts.length} alerts. '
              'The Excel workbook lists every alert.',
              style: pw.TextStyle(font: italic, fontSize: 6.3, color: _muted),
            ),
          ),
      ],
    ),

    // Rankings start on a fresh page so a section title is never stranded at
    // the bottom of a page with its table overleaf.
    pw.NewPage(),

    // 4 — Top products
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        sectionTitle('4', 'Top Performing Products'),
        if (topRows.isEmpty)
          pw.Text(
            'No products were sold in this period.',
            style: pw.TextStyle(font: italic, fontSize: 7.5, color: _muted),
          )
        else ...[
          pw.Text(
            'Ranked by revenue generated in the selected period.',
            style: const pw.TextStyle(fontSize: 6.5, color: _muted),
          ),
          pw.SizedBox(height: 3),
          dataTable(
            headers: const [
              'Product',
              'Units',
              'Revenue',
              'Profit',
              'Avg price',
              'Revenue share',
            ],
            rows: topRows,
            alignments: productAlignments,
            headerColor: _green,
          ),
        ],
      ],
    ),

    // 5 — Least products
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        sectionTitle('5', 'Least Performing Products'),
        if (report.leastProductsNote != null)
          noteBox(safe(report.leastProductsNote!), color: _muted)
        else ...[
          pw.Text(
            'Ranked by lowest revenue among products outside the top 10.',
            style: const pw.TextStyle(fontSize: 6.5, color: _muted),
          ),
          pw.SizedBox(height: 3),
          dataTable(
            headers: const [
              'Product',
              'Units',
              'Revenue',
              'Profit',
              'Avg price',
              'Revenue share',
            ],
            rows: leastRows,
            alignments: productAlignments,
            headerColor: _amber,
          ),
        ],
      ],
    ),

    // 6 — Disposed products: stock written off, never restocked.
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        sectionTitle('6', 'Disposed Products (Stock Loss)'),
        if (!report.hasDisposals)
          pw.Text(
            'No products were disposed in this period.',
            style: pw.TextStyle(font: italic, fontSize: 7.5, color: _muted),
          )
        else ...[
          pw.Text(
            'Units refunded and thrown away (damaged, expired or unsellable). '
            'They never return to stock, so the value shown is a loss.',
            style: const pw.TextStyle(fontSize: 6.5, color: _muted),
          ),
          pw.SizedBox(height: 3),
          dataTable(
            headers: const [
              'Date',
              'Product',
              'Units',
              'Unit cost',
              'Loss',
              'Customer',
            ],
            rows: report.disposals
                .take(15)
                .map((d) => [
                      d.timestamp == null
                          ? '-'
                          : DateFormat('dd MMM yyyy').format(d.timestamp!),
                      safe(d.product),
                      qty(d.quantity),
                      amount(d.unitCost),
                      amount(d.loss),
                      safe(d.customer),
                    ])
                .toList(),
            alignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerLeft,
            },
            headerColor: _red,
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            'Total disposed: ${qty(report.disposedUnits)} units - loss '
            '${amount(report.disposedLoss)}',
            style: pw.TextStyle(font: bold, fontSize: 7, color: _red),
          ),
          if (report.disposals.length > 15)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 3),
              child: pw.Text(
                'Showing 15 of ${report.disposals.length} disposed lines. '
                'The Excel workbook lists all of them.',
                style:
                    pw.TextStyle(font: italic, fontSize: 6.3, color: _muted),
              ),
            ),
        ],
      ],
    ),

    // 7 — Report information, kept with the closing statement.
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        sectionTitle('7', 'Report Information'),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: _panel,
            border: pw.Border.all(color: _line, width: 0.6),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Column(
            children: [
              _infoRow('Business', businessName, bold),
              _infoRow('Branch', branchName, bold),
              _infoRow('Report period', periodLabel, bold),
              _infoRow('Applied filters', filtersApplied, bold),
              _infoRow('Currency', report.currency, bold),
              _infoRow('Generated by', generatedBy, bold),
              _infoRow('Generated at', generated, bold),
              _infoRow('Report reference', report.reference, bold, last: true),
            ],
          ),
        ),
        pw.SizedBox(height: 8),
        pw.Center(
          child: pw.Text(
            'This report reflects the local ledger snapshot of GM Inventory '
            'Everywhere at the time of generation.',
            style: pw.TextStyle(font: italic, fontSize: 6.3, color: _muted),
            textAlign: pw.TextAlign.center,
          ),
        ),
      ],
    ),
  ];

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 24),
      theme: theme,
      header: header,
      footer: footer,
              maxPages: 80,
        build: (ctx) => body,
    ),
  );

  return doc.save();
}

pw.Widget _infoRow(String label, String value, pw.Font bold,
    {bool last = false}) {
  return pw.Column(
    children: [
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2.6),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: 92,
              child: pw.Text(
                label,
                style: const pw.TextStyle(fontSize: 7.3, color: _muted),
              ),
            ),
            pw.Expanded(
              child: pw.Text(
                value,
                style: pw.TextStyle(font: bold, fontSize: 7.6, color: _ink),
              ),
            ),
          ],
        ),
      ),
      if (!last) pw.Divider(color: _line, thickness: 0.4, height: 1),
    ],
  );
}

pw.TextAlign _textAlign(pw.Alignment? alignment) {
  if (alignment == pw.Alignment.centerRight) return pw.TextAlign.right;
  if (alignment == pw.Alignment.center) return pw.TextAlign.center;
  return pw.TextAlign.left;
}

pw.ImageProvider? _safeImage(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) return null;
  try {
    return pw.MemoryImage(bytes);
  } catch (_) {
    return null;
  }
}
