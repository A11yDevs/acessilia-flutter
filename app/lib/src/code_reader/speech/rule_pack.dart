import 'dart:convert';

/// Pacote de regras de fala de um idioma (`assets/code_reader/rules/<locale>.json`).
///
/// O mesmo arquivo é lido pela implementação de referência em Node.js
/// (`tool/code_reader/semantic_reference.mjs`), o que mantém Dart e referência
/// em sincronia. O servidor pode publicar pacotes novos por SDUI.
class RulePack {
  RulePack({
    required this.locale,
    required this.words,
    required this.roles,
    required this.labels,
    required this.operators,
    required this.punctuation,
    required this.rules,
    this.decimalSeparator = '.',
    this.maxInlineDepth = 4,
  });

  factory RulePack.fromJson(Map<String, dynamic> json) {
    Map<String, String> strMap(String key) =>
        (json[key] as Map<String, dynamic>? ?? const <String, dynamic>{})
            .map((k, v) => MapEntry(k, v as String));
    final rules = <SpeechRule>[];
    final rawRules = json['rules'] as List<dynamic>;
    for (var i = 0; i < rawRules.length; i++) {
      rules.add(SpeechRule.fromJson(rawRules[i] as Map<String, dynamic>, i));
    }
    return RulePack(
      locale: json['locale'] as String,
      decimalSeparator: (json['decimalSeparator'] as String?) ?? '.',
      maxInlineDepth: (json['maxInlineDepth'] as int?) ?? 4,
      words: strMap('words'),
      roles: strMap('roles'),
      labels: strMap('labels'),
      operators: strMap('operators'),
      punctuation: strMap('punctuation'),
      rules: rules,
    );
  }

  static RulePack parse(String jsonText) => RulePack.fromJson(jsonDecode(jsonText) as Map<String, dynamic>);

  /// Caminho do pacote embutido no app. A leitura do asset fica na camada de
  /// UI (`CodeNavigator`), para que este arquivo continue em Dart puro.
  static String assetPath(String locale) => 'assets/code_reader/rules/$locale.json';

  final String locale;
  final String decimalSeparator;
  final int maxInlineDepth;
  final Map<String, String> words;
  final Map<String, String> roles;
  final Map<String, String> labels;
  final Map<String, String> operators;
  final Map<String, String> punctuation;
  final List<SpeechRule> rules;

  String word(String key) => words[key] ?? key;
}

enum RuleContext { summary, inline }

/// Uma regra: tipos de nó + condições (`when`) + template.
class SpeechRule {
  SpeechRule({
    required this.id,
    required this.types,
    required this.context,
    required this.template,
    required this.order,
    this.when = const <String, Object?>{},
    this.priority = 0,
  });

  factory SpeechRule.fromJson(Map<String, dynamic> json, int order) => SpeechRule(
        id: json['id'] as String,
        types: (json['types'] as List<dynamic>).cast<String>().toSet(),
        context: json['context'] == 'inline' ? RuleContext.inline : RuleContext.summary,
        template: json['template'] as String,
        when: (json['when'] as Map<String, dynamic>?) ?? const <String, Object?>{},
        priority: (json['priority'] as int?) ?? 0,
        order: order,
      );

  final String id;
  final Set<String> types;
  final RuleContext context;
  final String template;
  final Map<String, Object?> when;
  final int priority;

  /// Posição no arquivo; desempata regras igualmente específicas.
  final int order;
}
