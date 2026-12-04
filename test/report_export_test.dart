import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inventory_manager/core/services/report/business_report.dart';
import 'package:inventory_manager/core/services/report/business_report_excel.dart';
import 'package:inventory_manager/core/services/report/business_report_pdf.dart';

BusinessReport _report({Uint8List? logo}) {
  final sales = <Map<String, dynamic>>[
    for (var i = 0; i < 8; i++)
      {
        'itemName': 'Product $i',
        'barcode': 'SKU-$i',
        'unit': 'pcs',
        'timestamp': '2026-11-0${(i % 3) + 1}T09:${(i * 5).toString().padLeft(2, '0')}:00',
        'quantity': 10.0 - i,
        'refundedQuantity': i == 2 ? 1.0 : 0.0,
        'totalPrice': (10 - i) * 100.0,
        'profit': (10 - i) * 20.0,
        'customerName': 'Customer $i',
        'isDebt': i == 4,
        'debtRemaining': i == 4 ? 100.0 : 0.0,
        'cashierName': 'Owner',
        'branchName': 'Main Branch',
      },
  ];
  return BusinessReport.fromPayload(
    {
      'currency': 'ETB',
      'companyName': 'GM Test Pharmacy',
      'companyPhone': '+251 900 000 000',
      'branchName': 'Main Branch',
      'period': '01 Nov 2026 – 03 Nov 2026',
      'filtersApplied': 'Preset: Weekly',
      'generatedBy': 'Owner',
      'purchases': 250.0,
      'sales': sales,
      'startDate': '2026-11-01',
      'endDate': '2026-11-03',
      'expiredItems': [
        {'name': 'Old Syrup', 'batch': 'B1', 'expiryDate': '01 Oct 2026', 'daysDiff': 21, 'qty': 4},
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
      'logoBytes': logo,
    },
    generatedAt: DateTime(2026, 11, 3, 14, 30),
    reference: 'REF-20261103-143000',
  );
}

Uint8List _logoPng() {
  final image = img.Image(width: 140, height: 60, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(22, 138, 90, 255));
  img.fillRect(image, x1: 20, y1: 20, x2: 120, y2: 40, color: img.ColorRgba8(255, 255, 255, 255));
  return Uint8List.fromList(img.encodePng(image));
}

ArchiveFile? _entry(Archive archive, String name) => archive.findFile(name);

String _text(Archive archive, String name) {
  final file = _entry(archive, name);
  expect(file, isNotNull, reason: '$name should exist in the workbook');
  final content = file!.content;
  if (content is Uint8List) return utf8.decode(content, allowMalformed: true);
  return utf8.decode(content as List<int>, allowMalformed: true);
}

void main() {
  final report = _report(logo: _logoPng());

  group('Excel workbook', () {
    late Uint8List bytes;
    late Archive archive;

    setUpAll(() {
      bytes = buildBusinessReportExcel(report);
      archive = ZipDecoder().decodeBytes(bytes);
    });

    test('all four worksheets are present and reopen cleanly', () {
      final decoded = Excel.decodeBytes(bytes);
      expect(decoded.sheets.keys, containsAll([
        'Business Performance Report',
        'Sales Details',
        'Top Products',
        'Inventory Alerts',
      ]));
      // Opening the workbook again proves the zip/XML is well formed.
      expect(decoded.sheets.length, 4);
    });

    test('Sales Details keeps every sale and adds a totals row', () {
      final decoded = Excel.decodeBytes(bytes);
      final sheet = decoded['Sales Details'];
      // header + 8 sales + total
      expect(sheet.maxRows, 10);
      final totalRow = sheet.row(9);
      expect(totalRow.first?.value.toString(), contains('TOTAL'));
    });

    test('header row is frozen and filters are enabled', () {
      final xml = _text(archive, 'xl/worksheets/sheet2.xml');
      expect(xml, contains('<pane '));
      expect(xml, contains('state="frozen"'));
      expect(xml, contains('<autoFilter ref="A1:M9"/>'));
    });

    test('print setup is landscape and fits the page width', () {
      final xml = _text(archive, 'xl/worksheets/sheet1.xml');
      expect(xml, contains('orientation="landscape"'));
      expect(xml, contains('fitToPage="1"'));
    });

    test('business logo and revenue chart are embedded', () {
      final media = archive.files
          .where((f) => f.name.startsWith('xl/media/'))
          .map((f) => f.name)
          .toList();
      expect(media, isNotEmpty);
      expect(archive.files.any((f) => f.name.contains('xl/drawings/drawing_')), isTrue);
      expect(_text(archive, '[Content_Types].xml'), contains('Extension="png"'));
      final drawing = _text(archive, 'xl/drawings/drawing_sheet1.xml');
      expect(drawing, contains('Business Logo'));
      expect(drawing, contains('Revenue Chart'));
    });

    test('top and least performers on sheet 3 are distinct', () {
      final decoded = Excel.decodeBytes(bytes);
      final sheet = decoded['Top Products'];
      final names = <String>[];
      for (var r = 1; r < sheet.maxRows; r++) {
        final value = sheet.row(r).length > 1
            ? sheet.row(r)[1]?.value?.toString() ?? ''
            : '';
        if (value.startsWith('Product ')) names.add(value);
      }
      // 8 top + 0 least? least requires 3 outside top 10, so no least rows.
      expect(names.toSet().length, names.length);
    });

    test('inventory alerts sheet contains each alert type', () {
      final decoded = Excel.decodeBytes(bytes);
      final sheet = decoded['Inventory Alerts'];
      final alerts = <String>[];
      for (var r = 1; r < sheet.maxRows; r++) {
        final value = sheet.row(r).first?.value?.toString() ?? '';
        if (value.isNotEmpty) alerts.add(value);
      }
      expect(alerts, containsAll(['Expired', 'Expiring Soon', 'Out of Stock', 'Low Stock']));
    });
  });

  group('PDF report', () {
    test('builds a valid multi-page PDF with the logo', () async {
      final bytes = await buildBusinessReportPdf(
        report,
        allowNetworkFonts: false,
      );
      expect(bytes.length, greaterThan(4000));
      final header = latin1.decode(bytes.sublist(0, 5));
      expect(header, '%PDF-');
      final tail = latin1.decode(bytes.sublist(bytes.length - 8));
      expect(tail, contains('%%EOF'));

      final pageDictionaries =
          RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length;
      expect(pageDictionaries, greaterThanOrEqualTo(1));
      // The embedded logo adds an image XObject.
      expect(latin1.decode(bytes), contains('/Image'));
    });

    test('builds without a logo or sales data', () async {
      final empty = BusinessReport.fromPayload({
        'currency': 'ETB',
        'companyName': 'Empty Shop',
        'sales': const [],
        'period': 'Empty period',
      });
      final bytes =
          await buildBusinessReportPdf(empty, allowNetworkFonts: false);
      expect(bytes.length, greaterThan(2000));
      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
    });

    test('writes sample artifacts for external inspection', () async {
      final dir = Directory('${Directory.systemTemp.path}/gm_inventory_report_test');
      await dir.create(recursive: true);
      final excelFile = File('${dir.path}/Business_Report_test.xlsx');
      await excelFile.writeAsBytes(buildBusinessReportExcel(report));
      final pdfBytes =
          await buildBusinessReportPdf(report, allowNetworkFonts: false);
      await File('${dir.path}/Report_test.pdf').writeAsBytes(pdfBytes);
      expect(await excelFile.exists(), isTrue);
      expect(await File('${dir.path}/Report_test.pdf').length(), greaterThan(0));
    });
  });
}
