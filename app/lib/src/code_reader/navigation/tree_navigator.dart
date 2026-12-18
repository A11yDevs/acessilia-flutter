import '../audio/earcon_spec.dart';
import '../model/semantic_node.dart';

/// Comportamento das setas verticais.
enum VerticalMode {
  /// Todos os itens visíveis, como manda a APG do WAI-ARIA. É o padrão: dá para
  /// sair de um item dentro de uma função direto para a próxima função, sem
  /// recolher nada. Os saltos entre irmãos ficam em `]` e `[`.
  visible,

  /// Só entre irmãos ("mesmo nível de escopo"). Opcional.
  siblings,
}

/// Item visível da árvore, com os atributos ARIA já calculados.
class VisibleItem {
  const VisibleItem({
    required this.node,
    required this.level,
    required this.posInSet,
    required this.setSize,
    required this.expanded,
  });

  final SemanticNode node;

  /// `aria-level`, começando em 1 nos filhos de `program`.
  final int level;
  final int posInSet;
  final int setSize;

  /// `null` para folhas (sem `aria-expanded`).
  final bool? expanded;
}

/// Resultado de um comando de teclado.
class NavOutcome {
  const NavOutcome({this.moved = false, this.earcon, this.level = 0, this.announcement});

  final bool moved;
  final Earcon? earcon;

  /// Nível do nó focado (para o earcon `depth`).
  final int level;

  /// Texto extra para a região aria-live (detalhe com Espaço, por exemplo).
  final String? announcement;
}

/// Estado e regras de navegação, em Dart puro (testável sem interface).
///
/// O nó `program` não é um item: a árvore começa nos seus filhos, e o rótulo
/// da árvore faz o papel dele.
class TreeNavigator {
  TreeNavigator(SemanticDocument document, {this.verticalMode = VerticalMode.visible}) : _doc = document {
    final top = _topLevel;
    _focusedId = top.isEmpty ? _doc.root.id : top.first.id;
  }

  SemanticDocument _doc;
  VerticalMode verticalMode;
  final Set<String> expanded = <String>{};
  late String _focusedId;

  SemanticDocument get document => _doc;
  String get focusedId => _focusedId;
  SemanticNode get focused => _doc.byId(_focusedId) ?? _doc.root;

  List<SemanticNode> get _topLevel => _doc.root.children;

  /// `aria-level` de um nó (filhos de `program` = 1).
  int levelOf(String id) => _doc.depthOf(id);

  bool isExpanded(String id) => expanded.contains(id);

  List<SemanticNode> _siblings(String id) {
    final parent = _doc.parentOf(id);
    return parent == null ? <SemanticNode>[_doc.root] : parent.children;
  }

  SemanticNode? _parentItem(String id) {
    final p = _doc.parentOf(id);
    return (p == null || p.id == _doc.root.id) ? null : p;
  }

  /// Itens visíveis em ordem de leitura, com os atributos ARIA.
  List<VisibleItem> visibleItems() {
    final out = <VisibleItem>[];
    void walk(List<SemanticNode> nodes, int level) {
      for (var i = 0; i < nodes.length; i++) {
        final n = nodes[i];
        final isOpen = expanded.contains(n.id);
        out.add(VisibleItem(
          node: n,
          level: level,
          posInSet: i + 1,
          setSize: nodes.length,
          expanded: n.hasChildren ? isOpen : null,
        ));
        if (n.hasChildren && isOpen) walk(n.children, level + 1);
      }
    }

    walk(_topLevel, 1);
    return out;
  }

  NavOutcome _moveTo(SemanticNode n, Earcon earcon) {
    _focusedId = n.id;
    return NavOutcome(moved: true, earcon: earcon, level: levelOf(n.id));
  }

  NavOutcome _boundary() => NavOutcome(earcon: Earcon.boundary, level: levelOf(_focusedId));

  NavOutcome next() => verticalMode == VerticalMode.visible ? _visibleStep(1) : _siblingStep(1);

  NavOutcome previous() => verticalMode == VerticalMode.visible ? _visibleStep(-1) : _siblingStep(-1);

  /// `]`: próximo irmão, qualquer que seja o modo das setas verticais.
  NavOutcome nextSibling() => _siblingStep(1);

  /// `[`: irmão anterior, qualquer que seja o modo das setas verticais.
  NavOutcome previousSibling() => _siblingStep(-1);

  NavOutcome _siblingStep(int delta) {
    final sibs = _siblings(_focusedId);
    final i = sibs.indexWhere((s) => s.id == _focusedId);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= sibs.length) return _boundary();
    return _moveTo(sibs[j], Earcon.depth);
  }

  /// Passo na ordem de leitura. O earcon diz se o passo mudou de escopo:
  /// entrou num nível mais fundo, saiu para um mais raso, ou ficou no mesmo.
  NavOutcome _visibleStep(int delta) {
    final items = visibleItems();
    final i = items.indexWhere((v) => v.node.id == _focusedId);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= items.length) return _boundary();
    final from = items[i].level;
    final to = items[j].level;
    final earcon = to > from ? Earcon.scopeEnter : (to < from ? Earcon.scopeExit : Earcon.depth);
    return _moveTo(items[j].node, earcon);
  }

  /// `O` ("onde estou"): caminho do item atual desde a raiz, com o começo do
  /// resumo de cada ancestral. Ex.: "função calcularFrete > condicional se".
  String breadcrumb() {
    final chain = <String>[_short(focused.speechSummary)];
    var p = _parentItem(_focusedId);
    while (p != null) {
      chain.add(_short(p.speechSummary));
      p = _parentItem(p.id);
    }
    return 'nível ${chain.length}: ${chain.reversed.join(' > ')}';
  }

  /// Home: primeiro item visível (modo padrão) ou primeiro irmão.
  NavOutcome first() => _edge(first: true);

  /// End: último item visível (modo padrão) ou último irmão.
  NavOutcome last() => _edge(first: false);

  NavOutcome _edge({required bool first}) {
    final candidates = verticalMode == VerticalMode.visible
        ? visibleItems().map((v) => v.node).toList()
        : _siblings(_focusedId);
    // Arquivo vazio: não há item para onde ir.
    if (candidates.isEmpty) return _boundary();
    final target = first ? candidates.first : candidates.last;
    if (target.id == _focusedId) return _boundary();
    return _moveTo(target, Earcon.depth);
  }

  /// Seta para a direita: expande e entra no primeiro filho.
  NavOutcome right() {
    final n = focused;
    if (!n.hasChildren) return NavOutcome(earcon: Earcon.leaf, level: levelOf(n.id));
    expanded.add(n.id);
    return _moveTo(n.children.first, Earcon.scopeEnter);
  }

  /// Seta para a esquerda: recolhe; se já recolhido (ou folha), vai ao pai.
  NavOutcome left() {
    final n = focused;
    if (n.hasChildren && expanded.contains(n.id)) {
      expanded.remove(n.id);
      return NavOutcome(moved: true, earcon: Earcon.scopeExit, level: levelOf(n.id));
    }
    final parent = _parentItem(n.id);
    if (parent == null) return _boundary();
    return _moveTo(parent, Earcon.scopeExit);
  }

  /// `*`: expande todos os irmãos que têm filhos.
  NavOutcome expandSiblings() {
    var any = false;
    for (final s in _siblings(_focusedId)) {
      if (s.hasChildren && expanded.add(s.id)) any = true;
    }
    return NavOutcome(moved: any, earcon: any ? Earcon.scopeEnter : Earcon.boundary, level: levelOf(_focusedId));
  }

  /// Foca um nó qualquer, expandindo os ancestrais para que fique visível.
  void reveal(String id) {
    final n = _doc.byId(id);
    if (n == null) return;
    for (final a in _doc.ancestorsOf(id)) {
      if (a.id != _doc.root.id) expanded.add(a.id);
    }
    _focusedId = n.id == _doc.root.id && _topLevel.isNotEmpty ? _topLevel.first.id : n.id;
  }

  /// Sincronização editor → árvore: nó mais profundo no offset do cursor.
  SemanticNode revealOffset(int offset) {
    final n = _doc.deepestAt(offset);
    reveal(n.id);
    return focused;
  }

  /// Detalhe falado com Espaço: lista os filhos ou o código literal de uma folha.
  String detail({String Function(SemanticNode)? literal}) {
    final n = focused;
    if (!n.hasChildren) return literal?.call(n) ?? n.rawCode;
    final parts = n.children.map((c) => _short(c.speechSummary)).join('; ');
    return '${n.children.length} itens: $parts';
  }

  /// Começo do resumo, até a primeira vírgula ou dois-pontos ("condicional se").
  static String _short(String s) {
    final cut = s.indexOf(RegExp('[,:]'));
    return cut > 0 ? s.substring(0, cut) : s;
  }

  /// Troca o documento após um reparse, preservando foco e expansão por `id`.
  void replaceDocument(SemanticDocument doc) {
    final oldFocus = _focusedId;
    _doc = doc;
    expanded.removeWhere((id) => doc.byId(id) == null);
    final target = _nearestExisting(oldFocus);
    if (target == null || target == doc.root.id) {
      _focusedId = _topLevel.isEmpty ? doc.root.id : _topLevel.first.id;
    } else {
      _focusedId = target;
    }
  }

  String? _nearestExisting(String id) {
    var current = id;
    while (true) {
      if (_doc.byId(current) != null) return current;
      final cut = current.lastIndexOf('/');
      if (cut < 0) return null;
      current = current.substring(0, cut);
    }
  }
}
