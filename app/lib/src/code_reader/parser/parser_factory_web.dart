import 'syntax_parser.dart';
import 'tree_sitter_wasm.dart';

/// Web: `web-tree-sitter` (WASM) via `dart:js_interop`.
SyntaxParser? createPlatformParser({String language = 'javascript'}) => TreeSitterWasmParser(language: language);
