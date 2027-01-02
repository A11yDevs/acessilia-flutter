import 'dart:io';

import 'package:acessilia_app/src/code_reader/code_reader_core.dart';
import 'package:acessilia_app/src/code_reader/parser/tree_sitter_ffi.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

/// Só roda com a biblioteca nativa compilada:
///   tool/code_reader/build_native.sh   (gera build/native/libtree_sitter_acessilia.*)
void main() {
  final lib = 'build/native/${TreeSitterFfiParser.defaultLibraryName}';
  final skip = File(lib).existsSync() ? false : 'biblioteca nativa ausente; rode tool/code_reader/build_native.sh';

  Map<String, Object?> shape(CstNode n) => <String, Object?>{
        'type': n.type,
        'field': n.fieldName,
        'start': n.range.startOffset,
        'end': n.range.endOffset,
        'kids': n.children.map(shape).toList(),
      };

  test('FFI produz a mesma CST que o web-tree-sitter', () async {
    final parser = TreeSitterFfiParser(libraryPath: lib);
    await parser.ensureReady();
    final fixture = loadCst('exemplo');
    expect(shape(parser.parse(fixture.source)), equals(shape(fixture.root)));
    parser.dispose();
  }, skip: skip);

  test('FFI com a gramática de Python produz a mesma CST que o web-tree-sitter', () async {
    final parser = TreeSitterFfiParser(language: 'python', libraryPath: lib);
    await parser.ensureReady();
    for (final name in <String>['exemplo', 'construcoes', 'variacoes']) {
      final fixture = loadCst(name, language: 'python');
      expect(shape(parser.parse(fixture.source)), equals(shape(fixture.root)), reason: name);
    }
    parser.dispose();
  }, skip: skip);

  test('FFI com a gramática de Java produz a mesma CST que o web-tree-sitter', () async {
    final parser = TreeSitterFfiParser(language: 'java', libraryPath: lib);
    await parser.ensureReady();
    for (final name in <String>['exemplo', 'construcoes', 'quebrado']) {
      final fixture = loadCst(name, language: 'java');
      expect(shape(parser.parse(fixture.source)), equals(shape(fixture.root)), reason: name);
    }
    parser.dispose();
  }, skip: skip);

  test('gramática ausente na biblioteca vira aviso, não exceção solta', () async {
    final parser = TreeSitterFfiParser(language: 'cobol', libraryPath: lib);
    Object? error;
    try {
      await parser.ensureReady();
    } catch (e) {
      error = e;
    }
    expect(error, isA<ParserUnavailableException>());
  }, skip: skip);

  test('reparse incremental após edição, com acentos (UTF-16)', () async {
    final parser = TreeSitterFfiParser(libraryPath: lib);
    await parser.ensureReady();
    const before = 'const ação = 1;\nf(ação);\n';
    const after = 'const ação = 1;\ng(ação, 2);\n';
    parser.parse(before);
    final root = parser.parse(after, edit: TextEdit.diff(before, after));
    final call = root.children[1].children.first; // expression_statement > call_expression
    expect(call.type, 'call_expression');
    expect(after.substring(call.range.startOffset, call.range.endOffset), 'g(ação, 2)');
    parser.dispose();
  }, skip: skip);
}
