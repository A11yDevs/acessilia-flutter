import '../model/cst_node.dart';

/// Um filho navegável encontrado na CST, já com o papel (campo) herdado.
class NavEntry {
  NavEntry(this.cst, this.role, {this.grouped = false});

  final CstNode cst;
  final String? role;
  bool grouped;
}

/// Decide quais nós da CST viram itens da árvore, por linguagem.
///
/// A fonte única é `assets/code_reader/languages/<linguagem>.json`, lida pelo
/// Node (`tool/code_reader/semantic_reference.mjs`) e por [NavigationPolicy.fromJson].
/// A constante [javascript] existe só por conveniência e é conferida contra o
/// JSON por um teste.
class NavigationPolicy {
  const NavigationPolicy({
    required this.transparent,
    required this.flattenBody,
    required this.leaf,
    required this.hiddenTypes,
    required this.hiddenFields,
    required this.skipIfEmpty,
    required this.singleDelegate,
    required this.listLike,
    required this.expressionTypes,
    this.flattenParents = const <String>{},
    this.alwaysHiddenFields = const <String, Set<String>>{},
    this.argumentLists = const <String>{},
    this.paramLists = const <String>{},
    this.passthrough = const <String>{},
    this.hiddenSimple = const <String>{},
  });

  factory NavigationPolicy.fromJson(Map<String, dynamic> json) {
    Set<String> set(String key) => ((json[key] as List<dynamic>?) ?? const <dynamic>[]).cast<String>().toSet();
    Map<String, Set<String>> map(String key) => ((json[key] as Map<String, dynamic>?) ?? const <String, dynamic>{})
        .map((k, v) => MapEntry(k, (v as List<dynamic>).cast<String>().toSet()));
    return NavigationPolicy(
      transparent: set('transparent'),
      flattenBody: set('flattenBody'),
      flattenParents: set('flattenParents'),
      leaf: set('leaf'),
      hiddenTypes: set('hiddenTypes'),
      hiddenFields: map('hiddenFields'),
      alwaysHiddenFields: map('alwaysHiddenFields'),
      skipIfEmpty: set('skipIfEmpty'),
      singleDelegate: set('singleDelegate'),
      listLike: set('listLike'),
      expressionTypes: set('expressionTypes'),
      argumentLists: set('argumentLists'),
      paramLists: set('paramLists'),
      passthrough: set('passthrough'),
      hiddenSimple: set('hiddenSimple'),
    );
  }

  /// Lê `languages/<linguagem>.json` (campo `policy`).
  factory NavigationPolicy.fromLanguageJson(Map<String, dynamic> languageJson) =>
      NavigationPolicy.fromJson(languageJson['policy'] as Map<String, dynamic>);

  /// Blocos achatados também fora do campo `body`, quando o pai está aqui
  /// (`except_clause` em Python, cujo bloco não tem nome de campo).
  final Set<String> flattenParents;

  /// Campos ocultos por tipo de pai, qualquer que seja o filho (ao contrário de
  /// [hiddenFields], que só oculta filhos simples).
  final Map<String, Set<String>> alwaysHiddenFields;

  /// Listas de argumentos de chamada: transparentes, e seus itens ganham o papel `argument`.
  final Set<String> argumentLists;

  /// Nós que são listas de parâmetros (cada filho nomeado é um parâmetro).
  final Set<String> paramLists;

  /// Tipos (além dos [leaf]) que também são "simples" a ponto de se ocultar um
  /// campo já dito no resumo, como o objeto chamado em `a.b()`.
  final Set<String> hiddenSimple;

  /// Nós cuja fala curta é a do primeiro filho (`else_clause` em JavaScript).
  final Set<String> passthrough;

  /// Nós que somem: seus filhos sobem um nível.
  final Set<String> transparent;

  /// Blocos achatados quando estão no campo `body` (as instruções sobem).
  final Set<String> flattenBody;

  /// Tipos sem filhos navegáveis.
  final Set<String> leaf;

  /// Tipos nunca navegáveis.
  final Set<String> hiddenTypes;

  /// Campos ocultos por tipo de pai (`*` vale para todos). Só se aplicam
  /// quando o filho é simples, porque a informação já está no resumo.
  final Map<String, Set<String>> hiddenFields;

  final Set<String> skipIfEmpty;

  /// Declarações cujo único declarador é "transparente" para templates.
  final Set<String> singleDelegate;

  /// Nós cujos filhos são uma lista (contagens `{count:...}`).
  final Set<String> listLike;

  /// Expressões: ganham "abre grupo / fecha grupo" ao redor de parênteses.
  final Set<String> expressionTypes;

  static const NavigationPolicy javascript = NavigationPolicy(
    transparent: <String>{'expression_statement', 'parenthesized_expression', 'else_clause', 'arguments', 'switch_body'},
    flattenBody: <String>{'statement_block', 'class_body'},
    leaf: <String>{
      'identifier', 'property_identifier', 'shorthand_property_identifier', 'private_property_identifier',
      'statement_identifier', 'number', 'string', 'template_string', 'regex', 'comment', 'true', 'false',
      'null', 'undefined', 'this', 'super',
    },
    hiddenTypes: <String>{'optional_chain'},
    hiddenFields: <String, Set<String>>{
      '*': <String>{'name', 'kind'},
      'call_expression': <String>{'function'},
      'new_expression': <String>{'constructor'},
    },
    skipIfEmpty: <String>{'formal_parameters'},
    singleDelegate: <String>{'lexical_declaration', 'variable_declaration'},
    listLike: <String>{
      'program', 'statement_block', 'class_body', 'formal_parameters', 'arguments', 'object', 'array', 'switch_body',
    },
    expressionTypes: <String>{
      'binary_expression', 'unary_expression', 'update_expression', 'member_expression', 'subscript_expression',
      'call_expression', 'ternary_expression', 'assignment_expression', 'augmented_assignment_expression',
      'await_expression', 'new_expression', 'spread_element',
    },
    argumentLists: <String>{'arguments'},
    paramLists: <String>{'formal_parameters'},
    passthrough: <String>{'else_clause'},
    hiddenSimple: <String>{'member_expression'},
  );

  bool _hiddenField(CstNode parent, CstNode child) {
    final field = child.fieldName;
    if (field == null) return false;
    if (alwaysHiddenFields[parent.type]?.contains(field) ?? false) return true;
    final specific = hiddenFields[parent.type];
    if (specific != null && specific.contains(field)) {
      return leaf.contains(child.type) || hiddenSimple.contains(child.type);
    }
    return (hiddenFields['*'] ?? const <String>{}).contains(field) && leaf.contains(child.type);
  }

  /// Filhos navegáveis de [cst], aplicando ocultação, transparência e achatamento.
  List<NavEntry> navChildren(CstNode cst, [String? inheritedRole]) {
    if (leaf.contains(cst.type)) return <NavEntry>[];
    final out = <NavEntry>[];
    final named = cst.namedChildren.toList();
    final declarators = named.where((x) => x.type == 'variable_declarator').length;
    for (final c in named) {
      if (_hiddenField(cst, c) || hiddenTypes.contains(c.type)) continue;
      final role = c.fieldName ?? inheritedRole;
      if (transparent.contains(c.type)) {
        final roleForKids = argumentLists.contains(c.type) ? 'argument' : role;
        final kids = navChildren(c, roleForKids);
        if (c.type == 'parenthesized_expression') {
          for (final k in kids) {
            k.grouped = true;
          }
        }
        out.addAll(kids);
      } else if (flattenBody.contains(c.type) && (c.fieldName == 'body' || flattenParents.contains(cst.type))) {
        out.addAll(navChildren(c));
      } else if (c.type == 'variable_declarator' && singleDelegate.contains(cst.type) && declarators == 1) {
        out.addAll(navChildren(c));
      } else if (skipIfEmpty.contains(c.type) && c.namedChildren.isEmpty) {
        continue;
      } else {
        out.add(NavEntry(c, c.fieldName ?? inheritedRole));
      }
    }
    return out;
  }
}
