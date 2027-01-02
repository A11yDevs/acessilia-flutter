import 'package:flutter/services.dart';

import '../controller/code_reader_controller.dart';

/// Mapa de teclas da árvore, compartilhado pelos dois renderizadores.
///
/// Na web, o DOM ARIA usa [commandForDomKey] (valores de `KeyboardEvent.key`);
/// no nativo, [commandForKey] (teclas lógicas do Flutter).
TreeCommand? commandForKey(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.arrowDown) return TreeCommand.next;
  if (key == LogicalKeyboardKey.arrowUp) return TreeCommand.previous;
  if (key == LogicalKeyboardKey.arrowRight) return TreeCommand.right;
  if (key == LogicalKeyboardKey.arrowLeft) return TreeCommand.left;
  if (key == LogicalKeyboardKey.home) return TreeCommand.first;
  if (key == LogicalKeyboardKey.end) return TreeCommand.last;
  if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) return TreeCommand.activate;
  if (key == LogicalKeyboardKey.space) return TreeCommand.detail;
  if (key == LogicalKeyboardKey.bracketRight) return TreeCommand.nextSibling;
  if (key == LogicalKeyboardKey.bracketLeft) return TreeCommand.previousSibling;
  if (key == LogicalKeyboardKey.keyO) return TreeCommand.whereAmI;
  if (key == LogicalKeyboardKey.keyL) return TreeCommand.toggleNodeMode;
  if (key == LogicalKeyboardKey.keyT) return TreeCommand.typeInfo;
  if (key == LogicalKeyboardKey.keyD) return TreeCommand.declaration;
  if (key == LogicalKeyboardKey.keyR) return TreeCommand.references;
  if (key == LogicalKeyboardKey.keyV) return TreeCommand.toggleStale;
  if (key == LogicalKeyboardKey.asterisk || key == LogicalKeyboardKey.numpadMultiply) {
    return TreeCommand.expandSiblings;
  }
  return null;
}

TreeCommand? commandForDomKey(String key) => switch (key) {
      'ArrowDown' => TreeCommand.next,
      'ArrowUp' => TreeCommand.previous,
      'ArrowRight' => TreeCommand.right,
      'ArrowLeft' => TreeCommand.left,
      'Home' => TreeCommand.first,
      'End' => TreeCommand.last,
      'Enter' => TreeCommand.activate,
      ' ' => TreeCommand.detail,
      ']' => TreeCommand.nextSibling,
      '[' => TreeCommand.previousSibling,
      'o' || 'O' => TreeCommand.whereAmI,
      'l' || 'L' => TreeCommand.toggleNodeMode,
      't' || 'T' => TreeCommand.typeInfo,
      'd' || 'D' => TreeCommand.declaration,
      'r' || 'R' => TreeCommand.references,
      'v' || 'V' => TreeCommand.toggleStale,
      '*' => TreeCommand.expandSiblings,
      _ => null,
    };
