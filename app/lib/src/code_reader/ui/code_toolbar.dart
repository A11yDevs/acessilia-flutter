import 'package:flutter/widgets.dart';

import '../controller/code_reader_controller.dart';
import '../semantic/code_language.dart';
import 'tree_focus_bridge.dart';

import 'code_toolbar_stub.dart' if (dart.library.js_interop) 'code_toolbar_web.dart' as impl;

/// Barra de opções (linguagem, modo de leitura, sons, setas verticais, atalhos).
///
/// Na web é HTML de verdade (`select`, `radio`, `checkbox`), porque leitores de
/// tela leem esses controles pelo nome e pelo estado, e o Tab passa por eles na
/// ordem natural. No nativo devolve `null` e a tela usa os widgets do Flutter.
Widget? buildPlatformToolbar({
  required CodeReaderController controller,
  required List<CodeLanguage> languages,
  required CodeLanguage? language,
  required ValueChanged<String> onLanguage,
  required VoidCallback onShortcuts,
  required TreeFocusBridge bridge,
}) =>
    impl.buildPlatformToolbar(
      controller: controller,
      languages: languages,
      language: language,
      onLanguage: onLanguage,
      onShortcuts: onShortcuts,
      bridge: bridge,
    );
