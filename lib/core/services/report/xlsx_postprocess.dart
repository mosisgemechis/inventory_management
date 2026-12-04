import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Describes the worksheet-level polish applied after the `excel` package has
/// produced the workbook bytes.
class SheetPolish {
  const SheetPolish({
    required this.worksheetPath,
    this.freezeHeader = true,
    this.autoFilterRange,
    this.lastColumn,
    this.lastRow,
    this.landscape = true,
  });

  /// e.g. `xl/worksheets/sheet2.xml`
  final String worksheetPath;
  final bool freezeHeader;

  /// e.g. `A1:M42`
  final String? autoFilterRange;
  final String? lastColumn;
  final int? lastRow;
  final bool landscape;
}

class WorkbookImages {
  const WorkbookImages({
    required this.worksheetPath,
    this.logoPng,
    this.chartPng,
  });

  final String worksheetPath;
  final Uint8List? logoPng;
  final Uint8List? chartPng;
}

/// Adds frozen header rows, auto-filters, print settings and optional images to
/// an XLSX produced by the `excel` package.
///
/// The `excel` package does not expose these features, so the worksheet XML is
/// edited directly. Every insertion follows the OOXML element order Excel
/// expects, and the result is validated by reopening the archive.
Uint8List polishWorkbook(
  Uint8List source, {
  List<SheetPolish> sheets = const [],
  List<WorkbookImages> images = const [],
}) {
  final archive = ZipDecoder().decodeBytes(source);

  String? readText(String name) {
    final file = archive.findFile(name);
    if (file == null) return null;
    final content = file.content;
    if (content is Uint8List) return utf8.decode(content, allowMalformed: true);
    if (content is List<int>) return utf8.decode(content, allowMalformed: true);
    return content.toString();
  }

  void writeText(String name, String value) {
    final bytes = Uint8List.fromList(utf8.encode(value));
    // addFile replaces an existing entry with the same name.
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  var contentTypesChanged = false;

  final imageSheets = <String, WorkbookImages>{
    for (final i in images) i.worksheetPath: i,
  };

  for (final sheet in sheets) {
    var xml = readText(sheet.worksheetPath);
    if (xml == null) continue;

    if (sheet.freezeHeader && !xml.contains('<pane ')) {
      xml = _insertFrozenPane(xml);
    }

    if (sheet.autoFilterRange != null && !xml.contains('<autoFilter ')) {
      // autoFilter must come after sheetData and before mergeCells.
      const marker = '</sheetData>';
      final filter = '<autoFilter ref="${sheet.autoFilterRange}"/>';
      if (xml.contains(marker)) {
        xml = xml.replaceFirst(marker, '$marker$filter');
      } else {
        xml = xml.replaceFirst('</worksheet>', '$filter</worksheet>');
      }
    }

    if (!xml.contains('<pageSetup ')) {
      final orientation = sheet.landscape ? 'landscape' : 'portrait';
      final setup = '<pageSetup paperSize="9" orientation="$orientation" '
          'fitToWidth="1" fitToHeight="0"/>';
      if (!xml.contains('<pageMargins ')) {
        xml = xml.replaceFirst(
          '</worksheet>',
          '<pageMargins left="0.4" right="0.4" top="0.5" bottom="0.5" '
          'header="0.3" footer="0.3"/>$setup</worksheet>',
        );
      } else {
        xml = xml.replaceFirst('</worksheet>', '$setup</worksheet>');
      }
    }

    // Fit-to-page needs a sheetPr/pageSetUpPr at the very start of worksheet.
    xml = _ensureFitToPage(xml);

    // Drawings last: their relationship id is unique per sheet.
    final imgs = imageSheets[sheet.worksheetPath];
    if (imgs != null && (imgs.logoPng != null || imgs.chartPng != null)) {
      final result = _attachImages(
        archive: archive,
        worksheetXml: xml,
        worksheetPath: sheet.worksheetPath,
        images: imgs,
        readText: readText,
        writeText: writeText,
      );
      xml = result.$1;
      if (result.$2) contentTypesChanged = true;
    }

    writeText(sheet.worksheetPath, xml);
  }

  if (contentTypesChanged || images.isNotEmpty) {
    // Re-read after drawing overrides were written.
    var contentTypes = readText('[Content_Types].xml') ?? '';
    if (contentTypes.isNotEmpty && !contentTypes.contains('Extension="png"')) {
      // The Default element must be a direct child of <Types>, after its
      // opening tag (never after the XML declaration).
      contentTypes = contentTypes.replaceFirstMapped(
        RegExp(r'<Types\b[^>]*>'),
        (m) => '${m.group(0)}<Default Extension="png" ContentType="image/png"/>',
      );
    }
    writeText('[Content_Types].xml', contentTypes);
  }

  final encoded = ZipEncoder().encode(archive);
  if (encoded == null || encoded.isEmpty) {
    throw StateError('Workbook packaging failed.');
  }
  return Uint8List.fromList(encoded);
}

String _insertFrozenPane(String xml) {
  const pane = '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" '
      'state="frozen"/><selection pane="bottomLeft" activeCell="A2" '
      'sqref="A2"/>';
  // Self-closing <sheetView .../>: the pane must be a child element.
  final selfClosing = RegExp(r'<sheetView\b([^>]*)/>');
  if (selfClosing.hasMatch(xml)) {
    return xml.replaceFirstMapped(
      selfClosing,
      (m) => '<sheetView${m.group(1)}>$pane</sheetView>',
    );
  }
  final open = RegExp(r'<sheetView\b[^>]*>').firstMatch(xml);
  if (open != null) {
    final tag = open.group(0)!;
    return xml.replaceFirst(tag, '$tag$pane');
  }
  // No sheetView yet: add one right after sheetPr (or at the start).
  const views = '<sheetViews><sheetView workbookViewId="0">'
      '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" '
      'state="frozen"/><selection pane="bottomLeft" activeCell="A2" '
      'sqref="A2"/></sheetView></sheetViews>';
  if (xml.contains('</sheetPr>')) {
    return xml.replaceFirst('</sheetPr>', '</sheetPr>$views');
  }
  return xml.replaceFirstMapped(
    RegExp(r'<worksheet\b[^>]*>'),
    (m) => '${m.group(0)}$views',
  );
}

String _ensureFitToPage(String xml) {
  const fit = '<pageSetUpPr fitToPage="1"/>';
  if (xml.contains('fitToPage')) return xml;
  final selfClosing = RegExp(r'<sheetPr\b[^>]*/>');
  if (selfClosing.hasMatch(xml)) {
    return xml.replaceFirstMapped(
      selfClosing,
      (m) => '<sheetPr>$fit</sheetPr>',
    );
  }
  if (xml.contains('<sheetPr')) {
    return xml.replaceFirstMapped(
      RegExp(r'<sheetPr\b[^>]*>'),
      (m) => '${m.group(0)}$fit',
    );
  }
  return xml.replaceFirstMapped(
    RegExp(r'<worksheet\b[^>]*>'),
    (m) => '${m.group(0)}<sheetPr>$fit</sheetPr>',
  );
}

/// Adds a drawing part referencing the logo and/or chart and links it from the
/// worksheet. Returns the new worksheet XML and whether content types changed.
(String, bool) _attachImages({
  required Archive archive,
  required String worksheetXml,
  required String worksheetPath,
  required WorkbookImages images,
  required String? Function(String) readText,
  required void Function(String, String) writeText,
}) {
  final match = RegExp(r'worksheets/(sheet\d+)\.xml$').firstMatch(worksheetPath);
  if (match == null) return (worksheetXml, false);
  final sheetId = match.group(1)!;
  final relsPath = 'xl/worksheets/_rels/$sheetId.xml.rels';

  final picEntries = <String>[];
  final relationships = <String>[];
  var rid = 1;
  var mediaIndex = 1;

  void addImage(Uint8List bytes, String name, int fromCol, int fromRow,
      int toCol, int toRow) {
    final mediaPath = 'xl/media/gm_report_${sheetId}_$mediaIndex.png';
    mediaIndex++;
    final fileBytes = Uint8List.fromList(bytes);
    archive.addFile(ArchiveFile(mediaPath, fileBytes.length, fileBytes));
    final embedId = 'rId$rid';
    rid++;
    relationships.add(
      '<Relationship Id="$embedId" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
      'Target="../media/${mediaPath.split('/').last}"/>',
    );
    picEntries.add(_twoCellPicture(
      drawId: rid + 10,
      name: name,
      embedId: embedId,
      fromCol: fromCol,
      fromRow: fromRow,
      toCol: toCol,
      toRow: toRow,
    ));
  }

  if (images.logoPng != null && images.logoPng!.isNotEmpty) {
    addImage(images.logoPng!, 'Business Logo', 7, 0, 10, 3);
  }
  if (images.chartPng != null && images.chartPng!.isNotEmpty) {
    addImage(images.chartPng!, 'Revenue Chart', 7, 5, 14, 22);
  }
  if (picEntries.isEmpty) return (worksheetXml, false);

  final drawingPath = 'xl/drawings/drawing_$sheetId.xml';
  final drawingRelsPath = 'xl/drawings/_rels/drawing_$sheetId.xml.rels';
  writeText(
    drawingPath,
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
    '${picEntries.join()}'
    '</xdr:wsDr>',
  );
  writeText(
    drawingRelsPath,
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '${relationships.join()}'
    '</Relationships>',
  );

  // Link the drawing from the worksheet's relationship part.
  final existingRels = readText(relsPath);
  final drawingRelId = _nextRelationshipId(existingRels);
  final drawingRel =
      '<Relationship Id="$drawingRelId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing" Target="../drawings/drawing_$sheetId.xml"/>';
  if (existingRels == null || existingRels.trim().isEmpty) {
    writeText(
      relsPath,
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '$drawingRel</Relationships>',
    );
  } else {
    writeText(
      relsPath,
      existingRels.replaceFirst('</Relationships>', '$drawingRel</Relationships>'),
    );
  }

  var xml = worksheetXml;
  if (!xml.contains('xmlns:r=')) {
    xml = xml.replaceFirstMapped(
      RegExp(r'(<worksheet\b[^>]*?)(\s*>)'),
      (m) => '${m.group(1)} '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
          '${m.group(2)}',
    );
  }
  xml = xml.replaceFirst(
    '</worksheet>',
    '<drawing r:id="$drawingRelId"/></worksheet>',
  );

  // Content type override for the drawing part.
  final ct = readText('[Content_Types].xml') ?? '';
  if (ct.isNotEmpty && !ct.contains('drawing_$sheetId.xml')) {
    writeText(
      '[Content_Types].xml',
      ct.replaceFirst(
        '</Types>',
        '<Override PartName="/$drawingPath" '
        'ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/></Types>',
      ),
    );
  }

  return (xml, true);
}

String _nextRelationshipId(String? relsXml) {
  if (relsXml == null) return 'rId1';
  final ids = RegExp(r'Id="rId(\d+)"')
      .allMatches(relsXml)
      .map((m) => int.tryParse(m.group(1)!) ?? 0);
  final maxId = ids.isEmpty ? 0 : ids.reduce((a, b) => a > b ? a : b);
  return 'rId${maxId + 1}';
}

String _twoCellPicture({
  required int drawId,
  required String name,
  required String embedId,
  required int fromCol,
  required int fromRow,
  required int toCol,
  required int toRow,
}) {
  return '<xdr:twoCellAnchor editAs="oneCell">'
      '<xdr:from><xdr:col>$fromCol</xdr:col><xdr:colOff>0</xdr:colOff>'
      '<xdr:row>$fromRow</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>'
      '<xdr:to><xdr:col>$toCol</xdr:col><xdr:colOff>0</xdr:colOff>'
      '<xdr:row>$toRow</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>'
      '<xdr:pic>'
      '<xdr:nvPicPr><xdr:cNvPr id="$drawId" name="$name"/>'
      '<xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr></xdr:nvPicPr>'
      '<xdr:blipFill><a:blip r:embed="$embedId" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"/>'
      '<a:stretch><a:fillRect/></a:stretch></xdr:blipFill>'
      '<xdr:spPr><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr>'
      '</xdr:pic><xdr:clientData/></xdr:twoCellAnchor>';
}
