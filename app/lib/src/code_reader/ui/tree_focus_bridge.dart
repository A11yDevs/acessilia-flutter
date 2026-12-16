import 'package:flutter/widgets.dart';

/// Liga a árvore (seja qual for o renderizador) ao editor para a tecla F6.
class TreeFocusBridge {
  /// Preenchido pelo renderizador: coloca o foco no item atual da árvore.
  VoidCallback? focusTree;

  /// Preenchido pela tela: coloca o foco no editor.
  VoidCallback? focusEditor;
}
