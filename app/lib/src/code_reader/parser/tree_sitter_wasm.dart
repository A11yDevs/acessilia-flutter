import 'dart:convert';
import 'dart:js_interop';

import '../model/cst_node.dart';
import 'syntax_parser.dart';

/// Ponte publicada por `web/code_reader/acessilia_tree_sitter.js`.
extension type _AcessiliaTreeSitter._(JSObject _) implements JSObject {
  external JSPromise<JSNumber> create(JSString grammarUrl);
  external JSString parse(JSNumber handle, JSString source, JSNumber start, JSNumber oldEnd, JSNumber newEnd);
  external void dispose(JSNumber handle);
}

@JS('acessiliaTreeSitter')
external _AcessiliaTreeSitter? get _bridge;

/// Adaptador web: web-tree-sitter 0.25 (WASM), incremental.
///
/// Cada instância tem o seu analisador e a sua árvore na ponte, então
/// linguagens diferentes (ou dois leitores abertos) não se misturam.
///
/// A ponte devolve a CST já em JSON, no mesmo formato das fixtures: uma
/// chamada de interop por parse em vez de uma por nó.
class TreeSitterWasmParser implements SyntaxParser {
  TreeSitterWasmParser({this.language = 'javascript', String? grammarUrl})
      : grammarUrl = grammarUrl ?? 'code_reader/tree-sitter-$language.wasm';

  @override
  final String language;
  final String grammarUrl;
  bool _ready = false;
  bool _hasTree = false;
  int _handle = -1;

  @override
  String get name => 'Tree-sitter (WASM)';

  @override
  bool get isIncremental => true;

  @override
  Future<void> ensureReady() async {
    if (_ready) return;
    final bridge = _bridge;
    if (bridge == null) {
      throw ParserUnavailableException(
          'acessilia_tree_sitter.js não foi carregado. Confira o <script type="module"> em web/index.html.');
    }
    _handle = (await bridge.create(grammarUrl.toJS).toDart).toDartInt;
    _ready = true;
  }

  @override
  CstNode parse(String source, {TextEdit? edit}) {
    final bridge = _bridge;
    if (!_ready || bridge == null) throw ParserUnavailableException('Chame ensureReady() antes de parse().');
    final e = _hasTree ? edit : null;
    final json = bridge
        .parse(
          _handle.toJS,
          source.toJS,
          (e?.startOffset ?? -1).toJS,
          (e?.oldEndOffset ?? -1).toJS,
          (e?.newEndOffset ?? -1).toJS,
        )
        .toDart;
    _hasTree = true;
    return CstNode.fromJson(jsonDecode(json) as Map<String, dynamic>);
  }

  @override
  void dispose() {
    final bridge = _bridge;
    if (_ready && bridge != null) bridge.dispose(_handle.toJS);
    _ready = false;
    _hasTree = false;
  }
}
