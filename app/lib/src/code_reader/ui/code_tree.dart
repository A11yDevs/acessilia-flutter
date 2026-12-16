import 'package:flutter/widgets.dart';

import '../controller/code_reader_controller.dart';
import 'tree_focus_bridge.dart';

import 'code_tree_native.dart' if (dart.library.js_interop) 'aria_tree_dom_web.dart' as impl;

/// Árvore do código: DOM WAI-ARIA real na web, `Semantics` no nativo.
Widget buildCodeTree(CodeReaderController controller, TreeFocusBridge bridge) =>
    impl.buildPlatformTree(controller, bridge);
