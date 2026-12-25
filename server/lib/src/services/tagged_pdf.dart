import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'structured_content.dart';

/// Hand-built tagged PDF with a really embedded font.
///
/// The previous generator declared `pdfuaid:part 1` while using
/// non-embedded Type1 Helvetica with no ToUnicode map and one `/P`
/// structure element per rendered line — a false PDF/UA claim.
/// This generator instead:
///
/// * embeds a full TrueType font found on the system (Liberation
///   Sans / DejaVu Sans / Noto Sans; the production image installs
///   `fonts-liberation`) as CIDFontType2 with Identity-H encoding,
///   real glyph widths and a ToUnicode CMap, so text extraction
///   and screen readers get the actual characters;
/// * builds a real structure tree from the structured blocks:
///   `Document > H1..H6 / P / L > LI > (Lbl, LBody) / BlockQuote`,
///   with `Link` elements + annotations for hyperlinks, a correct
///   ParentTree, `/Tabs /S`, document language and title;
/// * only declares PDF/UA in the XMP metadata when the font was
///   actually embedded. Without a system font it falls back to
///   tagged Helvetica/WinAnsi and does **not** claim PDF/UA —
///   [TaggedPdfResult.declaredPdfUa] says which happened.
class TaggedPdfResult {
  const TaggedPdfResult(
    this.bytes, {
    required this.embeddedFont,
    required this.declaredPdfUa,
  });

  final List<int> bytes;
  final bool embeddedFont;
  final bool declaredPdfUa;
}

class TaggedPdfBuilder {
  TaggedPdfBuilder({String? regularFontPath, String? boldFontPath})
    : _regularFontPath = regularFontPath,
      _boldFontPath = boldFontPath;

  final String? _regularFontPath;
  final String? _boldFontPath;

  static const _regularCandidates = <String>[
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
    '/usr/share/fonts/truetype/liberation2/LiberationSans-Regular.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
    '/usr/share/fonts/truetype/freefont/FreeSans.ttf',
  ];
  static const _boldCandidates = <String>[
    '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
    '/usr/share/fonts/truetype/liberation2/LiberationSans-Bold.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
    '/usr/share/fonts/truetype/freefont/FreeSansBold.ttf',
  ];

  static final Map<String, _TtfFont?> _fontCache = {};

  _TtfFont? _loadFont(String? override, String envName, List<String> paths) {
    final candidates = <String>[
      if (override != null) override,
      if (override == null && Platform.environment[envName] != null)
        Platform.environment[envName]!,
      if (override == null) ...paths,
    ];
    for (final path in candidates) {
      if (_fontCache.containsKey(path)) {
        final cached = _fontCache[path];
        if (cached != null) return cached;
        continue;
      }
      _TtfFont? font;
      try {
        final file = File(path);
        if (file.existsSync()) {
          font = _TtfFont.parse(file.readAsBytesSync(), path);
        }
      } catch (_) {
        font = null;
      }
      _fontCache[path] = font;
      if (font != null) return font;
    }
    return null;
  }

  /// Builds the PDF. [blocks] must start with the document title as
  /// an H1 heading (see `normalizeHeadingLevels` for the rest).
  /// With [tagged] false the font is still embedded with ToUnicode
  /// (extractable text) but no structure tree/metadata is emitted.
  TaggedPdfResult build({
    required String title,
    required List<ContentBlock> blocks,
    required bool tagged,
  }) {
    final regular = _loadFont(
      _regularFontPath,
      'ACESSILIA_PDF_FONT',
      _regularCandidates,
    );
    final bold = regular == null
        ? null
        : _loadFont(
                _boldFontPath,
                'ACESSILIA_PDF_FONT_BOLD',
                _boldCandidates,
              ) ??
              regular;
    final embedded = regular != null;
    final declareUa = tagged && embedded;

    final layout = _Layout(regular: regular, bold: bold).layout(blocks);

    final writer = _PdfWriter(
      title: title,
      tagged: tagged,
      declareUa: declareUa,
      regular: regular,
      bold: bold,
      blocks: blocks,
      layout: layout,
    );
    return TaggedPdfResult(
      writer.write(),
      embeddedFont: embedded,
      declaredPdfUa: declareUa,
    );
  }
}

// ────────────────────────────────────────────────────────────────
// TrueType parsing (cmap, hmtx, head, hhea, maxp)
// ────────────────────────────────────────────────────────────────

class _TtfFont {
  _TtfFont._(
    this.bytes,
    this.familyName,
    this.unitsPerEm,
    this.bbox,
    this.ascent,
    this.descent,
    this.capHeight,
    this._cmap,
    this._advances,
  );

  final Uint8List bytes;
  final String familyName;
  final int unitsPerEm;
  final List<int> bbox;
  final int ascent;
  final int descent;
  final int capHeight;
  final Map<int, int> _cmap; // unicode code point -> glyph id
  final List<int> _advances; // glyph id -> advance in font units

  int glyphFor(int codePoint) => _cmap[codePoint] ?? 0;

  /// Advance width in thousandths of an em (PDF glyph space).
  int width1000(int glyphId) {
    final advance = glyphId < _advances.length
        ? _advances[glyphId]
        : _advances.last;
    return (advance * 1000 / unitsPerEm).round();
  }

  double textWidth(String text, double fontSize, {bool bold = false}) {
    var units = 0;
    for (final rune in text.runes) {
      units += width1000(glyphFor(rune));
    }
    return units * fontSize / 1000;
  }

  /// Reverse map for ToUnicode: glyph id -> unicode code point,
  /// preferring printable BMP characters.
  Map<int, int> get unicodeForGlyph {
    final reverse = <int, int>{};
    final entries = _cmap.entries.toList()
      ..sort((a, b) {
        int rank(int cp) => cp < 0x20 ? 2 : (cp > 0xFFFF ? 1 : 0);
        final byRank = rank(a.key).compareTo(rank(b.key));
        return byRank != 0 ? byRank : a.key.compareTo(b.key);
      });
    for (final entry in entries) {
      if (entry.value != 0) reverse.putIfAbsent(entry.value, () => entry.key);
    }
    return reverse;
  }

  static _TtfFont? parse(Uint8List bytes, String path) {
    if (bytes.length < 12) return null;
    final data = ByteData.sublistView(bytes);
    final sfnt = data.getUint32(0);
    if (sfnt != 0x00010000 && sfnt != 0x74727565) return null; // TTF/'true'
    final numTables = data.getUint16(4);
    final tables = <String, (int, int)>{};
    for (var i = 0; i < numTables; i++) {
      final offset = 12 + i * 16;
      final tag = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      tables[tag] = (data.getUint32(offset + 8), data.getUint32(offset + 12));
    }
    final head = tables['head'];
    final hhea = tables['hhea'];
    final maxp = tables['maxp'];
    final hmtx = tables['hmtx'];
    final cmapTable = tables['cmap'];
    if (head == null ||
        hhea == null ||
        maxp == null ||
        hmtx == null ||
        cmapTable == null) {
      return null;
    }
    final unitsPerEm = data.getUint16(head.$1 + 18);
    final bbox = [
      for (var i = 0; i < 4; i++)
        (data.getInt16(head.$1 + 36 + i * 2) * 1000 / unitsPerEm).round(),
    ];
    final ascent = (data.getInt16(hhea.$1 + 4) * 1000 / unitsPerEm).round();
    final descent = (data.getInt16(hhea.$1 + 6) * 1000 / unitsPerEm).round();
    final numHMetrics = data.getUint16(hhea.$1 + 34);
    final numGlyphs = data.getUint16(maxp.$1 + 4);
    final advances = <int>[];
    for (var glyph = 0; glyph < numGlyphs; glyph++) {
      final index = glyph < numHMetrics ? glyph : numHMetrics - 1;
      advances.add(data.getUint16(hmtx.$1 + index * 4));
    }
    var capHeight = (ascent * 0.7).round();
    final os2 = tables['OS/2'];
    if (os2 != null && os2.$2 >= 90) {
      final value = data.getInt16(os2.$1 + 88);
      if (value > 0) capHeight = (value * 1000 / unitsPerEm).round();
    }
    final cmap = _parseCmap(data, cmapTable.$1);
    if (cmap.isEmpty) return null;
    final family = path.contains('Liberation')
        ? 'LiberationSans'
        : path.contains('DejaVu')
        ? 'DejaVuSans'
        : path.contains('Noto')
        ? 'NotoSans'
        : 'EmbeddedSans';
    return _TtfFont._(
      bytes,
      family,
      unitsPerEm,
      bbox,
      ascent,
      descent,
      capHeight,
      cmap,
      advances,
    );
  }

  static Map<int, int> _parseCmap(ByteData data, int cmapOffset) {
    final numSubtables = data.getUint16(cmapOffset + 2);
    int? bestOffset;
    var bestScore = -1;
    for (var i = 0; i < numSubtables; i++) {
      final record = cmapOffset + 4 + i * 8;
      final platform = data.getUint16(record);
      final encoding = data.getUint16(record + 2);
      final offset = cmapOffset + data.getUint32(record + 4);
      final format = data.getUint16(offset);
      if (format != 4 && format != 12) continue;
      var score = format == 12 ? 10 : 0;
      if (platform == 3 && encoding == 10) score += 5;
      if (platform == 3 && encoding == 1) score += 4;
      if (platform == 0) score += 3;
      if (score > bestScore) {
        bestScore = score;
        bestOffset = offset;
      }
    }
    if (bestOffset == null) return const {};
    final offset = bestOffset;
    final format = data.getUint16(offset);
    final cmap = <int, int>{};
    if (format == 12) {
      final groups = data.getUint32(offset + 12);
      for (var i = 0; i < groups; i++) {
        final group = offset + 16 + i * 12;
        final start = data.getUint32(group);
        final end = data.getUint32(group + 4);
        final startGlyph = data.getUint32(group + 8);
        for (var cp = start; cp <= end && cp - start < 0x110000; cp++) {
          cmap[cp] = startGlyph + (cp - start);
        }
      }
    } else {
      final segCount = data.getUint16(offset + 6) ~/ 2;
      final endCodes = offset + 14;
      final startCodes = endCodes + segCount * 2 + 2;
      final idDeltas = startCodes + segCount * 2;
      final idRangeOffsets = idDeltas + segCount * 2;
      for (var segment = 0; segment < segCount; segment++) {
        final end = data.getUint16(endCodes + segment * 2);
        final start = data.getUint16(startCodes + segment * 2);
        final delta = data.getInt16(idDeltas + segment * 2);
        final rangeOffsetPos = idRangeOffsets + segment * 2;
        final rangeOffset = data.getUint16(rangeOffsetPos);
        for (var cp = start; cp <= end && cp != 0xFFFF; cp++) {
          int glyph;
          if (rangeOffset == 0) {
            glyph = (cp + delta) & 0xFFFF;
          } else {
            final glyphPos = rangeOffsetPos + rangeOffset + (cp - start) * 2;
            glyph = data.getUint16(glyphPos);
            if (glyph != 0) glyph = (glyph + delta) & 0xFFFF;
          }
          if (glyph != 0) cmap[cp] = glyph;
        }
      }
    }
    return cmap;
  }
}

// ────────────────────────────────────────────────────────────────
// Layout: blocks -> positioned line segments per page
// ────────────────────────────────────────────────────────────────

class _Segment {
  _Segment({
    required this.text,
    required this.x,
    required this.y,
    required this.fontSize,
    required this.bold,
    required this.blockIndex,
    this.href,
    this.isLabel = false,
  });

  final String text;
  final double x;
  final double y; // baseline
  final double fontSize;
  final bool bold;
  final int blockIndex;
  final String? href;
  final bool isLabel;
  int page = 0;
  int mcid = -1;
  double width = 0;
}

class _Layout {
  _Layout({required this.regular, required this.bold});

  final _TtfFont? regular;
  final _TtfFont? bold;

  static const pageWidth = 595.0;
  static const pageHeight = 842.0;
  static const margin = 56.0;
  static const topY = 786.0;
  static const bottomY = 64.0;
  static const contentWidth = pageWidth - margin * 2;

  double measure(String text, double size, bool bold) {
    final font = bold ? this.bold : regular;
    if (font != null) return font.textWidth(text, size);
    // Helvetica/WinAnsi fallback approximation.
    return text.length * size * (bold ? 0.56 : 0.5);
  }

  ({double size, double leading, double before, double after, bool bold})
  _styleFor(ContentBlock block) => switch (block.kind) {
    BlockKind.heading => switch (block.headingLevel) {
      1 => (size: 20.0, leading: 26.0, before: 0.0, after: 14.0, bold: true),
      2 => (size: 16.0, leading: 21.0, before: 16.0, after: 7.0, bold: true),
      3 => (size: 14.0, leading: 18.0, before: 14.0, after: 6.0, bold: true),
      4 => (size: 12.5, leading: 16.0, before: 12.0, after: 5.0, bold: true),
      _ => (size: 11.5, leading: 15.0, before: 10.0, after: 4.0, bold: true),
    },
    BlockKind.listItem => (
      size: 11.0,
      leading: 15.5,
      before: 0.0,
      after: 3.0,
      bold: false,
    ),
    BlockKind.preformatted => (
      size: 9.5,
      leading: 13.0,
      before: 6.0,
      after: 8.0,
      bold: false,
    ),
    _ => (size: 11.0, leading: 15.5, before: 0.0, after: 8.0, bold: false),
  };

  List<List<_Segment>> layout(List<ContentBlock> blocks) {
    final pages = <List<_Segment>>[[]];
    var y = topY;

    void newPage() {
      pages.add([]);
      y = topY;
    }

    for (var blockIndex = 0; blockIndex < blocks.length; blockIndex++) {
      final block = blocks[blockIndex];
      final style = _styleFor(block);
      final indent = switch (block.kind) {
        BlockKind.listItem => 18.0 + block.listDepth * 18.0,
        BlockKind.blockquote => 24.0,
        _ => 0.0,
      };
      final label = block.kind == BlockKind.listItem
          ? (block.ordered ? '${block.listIndex}.' : '•')
          : null;
      final textX = margin + indent;
      final available = contentWidth - indent;

      // Words with their link target, wrapped to the line width.
      final words = <({String text, String? href})>[];
      for (final run in block.runs) {
        for (final word in run.text.split(RegExp(r'\s+'))) {
          if (word.isNotEmpty) words.add((text: word, href: run.href));
        }
      }
      if (words.isEmpty) continue;
      final spaceWidth = measure(' ', style.size, style.bold);
      final lines = <List<({String text, String? href, double width})>>[];
      var line = <({String text, String? href, double width})>[];
      var lineWidth = 0.0;
      void pushLine() {
        if (line.isNotEmpty) lines.add(line);
        line = [];
        lineWidth = 0;
      }

      for (final word in words) {
        var remaining = word.text;
        while (true) {
          final width = measure(remaining, style.size, style.bold);
          final needed = line.isEmpty ? width : lineWidth + spaceWidth + width;
          if (needed <= available) {
            line.add((text: remaining, href: word.href, width: width));
            lineWidth = needed;
            break;
          }
          if (line.isNotEmpty) {
            pushLine();
            continue;
          }
          // Single word wider than the line: split by characters.
          var cut = remaining.length - 1;
          while (cut > 1 &&
              measure(remaining.substring(0, cut), style.size, style.bold) >
                  available) {
            cut--;
          }
          final piece = remaining.substring(0, cut);
          line.add((
            text: piece,
            href: word.href,
            width: measure(piece, style.size, style.bold),
          ));
          pushLine();
          remaining = remaining.substring(cut);
        }
      }
      pushLine();

      // Keep a heading with at least the first line after it.
      var neededHeight = style.before + lines.length * style.leading;
      if (block.kind == BlockKind.heading && blockIndex + 1 < blocks.length) {
        neededHeight += _styleFor(blocks[blockIndex + 1]).leading;
      }
      if (y < topY && y - neededHeight < bottomY && lines.length <= 3) {
        newPage();
      } else if (y < topY) {
        y -= style.before;
      }

      for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
        if (y - style.leading < bottomY && pages.last.isNotEmpty) newPage();
        y -= style.leading;
        final baseline = y + (style.leading - style.size) * 0.35;
        if (label != null && lineIndex == 0) {
          final segment = _Segment(
            text: label,
            x: margin + block.listDepth * 18.0,
            y: baseline,
            fontSize: style.size,
            bold: false,
            blockIndex: blockIndex,
            isLabel: true,
          )..page = pages.length - 1;
          segment.width = measure(label, style.size, false);
          pages.last.add(segment);
        }
        // Merge consecutive words with the same target into one
        // segment (one marked-content sequence per run/line).
        var x = textX;
        String? segmentHref;
        var segmentText = StringBuffer();
        var segmentX = x;
        void flushSegment() {
          if (segmentText.isEmpty) return;
          final text = segmentText.toString();
          final segment = _Segment(
            text: text,
            x: segmentX,
            y: baseline,
            fontSize: style.size,
            bold: style.bold,
            blockIndex: blockIndex,
            href: segmentHref,
          )..page = pages.length - 1;
          segment.width = measure(text, style.size, style.bold);
          pages.last.add(segment);
          segmentText = StringBuffer();
        }

        for (final word in lines[lineIndex]) {
          if (segmentText.isNotEmpty && word.href != segmentHref) {
            flushSegment();
            segmentX = x;
          }
          if (segmentText.isEmpty) {
            segmentHref = word.href;
            segmentX = x;
          } else {
            segmentText.write(' ');
          }
          segmentText.write(word.text);
          x += word.width + spaceWidth;
        }
        flushSegment();
      }
      y -= style.after;
    }
    if (pages.length > 1 && pages.last.isEmpty) pages.removeLast();
    // MCIDs are sequential per page in reading order.
    for (final page in pages) {
      for (var i = 0; i < page.length; i++) {
        page[i].mcid = i;
      }
    }
    return pages;
  }
}

// ────────────────────────────────────────────────────────────────
// PDF serialization
// ────────────────────────────────────────────────────────────────

class _StructElem {
  _StructElem(this.type, {this.blockIndex});

  final String type;
  final int? blockIndex;
  int objectId = 0;
  _StructElem? parent;

  /// Ordered children: marked-content refs, child elements and
  /// annotation object refs, in reading order.
  final List<Object> kids = []; // _Segment | _StructElem | _AnnotRef
}

class _AnnotRef {
  _AnnotRef(this.segment);
  final _Segment segment;
  int objectId = 0;
  int structParentKey = 0;
}

class _PdfWriter {
  _PdfWriter({
    required this.title,
    required this.tagged,
    required this.declareUa,
    required this.regular,
    required this.bold,
    required this.blocks,
    required this.layout,
  });

  final String title;
  final bool tagged;
  final bool declareUa;
  final _TtfFont? regular;
  final _TtfFont? bold;
  final List<ContentBlock> blocks;
  final List<List<_Segment>> layout;

  final Map<int, List<int>> _objects = {};
  int _nextId = 1;
  int _reserve() => _nextId++;

  List<int> write() {
    final catalogId = _reserve();
    final pagesId = _reserve();
    // Fonts: Type0 + CIDFont + descriptor + font file + ToUnicode
    // per embedded font; a single object per Type1 fallback font.
    final regularFont = _FontObjects.reserve(this, regular, bold: false);
    final boldFont = identical(bold, regular) || bold == null
        ? regularFont
        : _FontObjects.reserve(this, bold, bold: true);
    final structRootId = tagged ? _reserve() : 0;
    final metadataId = tagged ? _reserve() : 0;
    final pageIds = <int>[];
    final contentIds = <int>[];
    for (var i = 0; i < layout.length; i++) {
      pageIds.add(_reserve());
      contentIds.add(_reserve());
    }

    // Structure tree (also allocates annotation objects).
    final annotsByPage = <int, List<_AnnotRef>>{};
    _StructElem? documentElem;
    final parentTree = <int, List<int>>{};
    if (tagged) {
      documentElem = _buildStructure(annotsByPage);
      // ParentTree: page key -> [struct elem per MCID]; annotation
      // StructParent keys continue after the page keys.
      final elemBySegment = <_Segment, _StructElem>{};
      void collect(_StructElem elem) {
        for (final kid in elem.kids) {
          if (kid is _Segment) elemBySegment[kid] = elem;
          if (kid is _StructElem) collect(kid);
        }
      }

      collect(documentElem);
      for (var page = 0; page < layout.length; page++) {
        parentTree[page] = [
          for (final segment in layout[page])
            elemBySegment[segment]?.objectId ?? documentElem.objectId,
        ];
      }
      var annotKey = layout.length;
      for (final annots in annotsByPage.values) {
        for (final annot in annots) {
          annot.structParentKey = annotKey++;
          // The Link element owning this annotation.
          final owner = _linkOwnerOf(documentElem, annot);
          parentTree[annot.structParentKey] = [owner.objectId];
        }
      }
      _writeStructElems(documentElem, structRootId, pageIds);
      final nums = parentTree.entries
          .map((e) => '${e.key} [${e.value.map((id) => '$id 0 R').join(' ')}]')
          .join(' ');
      _objects[structRootId] = _object(
        '<< /Type /StructTreeRoot /K ${documentElem.objectId} 0 R '
        '/ParentTree << /Nums [$nums] >> '
        '/ParentTreeNextKey ${layout.length + _annotCount(annotsByPage)} >>',
      );
      _objects[metadataId] = _streamObject(
        utf8.encode(_xmp()),
        dict: '/Type /Metadata /Subtype /XML',
      );
    } else {
      // Untagged: link annotations still work, without StructParent.
      for (final page in layout) {
        for (final segment in page) {
          if (segment.href != null) {
            final annot = _AnnotRef(segment)..objectId = _reserve();
            annotsByPage.putIfAbsent(segment.page, () => []).add(annot);
          }
        }
      }
    }
    for (final annots in annotsByPage.values) {
      for (final annot in annots) {
        _objects[annot.objectId] = _object(_annotationDict(annot, tagged));
      }
    }

    regularFont.write(
      this,
      bold: false,
      includeBoldSegments: identical(boldFont, regularFont),
    );
    if (!identical(boldFont, regularFont)) {
      boldFont.write(this, bold: true, includeBoldSegments: true);
    }

    _objects[pagesId] = _object(
      '<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] '
      '/Count ${pageIds.length} >>',
    );
    for (var page = 0; page < layout.length; page++) {
      final content = _contentStream(layout[page]);
      _objects[contentIds[page]] = _streamObject(
        zlib.encode(latin1.encode(content)),
        dict: '/Filter /FlateDecode',
      );
      final annots = annotsByPage[page] ?? const <_AnnotRef>[];
      _objects[pageIds[page]] = _object(
        '<< /Type /Page /Parent $pagesId 0 R '
        '/MediaBox [0 0 ${_Layout.pageWidth.toInt()} ${_Layout.pageHeight.toInt()}] '
        '/Resources << /Font << /F1 ${regularFont.type0Id} 0 R '
        '/F2 ${boldFont.type0Id} 0 R >> >> '
        '/Contents ${contentIds[page]} 0 R'
        '${tagged ? ' /StructParents $page /Tabs /S' : ''}'
        '${annots.isEmpty ? '' : ' /Annots [${annots.map((a) => '${a.objectId} 0 R').join(' ')}]'}'
        ' >>',
      );
    }

    _objects[catalogId] = _object(
      '<< /Type /Catalog /Pages $pagesId 0 R /Lang (pt-BR) '
      '/ViewerPreferences << /DisplayDocTitle true >>'
      '${tagged ? ' /MarkInfo << /Marked true >> '
                '/StructTreeRoot $structRootId 0 R '
                '/Metadata $metadataId 0 R' : ''} >>',
    );

    return _serialize(catalogId);
  }

  int _annotCount(Map<int, List<_AnnotRef>> annots) =>
      annots.values.fold(0, (sum, list) => sum + list.length);

  _StructElem _linkOwnerOf(_StructElem root, _AnnotRef annot) {
    _StructElem? found;
    void visit(_StructElem elem) {
      for (final kid in elem.kids) {
        if (identical(kid, annot)) found = elem;
        if (kid is _StructElem) visit(kid);
      }
    }

    visit(root);
    return found ?? root;
  }

  /// Builds Document > blocks, grouping consecutive list items of
  /// the same depth into L > LI > (Lbl, LBody), and wrapping link
  /// segments in Link elements with annotation refs.
  _StructElem _buildStructure(Map<int, List<_AnnotRef>> annotsByPage) {
    final document = _StructElem('Document');
    // Segments grouped by block, in reading order.
    final byBlock = <int, List<_Segment>>{};
    for (final page in layout) {
      for (final segment in page) {
        byBlock.putIfAbsent(segment.blockIndex, () => []).add(segment);
      }
    }
    final blockIndexes = byBlock.keys.toList()..sort();
    // Block metadata is recovered from the segments + a side table
    // the layout recorded through _blockTypes.
    _StructElem? currentList;
    var currentListDepth = -1;

    void addKids(_StructElem parent, List<_Segment> segments) {
      _StructElem? openLink;
      String? openHref;
      for (final segment in segments) {
        if (segment.href == null) {
          openLink = null;
          openHref = null;
          parent.kids.add(segment);
          continue;
        }
        if (openLink == null || openHref != segment.href) {
          openLink = _StructElem('Link')..parent = parent;
          openHref = segment.href;
          parent.kids.add(openLink);
        }
        openLink.kids.add(segment);
        final annot = _AnnotRef(segment);
        openLink.kids.add(annot);
        annotsByPage.putIfAbsent(segment.page, () => []).add(annot);
      }
    }

    for (final blockIndex in blockIndexes) {
      final segments = byBlock[blockIndex]!;
      final info = blocks[blockIndex];
      if (info.kind == BlockKind.listItem) {
        if (currentList == null || currentListDepth != info.listDepth) {
          currentList = _StructElem('L')..parent = document;
          currentListDepth = info.listDepth;
          document.kids.add(currentList);
        }
        final item = _StructElem('LI', blockIndex: blockIndex)
          ..parent = currentList;
        currentList.kids.add(item);
        final labels = segments.where((s) => s.isLabel).toList();
        final body = segments.where((s) => !s.isLabel).toList();
        if (labels.isNotEmpty) {
          final lbl = _StructElem('Lbl')..parent = item;
          lbl.kids.addAll(labels);
          item.kids.add(lbl);
        }
        final lbody = _StructElem('LBody')..parent = item;
        addKids(lbody, body);
        item.kids.add(lbody);
        continue;
      }
      currentList = null;
      currentListDepth = -1;
      final type = switch (info.kind) {
        BlockKind.heading => 'H${info.headingLevel}',
        BlockKind.blockquote => 'BlockQuote',
        _ => 'P',
      };
      final elem = _StructElem(type, blockIndex: blockIndex)..parent = document;
      addKids(elem, segments);
      document.kids.add(elem);
    }

    // Allocate object ids depth-first (document first).
    void allocate(_StructElem elem) {
      elem.objectId = _reserve();
      for (final kid in elem.kids) {
        if (kid is _StructElem) allocate(kid);
        if (kid is _AnnotRef) kid.objectId = _reserve();
      }
    }

    allocate(document);
    return document;
  }

  void _writeStructElems(
    _StructElem elem,
    int structRootId,
    List<int> pageIds,
  ) {
    final kids = <String>[];
    for (final kid in elem.kids) {
      switch (kid) {
        case _Segment segment:
          kids.add(
            '<< /Type /MCR /Pg ${pageIds[segment.page]} 0 R '
            '/MCID ${segment.mcid} >>',
          );
        case _StructElem child:
          kids.add('${child.objectId} 0 R');
          _writeStructElems(child, structRootId, pageIds);
        case _AnnotRef annot:
          kids.add(
            '<< /Type /OBJR /Pg ${pageIds[annot.segment.page]} 0 R '
            '/Obj ${annot.objectId} 0 R >>',
          );
      }
    }
    final parentId = elem.parent?.objectId ?? structRootId;
    final alt = elem.type == 'Link' ? ' /Alt (Link)' : '';
    _objects[elem.objectId] = _object(
      '<< /Type /StructElem /S /${elem.type} /P $parentId 0 R$alt '
      '/K [${kids.join(' ')}] >>',
    );
  }

  String _annotationDict(_AnnotRef annot, bool tagged) {
    final segment = annot.segment;
    final rect =
        '[${segment.x.toStringAsFixed(1)} '
        '${(segment.y - 3).toStringAsFixed(1)} '
        '${(segment.x + segment.width).toStringAsFixed(1)} '
        '${(segment.y + segment.fontSize).toStringAsFixed(1)}]';
    return '<< /Type /Annot /Subtype /Link /Rect $rect /Border [0 0 0] '
        '/F 4 /Contents (${_escapeLiteral(segment.text)}) '
        '${tagged ? '/StructParent ${annot.structParentKey} ' : ''}'
        '/A << /S /URI /URI (${_escapeLiteral(segment.href!)}) >> >>';
  }

  String _contentStream(List<_Segment> segments) {
    final buffer = StringBuffer();
    // Owner structure type per segment for the marked-content tag.
    for (final segment in segments) {
      final tag = _tagFor(segment);
      if (tagged) buffer.writeln('/$tag << /MCID ${segment.mcid} >> BDC');
      if (segment.href != null) {
        buffer.writeln('0.043 0.361 0.651 rg');
      }
      final fontName = segment.bold ? 'F2' : 'F1';
      final shown = _showText(segment);
      buffer.writeln(
        'BT /$fontName ${segment.fontSize} Tf '
        '1 0 0 1 ${segment.x.toStringAsFixed(1)} '
        '${segment.y.toStringAsFixed(1)} Tm $shown Tj ET',
      );
      if (segment.href != null) {
        buffer.writeln(
          'q 0.043 0.361 0.651 RG 0.7 w '
          '${segment.x.toStringAsFixed(1)} '
          '${(segment.y - 2).toStringAsFixed(1)} m '
          '${(segment.x + segment.width).toStringAsFixed(1)} '
          '${(segment.y - 2).toStringAsFixed(1)} l S Q',
        );
        buffer.writeln('0 g');
      }
      if (tagged) buffer.writeln('EMC');
    }
    return buffer.toString();
  }

  String _tagFor(_Segment segment) {
    if (segment.href != null) return 'Link';
    if (segment.isLabel) return 'Lbl';
    final info = segment.blockIndex < blocks.length
        ? blocks[segment.blockIndex]
        : null;
    return switch (info?.kind) {
      BlockKind.heading => 'H${info!.headingLevel}',
      BlockKind.listItem => 'LBody',
      BlockKind.blockquote => 'BlockQuote',
      _ => 'P',
    };
  }

  String _showText(_Segment segment) {
    final font = segment.bold ? bold : regular;
    if (font == null) return '(${_escapeLiteral(segment.text)})';
    final hex = StringBuffer('<');
    for (final rune in segment.text.runes) {
      hex.write(font.glyphFor(rune).toRadixString(16).padLeft(4, '0'));
    }
    hex.write('>');
    return hex.toString();
  }

  String _escapeLiteral(String text) {
    // WinAnsi/Latin-1 literal; anything outside becomes '-'.
    final winAnsi = String.fromCharCodes(
      text.codeUnits.map((unit) => unit <= 0xFF ? unit : 0x2D),
    );
    return winAnsi
        .replaceAll(r'\', r'\\')
        .replaceAll('(', r'\(')
        .replaceAll(')', r'\)');
  }

  String _xmp() {
    final now = DateTime.now().toUtc().toIso8601String();
    return '''<?xpacket begin="\uFEFF" id="W5M0MpCehiHzreSzNTczkc9d"?>
<x:xmpmeta xmlns:x="adobe:ns:meta/">
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
<rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:title><rdf:Alt><rdf:li xml:lang="pt-BR">${_escapeXml(title)}</rdf:li></rdf:Alt></dc:title>
<dc:language><rdf:Bag><rdf:li>pt-BR</rdf:li></rdf:Bag></dc:language>
</rdf:Description>
<rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/">
<xmp:CreateDate>$now</xmp:CreateDate>
<xmp:CreatorTool>Acessília</xmp:CreatorTool>
</rdf:Description>
${declareUa ? '''<rdf:Description rdf:about="" xmlns:pdfuaid="http://www.aiim.org/pdfua/ns/id/">
<pdfuaid:part>1</pdfuaid:part>
</rdf:Description>
''' : ''}</rdf:RDF>
</x:xmpmeta>
<?xpacket end="w"?>''';
  }

  String _escapeXml(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  List<int> _object(String body) => latin1.encode(
    String.fromCharCodes(
      body.codeUnits.map((unit) => unit <= 0xFF ? unit : 0x2D),
    ),
  );

  List<int> _streamObject(List<int> stream, {String dict = ''}) {
    final header = latin1.encode(
      '<< $dict /Length ${stream.length} >>\nstream\n',
    );
    final footer = latin1.encode('\nendstream');
    return [...header, ...stream, ...footer];
  }

  List<int> _serialize(int catalogId) {
    final out = BytesBuilder();
    void write(String text) => out.add(latin1.encode(text));
    write('%PDF-1.7\n%\xE2\xE3\xCF\xD3\n');
    final offsets = <int, int>{};
    final maxId = _nextId - 1;
    for (var id = 1; id <= maxId; id++) {
      final body = _objects[id];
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
      write('${(offsets[id] ?? 0).toString().padLeft(10, '0')} 00000 n \n');
    }
    final now = DateTime.now().toUtc();
    String two(int value) => value.toString().padLeft(2, '0');
    final date =
        'D:${now.year}${two(now.month)}${two(now.day)}'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}Z';
    write(
      'trailer\n<< /Size ${maxId + 1} /Root $catalogId 0 R '
      '/Info << /Title ${_utf16Hex(title)} /Author (Acess\\355lia) '
      '/Creator (Acess\\355lia) /Producer (Acess\\355lia) '
      '/CreationDate ($date) /ModDate ($date) >> >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    );
    return out.takeBytes();
  }

  String _utf16Hex(String text) {
    final bytes = <int>[0xFE, 0xFF];
    for (final unit in text.codeUnits) {
      bytes.add(unit >> 8);
      bytes.add(unit & 0xFF);
    }
    return '<${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}>';
  }
}

class _FontObjects {
  _FontObjects(
    this.font,
    this.type0Id,
    this.cidId,
    this.descriptorId,
    this.fileId,
    this.toUnicodeId,
  );

  final _TtfFont? font;
  final int type0Id;
  final int cidId;
  final int descriptorId;
  final int fileId;
  final int toUnicodeId;

  static _FontObjects reserve(
    _PdfWriter writer,
    _TtfFont? font, {
    required bool bold,
  }) {
    if (font == null) {
      return _FontObjects(null, writer._reserve(), 0, 0, 0, 0);
    }
    return _FontObjects(
      font,
      writer._reserve(),
      writer._reserve(),
      writer._reserve(),
      writer._reserve(),
      writer._reserve(),
    );
  }

  void write(
    _PdfWriter writer, {
    required bool bold,
    required bool includeBoldSegments,
  }) {
    final font = this.font;
    if (font == null) {
      writer._objects[type0Id] = writer._object(
        '<< /Type /Font /Subtype /Type1 '
        '/BaseFont /${bold ? 'Helvetica-Bold' : 'Helvetica'} '
        '/Encoding /WinAnsiEncoding >>',
      );
      return;
    }
    final name = bold ? '${font.familyName}-Bold' : font.familyName;
    // Glyphs actually used with this font, for /W and ToUnicode.
    final usedGlyphs = <int>{0};
    for (final page in writer.layout) {
      for (final segment in page) {
        if (segment.bold && !includeBoldSegments) continue;
        if (!segment.bold && bold) continue;
        for (final rune in segment.text.runes) {
          usedGlyphs.add(font.glyphFor(rune));
        }
      }
    }
    final sortedGlyphs = usedGlyphs.toList()..sort();
    final widths = sortedGlyphs
        .map((glyph) => '$glyph [${font.width1000(glyph)}]')
        .join(' ');
    writer._objects[type0Id] = writer._object(
      '<< /Type /Font /Subtype /Type0 /BaseFont /$name '
      '/Encoding /Identity-H /DescendantFonts [$cidId 0 R] '
      '/ToUnicode $toUnicodeId 0 R >>',
    );
    writer._objects[cidId] = writer._object(
      '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /$name '
      '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
      '/Supplement 0 >> '
      '/FontDescriptor $descriptorId 0 R '
      '/DW ${font.width1000(0)} /W [$widths] '
      '/CIDToGIDMap /Identity >>',
    );
    writer._objects[descriptorId] = writer._object(
      '<< /Type /FontDescriptor /FontName /$name /Flags 32 '
      '/FontBBox [${font.bbox.join(' ')}] /ItalicAngle 0 '
      '/Ascent ${font.ascent} /Descent ${font.descent} '
      '/CapHeight ${font.capHeight} /StemV 80 '
      '/FontFile2 $fileId 0 R >>',
    );
    writer._objects[fileId] = writer._streamObject(
      zlib.encode(font.bytes),
      dict: '/Filter /FlateDecode /Length1 ${font.bytes.length}',
    );
    writer._objects[toUnicodeId] = writer._streamObject(
      zlib.encode(latin1.encode(_toUnicodeCmap(font, sortedGlyphs))),
      dict: '/Filter /FlateDecode',
    );
  }

  String _toUnicodeCmap(_TtfFont font, List<int> glyphs) {
    final unicode = font.unicodeForGlyph;
    final entries = <String>[];
    for (final glyph in glyphs) {
      final codePoint = glyph == 0 ? 0xFFFD : unicode[glyph];
      if (codePoint == null) continue;
      final hex = codePoint > 0xFFFF
          ? () {
              final value = codePoint - 0x10000;
              final high = 0xD800 + (value >> 10);
              final low = 0xDC00 + (value & 0x3FF);
              return '${high.toRadixString(16).padLeft(4, '0')}'
                  '${low.toRadixString(16).padLeft(4, '0')}';
            }()
          : codePoint.toRadixString(16).padLeft(4, '0');
      entries.add(
        '<${glyph.toRadixString(16).padLeft(4, '0')}> <${hex.toUpperCase()}>',
      );
    }
    final buffer = StringBuffer()
      ..writeln('/CIDInit /ProcSet findresource begin')
      ..writeln('12 dict begin')
      ..writeln('begincmap')
      ..writeln(
        '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) '
        '/Supplement 0 >> def',
      )
      ..writeln('/CMapName /Adobe-Identity-UCS def')
      ..writeln('/CMapType 2 def')
      ..writeln('1 begincodespacerange')
      ..writeln('<0000> <FFFF>')
      ..writeln('endcodespacerange');
    for (var i = 0; i < entries.length; i += 100) {
      final chunk = entries.sublist(
        i,
        i + 100 > entries.length ? entries.length : i + 100,
      );
      buffer
        ..writeln('${chunk.length} beginbfchar')
        ..writeln(chunk.join('\n'))
        ..writeln('endbfchar');
    }
    buffer
      ..writeln('endcmap')
      ..writeln('CMapName currentdict /CMap defineresource pop')
      ..writeln('end')
      ..writeln('end');
    return buffer.toString();
  }
}
