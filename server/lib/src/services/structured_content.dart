/// Structured document blocks parsed from the processed accessible
/// HTML (or, when there is no HTML, from plain text).
///
/// Downloads used to flatten everything into paragraphs: headings,
/// lists and links from the processed HTML were lost in DOCX, TXT,
/// MP3 and PDF. Every exporter now consumes these blocks instead,
/// so a heading stays a heading (DOCX `Heading2`, PDF `/H2`, TXT
/// underlined title, MP3 announced as a title), a list stays a list
/// and a link keeps its target.
library;

/// One inline run of text, optionally a hyperlink.
class TextRun {
  const TextRun(this.text, {this.href});

  final String text;

  /// Absolute http(s)/mailto target, or `null` for plain text.
  /// Relative/fragment targets are dropped at parse time (they do
  /// not resolve outside the processed document).
  final String? href;

  bool get isLink => href != null && href!.isNotEmpty;
}

enum BlockKind { heading, paragraph, listItem, blockquote, preformatted }

/// One block of the document.
class ContentBlock {
  const ContentBlock({
    required this.kind,
    required this.runs,
    this.headingLevel = 0,
    this.ordered = false,
    this.listIndex = 0,
    this.listDepth = 0,
  });

  final BlockKind kind;
  final List<TextRun> runs;

  /// 1–6 for [BlockKind.heading], 0 otherwise.
  final int headingLevel;

  /// For [BlockKind.listItem]: numbered (`<ol>`) vs bulleted.
  final bool ordered;

  /// For ordered items: 1-based position inside its list.
  final int listIndex;

  /// Nesting depth of the list (0 = outermost).
  final int listDepth;

  String get text => runs.map((run) => run.text).join().trim();

  bool get isEmpty => text.isEmpty;

  ContentBlock withHeadingLevel(int level) => ContentBlock(
    kind: kind,
    runs: runs,
    headingLevel: level,
    ordered: ordered,
    listIndex: listIndex,
    listDepth: listDepth,
  );
}

String decodeHtmlEntities(String value) => value
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'")
    .replaceAllMapped(
      RegExp(r'&#x([0-9a-fA-F]+);'),
      (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
    )
    .replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (m) => String.fromCharCode(int.parse(m.group(1)!)),
    )
    .replaceAll('&amp;', '&');

String? _usableHref(String? raw) {
  if (raw == null) return null;
  final href = decodeHtmlEntities(raw.trim());
  if (href.isEmpty || href.startsWith('#')) return null;
  final uri = Uri.tryParse(href);
  if (uri == null) return null;
  if (uri.scheme == 'http' || uri.scheme == 'https' || uri.scheme == 'mailto') {
    return href;
  }
  return null;
}

/// Parses processed/source HTML into structured blocks.
///
/// Deliberately a small tolerant tokenizer, not a full HTML parser:
/// it understands headings, paragraphs, lists (nested, ordered or
/// not), blockquotes, preformatted text, table rows (kept as
/// `cell | cell` paragraphs), figure captions, images (alt text as
/// a paragraph) and links. Script/style/head and the technical
/// `<aside class="meta">` block are dropped.
List<ContentBlock> parseHtmlBlocks(String html) {
  var source = html
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
      .replaceAll(
        RegExp(
          r'<(script|style|head|noscript)\b[\s\S]*?</\1>',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(
        RegExp(
          r'<aside\s+class=["\x27]meta["\x27][\s\S]*?</aside>',
          caseSensitive: false,
        ),
        ' ',
      );

  final blocks = <ContentBlock>[];
  var runs = <TextRun>[];
  BlockKind? openKind;
  var openHeadingLevel = 0;
  var quoteDepth = 0;
  // Stack of open lists: (ordered, nextIndex).
  final listStack = <({bool ordered, int next})>[];
  String? currentHref;
  var inPre = false;
  var tableRowCells = <String>[];
  var inTableCell = false;
  var cellRuns = <TextRun>[];

  void addText(String raw) {
    var text = decodeHtmlEntities(raw);
    if (!inPre) text = text.replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) return;
    final target = inTableCell ? cellRuns : runs;
    if (target.isNotEmpty && target.last.href == currentHref && !inTableCell) {
      final last = target.removeLast();
      target.add(TextRun(last.text + text, href: last.href));
    } else if (target.isNotEmpty &&
        target.last.href == currentHref &&
        inTableCell) {
      final last = target.removeLast();
      target.add(TextRun(last.text + text, href: last.href));
    } else {
      target.add(TextRun(text, href: currentHref));
    }
  }

  List<TextRun> trimmedRuns(List<TextRun> input) {
    final out = <TextRun>[];
    for (final run in input) {
      var text = run.text;
      if (out.isEmpty) text = text.trimLeft();
      if (text.isEmpty) continue;
      out.add(TextRun(text, href: run.href));
    }
    while (out.isNotEmpty && out.last.text.trim().isEmpty) {
      out.removeLast();
    }
    if (out.isNotEmpty) {
      final last = out.removeLast();
      out.add(TextRun(last.text.trimRight(), href: last.href));
    }
    return out.where((run) => run.text.isNotEmpty).toList();
  }

  void flush({BlockKind? as}) {
    final clean = trimmedRuns(runs);
    runs = <TextRun>[];
    if (clean.isEmpty) {
      openKind = null;
      return;
    }
    final kind =
        as ??
        openKind ??
        (quoteDepth > 0 ? BlockKind.blockquote : BlockKind.paragraph);
    blocks.add(
      ContentBlock(
        kind: kind,
        runs: clean,
        headingLevel: kind == BlockKind.heading ? openHeadingLevel : 0,
        ordered: kind == BlockKind.listItem && listStack.isNotEmpty
            ? listStack.last.ordered
            : false,
        listIndex: kind == BlockKind.listItem && listStack.isNotEmpty
            ? listStack.last.next
            : 0,
        listDepth: kind == BlockKind.listItem && listStack.isNotEmpty
            ? listStack.length - 1
            : 0,
      ),
    );
    if (kind == BlockKind.listItem && listStack.isNotEmpty) {
      final top = listStack.removeLast();
      listStack.add((ordered: top.ordered, next: top.next + 1));
    }
    openKind = null;
    openHeadingLevel = 0;
  }

  final tokenPattern = RegExp(r'<(/?)([a-zA-Z][a-zA-Z0-9]*)\b([^>]*)>|([^<]+)');
  for (final match in tokenPattern.allMatches(source)) {
    final text = match.group(4);
    if (text != null) {
      addText(text);
      continue;
    }
    final closing = match.group(1) == '/';
    final tag = match.group(2)!.toLowerCase();
    final attrs = match.group(3) ?? '';
    String? attr(String name) {
      final m = RegExp(
        '$name\\s*=\\s*(?:"([^"]*)"|\x27([^\x27]*)\x27|([^\\s>]+))',
        caseSensitive: false,
      ).firstMatch(attrs);
      return m?.group(1) ?? m?.group(2) ?? m?.group(3);
    }

    switch (tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        if (closing) {
          flush(as: BlockKind.heading);
        } else {
          flush();
          openKind = BlockKind.heading;
          openHeadingLevel = int.parse(tag.substring(1));
        }
      case 'p' ||
          'div' ||
          'section' ||
          'article' ||
          'main' ||
          'header' ||
          'footer' ||
          'figure' ||
          'figcaption' ||
          'caption' ||
          'address':
        flush();
      case 'blockquote':
        flush();
        quoteDepth = closing
            ? (quoteDepth > 0 ? quoteDepth - 1 : 0)
            : quoteDepth + 1;
      case 'pre':
        flush();
        inPre = !closing;
        if (!closing) openKind = BlockKind.preformatted;
        if (closing) flush(as: BlockKind.preformatted);
      case 'ul' || 'ol':
        flush();
        if (closing) {
          if (listStack.isNotEmpty) listStack.removeLast();
        } else {
          final start = int.tryParse(attr('start') ?? '') ?? 1;
          listStack.add((ordered: tag == 'ol', next: start));
        }
      case 'li':
        flush();
        if (!closing) {
          if (listStack.isEmpty) listStack.add((ordered: false, next: 1));
          openKind = BlockKind.listItem;
        }
      case 'a':
        currentHref = closing ? null : _usableHref(attr('href'));
      case 'br':
        addText(inPre ? '\n' : ' ');
      case 'img':
        if (!closing) {
          final alt = decodeHtmlEntities(attr('alt') ?? '').trim();
          if (alt.isNotEmpty) {
            flush();
            blocks.add(
              ContentBlock(
                kind: BlockKind.paragraph,
                runs: [TextRun('Imagem: $alt')],
              ),
            );
          }
        }
      case 'tr':
        if (closing) {
          final cells = tableRowCells.where((c) => c.isNotEmpty).toList();
          tableRowCells = <String>[];
          if (cells.isNotEmpty) {
            blocks.add(
              ContentBlock(
                kind: BlockKind.paragraph,
                runs: [TextRun(cells.join(' | '))],
              ),
            );
          }
        }
      case 'td' || 'th':
        if (closing) {
          tableRowCells.add(
            trimmedRuns(cellRuns).map((r) => r.text).join().trim(),
          );
          cellRuns = <TextRun>[];
          inTableCell = false;
        } else {
          inTableCell = true;
          cellRuns = <TextRun>[];
        }
      default:
        break;
    }
  }
  flush();
  return blocks.where((block) => !block.isEmpty).toList();
}

/// Parses plain text into blocks: `#`/`##` headings, `-`/`*` bullet
/// items, `1.` numbered items, blank-line separated paragraphs.
List<ContentBlock> parseTextBlocks(String text) {
  final blocks = <ContentBlock>[];
  var paragraph = <String>[];

  void flushParagraph() {
    final joined = paragraph.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    paragraph = <String>[];
    if (joined.isNotEmpty) {
      blocks.add(
        ContentBlock(kind: BlockKind.paragraph, runs: [TextRun(joined)]),
      );
    }
  }

  for (final rawLine in text.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) {
      flushParagraph();
      continue;
    }
    final heading = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(line);
    final bullet = RegExp(r'^[-*•]\s+(.+)$').firstMatch(line);
    final numbered = RegExp(r'^(\d{1,3})[.)]\s+(.+)$').firstMatch(line);
    if (heading != null) {
      flushParagraph();
      blocks.add(
        ContentBlock(
          kind: BlockKind.heading,
          runs: [TextRun(heading.group(2)!.trim())],
          headingLevel: heading.group(1)!.length,
        ),
      );
    } else if (bullet != null) {
      flushParagraph();
      blocks.add(
        ContentBlock(
          kind: BlockKind.listItem,
          runs: [TextRun(bullet.group(1)!.trim())],
        ),
      );
    } else if (numbered != null) {
      flushParagraph();
      blocks.add(
        ContentBlock(
          kind: BlockKind.listItem,
          runs: [TextRun(numbered.group(2)!.trim())],
          ordered: true,
          listIndex: int.parse(numbered.group(1)!),
        ),
      );
    } else {
      paragraph.add(line);
    }
  }
  flushParagraph();
  return blocks;
}

/// Blocks for a material: processed HTML when available, else text.
List<ContentBlock> blocksFrom({String? html, required String text}) {
  if (html != null && html.trim().isNotEmpty) {
    final blocks = parseHtmlBlocks(html);
    if (blocks.isNotEmpty) return blocks;
  }
  return parseTextBlocks(text);
}

/// Plain-text rendering that keeps the structure visible: headings
/// underlined, list markers, link targets in parentheses.
String blocksToPlainText(List<ContentBlock> input) {
  final blocks = input.where((block) => !block.isEmpty).toList();
  final out = <String>[];
  for (final block in blocks) {
    final text = block.runs
        .map(
          (run) => run.isLink && run.text.trim() != run.href
              ? '${run.text} (${run.href})'
              : run.text,
        )
        .join()
        .trim();
    if (text.isEmpty) continue;
    switch (block.kind) {
      case BlockKind.heading:
        final marker = block.headingLevel <= 1 ? '=' : '-';
        out.add('$text\n${marker * (text.length > 72 ? 72 : text.length)}');
      case BlockKind.listItem:
        final indent = '  ' * block.listDepth;
        final marker = block.ordered ? '${block.listIndex}.' : '-';
        out.add('$indent$marker $text');
      case BlockKind.blockquote:
        out.add('> $text');
      case BlockKind.paragraph || BlockKind.preformatted:
        out.add(text);
    }
  }
  // List items stay on consecutive lines; everything else is
  // separated by a blank line.
  final buffer = StringBuffer();
  for (var i = 0; i < out.length; i++) {
    if (i > 0) {
      final previousWasItem = blocks[i - 1].kind == BlockKind.listItem;
      final currentIsItem = blocks[i].kind == BlockKind.listItem;
      buffer.write(previousWasItem && currentIsItem ? '\n' : '\n\n');
    }
    buffer.write(out[i]);
  }
  return buffer.toString();
}

/// Narration text for MP3: headings and list structure are spoken
/// ("Título: …", "Item 2: …") instead of being flattened away.
String blocksToNarration(List<ContentBlock> blocks) {
  final parts = <String>[];
  for (final block in blocks) {
    final text = block.text;
    if (text.isEmpty) continue;
    final sentence = RegExp(r'[.!?…:]$').hasMatch(text) ? text : '$text.';
    switch (block.kind) {
      case BlockKind.heading:
        parts.add('Título: $sentence');
      case BlockKind.listItem:
        parts.add(
          block.ordered ? 'Item ${block.listIndex}: $sentence' : sentence,
        );
      case BlockKind.blockquote:
        parts.add('Citação: $sentence');
      case BlockKind.paragraph || BlockKind.preformatted:
        parts.add(sentence);
    }
  }
  return parts.join('\n');
}

/// Re-levels content headings under a document title (H1): the
/// shallowest content heading becomes H2 and no level is ever
/// skipped, which PDF/UA and DOCX navigation require.
List<ContentBlock> normalizeHeadingLevels(List<ContentBlock> blocks) {
  final levels = blocks
      .where((b) => b.kind == BlockKind.heading)
      .map((b) => b.headingLevel)
      .toList();
  if (levels.isEmpty) return blocks;
  final shallowest = levels.reduce((a, b) => a < b ? a : b);
  var previous = 1; // the document title
  return [
    for (final block in blocks)
      if (block.kind == BlockKind.heading)
        block.withHeadingLevel(() {
          var level = block.headingLevel - shallowest + 2;
          if (level > 6) level = 6;
          if (level > previous + 1) level = previous + 1;
          previous = level;
          return level;
        }())
      else
        block,
  ];
}
