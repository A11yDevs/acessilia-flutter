import 'package:flutter/widgets.dart';

import '../controller/code_reader_controller.dart';
import '../semantic/code_language.dart';
import 'tree_focus_bridge.dart';

/// Fora da web a barra é feita de widgets do Flutter (`null` = use o padrão).
Widget? buildPlatformToolbar({
  required CodeReaderController controller,
  required List<CodeLanguage> languages,
  required CodeLanguage? language,
  required ValueChanged<String> onLanguage,
  required VoidCallback onShortcuts,
  required TreeFocusBridge bridge,
}) =>
    null;
