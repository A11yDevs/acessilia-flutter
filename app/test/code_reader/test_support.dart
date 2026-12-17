import 'dart:convert';
import 'dart:io';

import 'package:acessilia_app/src/code_reader/code_reader_core.dart';

/// Lê arquivos relativos à raiz do pacote (`flutter test` roda em app/).
String readFile(String path) => File(path).readAsStringSync();

RulePack loadPack({String locale = 'pt-BR', String language = 'javascript'}) => RulePack.parseMerged(
      readFile('assets/code_reader/rules/$locale.common.json'),
      readFile('assets/code_reader/rules/$locale.$language.json'),
    );

CodeLanguage loadLanguage(String id) =>
    CodeLanguage.fromJson(jsonDecode(readFile(CodeLanguage.assetPath(id))) as Map<String, dynamic>);

/// Fixture gerada por `tool/code_reader/semantic_reference.mjs --cst` a partir
/// do Tree-sitter real (tree-sitter-javascript e tree-sitter-python 0.25).
/// As fixtures de JavaScript ficam em `fixtures/`, as das outras linguagens em `fixtures/<linguagem>/`.
String _fixturePath(String name, String language) =>
    language == 'javascript' ? 'test/code_reader/fixtures/$name' : 'test/code_reader/fixtures/$language/$name';

({String source, CstNode root}) loadCst(String name, {String language = 'javascript'}) {
  final json = jsonDecode(readFile('${_fixturePath(name, language)}.cst.json')) as Map<String, dynamic>;
  return (source: json['source'] as String, root: CstNode.fromJson(json['root'] as Map<String, dynamic>));
}

Map<String, dynamic> loadGolden(String file, {String language = 'javascript'}) =>
    jsonDecode(readFile(language == 'javascript'
        ? 'test/code_reader/fixtures/$file'
        : 'test/code_reader/fixtures/$language/$file')) as Map<String, dynamic>;

SemanticDocument serializeFixture(String name, {SpeechMode mode = SpeechMode.structural, String language = 'javascript'}) {
  final cst = loadCst(name, language: language);
  final lang = loadLanguage(language);
  return SemanticSerializer(pack: loadPack(language: language), policy: lang.policy, language: lang.id)
      .serialize(cst.source, cst.root, mode: mode);
}
