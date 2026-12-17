import 'package:flutter/widgets.dart';

/// Liga a árvore (seja qual for o renderizador), o editor e a barra de opções
/// para as teclas F6 (estrutura ⇄ editor) e F8 (barra de opções).
class TreeFocusBridge {
  /// Preenchido pelo renderizador: coloca o foco no item atual da árvore.
  VoidCallback? focusTree;

  /// Preenchido pela tela: coloca o foco no editor.
  VoidCallback? focusEditor;

  /// Preenchido pela tela: coloca o foco no primeiro controle da barra de opções.
  VoidCallback? focusToolbar;

  /// A tela marca antes de recriar a barra (troca de linguagem): a barra nova
  /// pega o foco, para não deixá-lo perdido na página.
  bool refocusToolbar = false;
}
