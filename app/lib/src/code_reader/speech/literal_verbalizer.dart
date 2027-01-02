import 'rule_pack.dart';

/// Modo Literal: verbaliza caracteres exatos, pontuação e indentação.
class LiteralVerbalizer {
  LiteralVerbalizer(this.pack, {this.announceSpaces = false});

  final RulePack pack;

  /// Se `true`, espaços internos também são falados ("espaço", "3 espaços").
  final bool announceSpaces;

  static final RegExp _token = RegExp(r'([A-Za-zÀ-ÿ0-9_$]+)|(\s+)|(.)', unicode: true);
  static final RegExp _leadingWs = RegExp(r'^[ \t]*');

  /// Descreve a indentação de uma linha ("2 espaços", "1 tab e 2 espaços").
  String indentation(String line) {
    final ws = _leadingWs.firstMatch(line)?.group(0) ?? '';
    if (ws.isEmpty) return '';
    final tabs = ws.codeUnits.where((c) => c == 0x09).length;
    final spaces = ws.length - tabs;
    final parts = <String>[
      if (tabs > 0) '$tabs ${tabs == 1 ? pack.word('tab') : pack.word('tabs')}',
      if (spaces > 0) '$spaces ${spaces == 1 ? pack.word('space') : pack.word('spaces')}',
    ];
    return parts.join(' e ');
  }

  /// Largura da indentação em colunas (tab = 4), usada pelo earcon `indent`.
  static int indentWidth(String line) {
    var w = 0;
    for (final c in line.codeUnits) {
      if (c == 0x20) {
        w += 1;
      } else if (c == 0x09) {
        w += 4;
      } else {
        break;
      }
    }
    return w;
  }

  String verbalize(String code) {
    final words = <String>[];
    final lines = code.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) words.add(pack.word('newline'));
      final line = lines[i];
      final ind = indentation(line);
      if (ind.isNotEmpty) words.add(ind);
      final body = line.trimLeft();
      for (final m in _token.allMatches(body)) {
        if (m.group(1) != null) {
          words.add(m.group(1)!);
        } else if (m.group(2) != null) {
          if (announceSpaces) {
            final n = m.group(2)!.length;
            words.add(n == 1 ? pack.word('space') : '$n ${pack.word('spaces')}');
          }
        } else {
          final ch = m.group(3)!;
          words.add(pack.punctuation[ch] ?? ch);
        }
      }
    }
    return words.join(' ');
  }

  /// Resumo literal de um nó: a primeira linha (com a indentação real) e a
  /// contagem de linhas quando o nó ocupa mais de uma.
  String summary(String rawCode, {String? firstLineWithIndent}) {
    final trimmed = rawCode.endsWith('\n') ? rawCode.substring(0, rawCode.length - 1) : rawCode;
    final lines = trimmed.split('\n');
    final first = verbalize(firstLineWithIndent ?? lines.first);
    if (lines.length == 1) return first;
    return '$first, ${lines.length} ${pack.word('lines')}';
  }
}
