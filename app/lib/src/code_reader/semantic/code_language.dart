import 'navigation_policy.dart';

/// Uma linguagem de programação suportada pelo leitor.
///
/// Vem de `assets/code_reader/languages/<id>.json`, o mesmo arquivo que a
/// referência em Node.js lê. Para acrescentar uma linguagem: gramática
/// Tree-sitter (WASM e biblioteca nativa), este arquivo e o pacote de regras
/// `rules/<locale>.<id>.json`.
class CodeLanguage {
  const CodeLanguage({
    required this.id,
    required this.name,
    required this.extensions,
    required this.grammar,
    required this.policy,
  });

  factory CodeLanguage.fromJson(Map<String, dynamic> json) => CodeLanguage(
        id: json['id'] as String,
        name: json['name'] as String,
        extensions: ((json['extensions'] as List<dynamic>?) ?? const <dynamic>[]).cast<String>(),
        grammar: json['grammar'] as String,
        policy: NavigationPolicy.fromLanguageJson(json),
      );

  /// Identificador: nome do símbolo `tree_sitter_<id>` e do `.wasm`.
  final String id;

  /// Nome para exibir e falar ("Python").
  final String name;

  /// Extensões de arquivo, com ponto e minúsculas (`.py`).
  final List<String> extensions;

  /// Nome da gramática Tree-sitter (`tree-sitter-python`).
  final String grammar;

  final NavigationPolicy policy;

  /// Linguagens embutidas, na ordem em que aparecem no seletor.
  static const List<String> builtInIds = <String>['javascript', 'python', 'java'];

  /// Linguagem usada quando nada indica outra.
  static const String defaultId = 'javascript';

  static String assetPath(String id) => 'assets/code_reader/languages/$id.json';

  /// Procura pela extensão de [fileName] (`calcular.PY` acha Python).
  static CodeLanguage? detect(Iterable<CodeLanguage> languages, String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0) return null;
    final ext = fileName.substring(dot).toLowerCase();
    for (final l in languages) {
      if (l.extensions.contains(ext)) return l;
    }
    return null;
  }

  @override
  String toString() => 'CodeLanguage($id)';
}
