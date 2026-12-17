// Ligação mínima com a API C do Tree-sitter (0.25) via dart:ffi.
//
// A biblioteca esperada junta o núcleo do Tree-sitter e a gramática numa só
// biblioteca dinâmica (ver tool/code_reader/build_native.sh):
//   Linux/Android: libtree_sitter_acessilia.so
//   Windows:       tree_sitter_acessilia.dll
//   macOS:         libtree_sitter_acessilia.dylib
//
// O texto é passado em UTF-16LE (TSInputEncodingUTF16LE = 1). Assim os offsets
// em bytes do Tree-sitter divididos por 2 já são índices do String do Dart.
// O layout das structs e o uso da API foram conferidos contra a biblioteca
// compilada (tool/code_reader/ffi_layout_check.py).
import 'dart:ffi';
import 'dart:io' show Platform, File;

import 'package:ffi/ffi.dart';

import '../model/cst_node.dart';
import '../model/source_range.dart';
import 'syntax_parser.dart';

final class TSPoint extends Struct {
  @Uint32()
  external int row;
  @Uint32()
  external int column;
}

final class TSNode extends Struct {
  @Array(4)
  external Array<Uint32> context;
  external Pointer<Void> id;
  external Pointer<Void> tree;
}

final class TSInputEdit extends Struct {
  @Uint32()
  external int startByte;
  @Uint32()
  external int oldEndByte;
  @Uint32()
  external int newEndByte;
  external TSPoint startPoint;
  external TSPoint oldEndPoint;
  external TSPoint newEndPoint;
}

const int _tsInputEncodingUtf16Le = 1;

class _TreeSitterBindings {
  _TreeSitterBindings(DynamicLibrary lib, String language)
      : parserNew = lib.lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>('ts_parser_new'),
        parserDelete =
            lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('ts_parser_delete'),
        parserSetLanguage = lib.lookupFunction<Bool Function(Pointer<Void>, Pointer<Void>),
            bool Function(Pointer<Void>, Pointer<Void>)>('ts_parser_set_language'),
        parserParseStringEncoding = lib.lookupFunction<
            Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Uint8>, Uint32, Int32),
            Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Uint8>, int, int)>(
          'ts_parser_parse_string_encoding',
        ),
        treeDelete = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('ts_tree_delete'),
        treeRootNode = lib.lookupFunction<TSNode Function(Pointer<Void>), TSNode Function(Pointer<Void>)>(
          'ts_tree_root_node',
        ),
        treeEdit = lib.lookupFunction<Void Function(Pointer<Void>, Pointer<TSInputEdit>),
            void Function(Pointer<Void>, Pointer<TSInputEdit>)>('ts_tree_edit'),
        nodeType = lib.lookupFunction<Pointer<Utf8> Function(TSNode), Pointer<Utf8> Function(TSNode)>('ts_node_type'),
        nodeStartByte = lib.lookupFunction<Uint32 Function(TSNode), int Function(TSNode)>('ts_node_start_byte'),
        nodeEndByte = lib.lookupFunction<Uint32 Function(TSNode), int Function(TSNode)>('ts_node_end_byte'),
        nodeStartPoint = lib.lookupFunction<TSPoint Function(TSNode), TSPoint Function(TSNode)>('ts_node_start_point'),
        nodeEndPoint = lib.lookupFunction<TSPoint Function(TSNode), TSPoint Function(TSNode)>('ts_node_end_point'),
        nodeChildCount = lib.lookupFunction<Uint32 Function(TSNode), int Function(TSNode)>('ts_node_child_count'),
        nodeChild = lib.lookupFunction<TSNode Function(TSNode, Uint32), TSNode Function(TSNode, int)>('ts_node_child'),
        nodeIsNamed = lib.lookupFunction<Bool Function(TSNode), bool Function(TSNode)>('ts_node_is_named'),
        nodeIsMissing = lib.lookupFunction<Bool Function(TSNode), bool Function(TSNode)>('ts_node_is_missing'),
        nodeFieldNameForChild = lib.lookupFunction<Pointer<Utf8> Function(TSNode, Uint32),
            Pointer<Utf8> Function(TSNode, int)>('ts_node_field_name_for_child'),
        languageFn =
            lib.lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>('tree_sitter_$language');

  final Pointer<Void> Function() parserNew;
  final void Function(Pointer<Void>) parserDelete;
  final bool Function(Pointer<Void>, Pointer<Void>) parserSetLanguage;
  final Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Uint8>, int, int) parserParseStringEncoding;
  final void Function(Pointer<Void>) treeDelete;
  final TSNode Function(Pointer<Void>) treeRootNode;
  final void Function(Pointer<Void>, Pointer<TSInputEdit>) treeEdit;
  final Pointer<Utf8> Function(TSNode) nodeType;
  final int Function(TSNode) nodeStartByte;
  final int Function(TSNode) nodeEndByte;
  final TSPoint Function(TSNode) nodeStartPoint;
  final TSPoint Function(TSNode) nodeEndPoint;
  final int Function(TSNode) nodeChildCount;
  final TSNode Function(TSNode, int) nodeChild;
  final bool Function(TSNode) nodeIsNamed;
  final bool Function(TSNode) nodeIsMissing;
  final Pointer<Utf8> Function(TSNode, int) nodeFieldNameForChild;
  final Pointer<Void> Function() languageFn;
}

/// Adaptador nativo, incremental.
class TreeSitterFfiParser implements SyntaxParser {
  TreeSitterFfiParser({this.language = 'javascript', this.libraryPath});

  @override
  final String language;

  /// Caminho explícito da biblioteca; senão usa `TREE_SITTER_LIB` ou o nome padrão.
  final String? libraryPath;

  _TreeSitterBindings? _ts;
  Pointer<Void> _parser = nullptr;
  Pointer<Void> _tree = nullptr;
  String? _lastSource;

  @override
  String get name => 'Tree-sitter (FFI)';

  @override
  bool get isIncremental => true;

  static String get defaultLibraryName {
    if (Platform.isWindows) return 'tree_sitter_acessilia.dll';
    if (Platform.isMacOS) return 'libtree_sitter_acessilia.dylib';
    return 'libtree_sitter_acessilia.so';
  }

  DynamicLibrary _open() {
    final candidates = <String>[
      if (libraryPath != null) libraryPath!,
      ?Platform.environment['TREE_SITTER_LIB'],
      defaultLibraryName,
      // Ao rodar `flutter test` ou `flutter run` a partir de app/.
      'build/native/$defaultLibraryName',
    ];
    final errors = <String>[];
    for (final c in candidates) {
      // Nomes sem barra são resolvidos pelo carregador do sistema.
      if (c.contains('/') && !File(c).existsSync()) continue;
      try {
        return DynamicLibrary.open(c);
      } on ArgumentError catch (e) {
        errors.add('$c: $e');
      }
    }
    throw ParserUnavailableException(
        'Biblioteca do Tree-sitter não encontrada ($defaultLibraryName). '
        'Rode tool/code_reader/build_native.sh. ${errors.join('; ')}');
  }

  @override
  Future<void> ensureReady() async {
    if (_ts != null) return;
    final _TreeSitterBindings bindings;
    try {
      bindings = _TreeSitterBindings(_open(), language);
    } on ArgumentError {
      // Símbolo `tree_sitter_<linguagem>` ausente: biblioteca compilada sem esta gramática.
      throw ParserUnavailableException(
          'A biblioteca nativa do Tree-sitter não inclui a gramática "$language". '
          'Recompile com tool/code_reader/build_native.sh.');
    }
    final parser = bindings.parserNew();
    if (!bindings.parserSetLanguage(parser, bindings.languageFn())) {
      bindings.parserDelete(parser);
      throw ParserUnavailableException('Versão da gramática incompatível com o núcleo do Tree-sitter.');
    }
    _ts = bindings;
    _parser = parser;
  }

  @override
  CstNode parse(String source, {TextEdit? edit}) {
    final ts = _ts;
    if (ts == null) throw ParserUnavailableException('Chame ensureReady() antes de parse().');

    final units = source.codeUnits;
    final buffer = calloc<Uint16>(units.isEmpty ? 1 : units.length);
    try {
      buffer.asTypedList(units.length).setAll(0, units);

      var oldTree = nullptr.cast<Void>();
      final previous = _lastSource;
      if (edit != null && _tree != nullptr && previous != null) {
        final e = calloc<TSInputEdit>();
        final before = LineIndex(previous);
        final after = LineIndex(source);
        e.ref
          ..startByte = edit.startOffset * 2
          ..oldEndByte = edit.oldEndOffset * 2
          ..newEndByte = edit.newEndOffset * 2;
        _setPoint(e.ref.startPoint, before.pointAt(edit.startOffset));
        _setPoint(e.ref.oldEndPoint, before.pointAt(edit.oldEndOffset));
        _setPoint(e.ref.newEndPoint, after.pointAt(edit.newEndOffset));
        ts.treeEdit(_tree, e);
        calloc.free(e);
        oldTree = _tree;
      }

      final newTree = ts.parserParseStringEncoding(
        _parser,
        oldTree,
        buffer.cast<Uint8>(),
        units.length * 2,
        _tsInputEncodingUtf16Le,
      );
      if (_tree != nullptr) ts.treeDelete(_tree);
      _tree = newTree;
      _lastSource = source;
      return _convert(ts, ts.treeRootNode(newTree), null);
    } finally {
      calloc.free(buffer);
    }
  }

  static void _setPoint(TSPoint target, SourcePoint p) {
    target
      ..row = p.line
      ..column = p.column * 2;
  }

  CstNode _convert(_TreeSitterBindings ts, TSNode node, String? field) {
    final count = ts.nodeChildCount(node);
    final children = <CstNode>[];
    for (var i = 0; i < count; i++) {
      final namePtr = ts.nodeFieldNameForChild(node, i);
      children.add(_convert(ts, ts.nodeChild(node, i), namePtr == nullptr ? null : namePtr.toDartString()));
    }
    final type = ts.nodeType(node).toDartString();
    final sp = ts.nodeStartPoint(node);
    final ep = ts.nodeEndPoint(node);
    return CstNode(
      type: type,
      isNamed: ts.nodeIsNamed(node),
      fieldName: field,
      isError: type == 'ERROR',
      isMissing: ts.nodeIsMissing(node),
      range: SourceRange(
        start: SourcePoint(sp.row, sp.column ~/ 2),
        end: SourcePoint(ep.row, ep.column ~/ 2),
        startOffset: ts.nodeStartByte(node) ~/ 2,
        endOffset: ts.nodeEndByte(node) ~/ 2,
      ),
      children: children,
    );
  }

  @override
  void dispose() {
    final ts = _ts;
    if (ts == null) return;
    if (_tree != nullptr) ts.treeDelete(_tree);
    if (_parser != nullptr) ts.parserDelete(_parser);
    _tree = nullptr;
    _parser = nullptr;
    _ts = null;
  }
}
