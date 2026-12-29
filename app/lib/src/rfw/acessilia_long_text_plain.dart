part of 'acessilia_local_widgets.dart';

// Parser de texto longo: texto puro para blocos.
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

/// Fallback sem blocos do servidor: quebra o texto corrido em
/// blocos — nunca um nó gigante. Espelha `_parseLines` do servidor.
///
/// A separação de parágrafos é LOCAL, linha a linha — nunca um
/// interruptor global "tem linha em branco", que fundia todos os
/// parágrafos de `\n` simples de um texto misto num bloco gigante:
/// linha em branco sempre separa; linha que termina frase seguida
/// de linha que abre outra (maiúscula/dígito/aspas) separa, em
/// qualquer parte do documento; uma sequência de linhas curtas
/// autônomas é um bloco por linha; linhas quebradas (continuação
/// em minúscula, ou linha anterior sem fim de frase) juntam num
/// parágrafo só. Linha com cara de cabeçalho no MEIO de um
/// parágrafo continua parágrafo; na borda do grupo, numa pilha de
/// cabeçalhos ou entre parágrafos autônomos completos, é cabeçalho.
///
/// Os níveis detectados são re-nivelados sob o H2 do título: o
/// mais raso vira 3 e nenhum nível é pulado.
List<_LongTextBlock> _longTextBlocksFromPlainText(String text) {
  if (text.trim().isEmpty) return const [];
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = <String>[];
  final blankBefore = <bool>[];
  var pendingBlank = true;
  for (final raw in normalized.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) {
      pendingBlank = true;
      continue;
    }
    lines.add(line);
    blankBefore.add(pendingBlank);
    pendingBlank = false;
  }
  if (lines.isEmpty) return const [];

  final detected = [for (final line in lines) _plainTextHeadingLevel(line)];
  final markdown = [
    for (final line in lines) RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(line),
  ];
  final bullet = [
    for (final line in lines) RegExp(r'^[-*•]\s+(.+)$').firstMatch(line),
  ];
  final numbered = [
    for (final line in lines)
      RegExp(r'^(\d{1,3})[.)]\s+(.+)$').firstMatch(line),
  ];
  final formula = [for (final line in lines) _isFormulaLine(line)];

  final groupOf = <int>[];
  var group = -1;
  for (var i = 0; i < lines.length; i++) {
    if (i == 0 || blankBefore[i]) group++;
    groupOf.add(group);
  }
  final groupLines = <int, List<int>>{};
  for (var i = 0; i < lines.length; i++) {
    groupLines.putIfAbsent(groupOf[i], () => []).add(i);
  }
  bool isStandaloneGroup(int g) {
    final members = groupLines[g]!;
    if (members.length < 2) return false;
    const continuationEnders = {
      'de',
      'da',
      'do',
      'das',
      'dos',
      'e',
      'ou',
      'que',
      'com',
      'para',
      'por',
      'a',
      'o',
      'as',
      'os',
      'um',
      'uma',
      'em',
      'no',
      'na',
      'ao',
      'à',
      'se',
      'como',
      'quando',
      'onde',
    };
    for (final i in members) {
      final text = lines[i];
      if (text.length > 90) return false;
      if (!_startsUpperOrDigit(text) &&
          markdown[i] == null &&
          bullet[i] == null &&
          !formula[i]) {
        return false;
      }
      if (RegExp(r'[,;:(\-–—]$').hasMatch(text)) return false;
      final words = _normalizedWords(text);
      if (words.isNotEmpty && continuationEnders.contains(words.last)) {
        return false;
      }
    }
    return true;
  }

  final standaloneGroup = {
    for (final g in groupLines.keys) g: isStandaloneGroup(g),
  };

  bool headingEligible(int i) {
    if (detected[i] == 0) return false;
    final members = groupLines[groupOf[i]]!;
    if (i == members.first || i == members.last) return true;
    if (detected[i - 1] > 0 || markdown[i - 1] != null) return true;
    if (i + 1 < lines.length &&
        (detected[i + 1] > 0 || markdown[i + 1] != null)) {
      return true;
    }
    if (members.length >= 4 && _endsSentence(lines[i - 1])) return true;
    if (standaloneGroup[groupOf[i]]! && members.length >= 4) return true;
    return false;
  }

  final blocks = <_LongTextBlock>[];
  var paragraph = <String>[];
  var formulaLines = <String>[];

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    final joined = paragraph.join(' ');
    paragraph = <String>[];
    for (final chunk in _splitLongParagraph(joined)) {
      blocks.add(_longTextBlock('paragraph', chunk));
    }
  }

  void flushFormula() {
    if (formulaLines.isEmpty) return;
    final joined = formulaLines.join('\n');
    formulaLines = <String>[];
    for (final chunk in _splitPreformatted(joined)) {
      blocks.add(_longTextBlock('preformatted', chunk));
    }
  }

  void flushAll() {
    flushParagraph();
    flushFormula();
  }

  void addHeading(String headingText, int level) {
    // Heading longo reparte: papel/nível só no primeiro pedaço,
    // continuação é parágrafo (idem `_expandLongTextBlocks`).
    final chunks = _splitLongParagraph(headingText);
    for (var i = 0; i < chunks.length; i++) {
      blocks.add(
        i == 0
            ? _longTextBlock('heading', chunks[i], level: level)
            : _longTextBlock('paragraph', chunks[i]),
      );
    }
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (blankBefore[i] && i > 0) flushAll();
    if (markdown[i] != null) {
      flushAll();
      addHeading(markdown[i]!.group(2)!.trim(), detected[i]);
    } else if (bullet[i] != null) {
      flushAll();
      blocks.add(_longTextBlock('listItem', bullet[i]!.group(1)!.trim()));
    } else if (numbered[i] != null) {
      flushAll();
      blocks.add(
        _longTextBlock(
          'listItem',
          numbered[i]!.group(2)!.trim(),
          ordered: true,
          listIndex: int.parse(numbered[i]!.group(1)!),
        ),
      );
    } else if (formula[i]) {
      flushParagraph();
      formulaLines.add(line);
    } else if (headingEligible(i)) {
      flushAll();
      addHeading(line, detected[i]);
    } else {
      flushFormula();
      final previous = paragraph.isEmpty ? null : paragraph.last;
      final aroundQuotedHeading =
          detected[i] > 0 || (i > 0 && detected[i - 1] > 0);
      if (previous != null &&
          !aroundQuotedHeading &&
          (standaloneGroup[groupOf[i]]! ||
              (_endsSentence(previous) && _startsUpperOrDigit(line)))) {
        flushParagraph();
      }
      paragraph.add(line);
    }
  }
  flushAll();

  // Re-nivela sob o H2 do título: o mais raso vira 3, sem pular.
  final headingLevels = [
    for (final block in blocks)
      if (block.kind == 'heading') block.level,
  ];
  if (headingLevels.isEmpty) return blocks;
  final shallowest = headingLevels.reduce((a, b) => a < b ? a : b);
  var previous = 2;
  return [
    for (final block in blocks)
      if (block.kind == 'heading')
        _longTextBlock(
          'heading',
          block.text,
          level: () {
            var level = (block.level - shallowest + 3).clamp(3, 6);
            if (level > previous + 1) level = previous + 1;
            previous = level;
            return level;
          }(),
        )
      else
        block,
  ];
}
