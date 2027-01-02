import '../model/cst_node.dart';
import '../semantic/code_language.dart';
import '../semantic/navigation_policy.dart';
import 'literal_verbalizer.dart';
import 'rule_pack.dart';

/// Contexto de um nó no momento da verbalização.
class SpeechContext {
  const SpeechContext({this.role, this.parentType});

  /// Papel do nó no pai (campo do Tree-sitter, já herdado pela política).
  final String? role;
  final String? parentType;
}

/// Segmento compilado de um template: texto puro ou marcador `{...}`.
class _Segment {
  const _Segment.text(this.value) : isPlaceholder = false;
  const _Segment.placeholder(this.value) : isPlaceholder = true;
  final String value;
  final bool isPlaceholder;
}

/// Motor de regras de verbalização no estilo do Speech Rule Engine.
///
/// Recebe um [RulePack] (dados) e uma [NavigationPolicy] (estrutura) e gera
/// as frases. É uma tradução direta de `SpeechRuleEngine` em
/// `tool/code_reader/semantic_reference.mjs`; os testes comparam as duas.
class SpeechRuleEngine {
  SpeechRuleEngine(this.pack, {this.policy = NavigationPolicy.javascript})
      : _literal = LiteralVerbalizer(pack) {
    for (final r in pack.rules) {
      _compiled[r] = _compileTemplate(r.template);
    }
  }

  final RulePack pack;
  final NavigationPolicy policy;
  final LiteralVerbalizer _literal;
  final Map<SpeechRule, List<_Segment>> _compiled = <SpeechRule, List<_Segment>>{};
  final Map<String, List<_Segment>> _templateCache = <String, List<_Segment>>{};

  /// Código-fonte do documento atual; deve ser definido antes de verbalizar.
  String source = '';

  // ---------------------------------------------------------------------------
  // Templates
  // ---------------------------------------------------------------------------

  static List<_Segment> _compileTemplate(String t) {
    final segs = <_Segment>[];
    final buf = StringBuffer();
    var i = 0;
    while (i < t.length) {
      if (t[i] == '{') {
        if (buf.isNotEmpty) {
          segs.add(_Segment.text(buf.toString()));
          buf.clear();
        }
        var depth = 1;
        var j = i + 1;
        while (j < t.length && depth > 0) {
          if (t[j] == '{') {
            depth++;
          } else if (t[j] == '}') {
            depth--;
          }
          j++;
        }
        segs.add(_Segment.placeholder(t.substring(i + 1, j - 1)));
        i = j;
      } else {
        buf.write(t[i]);
        i++;
      }
    }
    if (buf.isNotEmpty) segs.add(_Segment.text(buf.toString()));
    return segs;
  }

  /// Divide [s] por [sep] só no nível 0 de chaves.
  static List<String> splitTop(String s, String sep) {
    final parts = <String>[];
    var depth = 0;
    final cur = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '{') depth++;
      if (ch == '}') depth--;
      if (ch == sep && depth == 0) {
        parts.add(cur.toString());
        cur.clear();
      } else {
        cur.write(ch);
      }
    }
    parts.add(cur.toString());
    return parts;
  }

  static final RegExp _spaces = RegExp(r'\s+');

  /// Normaliza espaços no fim de uma frase completa.
  static String tidy(String s) => s.replaceAll(_spaces, ' ').replaceAll(' ,', ',').trim();

  // ---------------------------------------------------------------------------
  // Acesso à CST
  // ---------------------------------------------------------------------------

  String text(CstNode n) => source.substring(n.range.startOffset, n.range.endOffset);

  List<CstNode> _namedNoComments(CstNode n) => n.namedChildren.where((c) => !c.isComment).toList();

  /// Filho por campo (`condition`), por índice (`0`) ou por tipo (`~block`, o
  /// primeiro filho nomeado desse tipo). Declarações com um só declarador
  /// delegam ao declarador (`{name}` de `const x = 1`).
  CstNode? field(CstNode n, String name) {
    if (name.startsWith('~')) {
      final type = name.substring(1);
      for (final c in n.children) {
        if (c.isNamed && c.type == type) return c;
      }
      return null;
    }
    final index = int.tryParse(name);
    if (index != null) {
      final kids = _namedNoComments(n);
      return index < kids.length ? kids[index] : null;
    }
    for (final c in n.children) {
      if (c.fieldName == name && (c.isNamed || c.isMissing)) return c;
    }
    if (policy.singleDelegate.contains(n.type)) {
      final decls = n.children.where((c) => c.type == 'variable_declarator').toList();
      if (decls.length == 1) return field(decls.first, name);
    }
    return null;
  }

  /// Texto de um token (nomeado ou não) com o campo dado (`operator`, `kind`).
  String? token(CstNode n, String fieldName) {
    for (final c in n.children) {
      if (c.fieldName == fieldName) return text(c);
    }
    return null;
  }

  /// Operador de [n]: o token do campo `operator` ou, quando há vários
  /// (`a < b < c`, `x is not y`), os do campo `operators` separados por espaço.
  String? opText(CstNode n) {
    final single = token(n, 'operator');
    if (single != null) return single;
    final many = n.children.where((c) => c.fieldName == 'operators').map(text).toList();
    return many.isEmpty ? null : many.join(' ');
  }

  int count(CstNode n, String fieldName) {
    final target = fieldName == '.' ? n : field(n, fieldName);
    if (target == null) return 0;
    if (fieldName != '.' && !policy.listLike.contains(target.type)) {
      return n.children.where((c) => c.fieldName == fieldName && c.isNamed && !c.isComment).length;
    }
    return _namedNoComments(target).length;
  }

  List<CstNode> listItems(CstNode n, String fieldName) {
    final target = fieldName == '.' ? n : field(n, fieldName);
    return target == null ? <CstNode>[] : _namedNoComments(target);
  }

  // ---------------------------------------------------------------------------
  // Seleção de regra
  // ---------------------------------------------------------------------------

  bool _matches(SpeechRule rule, CstNode n, SpeechContext ctx) {
    final w = rule.when;
    if (w.isEmpty) return true;
    if (w.containsKey('role') && ctx.role != w['role']) return false;
    if (w.containsKey('parentType')) {
      final pt = w['parentType'];
      if (pt is List ? !pt.contains(ctx.parentType) : ctx.parentType != pt) return false;
    }
    if (w.containsKey('kind') && token(n, 'kind') != w['kind']) return false;
    if (w.containsKey('operator') && token(n, 'operator') != w['operator']) return false;
    if (w.containsKey('hasToken') && !n.children.any((c) => !c.isNamed && text(c) == w['hasToken'])) return false;
    if (w.containsKey('textStartsWith') && !text(n).startsWith(w['textStartsWith'] as String)) return false;
    if (w.containsKey('hasChild') && !n.children.any((c) => c.isNamed && c.type == w['hasChild'])) return false;
    if (w.containsKey('declarators') &&
        n.children.where((c) => c.type == 'variable_declarator').length != w['declarators']) {
      return false;
    }
    if (w.containsKey('fieldType')) {
      final ft = w['fieldType']! as Map<String, dynamic>;
      for (final e in ft.entries) {
        if (field(n, e.key)?.type != e.value) return false;
      }
    }
    return true;
  }

  SpeechRule? findRule(CstNode n, RuleContext context, SpeechContext ctx) {
    SpeechRule? best;
    for (final r in pack.rules) {
      if (r.context != context || !r.types.contains(n.type) || !_matches(r, n, ctx)) continue;
      if (best == null) {
        best = r;
        continue;
      }
      final byPriority = r.priority.compareTo(best.priority);
      final bySpecificity = r.when.length.compareTo(best.when.length);
      if (byPriority > 0 || (byPriority == 0 && bySpecificity > 0)) best = r;
      // Empate total: mantém a primeira no arquivo (ordem de iteração).
    }
    return best;
  }

  // ---------------------------------------------------------------------------
  // Renderização
  // ---------------------------------------------------------------------------

  String _missing(CstNode n) => '${pack.word('missing')} ${pack.punctuation[n.type] ?? n.type}';

  /// Resumo falado de um nó navegável (o `speechSummary`).
  String summary(CstNode n, SpeechContext ctx) {
    if (n.isMissing) return _missing(n);
    final rule = findRule(n, RuleContext.summary, ctx);
    if (rule != null) return tidy(_render(_compiled[rule]!, n, 0, ctx));
    final inlineText = inline(n, 0, false, ctx);
    final roleName = ctx.role == null ? null : pack.roles[ctx.role];
    if (roleName != null && (policy.expressionTypes.contains(n.type) || policy.leaf.contains(n.type))) {
      return '$roleName: $inlineText';
    }
    return inlineText;
  }

  /// Verbalização curta, usada dentro do resumo de outro nó.
  String inline(CstNode n, int depth, bool parentIsExpression, [SpeechContext ctx = const SpeechContext()]) {
    if (n.isMissing) return _missing(n);
    if (n.type == 'parenthesized_expression' || n.type == 'expression_statement') {
      final kids = _namedNoComments(n);
      if (kids.isEmpty) return '';
      final s = inline(kids.first, depth, false, ctx);
      if (n.type == 'parenthesized_expression' && parentIsExpression) {
        return '${pack.word('groupOpen')} $s ${pack.word('groupClose')}';
      }
      return s;
    }
    if (policy.passthrough.contains(n.type)) {
      final kids = n.namedChildren.toList();
      return kids.isEmpty ? '' : inline(kids.first, depth, false, ctx);
    }
    if (depth > pack.maxInlineDepth && !policy.leaf.contains(n.type)) {
      return pack.labels[n.type] ?? pack.labels['expression'] ?? n.type;
    }
    final rule = findRule(n, RuleContext.inline, ctx) ?? findRule(n, RuleContext.summary, ctx);
    if (rule != null) return tidy(_render(_compiled[rule]!, n, depth, ctx));
    return pack.labels[n.type] ?? n.type.replaceAll('_', ' ');
  }

  String _render(List<_Segment> segs, CstNode n, int depth, SpeechContext ctx) {
    final out = StringBuffer();
    for (final s in segs) {
      out.write(s.isPlaceholder ? _placeholder(s.value, n, depth, ctx) : s.value);
    }
    return out.toString();
  }

  String _sub(String template, CstNode n, int depth, SpeechContext ctx) =>
      _render(_templateCache.putIfAbsent(template, () => _compileTemplate(template)), n, depth, ctx);

  String _placeholder(String ph, CstNode n, int depth, SpeechContext ctx) {
    final isExpr = policy.expressionTypes.contains(n.type);
    if (ph.startsWith('?') || ph.startsWith('!')) {
      final parts = splitTop(ph.substring(1), ':');
      final present = field(n, parts.first) != null;
      return present == ph.startsWith('?') ? _sub(parts.skip(1).join(':'), n, depth, ctx) : '';
    }
    if (ph.startsWith('@')) {
      final child = field(n, ph.substring(1));
      return child == null
          ? ''
          : inline(child, depth + 1, isExpr, SpeechContext(role: child.fieldName, parentType: n.type));
    }
    final headRest = splitTop(ph, ':');
    final head = headRest.first;
    final rest = headRest.skip(1).join(':');
    switch (head) {
      case 'text':
        return text(n);
      case 'name':
        final nameNode = field(n, 'name');
        return nameNode == null ? '' : text(nameNode);
      case 'num':
        return text(n).replaceFirst('.', pack.decimalSeparator);
      case 'str':
        return _strValue(text(n));
      case 'comment':
        // Tira os marcadores (`//`, `/* */`, `#`) e o `*` que abre cada linha
        // de um comentário em bloco (estilo Javadoc).
        return text(n)
            .replaceAll(RegExp(r'^//\s?|^/\*+\s?|\s?\*+/$|^#+\s?'), '')
            .replaceAll(RegExp(r'\n[ \t]*\*(?!/)[ \t]?'), '\n')
            .trim();
      case 'comments':
        // Quantos comentários são filhos diretos: `{comments:|, 1 comentário|, # comentários|}`.
        final parts = splitTop(rest, '|');
        final c = n.children.where((x) => x.isComment).length;
        if (parts.length == 1) return '$c';
        final one = parts[1];
        final many = parts.length > 2 ? parts[2] : one;
        final zero = parts.length > 3 ? parts[3] : many;
        final form = c == 0 ? zero : (c == 1 ? one : many);
        return _sub(form.replaceAll('#', '$c'), n, depth, ctx);
      case 'op':
        final op = opText(n);
        return op == null ? '' : (pack.operators[op] ?? op);
      case 'count':
        final parts = splitTop(rest, '|');
        final c = count(n, parts.first);
        if (parts.length == 1) return '$c';
        final one = parts[1];
        final many = parts.length > 2 ? parts[2] : one;
        final zero = parts.length > 3 ? parts[3] : many;
        final form = c == 0 ? zero : (c == 1 ? one : many);
        return _sub(form.replaceAll('#', '$c'), n, depth, ctx);
      case 'ctype':
        final parts = splitTop(rest, '|');
        final c = n.namedChildren.where((x) => x.type == parts.first).length;
        if (parts.length == 1) return '$c';
        final one = parts[1];
        final many = parts.length > 2 ? parts[2] : one;
        final zero = parts.length > 3 ? parts[3] : many;
        final form = c == 0 ? zero : (c == 1 ? one : many);
        return _sub(form.replaceAll('#', '$c'), n, depth, ctx);
      case 'others':
        // Filhos nomeados, menos os do tipo dado: `{others:switch_label|...}`
        // conta as instruções de um `case`, sem o rótulo.
        final parts = splitTop(rest, '|');
        final c = _namedNoComments(n).where((x) => x.type != parts.first).length;
        if (parts.length == 1) return '$c';
        final one = parts[1];
        final many = parts.length > 2 ? parts[2] : one;
        final zero = parts.length > 3 ? parts[3] : many;
        final form = c == 0 ? zero : (c == 1 ? one : many);
        return _sub(form.replaceAll('#', '$c'), n, depth, ctx);
      case 'fields':
        return n.children
            .where((c) => c.fieldName == rest && c.isNamed && !c.isComment)
            .map((c) => inline(c, depth + 1, false, SpeechContext(parentType: n.type)))
            .join(', ');
      case 'list':
        return listItems(n, rest)
            .map((c) => inline(c, depth + 1, false, SpeechContext(parentType: n.type)))
            .join(', ');
      case 'fn':
        return _fn(rest, n, depth);
      default:
        return '{$ph}';
    }
  }

  String _fn(String name, CstNode n, int depth) {
    switch (name) {
      case 'params':
        final p = field(n, 'parameters') ?? field(n, 'parameter');
        var items = <CstNode>[];
        if (p != null) items = policy.paramLists.contains(p.type) ? _namedNoComments(p) : <CstNode>[p];
        if (policy.paramLists.contains(n.type)) items = _namedNoComments(n);
        if (items.isEmpty) return pack.word('paramNone');
        final list = items.map((c) => inline(c, depth + 1, false)).join(', ');
        return (items.length == 1 ? pack.word('paramOne') : pack.word('paramMany'))
            .replaceFirst('#', '${items.length}')
            .replaceFirst('{list}', list);
      case 'elseKind':
        final alt = field(n, 'alternative');
        final inner = alt == null || alt.namedChildren.isEmpty ? null : alt.namedChildren.first;
        // Python: elif_clause; JavaScript: else_clause > if_statement; Java: o próprio if_statement.
        final isElseIf = alt?.type == 'elif_clause' || alt?.type == 'if_statement' || inner?.type == 'if_statement';
        return isElseIf ? pack.word('elseIf') : pack.word('else');
      case 'comparison':
        // Operandos e operadores intercalados: `a < b < c` -> "a menor que b menor que c".
        final parts = <String>[];
        for (final c in n.children) {
          if (c.isComment) continue;
          if (c.isNamed) {
            parts.add(inline(c, depth + 1, true, SpeechContext(parentType: n.type)));
          } else if (c.fieldName == 'operators') {
            parts.add(pack.operators[text(c)] ?? text(c));
          }
        }
        return parts.join(' ');
      case 'modifiers':
      case 'modifiersF':
        // Palavras-chave de `modifiers` (Java) traduzidas por `words`: `mod.public`
        // ("público") ou, na forma feminina, `modF.public` ("pública"). Termina
        // com espaço para caber entre a palavra do tipo e o nome.
        final mods = n.children.where((c) => c.type == 'modifiers').firstOrNull;
        if (mods == null) return '';
        final words = <String>[
          for (final c in mods.children)
            if (!c.isNamed)
              (name == 'modifiersF' ? pack.words['modF.${text(c)}'] : null) ?? pack.words['mod.${text(c)}'] ?? text(c),
        ];
        return words.isEmpty ? '' : '${words.join(' ')} ';
      case 'annotations':
        // Anotações em `modifiers` (`@Override`): ", com anotação Override".
        final mods = n.children.where((c) => c.type == 'modifiers').firstOrNull;
        if (mods == null) return '';
        final names = <String>[
          for (final c in mods.namedChildren)
            if (c.type == 'marker_annotation' || c.type == 'annotation')
              if (field(c, 'name') case final nameNode?) text(nameNode),
        ];
        if (names.isEmpty) return '';
        return ', ${(names.length == 1 ? pack.word('annotationOne') : pack.word('annotationMany')).replaceFirst('{list}', names.join(', '))}';
      case 'shebang':
        // Programa da linha `#!` (`#!/usr/bin/env python3` -> `python3`).
        return CodeLanguage.shebangProgram(text(n)) ?? '';
      case 'literalHead':
        final firstLine = text(n).split('\n').first;
        return _literal.verbalize(firstLine.length > 40 ? firstLine.substring(0, 40) : firstLine);
      default:
        return '';
    }
  }

  static final RegExp _quoted = RegExp(r'''^[rRbBuUfF]{0,2}("""|\'\'\'|"|\')([\s\S]*?)\1$''');
  static final RegExp _manySpaces = RegExp(r'\s+');

  /// Conteúdo de um literal de texto, sem prefixo (`f`, `r`, `b`...) nem aspas
  /// (simples, duplas ou triplas), com espaços colapsados e limitado a 80
  /// caracteres. Vazio vira "vazio".
  String _strValue(String t) {
    if (t.length < 2) return t;
    final m = _quoted.firstMatch(t);
    var inner = (m != null ? m.group(2)! : t.substring(1, t.length - 1)).replaceAll(_manySpaces, ' ').trim();
    if (inner.isEmpty) return 'vazio';
    if (inner.length > 80) inner = '${inner.substring(0, 80).trimRight()}…';
    return inner;
  }
}
