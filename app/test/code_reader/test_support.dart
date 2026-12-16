import 'dart:convert';
import 'dart:io';

import 'package:acessilia_app/src/code_reader/code_reader_core.dart';

/// Lê arquivos relativos à raiz do pacote (`flutter test` roda em app/).
String readFile(String path) => File(path).readAsStringSync();

RulePack loadPack([String locale = 'pt-BR']) => RulePack.parse(readFile('assets/code_reader/rules/$locale.json'));

/// Fixture gerada por `tool/code_reader/semantic_reference.mjs --cst` a partir
/// do Tree-sitter real (tree-sitter-javascript 0.25).
({String source, CstNode root}) loadCst(String name) {
  final json = jsonDecode(readFile('test/code_reader/fixtures/$name.cst.json')) as Map<String, dynamic>;
  return (source: json['source'] as String, root: CstNode.fromJson(json['root'] as Map<String, dynamic>));
}

Map<String, dynamic> loadGolden(String file) =>
    jsonDecode(readFile('test/code_reader/fixtures/$file')) as Map<String, dynamic>;

SemanticDocument serializeFixture(String name, {SpeechMode mode = SpeechMode.structural}) {
  final cst = loadCst(name);
  return SemanticSerializer(pack: loadPack()).serialize(cst.source, cst.root, mode: mode);
}
