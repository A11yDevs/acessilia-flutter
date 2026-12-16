import 'syntax_parser.dart';
import 'tree_sitter_ffi.dart';

/// Desktop e Android: Tree-sitter via `dart:ffi`.
SyntaxParser? createPlatformParser({String language = 'javascript'}) => TreeSitterFfiParser(language: language);
