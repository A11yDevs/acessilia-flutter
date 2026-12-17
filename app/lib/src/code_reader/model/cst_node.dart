import 'source_range.dart';

/// Nó da Árvore Sintática Concreta, neutro em relação ao adaptador.
///
/// Os três adaptadores (FFI, WASM e JSON) entregam esta mesma estrutura, e o
/// resto do pipeline nunca sabe qual deles rodou. O formato JSON é o mesmo que
/// `tool/code_reader/semantic_reference.mjs --cst` grava.
class CstNode {
  CstNode({
    required this.type,
    required this.isNamed,
    required this.range,
    this.fieldName,
    this.isError = false,
    this.isMissing = false,
    List<CstNode>? children,
  }) : children = children ?? <CstNode>[];

  factory CstNode.fromJson(Map<String, dynamic> json) => CstNode(
        type: json['type'] as String,
        isNamed: json['named'] as bool,
        fieldName: json['field'] as String?,
        isError: (json['error'] as bool?) ?? false,
        isMissing: (json['missing'] as bool?) ?? false,
        range: SourceRange(
          start: SourcePoint.fromJson(json['start'] as Map<String, dynamic>),
          end: SourcePoint.fromJson(json['end'] as Map<String, dynamic>),
          startOffset: json['startOffset'] as int,
          endOffset: json['endOffset'] as int,
        ),
        children: <CstNode>[
          for (final c in (json['children'] as List<dynamic>? ?? const <dynamic>[]))
            CstNode.fromJson(c as Map<String, dynamic>),
        ],
      );

  /// Tipo do nó na gramática (`if_statement`) ou o texto do token anônimo (`(`).
  final String type;

  /// Nós nomeados são regras da gramática; anônimos são tokens literais.
  final bool isNamed;

  /// Nome do campo deste nó no pai (`condition`, `body`...), se houver.
  final String? fieldName;

  final bool isError;
  final bool isMissing;
  final SourceRange range;
  final List<CstNode> children;

  /// Filhos nomeados, incluindo tokens `MISSING` (que precisam ser anunciados).
  Iterable<CstNode> get namedChildren => children.where((c) => c.isNamed || c.isMissing);

  /// Comentários (`comment` em JavaScript e Python; `line_comment` e
  /// `block_comment` em Java) não contam como instruções nem itens de lista.
  bool get isComment => commentTypes.contains(type);

  static const Set<String> commentTypes = <String>{'comment', 'line_comment', 'block_comment'};

  Map<String, Object?> toJson() => <String, Object?>{
        'type': type,
        'named': isNamed,
        'field': fieldName,
        'error': isError,
        'missing': isMissing,
        'start': range.start.toJson(),
        'end': range.end.toJson(),
        'startOffset': range.startOffset,
        'endOffset': range.endOffset,
        'children': children.map((c) => c.toJson()).toList(),
      };
}
