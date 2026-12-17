import 'dart:async';
import 'dart:convert';

import '../model/cst_node.dart';
import '../model/semantic_node.dart';
import '../model/source_range.dart';

/// Fonte opcional de dados semânticos. Só acrescenta: nunca muda a árvore.
abstract class SemanticEnricher {
  /// Devolve, por `id` de nó, o que esta fonte sabe sobre ele.
  Future<Map<String, SemanticInfo>> enrich(SemanticDocument doc, String source, CstNode cst);
}

/// Aplica o resultado de vários enriquecedores ao documento.
Future<void> applyEnrichers(
  SemanticDocument doc,
  String source,
  CstNode cst,
  List<SemanticEnricher> enrichers,
) async {
  for (final e in enrichers) {
    try {
      final info = await e.enrich(doc, source, cst);
      info.forEach((id, value) {
        final node = doc.byId(id);
        if (node != null) node.semantics = node.semantics?.merge(value) ?? value;
      });
    } catch (_) {
      // Camada opcional: falhas não afetam a navegação sintática.
    }
  }
}

/// Análise local, sem rede: declaração e número de referências por nome.
///
/// Escopo simplificado: um nome declarado em qualquer ponto do arquivo vale
/// para todo o arquivo. Suficiente para "declarado na linha 2, 3 referências";
/// resolução real de escopo e tipos vem do [LspEnricher].
class LocalScopeEnricher implements SemanticEnricher {
  static const Set<String> _declaringParents = <String>{
    'variable_declarator',
    'function_declaration',
    'generator_function_declaration',
    'class_declaration',
    'method_definition',
    // Python
    'function_definition',
    'class_definition',
    'default_parameter',
    'typed_default_parameter',
    // Java
    'formal_parameter',
    'method_declaration',
    'constructor_declaration',
    'interface_declaration',
    'enum_declaration',
    'record_declaration',
    'enhanced_for_statement',
    'catch_formal_parameter',
    'resource',
  };

  /// Pais cujos filhos identificadores diretos são parâmetros (JavaScript e Python).
  static const Set<String> _parameterLists = <String>{
    'formal_parameters',
    'parameters',
    'lambda_parameters',
    'typed_parameter',
    'list_splat_pattern',
    'dictionary_splat_pattern',
  };

  @override
  Future<Map<String, SemanticInfo>> enrich(SemanticDocument doc, String source, CstNode cst) async {
    final declarations = <String, SourceRange>{};
    final references = <String, int>{};

    void walk(CstNode n, CstNode? parent) {
      if (n.type == 'identifier' || n.type == 'property_identifier' && parent?.type == 'method_definition') {
        final name = source.substring(n.range.startOffset, n.range.endOffset);
        final declares = (parent != null && _declaringParents.contains(parent.type) && n.fieldName == 'name') ||
            _parameterLists.contains(parent?.type) ||
            (parent?.type == 'arrow_function' && n.fieldName == 'parameter') ||
            // Python: `x = 1` e `for x in ...` declaram o nome.
            ((parent?.type == 'assignment' || parent?.type == 'for_statement') && n.fieldName == 'left');
        // `obj.campo`, `f(nome=1)` e `obj.metodo()` não são referências a variáveis.
        final notAVariable = (parent?.type == 'attribute' && n.fieldName == 'attribute') ||
            (parent?.type == 'keyword_argument' && n.fieldName == 'name') ||
            // Java: `obj.campo` e o nome do método em `obj.metodo()`.
            (parent?.type == 'field_access' && n.fieldName == 'field') ||
            (parent?.type == 'method_invocation' && n.fieldName == 'name');
        if (notAVariable) {
          // ignora
        } else if (declares) {
          declarations.putIfAbsent(name, () => n.range);
        } else if (n.type == 'identifier') {
          references[name] = (references[name] ?? 0) + 1;
        }
      }
      for (final c in n.children) {
        walk(c, n);
      }
    }

    walk(cst, null);

    String? declaredName(SemanticNode node) {
      if (node.type == 'identifier') return node.rawCode;
      final m = RegExp(r'^(?:async\s+)?(?:function\*?|class|const|let|var|def)\s+([A-Za-z_$][\w$]*)')
          .firstMatch(node.rawCode);
      return m?.group(1);
    }

    final out = <String, SemanticInfo>{};
    for (final node in doc.allNodes) {
      final name = declaredName(node);
      if (name == null) continue;
      final decl = declarations[name];
      if (decl == null && !references.containsKey(name)) continue;
      out[node.id] = SemanticInfo(declaration: decl, referenceCount: references[name] ?? 0);
    }
    return out;
  }
}

/// Transporte JSON-RPC 2.0 para um servidor de linguagem, independente do
/// canal: recebe um [Sink] e um [Stream] de mensagens de texto (por exemplo,
/// um WebSocket para a ponte `/api/v1/code/lsp` do servidor Shelf).
class JsonRpcLspTransport {
  JsonRpcLspTransport(this._out, Stream<String> incoming) {
    _sub = incoming.listen(_onMessage);
  }

  final Sink<String> _out;
  late final StreamSubscription<String> _sub;
  int _nextId = 1;
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  final StreamController<Map<String, dynamic>> _notifications = StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get notifications => _notifications.stream;

  Future<Object?> request(String method, Map<String, Object?> params) {
    final id = _nextId++;
    final c = Completer<Object?>();
    _pending[id] = c;
    _out.add(jsonEncode(<String, Object?>{'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}));
    return c.future.timeout(const Duration(seconds: 5), onTimeout: () {
      _pending.remove(id);
      return null;
    });
  }

  void notify(String method, Map<String, Object?> params) =>
      _out.add(jsonEncode(<String, Object?>{'jsonrpc': '2.0', 'method': method, 'params': params}));

  void _onMessage(String text) {
    final msg = jsonDecode(text) as Map<String, dynamic>;
    final id = msg['id'];
    if (id is int && _pending.containsKey(id)) {
      _pending.remove(id)!.complete(msg['result']);
    } else if (msg['method'] != null) {
      _notifications.add(msg);
    }
  }

  Future<void> close() async {
    await _sub.cancel();
    await _notifications.close();
  }
}

/// Enriquecimento por LSP: diagnósticos (push) e tipos via `hover` (sob demanda).
class LspEnricher implements SemanticEnricher {
  LspEnricher(this.transport, {required this.uri, this.languageId = 'javascript'}) {
    transport.notifications.where((m) => m['method'] == 'textDocument/publishDiagnostics').listen((m) {
      final params = m['params'] as Map<String, dynamic>;
      if (params['uri'] != uri) return;
      _diagnostics = <Map<String, dynamic>>[
        for (final d in params['diagnostics'] as List<dynamic>) d as Map<String, dynamic>,
      ];
    });
  }

  final JsonRpcLspTransport transport;
  final String uri;
  final String languageId;
  int _version = 0;
  List<Map<String, dynamic>> _diagnostics = <Map<String, dynamic>>[];
  final Map<String, String?> _hoverCache = <String, String?>{};

  void open(String text) {
    _version = 1;
    transport.notify('textDocument/didOpen', <String, Object?>{
      'textDocument': <String, Object?>{'uri': uri, 'languageId': languageId, 'version': _version, 'text': text},
    });
  }

  /// MVP: sincronização de texto completo. A versão incremental reaproveita a
  /// mesma `TextEdit` enviada ao Tree-sitter.
  void change(String text) {
    _version++;
    _hoverCache.clear();
    transport.notify('textDocument/didChange', <String, Object?>{
      'textDocument': <String, Object?>{'uri': uri, 'version': _version},
      'contentChanges': <Object>[
        <String, Object?>{'text': text},
      ],
    });
  }

  /// Tipo do nó via `textDocument/hover`, com cache por (versão, posição).
  Future<String?> typeAt(SourcePoint p) async {
    final key = '$_version:${p.line}:${p.column}';
    if (_hoverCache.containsKey(key)) return _hoverCache[key];
    final result = await transport.request('textDocument/hover', <String, Object?>{
      'textDocument': <String, Object?>{'uri': uri},
      'position': <String, Object?>{'line': p.line, 'character': p.column},
    });
    String? text;
    if (result is Map<String, dynamic>) {
      final contents = result['contents'];
      if (contents is Map<String, dynamic>) text = contents['value'] as String?;
      if (contents is String) text = contents;
    }
    final firstLine = text
        ?.split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty && !l.startsWith('```'), orElse: () => '');
    final value = (firstLine == null || firstLine.isEmpty) ? null : firstLine;
    _hoverCache[key] = value;
    return value;
  }

  @override
  Future<Map<String, SemanticInfo>> enrich(SemanticDocument doc, String source, CstNode cst) async {
    final lines = LineIndex(source);
    final out = <String, List<Diagnostic>>{};
    for (final d in _diagnostics) {
      final r = d['range'] as Map<String, dynamic>;
      final s = r['start'] as Map<String, dynamic>;
      final e = r['end'] as Map<String, dynamic>;
      final startOffset = lines.lineStart(s['line'] as int) + (s['character'] as int);
      final endOffset = lines.lineStart(e['line'] as int) + (e['character'] as int);
      final node = doc.deepestAt(startOffset);
      final severity = switch (d['severity']) { 1 => 'error', 2 => 'warning', 3 => 'information', _ => 'hint' };
      (out[node.id] ??= <Diagnostic>[]).add(Diagnostic(
        severity: severity,
        message: d['message'] as String,
        source: d['source'] as String?,
        range: SourceRange(
          start: SourcePoint(s['line'] as int, s['character'] as int),
          end: SourcePoint(e['line'] as int, e['character'] as int),
          startOffset: startOffset,
          endOffset: endOffset,
        ),
      ));
    }
    return out.map((id, list) => MapEntry(id, SemanticInfo(diagnostics: list)));
  }
}
