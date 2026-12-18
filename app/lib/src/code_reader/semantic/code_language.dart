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
    this.interpreters = const <String>[],
    required this.grammar,
    required this.policy,
  });

  factory CodeLanguage.fromJson(Map<String, dynamic> json) => CodeLanguage(
        id: json['id'] as String,
        name: json['name'] as String,
        extensions: ((json['extensions'] as List<dynamic>?) ?? const <dynamic>[]).cast<String>(),
        interpreters: ((json['interpreters'] as List<dynamic>?) ?? const <dynamic>[]).cast<String>(),
        grammar: json['grammar'] as String,
        policy: NavigationPolicy.fromLanguageJson(json),
      );

  /// Identificador: nome do símbolo `tree_sitter_<id>` e do `.wasm`.
  final String id;

  /// Nome para exibir e falar ("Python").
  final String name;

  /// Extensões de arquivo, com ponto e minúsculas (`.py`).
  final List<String> extensions;

  /// Programas que aparecem no shebang (`#!/usr/bin/env python3`), sem
  /// caminho. Versões no fim do nome (`python3.11`) também valem.
  final List<String> interpreters;

  /// Nome da gramática Tree-sitter (`tree-sitter-python`).
  final String grammar;

  final NavigationPolicy policy;

  /// Linguagens embutidas, na ordem em que aparecem no seletor.
  static const List<String> builtInIds = <String>['javascript', 'python', 'java'];

  /// Linguagem usada quando nada indica outra.
  static const String defaultId = 'javascript';

  static String assetPath(String id) => 'assets/code_reader/languages/$id.json';

  /// Descobre a linguagem pelo nome do arquivo e, se ele não resolver, pela
  /// primeira linha do código (shebang). Devolve `null` quando nada indica.
  ///
  /// `calcular.PY` acha Python; um arquivo sem extensão que começa com
  /// `#!/usr/bin/env python3` também.
  static CodeLanguage? detect(Iterable<CodeLanguage> languages, String fileName, {String? source}) =>
      _byExtension(languages, fileName) ?? (source == null ? null : _byShebang(languages, source));

  static CodeLanguage? _byExtension(Iterable<CodeLanguage> languages, String fileName) {
    // Só o último segmento do caminho conta (pastas podem ter ponto no nome).
    final base = fileName.split(RegExp(r'[/\\]')).last;
    final dot = base.lastIndexOf('.');
    if (dot < 0) return null;
    final ext = base.substring(dot).toLowerCase();
    for (final l in languages) {
      if (l.extensions.contains(ext)) return l;
    }
    return null;
  }

  static final RegExp _versionSuffix = RegExp(r'[\d.]+$');

  /// Programa indicado pelo shebang: `#!/usr/bin/python3` -> `python3`;
  /// `#!/usr/bin/env -S node --flag` -> `node`. `null` sem shebang.
  static String? shebangProgram(String source) {
    var text = source.startsWith('\uFEFF') ? source.substring(1) : source;
    if (!text.startsWith('#!')) return null;
    final newline = text.indexOf('\n');
    text = (newline < 0 ? text.substring(2) : text.substring(2, newline)).trim();
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return null;
    var i = 0;
    if (_basename(words[0]) == 'env') {
      i = 1;
      // Pula opções do env (`-S`, `-i`) e atribuições (`NODE_ENV=prod`).
      while (i < words.length && (words[i].startsWith('-') || words[i].contains('='))) {
        i++;
      }
    }
    return i < words.length ? _basename(words[i]) : null;
  }

  static String _basename(String path) => path.split('/').last;

  static CodeLanguage? _byShebang(Iterable<CodeLanguage> languages, String source) {
    final program = shebangProgram(source)?.toLowerCase();
    if (program == null) return null;
    final bare = program.replaceFirst(_versionSuffix, '');
    for (final l in languages) {
      if (l.interpreters.contains(program) || l.interpreters.contains(bare)) return l;
    }
    return null;
  }

  @override
  String toString() => 'CodeLanguage($id)';
}
