import '../model/cst_node.dart';
import '../model/semantic_node.dart';
import '../speech/literal_verbalizer.dart';
import '../speech/rule_pack.dart';
import '../speech/speech_rule_engine.dart';
import 'navigation_policy.dart';

/// Converte a CST do Tree-sitter no JSON semântico navegável.
///
/// IDs são caminhos estáveis (`program/function_declaration:0/if_statement:0`):
/// segmento = papel ou tipo, mais o índice entre irmãos com a mesma chave.
/// Assim o foco e os nós expandidos sobrevivem a um reparse.
class SemanticSerializer {
  SemanticSerializer({
    required this.pack,
    this.policy = NavigationPolicy.javascript,
    String? language,
  })  : language = language ?? pack.language ?? 'javascript',
        engine = SpeechRuleEngine(pack, policy: policy),
        literal = LiteralVerbalizer(pack);

  final RulePack pack;
  final NavigationPolicy policy;
  final String language;
  final SpeechRuleEngine engine;
  final LiteralVerbalizer literal;

  SemanticDocument serialize(String source, CstNode root, {SpeechMode mode = SpeechMode.structural}) {
    engine.source = source;
    final lines = source.split('\n');
    var hasErrors = false;

    SemanticNode build(NavEntry entry, String? parentId, Map<String, int> keyCounts, String? parentType) {
      final c = entry.cst;
      final keyBase = entry.role ?? c.type;
      final n = keyCounts[keyBase] ?? 0;
      keyCounts[keyBase] = n + 1;
      final id = parentId == null ? c.type : '$parentId/$keyBase:$n';
      final rawCode = source.substring(c.range.startOffset, c.range.endOffset);

      final String summary;
      if (mode == SpeechMode.literal) {
        final line = c.range.start.line < lines.length ? lines[c.range.start.line] : '';
        final col = c.range.start.column.clamp(0, line.length);
        final before = line.substring(0, col);
        final first = rawCode.split('\n').first;
        summary = literal.summary(rawCode, firstLineWithIndent: before.trim().isEmpty ? before + first : first);
      } else {
        summary = engine.summary(c, SpeechContext(role: entry.role, parentType: parentType));
      }
      if (c.isError || c.isMissing) hasErrors = true;

      final counts = <String, int>{};
      final children = <SemanticNode>[
        for (final e in policy.navChildren(c)) build(e, id, counts, c.type),
      ];
      return SemanticNode(
        id: id,
        type: c.type,
        role: entry.role,
        speechSummary: summary,
        rawCode: rawCode,
        range: c.range,
        flags: NodeFlags(error: c.isError, missing: c.isMissing, grouped: entry.grouped),
        children: children,
      );
    }

    final rootNode = build(NavEntry(root, null), null, <String, int>{}, null);
    return SemanticDocument(
      language: language,
      grammar: 'tree-sitter-$language',
      locale: pack.locale,
      mode: mode,
      hasErrors: hasErrors,
      root: rootNode,
    );
  }
}
