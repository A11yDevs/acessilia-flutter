import 'package:flutter/widgets.dart';

import '../controller/code_reader_controller.dart';
import 'code_tree_view.dart';
import 'tree_focus_bridge.dart';

Widget buildPlatformTree(CodeReaderController controller, TreeFocusBridge bridge) =>
    _NativeTree(controller: controller, bridge: bridge);

class _NativeTree extends StatefulWidget {
  const _NativeTree({required this.controller, required this.bridge});
  final CodeReaderController controller;
  final TreeFocusBridge bridge;
  @override
  State<_NativeTree> createState() => _NativeTreeState();
}

class _NativeTreeState extends State<_NativeTree> {
  final FocusNode _focus = FocusNode(debugLabel: 'code-tree');

  @override
  void initState() {
    super.initState();
    widget.bridge.focusTree = _focus.requestFocus;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CodeTreeView(controller: widget.controller, focusNode: _focus);
}
