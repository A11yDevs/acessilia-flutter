import 'source_range.dart';

/// Modo de verbalização de um documento.
enum SpeechMode { structural, literal }

/// Marcas de estado de um nó. Ver o JSON Schema em `docs/code_reader/`.
class NodeFlags {
  const NodeFlags({
    this.error = false,
    this.missing = false,
    this.grouped = false,
    this.stale = false,
  });

  factory NodeFlags.fromJson(Map<String, dynamic>? json) => json == null
      ? const NodeFlags()
      : NodeFlags(
          error: (json['error'] as bool?) ?? false,
          missing: (json['missing'] as bool?) ?? false,
          grouped: (json['grouped'] as bool?) ?? false,
          stale: (json['stale'] as bool?) ?? false,
        );

  final bool error;
  final bool missing;
  final bool grouped;
  final bool stale;

  bool get isEmpty => !error && !missing && !grouped && !stale;
  bool get hasProblem => error || missing;

  Map<String, bool>? toJson() {
    if (isEmpty) return null;
    return <String, bool>{
      if (error) 'error': true,
      if (missing) 'missing': true,
      if (grouped) 'grouped': true,
      if (stale) 'stale': true,
    };
  }
}

class Diagnostic {
  const Diagnostic({required this.severity, required this.message, required this.range, this.source});

  factory Diagnostic.fromJson(Map<String, dynamic> json) => Diagnostic(
        severity: json['severity'] as String,
        message: json['message'] as String,
        range: SourceRange.fromJson(json['range'] as Map<String, dynamic>),
        source: json['source'] as String?,
      );

  /// `error`, `warning`, `information` ou `hint`.
  final String severity;
  final String message;
  final SourceRange range;
  final String? source;

  Map<String, Object?> toJson() => <String, Object?>{
        'severity': severity,
        'message': message,
        'range': range.toJson(),
        if (source != null) 'source': source,
      };
}

/// Dados da camada semântica opcional (LSP, LSIF ou análise local).
class SemanticInfo {
  const SemanticInfo({
    this.typeSignature,
    this.declaration,
    this.referenceCount,
    this.diagnostics = const <Diagnostic>[],
  });

  factory SemanticInfo.fromJson(Map<String, dynamic> json) => SemanticInfo(
        typeSignature: json['typeSignature'] as String?,
        declaration: json['declaration'] == null
            ? null
            : SourceRange.fromJson(
                (json['declaration'] as Map<String, dynamic>)['range'] as Map<String, dynamic>),
        referenceCount: json['referenceCount'] as int?,
        diagnostics: <Diagnostic>[
          for (final d in (json['diagnostics'] as List<dynamic>? ?? const <dynamic>[]))
            Diagnostic.fromJson(d as Map<String, dynamic>),
        ],
      );

  final String? typeSignature;
  final SourceRange? declaration;
  final int? referenceCount;
  final List<Diagnostic> diagnostics;

  SemanticInfo merge(SemanticInfo other) => SemanticInfo(
        typeSignature: other.typeSignature ?? typeSignature,
        declaration: other.declaration ?? declaration,
        referenceCount: other.referenceCount ?? referenceCount,
        diagnostics: <Diagnostic>[...diagnostics, ...other.diagnostics],
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (typeSignature != null) 'typeSignature': typeSignature,
        if (declaration != null) 'declaration': <String, Object>{'range': declaration!.toJson()},
        if (referenceCount != null) 'referenceCount': referenceCount,
        if (diagnostics.isNotEmpty) 'diagnostics': diagnostics.map((d) => d.toJson()).toList(),
      };
}

/// Nó do formato intermediário em JSON semântico.
class SemanticNode {
  SemanticNode({
    required this.id,
    required this.type,
    required this.speechSummary,
    required this.rawCode,
    required this.range,
    this.role,
    this.flags = const NodeFlags(),
    this.semantics,
    List<SemanticNode>? children,
  }) : children = children ?? <SemanticNode>[];

  factory SemanticNode.fromJson(Map<String, dynamic> json) => SemanticNode(
        id: json['id'] as String,
        type: json['type'] as String,
        role: json['role'] as String?,
        speechSummary: json['speechSummary'] as String,
        rawCode: json['rawCode'] as String,
        range: SourceRange.fromJson(json['range'] as Map<String, dynamic>),
        flags: NodeFlags.fromJson(json['flags'] as Map<String, dynamic>?),
        semantics: json['semantics'] == null
            ? null
            : SemanticInfo.fromJson(json['semantics'] as Map<String, dynamic>),
        children: <SemanticNode>[
          for (final c in json['children'] as List<dynamic>) SemanticNode.fromJson(c as Map<String, dynamic>),
        ],
      );

  final String id;
  final String type;
  final String? role;
  final String speechSummary;
  final String rawCode;
  final SourceRange range;
  final NodeFlags flags;
  SemanticInfo? semantics;
  final List<SemanticNode> children;

  bool get hasChildren => children.isNotEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'type': type,
        if (role != null) 'role': role,
        'speechSummary': speechSummary,
        'rawCode': rawCode,
        'range': range.toJson(),
        if (flags.toJson() != null) 'flags': flags.toJson(),
        if (semantics != null) 'semantics': semantics!.toJson(),
        'children': children.map((c) => c.toJson()).toList(),
      };
}

/// Documento completo, com índices para navegação rápida.
class SemanticDocument {
  SemanticDocument({
    required this.language,
    required this.locale,
    required this.mode,
    required this.hasErrors,
    required this.root,
    this.grammar,
    this.version = '1.0',
  }) {
    _index(root, null, 0);
  }

  factory SemanticDocument.fromJson(Map<String, dynamic> json) => SemanticDocument(
        version: json['version'] as String,
        language: json['language'] as String,
        grammar: (json['parser'] as Map<String, dynamic>?)?['grammar'] as String?,
        locale: json['locale'] as String,
        mode: json['mode'] == 'literal' ? SpeechMode.literal : SpeechMode.structural,
        hasErrors: json['hasErrors'] as bool,
        root: SemanticNode.fromJson(json['root'] as Map<String, dynamic>),
      );

  final String version;
  final String language;
  final String? grammar;
  final String locale;
  final SpeechMode mode;
  final bool hasErrors;
  final SemanticNode root;

  final Map<String, SemanticNode> _byId = <String, SemanticNode>{};
  final Map<String, SemanticNode?> _parentOf = <String, SemanticNode?>{};
  final Map<String, int> _depthOf = <String, int>{};

  void _index(SemanticNode node, SemanticNode? parent, int depth) {
    _byId[node.id] = node;
    _parentOf[node.id] = parent;
    _depthOf[node.id] = depth;
    for (final c in node.children) {
      _index(c, node, depth + 1);
    }
  }

  SemanticNode? byId(String id) => _byId[id];
  SemanticNode? parentOf(String id) => _parentOf[id];

  /// Profundidade a partir da raiz (`program` = 0).
  int depthOf(String id) => _depthOf[id] ?? 0;

  Iterable<SemanticNode> get allNodes => _byId.values;

  List<SemanticNode> siblingsOf(String id) {
    final parent = _parentOf[id];
    return parent == null ? <SemanticNode>[root] : parent.children;
  }

  /// Ancestrais de [id], do pai até a raiz.
  List<SemanticNode> ancestorsOf(String id) {
    final out = <SemanticNode>[];
    var p = _parentOf[id];
    while (p != null) {
      out.add(p);
      p = _parentOf[p.id];
    }
    return out;
  }

  /// Nó navegável mais profundo que contém [offset]. Desce pelos filhos, que
  /// estão em ordem de offset, com busca binária: O(profundidade × log irmãos).
  SemanticNode deepestAt(int offset) {
    var node = root;
    while (true) {
      final kids = node.children;
      var lo = 0;
      var hi = kids.length - 1;
      SemanticNode? hit;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final r = kids[mid].range;
        if (offset < r.startOffset) {
          hi = mid - 1;
        } else if (offset > r.endOffset) {
          lo = mid + 1;
        } else {
          hit = kids[mid];
          // Em fronteiras (fim de um, início do próximo) prefere o que começa.
          if (offset == r.endOffset && mid + 1 < kids.length && kids[mid + 1].range.startOffset == offset) {
            hit = kids[mid + 1];
          }
          break;
        }
      }
      if (hit == null) return node;
      node = hit;
    }
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'version': version,
        'language': language,
        'parser': <String, Object?>{'name': 'tree-sitter', 'grammar': grammar ?? 'tree-sitter-$language'},
        'locale': locale,
        'mode': mode == SpeechMode.literal ? 'literal' : 'structural',
        'hasErrors': hasErrors,
        'root': root.toJson(),
      };
}
