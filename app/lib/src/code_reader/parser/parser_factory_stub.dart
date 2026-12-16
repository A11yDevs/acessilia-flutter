import 'syntax_parser.dart';

/// Plataforma sem FFI nem JS: não há parser real.
SyntaxParser? createPlatformParser({String language = 'javascript'}) => null;
