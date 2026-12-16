/// Coordenadas de código-fonte usadas em todo o leitor de código.
///
/// `line` e `column` começam em 0 (como no Tree-sitter). `column` e os
/// offsets estão em unidades UTF-16, as mesmas do `String` do Dart e do
/// `TextEditingController`, o que permite mapear um nó para o editor sem
/// conversão.
library;

class SourcePoint {
  const SourcePoint(this.line, this.column);

  factory SourcePoint.fromJson(Map<String, dynamic> json) =>
      SourcePoint(json['line'] as int, json['column'] as int);

  final int line;
  final int column;

  Map<String, Object> toJson() => <String, Object>{'line': line, 'column': column};

  @override
  bool operator ==(Object other) =>
      other is SourcePoint && other.line == line && other.column == column;

  @override
  int get hashCode => Object.hash(line, column);

  @override
  String toString() => '$line:$column';
}

class SourceRange {
  const SourceRange({
    required this.start,
    required this.end,
    required this.startOffset,
    required this.endOffset,
  });

  factory SourceRange.fromJson(Map<String, dynamic> json) => SourceRange(
        start: SourcePoint.fromJson(json['start'] as Map<String, dynamic>),
        end: SourcePoint.fromJson(json['end'] as Map<String, dynamic>),
        startOffset: json['startOffset'] as int,
        endOffset: json['endOffset'] as int,
      );

  final SourcePoint start;
  final SourcePoint end;

  /// Offset inicial, inclusivo.
  final int startOffset;

  /// Offset final, exclusivo.
  final int endOffset;

  int get length => endOffset - startOffset;

  /// `true` se o cursor em [offset] está dentro do intervalo. O fim é
  /// inclusivo para que o cursor logo após `}` ainda pertença ao bloco.
  bool containsOffset(int offset) => offset >= startOffset && offset <= endOffset;

  Map<String, Object> toJson() => <String, Object>{
        'start': start.toJson(),
        'end': end.toJson(),
        'startOffset': startOffset,
        'endOffset': endOffset,
      };

  @override
  bool operator ==(Object other) =>
      other is SourceRange &&
      other.startOffset == startOffset &&
      other.endOffset == endOffset &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(start, end, startOffset, endOffset);

  @override
  String toString() => '[$start-$end]';
}

/// Converte offsets UTF-16 em pontos (linha, coluna) para um texto fixo.
class LineIndex {
  LineIndex(String text) : _lineStarts = _computeLineStarts(text);

  final List<int> _lineStarts;

  static List<int> _computeLineStarts(String text) {
    final starts = <int>[0];
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
    }
    return starts;
  }

  int get lineCount => _lineStarts.length;

  int lineStart(int line) => _lineStarts[line];

  SourcePoint pointAt(int offset) {
    var lo = 0;
    var hi = _lineStarts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_lineStarts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return SourcePoint(lo, offset - _lineStarts[lo]);
  }
}
