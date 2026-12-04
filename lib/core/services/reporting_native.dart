import 'dart:io';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'report/business_report.dart';
import 'report/business_report_excel.dart';
import 'report/business_report_pdf.dart';
import 'reporting_interface.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Platform helpers
// ─────────────────────────────────────────────────────────────────────────────
bool get _isMobile => Platform.isAndroid || Platform.isIOS;

/// Returns the best writable directory for user-visible exports.
Future<Directory> _getExportDir() async {
  if (Platform.isAndroid) {
    final downloads = Directory('/storage/emulated/0/Download/CoreInventory');
    try {
      if (!await downloads.exists()) await downloads.create(recursive: true);
      final testFile = File('${downloads.path}/.tmp_test');
      await testFile.writeAsString('ok');
      await testFile.delete();
      return downloads;
    } catch (_) {
      final extDir = await getExternalStorageDirectory();
      final dir = Directory('${extDir!.path}/CoreInventory');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
  }
  return getApplicationDocumentsDirectory();
}

Future<String> _saveAndShare(
    Directory dir, String baseName, Uint8List bytes) async {
  final file = File('${dir.path}/$baseName');
  await file.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles([XFile(file.path)], text: 'GM Inventory export');
  return file.path;
}

/// Saves [bytes] on mobile (share sheet) or through the desktop save dialog.
Future<String> _saveExport({
  required Uint8List bytes,
  required String baseName,
  required String extension,
  required String dialogTitle,
}) async {
  if (_isMobile) {
    final dir = await _getExportDir();
    return _saveAndShare(dir, baseName, bytes);
  }
  String? outputFile = await FilePicker.platform.saveFile(
    dialogTitle: dialogTitle,
    fileName: baseName,
    type: FileType.custom,
    allowedExtensions: [extension],
  );
  if (outputFile == null) return 'Cancelled';
  if (!outputFile.toLowerCase().endsWith('.$extension')) {
    outputFile += '.$extension';
  }
  await File(outputFile).writeAsBytes(bytes, flush: true);
  return outputFile;
}

// ─────────────────────────────────────────────────────────────────────────────
// Service implementation
// ─────────────────────────────────────────────────────────────────────────────
class ReportingServiceImpl implements ReportingInterface {
  // ── CSV ──────────────────────────────────────────────────────────────────
  @override
  Future<String> exportToCSV(
      String fileName, List<String> headers, List<List<dynamic>> rows) async {
    final csvData = [headers, ...rows];
    final csv = const ListToCsvConverter().convert(csvData);
    final bytes = Uint8List.fromList(csv.codeUnits);
    return _saveExport(
      bytes: bytes,
      baseName: '$fileName.csv',
      extension: 'csv',
      dialogTitle: 'Save CSV',
    );
  }

  // ── Single-Sheet Legacy Excel Export ─────────────────────────────────────
  @override
  Future<String> exportToExcel(String fileName, String sheetName,
      List<String> headers, List<List<dynamic>> rows) async {
    final excel = Excel.createExcel();
    final sheet = excel[sheetName];
    excel.setDefaultSheet(sheetName);
    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());
    for (final row in rows) {
      sheet.appendRow(row.map((v) {
        if (v == null) return TextCellValue('');
        if (v is int) return IntCellValue(v);
        if (v is double) {
          if (v.isNaN || v.isInfinite) return IntCellValue(0);
          if (v.truncateToDouble() == v) return IntCellValue(v.toInt());
          return DoubleCellValue(v);
        }
        if (v is num) {
          final d = v.toDouble();
          if (d.isNaN || d.isInfinite) return IntCellValue(0);
          if (d.truncateToDouble() == d) return IntCellValue(d.toInt());
          return DoubleCellValue(d);
        }
        if (v is bool) return BoolCellValue(v);
        return TextCellValue(v.toString());
      }).toList());
    }

    if (excel.sheets.containsKey('Sheet1') && sheetName != 'Sheet1') {
      excel.delete('Sheet1');
    }
    for (var i = 0; i < headers.length; i++) {
      sheet.setColumnWidth(i, 20.0);
    }

    final savedBytes = excel.save();
    if (savedBytes == null || savedBytes.isEmpty) {
      throw Exception('Excel generation failed: no bytes produced.');
    }
    return _saveExport(
      bytes: Uint8List.fromList(savedBytes),
      baseName: '$fileName.xlsx',
      extension: 'xlsx',
      dialogTitle: 'Save Excel',
    );
  }

  // ── Multi-Sheet Business Performance Excel Report ────────────────────────
  @override
  Future<String> exportReportToExcel(
      String fileName, Map<String, dynamic> data) async {
    final report = BusinessReport.fromPayload(data);
    final bytes = buildBusinessReportExcel(report);
    return _saveExport(
      bytes: bytes,
      baseName: '$fileName.xlsx',
      extension: 'xlsx',
      dialogTitle: 'Save Business Performance Excel Report',
    );
  }

  // ── Business Performance PDF ─────────────────────────────────────────────
  @override
  Future<String> exportToPdf(String fileName, Map<String, dynamic> data) async {
    final report = BusinessReport.fromPayload(data);
    final bytes = await buildBusinessReportPdf(report);
    if (bytes.isEmpty) {
      throw StateError('PDF generation failed: no bytes produced.');
    }
    final baseName = '$fileName.pdf';

    if (_isMobile) {
      final dir = await _getExportDir();
      final file = File('${dir.path}/$baseName');
      await file.writeAsBytes(bytes, flush: true);
      await Printing.sharePdf(bytes: bytes, filename: baseName);
      return file.path;
    }

    return _saveExport(
      bytes: bytes,
      baseName: baseName,
      extension: 'pdf',
      dialogTitle: 'Save PDF Report',
    );
  }
}

ReportingInterface getReportingService() => ReportingServiceImpl();
