import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../controller/code_reader_controller.dart';
import '../navigation/tree_navigator.dart';
import 'html_key_passthrough.dart';
import 'html_route_guard_web.dart';
import 'html_theme_web.dart';
import 'tree_focus_bridge.dart';
import 'tree_keymap.dart';

Widget buildPlatformTree(CodeReaderController controller, TreeFocusBridge bridge) =>
    AriaTreeDom(controller: controller, bridge: bridge);

/// Renderizador web: DOM real com o padrão TreeView do WAI-ARIA.
///
/// `ul[role=tree] > li[role=treeitem] > ul[role=group]`, com `aria-level`,
/// `aria-posinset`, `aria-setsize`, `aria-expanded` e `aria-selected`
/// declarados (só ramos expandidos existem no DOM). Foco por roving tabindex.
class AriaTreeDom extends StatefulWidget {
  const AriaTreeDom({super.key, required this.controller, required this.bridge});

  final CodeReaderController controller;
  final TreeFocusBridge bridge;

  @override
  State<AriaTreeDom> createState() => _AriaTreeDomState();
}

class _AriaTreeDomState extends State<AriaTreeDom> {
  static const String _css = '''
.acr-host{height:100%;overflow:auto;line-height:1.45;color:var(--acr-fg);box-sizing:border-box;padding:4px}
.acr-tree,.acr-tree ul{list-style:none;margin:0;padding:0}
.acr-row{display:flex;gap:6px;padding:6px 8px;border-left:4px solid transparent;cursor:default}
.acr-twisty{flex:none;width:1em;text-align:center}
.acr-tree li[aria-selected=true]>.acr-row{background:var(--acr-selected-bg);color:var(--acr-selected-fg);border-left-color:var(--acr-focus);font-weight:700}
.acr-tree li:focus{outline:none}
.acr-tree li:focus>.acr-row{outline:3px solid var(--acr-selected-fg);outline-offset:-3px}
.acr-tree li[data-problem=true]:not([aria-selected=true])>.acr-row{color:var(--acr-error)}
.acr-sr{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}
''';

  web.HTMLDivElement? _host;
  final HtmlRouteGuard _guard = HtmlRouteGuard();
  web.HTMLUListElement? _tree;
  web.HTMLDivElement? _live;
  final Map<String, web.HTMLLIElement> _liById = <String, web.HTMLLIElement>{};
  final Map<String, web.HTMLUListElement> _groupById = <String, web.HTMLUListElement>{};
  final Map<String, String> _domIdByNode = <String, String>{};
  int _nextDomId = 0;
  String _structure = '';
  int _lastAnnouncement = 0;

  CodeReaderController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_render);
    installHtmlKeyPassthrough();
    widget.bridge.focusTree = _focusCurrent;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tema, tamanho de texto ou fonte mudaram nas preferências do app.
    _applyTheme();
    _guard.active = ModalRoute.isCurrentOf(context) ?? true;
  }

  void _applyTheme() {
    final host = _host;
    if (host != null) applyHtmlTheme(host, context, fontSize: c.fontSize);
  }

  @override
  void dispose() {
    c.removeListener(_render);
    _guard.detach();
    super.dispose();
  }

  void _onCreated(Object element) {
    final host = element as web.HTMLDivElement;
    host
      ..className = 'acr-host'
      ..setAttribute(htmlKeysAttribute, 'true');
    final style = web.document.createElement('style') as web.HTMLStyleElement;
    style.textContent = _css;
    final tree = web.document.createElement('ul') as web.HTMLUListElement
      ..className = 'acr-tree'
      ..setAttribute('role', 'tree')
      ..setAttribute('aria-label', 'Estrutura do código: ${c.title}');
    final live = web.document.createElement('div') as web.HTMLDivElement
      ..className = 'acr-sr'
      ..setAttribute('aria-live', 'polite');
    // role=application: leitores de tela passam as setas à página em vez de
    // usá-las no cursor virtual (modo de navegação), o que impedia andar pela
    // árvore depois de chegar a ela com o Tab.
    final app = web.document.createElement('div') as web.HTMLDivElement
      ..setAttribute('role', 'application')
      ..setAttribute('aria-label',
          'Navegador da estrutura do código. Setas navegam, F6 vai ao editor, F8 vai às opções.')
      ..append(tree);
    host
      ..append(style)
      ..append(app)
      ..append(live);

    tree.addEventListener('keydown', _onKeyDown.toJS);
    tree.addEventListener('click', _onClick.toJS);
    tree.addEventListener('focusin', _onFocusIn.toJS);
    _host = host;
    _guard.attach(host);
    _tree = tree;
    _live = live;
    _render();
  }

  void _onKeyDown(web.KeyboardEvent e) {
    if (e.key == 'F6') {
      e.preventDefault();
      e.stopPropagation();
      widget.bridge.focusEditor?.call();
      return;
    }
    if (e.key == 'F8') {
      e.preventDefault();
      e.stopPropagation();
      // O foco do Flutter só vale com o do navegador fora da árvore.
      (web.document.activeElement as web.HTMLElement?)?.blur();
      widget.bridge.focusToolbar?.call();
      return;
    }
    if (e.ctrlKey || e.altKey || e.metaKey) return;
    final cmd = commandForDomKey(e.key);
    if (cmd == null) return;
    // Consome a tecla aqui para que o Flutter não a processe de novo.
    e.preventDefault();
    e.stopPropagation();
    c.handle(cmd);
  }

  String? _nodeIdOf(web.EventTarget? target) {
    web.Element? el = (target != null && target.isA<web.Element>()) ? target as web.Element : null;
    while (el != null && el != _tree) {
      final id = el.getAttribute('data-node-id');
      if (id != null) return id;
      el = el.parentElement;
    }
    return null;
  }

  void _onClick(web.MouseEvent e) {
    final id = _nodeIdOf(e.target);
    if (id != null) c.focusNode(id);
  }

  void _onFocusIn(web.FocusEvent e) {
    final id = _nodeIdOf(e.target);
    if (id != null && id != c.navigator?.focusedId) c.focusNode(id);
  }

  void _focusCurrent() {
    final id = c.navigator?.focusedId;
    final li = id == null ? null : _liById[id];
    li?.focus();
  }

  String _domId(String nodeId) => _domIdByNode.putIfAbsent(nodeId, () => 'acr-${_nextDomId++}');

  web.HTMLLIElement _li(String nodeId) => _liById.putIfAbsent(nodeId, () {
        final li = web.document.createElement('li') as web.HTMLLIElement
          ..setAttribute('role', 'treeitem')
          ..setAttribute('data-node-id', nodeId)
          ..id = _domId(nodeId);
        // O marcador (▸ ▾ •) fica fora do nome acessível: o estado vem de aria-expanded.
        final twisty = web.document.createElement('span') as web.HTMLSpanElement
          ..className = 'acr-twisty'
          ..setAttribute('aria-hidden', 'true');
        final label = web.document.createElement('span') as web.HTMLSpanElement
          ..className = 'acr-label'
          ..id = '${li.id}-label';
        final row = web.document.createElement('div') as web.HTMLDivElement..className = 'acr-row';
        row
          ..append(twisty)
          ..append(label);
        li
          ..setAttribute('aria-labelledby', label.id)
          ..append(row);
        return li;
      });

  void _render() {
    final tree = _tree;
    final nav = c.navigator;
    if (tree == null || nav == null || !mounted) return;
    final items = nav.visibleItems();
    _applyTheme();
    final hadFocus = _host?.contains(web.document.activeElement) ?? false;

    final structure = items.map((v) => '${v.node.id}|${v.expanded}').join(';');
    if (structure != _structure) {
      _rebuild(tree, items);
      _structure = structure;
    }

    for (final v in items) {
      final li = _liById[v.node.id]!;
      final current = v.node.id == nav.focusedId;
      li
        ..setAttribute('aria-level', '${v.level}')
        ..setAttribute('aria-posinset', '${v.posInSet}')
        ..setAttribute('aria-setsize', '${v.setSize}')
        ..setAttribute('aria-selected', '$current')
        ..setAttribute('tabindex', current ? '0' : '-1')
        ..setAttribute('data-problem', '${v.node.flags.hasProblem}');
      if (v.expanded == null) {
        li.removeAttribute('aria-expanded');
      } else {
        li.setAttribute('aria-expanded', '${v.expanded}');
      }
      final label = c.labelFor(v.node);
      final row = li.firstElementChild!;
      final twisty = row.firstElementChild!;
      final span = row.lastElementChild!;
      twisty.textContent = v.expanded == null ? '•' : (v.expanded! ? '▾' : '▸');
      if (span.textContent != label) span.textContent = label;
    }

    final current = _liById[nav.focusedId];
    if (hadFocus && current != null && web.document.activeElement != current) {
      current.focus();
      current.scrollIntoView(web.ScrollIntoViewOptions(block: 'nearest'));
    } else {
      current?.scrollIntoView(web.ScrollIntoViewOptions(block: 'nearest'));
    }

    if (c.announcementSerial != _lastAnnouncement) {
      _lastAnnouncement = c.announcementSerial;
      final live = _live!;
      // Limpa e regrava para que o mesmo texto seja anunciado de novo.
      live.textContent = '';
      Future<void>.delayed(const Duration(milliseconds: 50), () => live.textContent = c.announcement);
    }
  }

  void _rebuild(web.HTMLUListElement tree, List<VisibleItem> items) {
    final visible = items.map((v) => v.node.id).toSet();
    for (final id in _liById.keys.where((id) => !visible.contains(id)).toList()) {
      _liById.remove(id)!.remove();
    }
    for (final id in _groupById.keys.toList()) {
      final stillOpen = items.any((v) => v.node.id == id && v.expanded == true);
      if (!stillOpen) _groupById.remove(id)!.remove();
    }
    final containers = <web.HTMLUListElement>[tree];
    for (final v in items) {
      while (containers.length > v.level) {
        containers.removeLast();
      }
      final li = _li(v.node.id);
      containers.last.append(li);
      if (v.expanded == true) {
        final group = _groupById.putIfAbsent(
          v.node.id,
          () => (web.document.createElement('ul') as web.HTMLUListElement)..setAttribute('role', 'group'),
        );
        li.append(group);
        containers.add(group);
      }
    }
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(tagName: 'div', onElementCreated: _onCreated);
}
