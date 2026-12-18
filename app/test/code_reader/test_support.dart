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

/// Repete [times] vezes o código e a CST de uma fixture, deslocando linhas e
/// offsets de cada cópia. Gera arquivos grandes com árvores reais (as cópias
/// são idênticas à saída do Tree-sitter para cada trecho) sem guardar
/// megabytes de fixture no repositório.
({String source, CstNode root}) repeatCst(({String source, CstNode root}) fixture, int times) {
  var source = fixture.source;
  if (!source.endsWith('\n')) source = '$source\n';
  final lines = '\n'.allMatches(source).length;
  CstNode shift(CstNode n, int copy) => CstNode(
        type: n.type,
        isNamed: n.isNamed,
        fieldName: n.fieldName,
        isError: n.isError,
        isMissing: n.isMissing,
        range: SourceRange(
          start: SourcePoint(n.range.start.line + copy * lines, n.range.start.column),
          end: SourcePoint(n.range.end.line + copy * lines, n.range.end.column),
          startOffset: n.range.startOffset + copy * source.length,
          endOffset: n.range.endOffset + copy * source.length,
        ),
        children: <CstNode>[for (final c in n.children) shift(c, copy)],
      );
  final root = fixture.root;
  final total = source * times;
  return (
    source: total,
    root: CstNode(
      type: root.type,
      isNamed: root.isNamed,
      range: SourceRange(
        start: const SourcePoint(0, 0),
        end: SourcePoint(lines * times, 0),
        startOffset: 0,
        endOffset: total.length,
      ),
      children: <CstNode>[
        for (var k = 0; k < times; k++)
          for (final c in root.children) shift(c, k),
      ],
    ),
  );
}
