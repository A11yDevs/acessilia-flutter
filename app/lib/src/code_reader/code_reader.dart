/// Acessilia Code Reader: leitor e navegador estrutural de código-fonte.
///
/// Pipeline: código → Tree-sitter (FFI/WASM) → CST → JSON semântico
/// (serializador + motor de regras de fala) → árvore WAI-ARIA + editor,
/// com earcons e enriquecimento LSP opcional.
library;

export 'audio/earcon_player.dart';
export 'code_reader_core.dart';
export 'code_reader_widgets.dart';
export 'controller/code_reader_controller.dart';
export 'ui/code_navigator.dart';
