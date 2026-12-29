part of 'acessilia_local_widgets.dart';

// Parser de texto longo: classificação de títulos, fórmulas e níveis.
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

List<String> _normalizedWords(String value) => value
    .toLowerCase()
    .split(RegExp(r'[\s\-–—/]+'))
    .map(
      (word) => word.replaceAll(RegExp(r'^[^a-zà-öø-ÿ]+|[^a-zà-öø-ÿ]+$'), ''),
    )
    .where((word) => word.isNotEmpty)
    .toList();

/// Past/conditional finite-verb shapes a lexicon cannot list whole
/// ("entregaram", "apresentava", "respondeu", "calculamos").
bool _looksLikeFiniteVerb(String word) {
  const exceptions = {
    'secretaria',
    'padaria',
    'livraria',
    'papelaria',
    'marcenaria',
    'oitava',
    'escrava',
    'museu',
    'programa',
    'programas',
  };
  if (exceptions.contains(word)) return false;
  if (word.length >= 6 &&
      (word.endsWith('aram') ||
          word.endsWith('eram') ||
          word.endsWith('iram'))) {
    return true;
  }
  if (word.length >= 7 && (word.endsWith('ava') || word.endsWith('avam'))) {
    return true;
  }
  if (word.length >= 6 && word.endsWith('ou')) return true;
  if (word.length >= 7 && word.endsWith('eu')) return true;
  if (word.length >= 6 && word.endsWith('iu')) return true;
  if (word.length >= 6 && (word.endsWith('amos') || word.endsWith('emos'))) {
    return true;
  }
  if (word.length >= 8 &&
      (word.endsWith('aria') ||
          word.endsWith('eriam') ||
          word.endsWith('iria'))) {
    return true;
  }
  return false;
}

/// Whether [remainder] (the part after "Capítulo 1:" / "1.2", or a
/// whole all-caps line) reads as a title rather than a sentence or
/// instruction: few words, no sentence punctuation, no finite-verb
/// or imperative marker. Commas, an internal colon and a trailing
/// question mark are title punctuation, not sentence punctuation:
/// "Limites, derivadas e integrais", "Funções: definição e
/// exemplos" and "O que é um limite?" are titles. A comma opening
/// a clause (", que…", ", pois…"), an instruction label
/// ("Atenção: …"), an exercise item ("Exercício 1: …") and a
/// quantity phrase ("Dois milhões de pessoas") are not.
bool _isTitleLike(String remainder, {required int maxWords}) {
  final clean = remainder.trim();
  if (clean.isEmpty) return true;
  if (RegExp(r'[.!…;]').hasMatch(clean)) return false;
  final question = clean.endsWith('?');
  if ('?'.allMatches(clean).length > (question ? 1 : 0)) return false;
  if (clean.endsWith(',') || clean.endsWith(':')) return false;
  final words = clean.split(RegExp(r'\s+'));
  if (words.length > maxWords) return false;
  final normalized = _normalizedWords(clean);
  if (normalized.isEmpty) return false;
  // Copula/existential markers are allowed inside a question title
  // ("O que é um limite?", "Como funciona uma função?").
  const questionAllowed = {
    'é',
    'são',
    'foi',
    'foram',
    'era',
    'existe',
    'existem',
    'significa',
    'representa',
    'corresponde',
    'fica',
    'começa',
    'termina',
    'funciona',
    'vale',
  };
  for (final word in normalized) {
    if (_imperativeVerbs.contains(word)) return false;
    if (_looksLikeFiniteVerb(word)) return false;
    if (_sentenceMarkers.contains(word) &&
        !(question && questionAllowed.contains(word))) {
      return false;
    }
  }
  // Instruction label, with or without its colon.
  if (_instructionLabels.contains(normalized.first)) return false;
  if ((normalized.first == 'nota' ||
          normalized.first == 'observação' ||
          normalized.first == 'dica') &&
      RegExp(r'^\S+\s*:').hasMatch(clean)) {
    return false;
  }
  // Exercise item, not a section: "Exercício 1: …", "Questão 2: …",
  // "Exercícios: calcule…" (imperative already caught above).
  const exerciseWords = {
    'exercício',
    'exercícios',
    'questão',
    'questões',
    'atividade',
    'problema',
    'tarefa',
  };
  if (exerciseWords.contains(normalized.first) &&
      RegExp(r'\d').hasMatch(clean)) {
    return false;
  }
  // Quantity phrase: quantity word directly before a unit.
  for (var i = 0; i + 1 < normalized.length; i++) {
    if (_quantityWords.contains(normalized[i]) &&
        _quantityUnits.contains(normalized[i + 1])) {
      return false;
    }
  }
  // Comma opening a clause, not a list: "Limites, que são…".
  const clauseStarters = {
    'que',
    'onde',
    'quando',
    'pois',
    'porque',
    'mas',
    'porém',
    'contudo',
    'entretanto',
    'logo',
    'portanto',
    'embora',
    'se',
  };
  final rawWords = clean.split(RegExp(r'\s+'));
  for (var i = 0; i + 1 < rawWords.length; i++) {
    if (rawWords[i].endsWith(',')) {
      final next = _normalizedWords(rawWords[i + 1]);
      if (next.isNotEmpty && clauseStarters.contains(next.first)) {
        return false;
      }
    }
  }
  return true;
}

/// Whether a plain-text line is a formula (or a line of one), so a
/// multi-line formula keeps its line breaks as preformatted text
/// instead of being collapsed into a paragraph:
/// "f(x) = x² + 2x + 1", "x = 3.14", LaTeX math, "$$" fences.
///
/// A prose line that merely contains "=" or a backslash is NOT a
/// formula: "Amor = respeito e cuidado", "Nota final = dez pontos"
/// and "O comando \n separa as linhas" stay paragraphs. An
/// equation needs a mathy side (digit, variable, function, Greek
/// or operator structure); a verbal label is fine only against a
/// mathy other side ("área do círculo = π r²").
bool _isFormulaLine(String line) {
  final clean = line.trim();
  if (clean.isEmpty) return false;
  if (clean == r'$$' || clean == r'\[' || clean == r'\]') return true;
  // Windows path / prose backslash escape, never math.
  if (RegExp(r'^[A-Za-z]:\\').hasMatch(clean)) return false;

  final words = clean.split(RegExp(r'\s+'));
  const mathFunctions = {
    'sin',
    'cos',
    'tan',
    'tg',
    'log',
    'ln',
    'lim',
    'max',
    'min',
    'exp',
    'det',
    'sen',
  };
  bool isProseWord(String word) {
    final normalized = word.toLowerCase().replaceAll(
      RegExp(r'^[^a-zà-öø-ÿ]+|[^a-zà-öø-ÿ]+$'),
      '',
    );
    return normalized.length >= 3 && !mathFunctions.contains(normalized);
  }

  final proseWords = words.where(isProseWord).length;

  // LaTeX: only known math commands, and not embedded in a prose
  // sentence ("A fórmula \frac{a}{b} representa a razão…").
  final latexCommands = RegExp(r'\\([a-zA-Z]+)')
      .allMatches(clean)
      .map((m) => m.group(1)!.toLowerCase())
      .toList();
  if (latexCommands.isNotEmpty) {
    const mathCommands = {
      'alpha',
      'beta',
      'gamma',
      'delta',
      'epsilon',
      'theta',
      'lambda',
      'mu',
      'pi',
      'sigma',
      'phi',
      'omega',
      'frac',
      'sqrt',
      'sum',
      'prod',
      'int',
      'lim',
      'infty',
      'leq',
      'geq',
      'neq',
      'approx',
      'times',
      'cdot',
      'div',
      'pm',
      'rightarrow',
      'leftarrow',
      'leftrightarrow',
      'partial',
      'nabla',
      'in',
      'notin',
      'subset',
      'cup',
      'cap',
      'forall',
      'exists',
      'log',
      'ln',
      'sin',
      'cos',
      'tan',
      'exp',
      'max',
      'min',
      'det',
      'text',
      'mathrm',
      'mathbf',
      'left',
      'right',
      'begin',
      'end',
    };
    final allMath = latexCommands.every(mathCommands.contains);
    if (allMath && proseWords <= 2 && words.length <= 14) return true;
    if (!allMath) return false;
    // Math commands inside prose: fall through to the symbol rules
    // below, which will reject on prose density.
  }

  bool sideIsMathy(String side) {
    final s = side.trim();
    if (s.isEmpty) return false;
    if (RegExp(r'\d').hasMatch(s)) return true;
    if (RegExp(r'[π∞√∫∑∏≤≥≠≈±×÷→←↔^_²³α-ωΑ-Ω]').hasMatch(s)) return true;
    if (RegExp(r'\\[a-zA-Z]+').hasMatch(s)) return true;
    // Variable or function call: "x", "f(x)", "a+b", "mc".
    if (RegExp(r'^[A-Za-z](\s*\(.*\))?$').hasMatch(s)) return true;
    if (RegExp(r'^[A-Za-z]{1,3}\s*\(').hasMatch(s)) return true;
    if (RegExp(r'^[A-Za-z0-9\s+\-*/().,]+$').hasMatch(s) &&
        RegExp(r'[+\-*/()]').hasMatch(s) &&
        !s.split(RegExp(r'\s+')).any(isProseWord)) {
      return true;
    }
    return false;
  }

  final hasRelation = RegExp(r'[=<>≤≥≠≈]').hasMatch(clean);
  if (hasRelation) {
    if (words.length > 14 || proseWords > 3) return false;
    final sides = clean.split(RegExp(r'[=<>≤≥≠≈]+'));
    if (sides.length < 2) return false;
    final mathySides = sides.where(sideIsMathy).length;
    // Both sides verbal ("Amor = respeito") is prose; one mathy
    // side against a short verbal label is a formula.
    return mathySides >= 1 && sides.every((s) => s.trim().isNotEmpty);
  }

  final hasMathSymbol = RegExp(r'[√∫∑∏π∞±×÷→←↔^²³]').hasMatch(clean);
  if (hasMathSymbol &&
      words.length <= 12 &&
      proseWords <= 3 &&
      (RegExp(r'\d').hasMatch(clean) ||
          RegExp(r'(^|\s)[A-Za-z](\s|$|\(|²|³)').hasMatch(clean) ||
          RegExp(r'[π∞√∫∑∏]').hasMatch(clean))) {
    return true;
  }
  // Numeric table/matrix row: mostly digits and separators. A row
  // of years ("2024 2025 2026") is a list of years, not a matrix.
  if (RegExp(r'^[\d\s.,+\-*/()|]+$').hasMatch(clean) &&
      RegExp(r'\d').allMatches(clean).length >= 3) {
    final tokens = clean.split(RegExp(r'\s+'));
    final allYears = tokens.every((t) => RegExp(r'^(19|20)\d\d$').hasMatch(t));
    return !allYears;
  }
  return false;
}

bool _endsSentence(String line) =>
    RegExp(r'[.!?…]["”»)\]]*$').hasMatch(line.trim());

bool _startsUpperOrDigit(String line) =>
    RegExp(r'^\s*["“«(\[]?[A-ZÀ-ÖØ-Þ0-9]').hasMatch(line);

/// Nível de cabeçalho detectado numa linha de texto corrido (sem
/// blocos do servidor), ou 0. Conservador, espelhando
/// `plainTextHeadingLevel` do servidor: "Capítulo 1: …" exige
/// separador depois do número ("Capítulo 1 Limites…" e "Capítulo 1
/// aborda…" são parágrafo), numeração decimal exige título
/// capitalizado sem verbo/imperativo/unidade ("3.14 é uma
/// aproximação…", "2.5 Litros de água…", "1.2 Calcule o limite…"
/// são parágrafo) e caixa alta só curta e sem instrução/verbo/
/// quantidade ("INTRODUÇÃO AOS LIMITES"; "CALCULE O LIMITE DA
/// FUNÇÃO" e "DOIS MILHÕES DE PESSOAS" são parágrafo). Vírgula,
/// dois-pontos interno e "?" final são pontuação de título
/// ("Limites, derivadas e integrais", "O que é um limite?"). Os
/// níveis já nascem sob o título H2 da tela (3–6).
int _plainTextHeadingLevel(String line) {
  final clean = line.trim();
  final markdown = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(clean);
  if (markdown != null) {
    return (markdown.group(1)!.length + 2).clamp(3, 6);
  }
  if (clean.length > 160) return 0;
  if (RegExp(r'[.!…]$').hasMatch(clean)) return 0;
  final chapter = RegExp(
    r'^(cap[ií]tulo|unidade|parte|se[çc][ãa]o|aula|m[óo]dulo)\s+'
    r'(\d{1,3}|[ivxlcdm]+)\s*(?:[:.\-–—)]\s*(.+))?$',
    caseSensitive: false,
  ).firstMatch(clean);
  if (chapter != null) {
    final rest = chapter.group(3);
    if (rest == null || _isTitleLike(rest, maxWords: 10)) return 3;
    return 0;
  }
  final decimal = RegExp(r'^(\d{1,2}(?:\.\d{1,2}){1,3})[.)]?\s+(.+)$')
      .firstMatch(clean);
  if (decimal != null) {
    final rest = decimal.group(2)!.trim();
    final firstLetter = RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').firstMatch(rest);
    final startsCapitalised =
        firstLetter != null &&
        firstLetter.group(0) == firstLetter.group(0)!.toUpperCase() &&
        firstLetter.start <= 1;
    final normalized = _normalizedWords(rest);
    final firstWord = normalized.isEmpty ? '' : normalized.first;
    const valueStarters = {
      'de',
      'para',
      'em',
      'no',
      'na',
      'nos',
      'nas',
      'com',
      'por',
      'pelo',
      'pela',
      'pelos',
      'pelas',
      'ao',
      'à',
      'aos',
      'às',
      'do',
      'da',
      'dos',
      'das',
      'num',
      'numa',
      'sobre',
      'sob',
      'entre',
      'após',
      'antes',
      'durante',
      'desde',
      'até',
      'contra',
      'segundo',
      'conforme',
      'sem',
      'que',
      'se',
      'já',
      'ainda',
      'também',
      'apenas',
      'somente',
      'cerca',
      'aproximadamente',
      'quase',
      'mais',
      'menos',
      'muito',
      'pouco',
      'assim',
      'então',
      'depois',
      'agora',
      'hoje',
      'ontem',
      'amanhã',
      'isso',
      'isto',
      'esse',
      'essa',
      'este',
      'esta',
      'aquele',
      'aquela',
      'ele',
      'ela',
      'eles',
      'elas',
      'você',
      'vocês',
      'nós',
      'eu',
    };
    const interrogatives = {
      'como',
      'quando',
      'onde',
      'qual',
      'quais',
      'quem',
      'quanto',
      'quanta',
      'quantos',
      'quantas',
    };
    final question = rest.endsWith('?');
    if (startsCapitalised &&
        !_quantityUnits.contains(firstWord) &&
        !valueStarters.contains(firstWord) &&
        !(interrogatives.contains(firstWord) && !question) &&
        _isTitleLike(rest, maxWords: 9)) {
      return (decimal.group(1)!.split('.').length + 2).clamp(3, 6);
    }
    return 0;
  }
  final letters = clean.replaceAll(RegExp(r'[^A-Za-zÀ-ÖØ-öø-ÿ]'), '');
  final words = clean.split(RegExp(r'\s+'));
  if (clean.length <= 56 &&
      words.length <= 6 &&
      letters.length >= 8 &&
      letters == letters.toUpperCase() &&
      !RegExp(r'[.!…;=]').hasMatch(clean) &&
      !RegExp(r'\d').hasMatch(clean) &&
      _isTitleLike(clean.toLowerCase(), maxWords: 6)) {
    if (clean.endsWith('?')) {
      final normalized = _normalizedWords(clean);
      const interrogativeOpeners = {
        'como',
        'quando',
        'onde',
        'qual',
        'quais',
        'quem',
        'quanto',
        'quanta',
        'quantos',
        'quantas',
      };
      final opensInterrogative =
          normalized.isNotEmpty &&
          (interrogativeOpeners.contains(normalized.first) ||
              (normalized.length >= 2 &&
                  normalized.first == 'o' &&
                  normalized[1] == 'que') ||
              (normalized.length >= 2 &&
                  normalized.first == 'por' &&
                  normalized[1] == 'que'));
      if (!opensInterrogative) return 0;
    }
    return 3;
  }
  return 0;
}
