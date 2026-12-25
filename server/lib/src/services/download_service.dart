import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../data/repositories/material_repository.dart';
import '../data/repositories/user_repository.dart';
import 'piper_tts_service.dart';
import 'processed_document_service.dart';

/// A download format cannot be produced in this environment right
/// now (e.g. no speech synthesizer/MP3 encoder installed). The
/// message is pt-BR and safe to show to the user: it never contains
/// internal paths or tool output.
class DownloadUnavailableException implements Exception {
  const DownloadUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Download service providing multi-format export with scope checks.
///
/// Every offered format is really generated from the material's
/// accessible text — the processed HTML when there is one
/// ([ProcessedDocumentService]), otherwise text extracted from the
/// source file (plain text, HTML, OOXML, PDF text layer). Internal
/// storage paths never appear in the output or in error messages.
class MaterialDownloadService {
  MaterialDownloadService({
    required UserRepository users,
    required MaterialRepository materials,
    ProcessedDocumentService? processedDocuments,
    PiperTtsService? tts,
  }) : _users = users,
       _materials = materials,
       _processedDocuments = processedDocuments,
       _tts = tts ?? PiperTtsService();

  final UserRepository _users;
  final MaterialRepository _materials;
  final ProcessedDocumentService? _processedDocuments;
  final PiperTtsService _tts;

  /// Checks if [userId] can download [materialId] in the requested format.
  ScopeCheck checkDownloadScope({
    required int materialId,
    required int userId,
    required DownloadFormat format,
  }) {
    return _materials.checkScope(
      materialId: materialId,
      userId: userId,
      users: _users,
      requirePublished: true,
    );
  }

  /// Generates the download content for a material.
  ///
  /// Returns the file bytes and suggested filename. Throws
  /// [DownloadUnavailableException] when the format cannot be
  /// produced here, and [StateError] with a user-safe pt-BR message
  /// when the material has no downloadable content.
  Future<(List<int> bytes, String filename)> generateDownload(
    int materialId,
    DownloadFormat format,
  ) async {
    final material = _materials.findById(materialId);
    if (material == null) {
      throw StateError('Material não encontrado.');
    }
    final content = await _loadContent(material);
    final baseFilename = _sanitizeFilename(material.title);
    final filename = '$baseFilename${format.extension}';
    final bytes = switch (format) {
      DownloadFormat.html => utf8.encode(_generateHtml(material, content)),
      DownloadFormat.txt => utf8.encode(_generateTxt(material, content)),
      DownloadFormat.docx => _generateDocx(material, content),
      DownloadFormat.pdf => _generatePdf(material, content, tagged: false),
      DownloadFormat.pdfUa => _generatePdf(material, content, tagged: true),
      DownloadFormat.mp3 => await _generateMp3(material, content),
      DownloadFormat.zip => await _generateZip(material, content),
    };
    return (bytes, filename);
  }

  // ──────────────────────────────────────────────────────────────
  // Content loading / text extraction
  // ──────────────────────────────────────────────────────────────

  Future<_MaterialContent> _loadContent(Material material) async {
    // 1. Processed accessible HTML (local copy or Core fetch).
    final processed = _processedDocuments;
    if (processed != null) {
      final version = processed.findProcessedVersionOrNull(material.id);
      if (version != null) {
        final html = await processed.loadProcessedHtmlEnhanced(version);
        if (html != null && html.trim().isNotEmpty) {
          return _MaterialContent(html: html, text: _htmlToText(html));
        }
      }
    }

    // 2. Source file of the latest version, when it is a local file.
    final latest = _materials.latestVersion(material.id);
    if (latest != null) {
      final file = _localSourceFile(latest);
      if (file != null) {
        final bytes = file.readAsBytesSync();
        final mime = latest.mimeType.toLowerCase();
        if (mime == 'text/html') {
          final html = utf8.decode(bytes, allowMalformed: true);
          return _MaterialContent(html: html, text: _htmlToText(html));
        }
        final text = _extractText(bytes, mime, latest.originalFilename);
        if (text != null && text.trim().isNotEmpty) {
          return _MaterialContent(text: text);
        }
        // Binary/visual source with no extractable text (image,
        // scanned PDF without a text layer, ...): say so honestly,
        // with the metadata we do have. Never a storage path.
        return _MaterialContent(
          text: _noTextFallback(material),
          hasExtractableText: false,
        );
      }
    }

    throw StateError(
      'Este material ainda não tem conteúdo disponível para download.',
    );
  }

  /// The latest version's file when [MaterialVersion.storagePath] is
  /// a local path that exists; `null` for remote (Core) storage.
  File? _localSourceFile(MaterialVersion version) {
    final storagePath = version.storagePath;
    if (storagePath.isEmpty ||
        storagePath.startsWith('http://') ||
        storagePath.startsWith('https://')) {
      return null;
    }
    // Paths recorded as `/uploads/...` are relative to the server
    // working directory, not to the filesystem root.
    final candidates = <String>[
      storagePath,
      if (storagePath.startsWith('/')) storagePath.substring(1),
      'uploads/${version.storageKey}',
    ];
    for (final candidate in candidates) {
      final file = File(candidate);
      if (file.existsSync()) return file;
    }
    return null;
  }

  String _noTextFallback(Material material) {
    final description = (material.description ?? '').trim();
    return [
      material.title,
      if (description.isNotEmpty) _htmlToText(description),
      'O arquivo original deste material é visual e ainda não tem '
          'texto extraível nem versão processada acessível. '
          'Solicite a acessibilidade do material para receber o '
          'conteúdo em texto.',
    ].join('\n\n');
  }

  /// Best-effort text extraction by MIME type / extension. Returns
  /// `null` when nothing readable could be extracted.
  String? _extractText(List<int> bytes, String mime, String filename) {
    final lowerName = filename.toLowerCase();
    try {
      if (mime.startsWith('text/') ||
          lowerName.endsWith('.txt') ||
          lowerName.endsWith('.md') ||
          lowerName.endsWith('.csv')) {
        return utf8.decode(bytes, allowMalformed: true);
      }
      if (mime.contains('wordprocessingml') || lowerName.endsWith('.docx')) {
        return _ooxmlText(bytes, 'word/document.xml', 'w:t', 'w:p');
      }
      if (mime.contains('presentationml') || lowerName.endsWith('.pptx')) {
        return _pptxText(bytes);
      }
      if (mime.contains('spreadsheetml') || lowerName.endsWith('.xlsx')) {
        return _ooxmlText(bytes, 'xl/sharedStrings.xml', 't', 'si');
      }
      if (mime == 'application/pdf' || lowerName.endsWith('.pdf')) {
        return _pdfText(bytes);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  String? _ooxmlText(
    List<int> bytes,
    String entryName,
    String textTag,
    String paragraphTag,
  ) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final entry = archive.files.where((f) => f.name == entryName).firstOrNull;
    if (entry == null) return null;
    final xml = utf8.decode(entry.content as List<int>, allowMalformed: true);
    return _xmlParagraphText(xml, textTag, paragraphTag);
  }

  String? _pptxText(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final slides =
        archive.files
            .where(
              (f) => RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(f.name),
            )
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    if (slides.isEmpty) return null;
    final parts = <String>[];
    for (var i = 0; i < slides.length; i++) {
      final xml = utf8.decode(
        slides[i].content as List<int>,
        allowMalformed: true,
      );
      final text = _xmlParagraphText(xml, 'a:t', 'a:p');
      if (text != null && text.trim().isNotEmpty) {
        parts.add('Slide ${i + 1}\n$text');
      }
    }
    return parts.isEmpty ? null : parts.join('\n\n');
  }

  String? _xmlParagraphText(String xml, String textTag, String paragraphTag) {
    final paragraphs = <String>[];
    for (final paragraph in RegExp(
      '<$paragraphTag[\\s>][\\s\\S]*?</$paragraphTag>',
    ).allMatches(xml)) {
      final runs = RegExp(
        '<$textTag(?:\\s[^>]*)?>([\\s\\S]*?)</$textTag>',
      ).allMatches(paragraph.group(0)!).map((m) => _decodeXml(m.group(1)!));
      final line = runs.join().trim();
      if (line.isNotEmpty) paragraphs.add(line);
    }
    if (paragraphs.isNotEmpty) return paragraphs.join('\n\n');
    final runs = RegExp(
      '<$textTag(?:\\s[^>]*)?>([\\s\\S]*?)</$textTag>',
    ).allMatches(xml).map((m) => _decodeXml(m.group(1)!)).join(' ');
    return runs.trim().isEmpty ? null : runs.trim();
  }

  /// Text layer of a PDF: literal strings shown by Tj/TJ operators
  /// in (possibly FlateDecode-compressed) content streams.
  String? _pdfText(List<int> bytes) {
    final raw = latin1.decode(bytes, allowInvalid: true);
    final lines = <String>[];
    for (final stream in RegExp(
      r'stream\r?\n([\s\S]*?)\r?\nendstream',
    ).allMatches(raw)) {
      var content = stream.group(1)!;
      try {
        content = latin1.decode(
          zlib.decode(latin1.encode(content)),
          allowInvalid: true,
        );
      } catch (_) {
        // Uncompressed stream: use as-is.
      }
      for (final shown in RegExp(
        r'\(((?:\\.|[^\\()])*)\)\s*Tj\b',
      ).allMatches(content)) {
        final text = _decodePdfString(shown.group(1)!).trim();
        if (text.isNotEmpty) lines.add(text);
      }
      // TJ arrays: [(... ) -120 (...)] TJ
      for (final array in RegExp(
        r'\[((?:\\.|[^\]])*)\]\s*TJ',
      ).allMatches(content)) {
        final parts = RegExp(
          r'\(((?:\\.|[^\\()])*)\)',
        ).allMatches(array.group(1)!).map((m) => _decodePdfString(m.group(1)!));
        final text = parts.join().trim();
        if (text.isNotEmpty) lines.add(text);
      }
    }
    return lines.isEmpty ? null : lines.join('\n');
  }

  String _decodePdfString(String value) => value
      .replaceAll(r'\(', '(')
      .replaceAll(r'\)', ')')
      .replaceAll(r'\\', r'\')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\r', '')
      .replaceAllMapped(
        RegExp(r'\\([0-7]{1,3})'),
        (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 8)),
      );

  String _decodeXml(String value) => value
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAllMapped(
        RegExp(r'&#x([0-9a-fA-F]+);'),
        (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
      )
      .replaceAllMapped(
        RegExp(r'&#(\d+);'),
        (m) => String.fromCharCode(int.parse(m.group(1)!)),
      )
      .replaceAll('&amp;', '&');

  /// HTML -> readable plain text, keeping block structure.
  String _htmlToText(String html) {
    var text = html
        .replaceAll(
          RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<style[\s\S]*?</style>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'<aside\s+class=["\x27]meta["\x27][\s\S]*?</aside>',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp(
            r'</(h[1-6]|p|li|blockquote|tr|div|section|article|figcaption|caption)>',
            caseSensitive: false,
          ),
          '\n\n',
        )
        .replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '- ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    text = _decodeXml(text).replaceAll('&nbsp;', ' ').replaceAll('&#39;', "'");
    final lines = text
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .toList();
    final out = <String>[];
    for (final line in lines) {
      if (line.isEmpty && (out.isEmpty || out.last.isEmpty)) continue;
      out.add(line);
    }
    while (out.isNotEmpty && out.last.isEmpty) {
      out.removeLast();
    }
    return out.join('\n');
  }

  // ──────────────────────────────────────────────────────────────
  // HTML / TXT
  // ──────────────────────────────────────────────────────────────

  String _generateHtml(Material material, _MaterialContent content) {
    final html = content.html;
    if (html != null &&
        RegExp(r'<html\b', caseSensitive: false).hasMatch(html)) {
      // Full processed document: serve as-is, only ensuring the
      // language is declared for screen readers.
      if (RegExp(r'<html[^>]*\blang=', caseSensitive: false).hasMatch(html)) {
        return html;
      }
      return html.replaceFirstMapped(
        RegExp(r'<html\b', caseSensitive: false),
        (_) => '<html lang="pt-BR"',
      );
    }
    final body =
        html ??
        content.text
            .split(RegExp(r'\n\s*\n'))
            .map((p) => '<p>${_escapeHtml(p.trim())}</p>')
            .join('\n');
    return '''<!DOCTYPE html>
<html lang="pt-BR">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${_escapeHtml(material.title)} — Acessília</title>
  <style>
    body { font-family: system-ui, sans-serif; line-height: 1.6;
      max-width: 800px; margin: 2rem auto; padding: 0 1rem;
      color: #1b1b1b; }
    header { border-bottom: 2px solid #0b5cad; padding-bottom: 1rem;
      margin-bottom: 2rem; }
    .meta { color: #4a4a4a; font-size: 0.9rem; }
    footer { margin-top: 3rem; padding: 1rem;
      border: 1px solid #0b5cad; border-radius: 0.5rem; }
  </style>
</head>
<body>
  <header>
    <h1>${_escapeHtml(material.title)}</h1>
    <p class="meta">Disciplina: ${_escapeHtml(material.subjectName ?? '—')} •
      Categoria: ${_escapeHtml(material.category)}</p>
  </header>
  <main>
$body
  </main>
  <footer>
    <p><strong>Selo Acessília</strong> — material processado para
      acessibilidade digital.</p>
  </footer>
</body>
</html>''';
  }

  String _generateTxt(Material material, _MaterialContent content) {
    final buffer = StringBuffer()
      ..writeln(material.title)
      ..writeln('=' * min(material.title.length, 72))
      ..writeln();
    if (material.subjectName != null) {
      buffer.writeln('Disciplina: ${material.subjectName}');
    }
    buffer
      ..writeln('Categoria: ${material.category}')
      ..writeln()
      ..writeln(content.text.trim())
      ..writeln()
      ..writeln('— Material acessível gerado pela Acessília.');
    return buffer.toString();
  }

  // ──────────────────────────────────────────────────────────────
  // DOCX (minimal valid OOXML package)
  // ──────────────────────────────────────────────────────────────

  List<int> _generateDocx(Material material, _MaterialContent content) {
    final paragraphs = <String>[
      '<w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr>'
          '<w:r><w:t xml:space="preserve">${_escapeXml(material.title)}</w:t></w:r></w:p>',
      for (final block in content.text.split(RegExp(r'\n\s*\n')))
        if (block.trim().isNotEmpty)
          '<w:p><w:r><w:t xml:space="preserve">'
              '${_escapeXml(block.trim().replaceAll('\n', ' '))}</w:t></w:r></w:p>',
    ];
    final documentXml =
        '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:body>
${paragraphs.join('\n')}
<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr>
</w:body>
</w:document>''';
    const stylesXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:docDefaults><w:rPrDefault><w:rPr><w:lang w:val="pt-BR"/></w:rPr></w:rPrDefault></w:docDefaults>
<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>
<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:qFormat/><w:rPr><w:b/><w:sz w:val="36"/></w:rPr></w:style>
</w:styles>''';
    const contentTypes =
        '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
</Types>''';
    const rootRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
</Relationships>''';
    const documentRels =
        '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';
    final coreProps =
        '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<dc:title>${_escapeXml(material.title)}</dc:title>
<dc:language>pt-BR</dc:language>
<dc:creator>Acessília</dc:creator>
</cp:coreProperties>''';

    final archive = Archive()
      ..addFile(ArchiveFile.string('[Content_Types].xml', contentTypes))
      ..addFile(ArchiveFile.string('_rels/.rels', rootRels))
      ..addFile(ArchiveFile.string('word/document.xml', documentXml))
      ..addFile(ArchiveFile.string('word/styles.xml', stylesXml))
      ..addFile(
        ArchiveFile.string('word/_rels/document.xml.rels', documentRels),
      )
      ..addFile(ArchiveFile.string('docProps/core.xml', coreProps));
    return ZipEncoder().encode(archive);
  }

  // ──────────────────────────────────────────────────────────────
  // PDF / PDF-UA (hand-built, tagged when [tagged])
  // ──────────────────────────────────────────────────────────────

  List<int> _generatePdf(
    Material material,
    _MaterialContent content, {
    required bool tagged,
  }) {
    // Layout: A4, Helvetica. Title as H1, then wrapped paragraphs.
    final blocks = <({bool heading, String text})>[
      (heading: true, text: material.title),
      for (final block in content.text.split(RegExp(r'\n\s*\n')))
        if (block.trim().isNotEmpty)
          (heading: false, text: block.trim().replaceAll('\n', ' ')),
    ];
    const linesPerPage = 44;
    final pages = <List<({bool heading, String line})>>[[]];
    for (final block in blocks) {
      final width = block.heading ? 52 : 92;
      for (final line in _wrapText(block.text, width)) {
        if (pages.last.length >= linesPerPage) pages.add([]);
        pages.last.add((heading: block.heading, line: line));
      }
      if (pages.last.length < linesPerPage) {
        pages.last.add((heading: false, line: ''));
      }
    }

    // Object plan (1-based):
    // 1 Catalog, 2 Pages, 3 Font, 4 FontBold, 5 StructTreeRoot,
    // 6 XMP metadata, 7 Info is in trailer (not an object here),
    // then per page: Page, Contents; then struct elements.
    // Simpler: assign ids sequentially while building.
    final objects = <int, List<int>>{};
    var nextId = 1;
    int reserve() => nextId++;

    final catalogId = reserve();
    final pagesId = reserve();
    final fontId = reserve();
    final fontBoldId = reserve();
    final structRootId = tagged ? reserve() : 0;
    final metadataId = tagged ? reserve() : 0;
    final pageIds = <int>[];
    final contentIds = <int>[];
    for (var i = 0; i < pages.length; i++) {
      pageIds.add(reserve());
      contentIds.add(reserve());
    }
    // Structure elements: Document + one per block line group.
    // Each rendered line is its own marked-content sequence (MCID),
    // grouped under an H1/P element per block line for simplicity
    // and a correct ParentTree.
    final documentStructId = tagged ? reserve() : 0;
    final lineStructIds = <List<int>>[];
    if (tagged) {
      for (final page in pages) {
        lineStructIds.add([
          for (final line in page) line.line.isEmpty ? 0 : reserve(),
        ]);
      }
    }

    objects[fontId] = _pdfObject(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
      '/Encoding /WinAnsiEncoding >>',
    );
    objects[fontBoldId] = _pdfObject(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold '
      '/Encoding /WinAnsiEncoding >>',
    );
    objects[pagesId] = _pdfObject(
      '<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] '
      '/Count ${pageIds.length} >>',
    );

    for (var p = 0; p < pages.length; p++) {
      final stream = StringBuffer();
      var y = 800.0;
      var mcid = 0;
      for (var i = 0; i < pages[p].length; i++) {
        final line = pages[p][i];
        if (line.line.isEmpty) {
          y -= 8;
          continue;
        }
        final size = line.heading ? 18 : 11;
        final font = line.heading ? 'F2' : 'F1';
        final tag = line.heading ? 'H1' : 'P';
        if (tagged) stream.writeln('/$tag << /MCID $mcid >> BDC');
        stream.writeln(
          'BT /$font $size Tf 56 ${y.toStringAsFixed(1)} Td '
          '(${_pdfEscape(line.line)}) Tj ET',
        );
        if (tagged) stream.writeln('EMC');
        mcid++;
        y -= line.heading ? 26 : 15;
      }
      final streamBytes = latin1.encode(stream.toString());
      objects[contentIds[p]] = _pdfStreamObject(streamBytes);
      objects[pageIds[p]] = _pdfObject(
        '<< /Type /Page /Parent $pagesId 0 R '
        '/MediaBox [0 0 595 842] '
        '/Resources << /Font << /F1 $fontId 0 R /F2 $fontBoldId 0 R >> >> '
        '/Contents ${contentIds[p]} 0 R'
        '${tagged ? ' /StructParents $p' : ''} >>',
      );
    }

    if (tagged) {
      final allLineStructs = <int>[];
      final parentTreeEntries = <String>[];
      for (var p = 0; p < pages.length; p++) {
        final pageStructs = <int>[];
        var mcid = 0;
        for (var i = 0; i < pages[p].length; i++) {
          final line = pages[p][i];
          if (line.line.isEmpty) continue;
          final structId = lineStructIds[p][i];
          pageStructs.add(structId);
          allLineStructs.add(structId);
          objects[structId] = _pdfObject(
            '<< /Type /StructElem /S /${line.heading ? 'H1' : 'P'} '
            '/P $documentStructId 0 R /Pg ${pageIds[p]} 0 R /K $mcid >>',
          );
          mcid++;
        }
        parentTreeEntries.add(
          '$p [${pageStructs.map((id) => '$id 0 R').join(' ')}]',
        );
      }
      objects[documentStructId] = _pdfObject(
        '<< /Type /StructElem /S /Document /P $structRootId 0 R '
        '/K [${allLineStructs.map((id) => '$id 0 R').join(' ')}] >>',
      );
      objects[structRootId] = _pdfObject(
        '<< /Type /StructTreeRoot /K $documentStructId 0 R '
        '/ParentTree << /Nums [${parentTreeEntries.join(' ')}] >> '
        '/ParentTreeNextKey ${pages.length} >>',
      );
      final xmp =
          '''<?xpacket begin="\uFEFF" id="W5M0MpCehiHzreSzNTczkc9d"?>
<x:xmpmeta xmlns:x="adobe:ns:meta/">
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
<rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:title><rdf:Alt><rdf:li xml:lang="pt-BR">${_escapeXml(material.title)}</rdf:li></rdf:Alt></dc:title>
<dc:language><rdf:Bag><rdf:li>pt-BR</rdf:li></rdf:Bag></dc:language>
</rdf:Description>
<rdf:Description rdf:about="" xmlns:pdfuaid="http://www.aiim.org/pdfua/ns/id/">
<pdfuaid:part>1</pdfuaid:part>
</rdf:Description>
</rdf:RDF>
</x:xmpmeta>
<?xpacket end="w"?>''';
      objects[metadataId] = _pdfStreamObject(
        utf8.encode(xmp),
        dict: '/Type /Metadata /Subtype /XML',
      );
    }

    objects[catalogId] = _pdfObject(
      '<< /Type /Catalog /Pages $pagesId 0 R /Lang (pt-BR) '
      '/ViewerPreferences << /DisplayDocTitle true >>'
      '${tagged ? ' /MarkInfo << /Marked true >> '
                '/StructTreeRoot $structRootId 0 R '
                '/Metadata $metadataId 0 R' : ''} >>',
    );

    // Serialize with a correct xref table.
    final out = BytesBuilder();
    void write(String text) => out.add(latin1.encode(text));
    write('%PDF-1.7\n%\xE2\xE3\xCF\xD3\n');
    final offsets = <int, int>{};
    final maxId = nextId - 1;
    for (var id = 1; id <= maxId; id++) {
      final body = objects[id];
      if (body == null) continue;
      offsets[id] = out.length;
      write('$id 0 obj\n');
      out.add(body);
      write('\nendobj\n');
    }
    final xrefOffset = out.length;
    write('xref\n0 ${maxId + 1}\n');
    write('0000000000 65535 f \n');
    for (var id = 1; id <= maxId; id++) {
      final offset = offsets[id] ?? 0;
      write('${offset.toString().padLeft(10, '0')} 00000 n \n');
    }
    write(
      'trailer\n<< /Size ${maxId + 1} /Root $catalogId 0 R '
      '/Info << /Title (${_pdfEscape(material.title)}) '
      '/Author (Acessília) /Creator (Acessília) >> >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    );
    return out.takeBytes();
  }

  List<int> _pdfObject(String body) => latin1.encode(_toWinAnsi(body));

  List<int> _pdfStreamObject(List<int> stream, {String dict = ''}) {
    final header = latin1.encode(
      '<< $dict /Length ${stream.length} >>\nstream\n',
    );
    final footer = latin1.encode('\nendstream');
    return [...header, ...stream, ...footer];
  }

  /// Helvetica/WinAnsi can carry Latin-1; anything outside becomes
  /// a plain hyphen/space instead of corrupting offsets.
  String _toWinAnsi(String text) => String.fromCharCodes(
    text.codeUnits.map((unit) => unit <= 0xFF ? unit : 0x2D),
  );

  String _pdfEscape(String text) => _toWinAnsi(
    text,
  ).replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');

  List<String> _wrapText(String text, int width) {
    final lines = <String>[];
    var current = '';
    for (final word in text.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      if (current.isEmpty) {
        current = word;
      } else if (current.length + 1 + word.length <= width) {
        current = '$current $word';
      } else {
        lines.add(current);
        current = word;
      }
      while (current.length > width) {
        lines.add(current.substring(0, width));
        current = current.substring(width);
      }
    }
    if (current.isNotEmpty) lines.add(current);
    return lines.isEmpty ? [''] : lines;
  }

  // ──────────────────────────────────────────────────────────────
  // MP3 (Piper when installed, espeak-ng otherwise; ffmpeg encode)
  // ──────────────────────────────────────────────────────────────

  Future<List<int>> _generateMp3(
    Material material,
    _MaterialContent content,
  ) async {
    if (!content.hasExtractableText) {
      throw const DownloadUnavailableException(
        'Este material ainda não tem texto para gerar o áudio. '
        'Solicite a acessibilidade do material primeiro.',
      );
    }
    var text = '${material.title}. ${content.text}';
    const maxChars = 12000;
    if (text.length > maxChars) {
      text =
          '${text.substring(0, maxChars)} '
          'Áudio interrompido aqui por ser um material muito longo. '
          'Baixe o texto completo em HTML ou TXT.';
    }
    final wav = await _synthesizeWav(text);
    return _encodeMp3(wav, title: material.title);
  }

  Future<Uint8List> _synthesizeWav(String text) async {
    // Piper first, but only when the binary and voice model are
    // really installed — synthesizeChunk otherwise falls back to a
    // synthetic tone in test environments, which must never be
    // shipped as if it were speech.
    final piperReady =
        _tts.piperBin.existsSync() &&
        File('${_tts.voicesDir.path}/pt_BR-cadu-medium.onnx').existsSync();
    if (piperReady) {
      final chunks = _speechChunks(text);
      final wavs = <Uint8List>[];
      for (final chunk in chunks) {
        wavs.add(await _tts.synthesizeChunk(chunk));
      }
      return _concatWavs(wavs);
    }
    // espeak-ng (installed in the production image) speaks pt-BR.
    try {
      final process = await Process.start('espeak-ng', [
        '-v',
        'pt-br',
        '-s',
        '150',
        '--stdout',
      ]);
      final stdoutFuture = process.stdout.fold<BytesBuilder>(
        BytesBuilder(),
        (builder, data) => builder..add(data),
      );
      final stderrFuture = process.stderr.drain<void>();
      process.stdin.add(utf8.encode(text));
      await process.stdin.close();
      final exitCode = await process.exitCode.timeout(
        const Duration(minutes: 5),
      );
      final wav = (await stdoutFuture).takeBytes();
      await stderrFuture;
      if (exitCode != 0 || wav.length <= 44) {
        throw const DownloadUnavailableException(
          'Não foi possível gerar o áudio deste material agora. '
          'Tente novamente em instantes ou baixe em HTML ou TXT.',
        );
      }
      return wav;
    } on ProcessException {
      throw const DownloadUnavailableException(
        'A geração de áudio não está disponível neste servidor. '
        'Baixe o material em HTML, TXT, DOCX ou PDF acessível.',
      );
    }
  }

  List<String> _speechChunks(String text) {
    final chunks = <String>[];
    var current = '';
    for (final sentence in text.split(RegExp(r'(?<=[.!?])\s+'))) {
      if (current.isNotEmpty && current.length + sentence.length > 600) {
        chunks.add(current.trim());
        current = sentence;
      } else {
        current = current.isEmpty ? sentence : '$current $sentence';
      }
    }
    if (current.trim().isNotEmpty) chunks.add(current.trim());
    return chunks.isEmpty ? [text] : chunks;
  }

  /// Concatenates PCM WAV buffers with identical format (Piper
  /// chunks): keep the first header, append the other data chunks,
  /// fix the RIFF/data sizes.
  Uint8List _concatWavs(List<Uint8List> wavs) {
    if (wavs.length == 1) return wavs.first;
    final builder = BytesBuilder()..add(wavs.first);
    var dataSize = wavs.first.length - 44;
    for (final wav in wavs.skip(1)) {
      if (wav.length <= 44) continue;
      builder.add(Uint8List.sublistView(wav, 44));
      dataSize += wav.length - 44;
    }
    final out = builder.takeBytes();
    final view = ByteData.view(out.buffer);
    view.setUint32(4, 36 + dataSize, Endian.little);
    view.setUint32(40, dataSize, Endian.little);
    return out;
  }

  Future<List<int>> _encodeMp3(Uint8List wav, {required String title}) async {
    try {
      final process = await Process.start('ffmpeg', [
        '-hide_banner',
        '-loglevel',
        'error',
        '-f',
        'wav',
        '-i',
        'pipe:0',
        '-codec:a',
        'libmp3lame',
        '-q:a',
        '4',
        '-metadata',
        'title=$title',
        '-metadata',
        'artist=Acessília',
        '-f',
        'mp3',
        'pipe:1',
      ]);
      final stdoutFuture = process.stdout.fold<BytesBuilder>(
        BytesBuilder(),
        (builder, data) => builder..add(data),
      );
      final stderrFuture = process.stderr.drain<void>();
      process.stdin.add(wav);
      await process.stdin.close();
      final exitCode = await process.exitCode.timeout(
        const Duration(minutes: 5),
      );
      final mp3 = (await stdoutFuture).takeBytes();
      await stderrFuture;
      if (exitCode != 0 || mp3.length < 100) {
        throw const DownloadUnavailableException(
          'Não foi possível gerar o áudio deste material agora. '
          'Tente novamente em instantes ou baixe em HTML ou TXT.',
        );
      }
      return mp3;
    } on ProcessException {
      throw const DownloadUnavailableException(
        'A geração de áudio não está disponível neste servidor. '
        'Baixe o material em HTML, TXT, DOCX ou PDF acessível.',
      );
    }
  }

  // ──────────────────────────────────────────────────────────────
  // ZIP (every format that can be produced here)
  // ──────────────────────────────────────────────────────────────

  Future<List<int>> _generateZip(
    Material material,
    _MaterialContent content,
  ) async {
    final base = _sanitizeFilename(material.title);
    final included = <String>[];
    final archive = Archive();
    void add(String name, List<int> bytes, String label) {
      archive.addFile(ArchiveFile.bytes(name, bytes));
      included.add(label);
    }

    add(
      '$base.html',
      utf8.encode(_generateHtml(material, content)),
      'HTML acessível',
    );
    add('$base.txt', utf8.encode(_generateTxt(material, content)), 'TXT');
    add('$base.docx', _generateDocx(material, content), 'DOCX');
    add(
      '$base.pdf',
      _generatePdf(material, content, tagged: true),
      'PDF acessível (PDF/UA)',
    );
    var audioNote = '';
    try {
      add('$base.mp3', await _generateMp3(material, content), 'MP3 (áudio)');
    } on DownloadUnavailableException catch (e) {
      audioNote = '\nÁudio MP3 não incluído: ${e.message}\n';
    }
    final readme =
        'Material: ${material.title}\n'
        'Formatos incluídos neste pacote: ${included.join(', ')}.\n'
        '$audioNote'
        '\nGerado pela Acessília.\n';
    archive.addFile(ArchiveFile.string('LEIA-ME.txt', readme));
    return ZipEncoder().encode(archive);
  }

  // ──────────────────────────────────────────────────────────────

  String _sanitizeFilename(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .trim();
    final truncated = cleaned.length > 100
        ? cleaned.substring(0, 100)
        : cleaned;
    return truncated.isEmpty ? 'material' : truncated;
  }

  String _escapeHtml(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  String _escapeXml(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

class _MaterialContent {
  const _MaterialContent({
    required this.text,
    this.html,
    this.hasExtractableText = true,
  });

  /// Plain text of the material (never contains storage paths).
  final String text;

  /// Processed/source HTML when available.
  final String? html;

  /// False for visual sources without a text layer: [text] is then
  /// an honest explanation, and audio is refused.
  final bool hasExtractableText;
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
