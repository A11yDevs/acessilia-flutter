import 'dart:convert';

import '../model/cst_node.dart';
import 'syntax_parser.dart';

/// Adaptador que lê CSTs já serializadas pelo Tree-sitter.
///
/// Usado nos testes (fixtures geradas por `tool/code_reader/semantic_reference.mjs`)
/// e como modo somente leitura quando nenhum parser nativo está disponível.
class JsonCstParser implements SyntaxParser {
  JsonCstParser(Map<String, CstNode> bySource) : _bySource = Map<String, CstNode>.of(bySource);

  /// Lê o formato `{source, language, root}` gravado por `--cst`.
  factory JsonCstParser.fromFixture(String jsonText) {
    final json = jsonDecode(jsonText) as Map<String, dynamic>;
    return JsonCstParser(<String, CstNode>{
      json['source'] as String: CstNode.fromJson(json['root'] as Map<String, dynamic>),
    });
  }

  final Map<String, CstNode> _bySource;

  /// Fontes conhecidas por este adaptador.
  Iterable<String> get sources => _bySource.keys;

  void add(String source, CstNode root) => _bySource[source] = root;

  @override
  String get name => 'Tree-sitter (CST pré-gerada)';

  @override
  String get language => 'javascript';

  @override
  bool get isIncremental => false;

  @override
  Future<void> ensureReady() async {}

  @override
  CstNode parse(String source, {TextEdit? edit}) {
    final root = _bySource[source];
    if (root == null) {
      throw ParserUnavailableException(
          'Sem parser nativo e sem CST pré-gerada para este texto. Compile a biblioteca com '
          'tool/code_reader/build_native.sh ou rode no navegador.');
    }
    return root;
  }

  @override
  void dispose() {}
}
