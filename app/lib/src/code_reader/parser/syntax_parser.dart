import '../model/cst_node.dart';

export 'parser_factory_stub.dart'
    if (dart.library.ffi) 'parser_factory_io.dart'
    if (dart.library.js_interop) 'parser_factory_web.dart';

/// Uma edição de texto em offsets UTF-16, como o editor a produz.
class TextEdit {
  const TextEdit({required this.startOffset, required this.oldEndOffset, required this.newEndOffset});

  /// Calcula a edição mínima entre dois textos (prefixo e sufixo comuns).
  factory TextEdit.diff(String before, String after) {
    var start = 0;
    final minLen = before.length < after.length ? before.length : after.length;
    while (start < minLen && before.codeUnitAt(start) == after.codeUnitAt(start)) {
      start++;
    }
    var oldEnd = before.length;
    var newEnd = after.length;
    while (oldEnd > start && newEnd > start && before.codeUnitAt(oldEnd - 1) == after.codeUnitAt(newEnd - 1)) {
      oldEnd--;
      newEnd--;
    }
    return TextEdit(startOffset: start, oldEndOffset: oldEnd, newEndOffset: newEnd);
  }

  final int startOffset;
  final int oldEndOffset;
  final int newEndOffset;

  bool get isEmpty => startOffset == oldEndOffset && startOffset == newEndOffset;
}

class ParserUnavailableException implements Exception {
  ParserUnavailableException(this.message);
  final String message;
  @override
  String toString() => 'ParserUnavailableException: $message';
}

/// Contrato comum dos adaptadores de Tree-sitter.
abstract class SyntaxParser {
  /// Nome legível do adaptador, exibido na interface ("Tree-sitter (FFI)").
  String get name;

  /// Linguagem da gramática carregada.
  String get language;

  /// `true` se o adaptador reaproveita a árvore anterior em [parse].
  bool get isIncremental;

  /// Carrega bibliotecas ou WASM. Pode lançar [ParserUnavailableException].
  Future<void> ensureReady();

  /// Analisa [source]. Com [edit] e uma árvore anterior, o reparse é
  /// incremental. [edit] parte do texto da última chamada a [parse].
  CstNode parse(String source, {TextEdit? edit});

  void dispose();
}
