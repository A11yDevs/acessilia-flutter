import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/code_reader_controller.dart';
import '../navigation/tree_navigator.dart';
import 'tree_keymap.dart';

/// Renderizador nativo da árvore (Windows, Linux, macOS, Android).
///
/// O Flutter ainda não tem `SemanticsRole.tree`/`treeItem`, nem
/// `aria-level`/`posinset`/`setsize`. Por isso o estado expandido usa a flag
/// nativa `expanded` e o nível e a posição vão no rótulo ("nível 2, 3 de 5").
class CodeTreeView extends StatefulWidget {
  const CodeTreeView({super.key, required this.controller, this.focusNode});

  final CodeReaderController controller;

  /// Foco da árvore como um todo (F6 alterna entre ele e o editor).
  final FocusNode? focusNode;

  @override
  State<CodeTreeView> createState() => _CodeTreeViewState();
}

class _CodeTreeViewState extends State<CodeTreeView> {
  late final FocusNode _treeFocus = widget.focusNode ?? FocusNode(debugLabel: 'code-tree');
  final Map<String, FocusNode> _itemFocus = <String, FocusNode>{};
  final Map<String, GlobalKey> _itemKeys = <String, GlobalKey>{};
  String? _lastFocusedId;

  CodeReaderController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onChange);
    _treeFocus.addListener(_onTreeFocus);
  }

  @override
  void dispose() {
    c.removeListener(_onChange);
    _treeFocus.removeListener(_onTreeFocus);
    if (widget.focusNode == null) _treeFocus.dispose();
    for (final f in _itemFocus.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _onTreeFocus() {
    // Ao entrar na árvore (Tab ou F6), o foco vai para o item atual.
    if (_treeFocus.hasPrimaryFocus) _focusCurrent();
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
    final id = c.navigator?.focusedId;
    if (id != _lastFocusedId) {
      _lastFocusedId = id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_treeFocus.hasFocus) _focusCurrent();
        _scrollToCurrent();
      });
    }
  }

  void _focusCurrent() {
    final id = c.navigator?.focusedId;
    if (id != null) _itemFocus[id]?.requestFocus();
  }

  void _scrollToCurrent() {
    final id = c.navigator?.focusedId;
    final ctx = id == null ? null : _itemKeys[id]?.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.3, duration: const Duration(milliseconds: 120));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final cmd = commandForKey(event.logicalKey);
    if (cmd == null) return KeyEventResult.ignored;
    c.handle(cmd);
    return KeyEventResult.handled;
  }

  /// Rótulo completo do item, com nível, posição e estado.
  String _semanticLabel(VisibleItem v) {
    final words = c.pack.words;
    final parts = <String>[
      c.labelFor(v.node),
      (words['level'] ?? 'nível #').replaceFirst('#', '${v.level}'),
      (words['position'] ?? '# de {total}').replaceFirst('#', '${v.posInSet}').replaceFirst('{total}', '${v.setSize}'),
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final nav = c.navigator;
    final doc = c.document;
    if (nav == null || doc == null) {
      return Center(child: Text(c.status ?? 'Carregando estrutura…'));
    }
    final items = nav.visibleItems();
    final theme = Theme.of(context);
    final liveIds = items.map((v) => v.node.id).toSet();
    _itemFocus.removeWhere((id, f) {
      final dead = !liveIds.contains(id);
      if (dead) f.dispose();
      return dead;
    });
    _itemKeys.removeWhere((id, _) => !liveIds.contains(id));

    return Focus(
      focusNode: _treeFocus,
      onKeyEvent: _onKey,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Estrutura do código: ${c.title}',
        child: ListView.builder(
          itemCount: items.length,
          itemBuilder: (context, i) {
            final v = items[i];
            final isCurrent = v.node.id == nav.focusedId;
            final focus = _itemFocus.putIfAbsent(v.node.id, () => FocusNode(debugLabel: v.node.id));
            final key = _itemKeys.putIfAbsent(v.node.id, () => GlobalKey());
            return Focus(
              key: key,
              focusNode: focus,
              onFocusChange: (has) {
                if (has && nav.focusedId != v.node.id) c.focusNode(v.node.id);
              },
              child: Semantics(
                // O rótulo inclui tudo; os textos visuais abaixo ficam de fora.
                label: _semanticLabel(v),
                expanded: v.expanded,
                selected: isCurrent,
                focusable: true,
                focused: isCurrent && focus.hasFocus,
                onTap: () => c.focusNode(v.node.id),
                excludeSemantics: true,
                child: _TreeRow(item: v, label: c.labelFor(v.node), isCurrent: isCurrent, theme: theme, onTap: () {
                  c.focusNode(v.node.id);
                  focus.requestFocus();
                }),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TreeRow extends StatelessWidget {
  const _TreeRow({
    required this.item,
    required this.label,
    required this.isCurrent,
    required this.theme,
    required this.onTap,
  });

  final VisibleItem item;
  final String label;
  final bool isCurrent;
  final ThemeData theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = item.node;
    final scheme = theme.colorScheme;
    final icon = item.expanded == null
        ? Icons.circle
        : (item.expanded! ? Icons.expand_more : Icons.chevron_right);
    return InkWell(
      onTap: onTap,
      canRequestFocus: false,
      child: Container(
        padding: EdgeInsets.only(left: 8.0 + (item.level - 1) * 20, top: 6, bottom: 6, right: 8),
        decoration: BoxDecoration(
          color: isCurrent ? scheme.primaryContainer : null,
          border: Border(left: BorderSide(color: isCurrent ? scheme.primary : Colors.transparent, width: 4)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, size: item.expanded == null ? 8 : 20, color: n.flags.hasProblem ? scheme.error : scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: n.flags.hasProblem ? scheme.error : (isCurrent ? scheme.onPrimaryContainer : null),
                  fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
