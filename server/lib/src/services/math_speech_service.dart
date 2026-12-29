/// Verbalização de matemática em pt-BR (etapa 13).
///
/// O detalhe do material mostrava a fórmula só na forma escrita
/// (`\frac{a}{b}`, `x² + 2x + 1`), que o leitor de tela lê símbolo a
/// símbolo ou pula. [MathSpeech.verbalize] transforma LaTeX e
/// notação unicode na leitura falada em português ("a sobre b",
/// "x ao quadrado mais 2 vezes x mais 1"), sem inventar conteúdo:
/// comando desconhecido vira o próprio nome, nunca some em silêncio.
///
/// [MathSpeech.isFormulaLine] decide se uma linha do documento
/// processado é fórmula (e não prosa com "=" ou código), com o
/// mesmo cuidado do classificador de blocos: "Amor = respeito e
/// cuidado" e `x = calcular(y);` não são matemática verbalizável.
class MathSpeech {
  const MathSpeech();

  static const Map<String, String> _greek = <String, String>{
    'alpha': 'alfa',
    'beta': 'beta',
    'gamma': 'gama',
    'delta': 'delta',
    'epsilon': 'épsilon',
    'varepsilon': 'épsilon',
    'zeta': 'zeta',
    'eta': 'eta',
    'theta': 'teta',
    'vartheta': 'teta',
    'iota': 'iota',
    'kappa': 'capa',
    'lambda': 'lambda',
    'mu': 'mi',
    'nu': 'ni',
    'xi': 'csi',
    'pi': 'pi',
    'rho': 'rô',
    'sigma': 'sigma',
    'tau': 'tau',
    'upsilon': 'ípsilon',
    'phi': 'fi',
    'varphi': 'fi',
    'chi': 'qui',
    'psi': 'psi',
    'omega': 'ômega',
    'Gamma': 'gama maiúsculo',
    'Delta': 'delta maiúsculo',
    'Theta': 'teta maiúsculo',
    'Lambda': 'lambda maiúsculo',
    'Xi': 'csi maiúsculo',
    'Pi': 'pi maiúsculo',
    'Sigma': 'sigma maiúsculo',
    'Phi': 'fi maiúsculo',
    'Psi': 'psi maiúsculo',
    'Omega': 'ômega maiúsculo',
  };

  static const Map<String, String> _commands = <String, String>{
    'infty': 'infinito',
    'pm': 'mais ou menos',
    'mp': 'menos ou mais',
    'times': 'vezes',
    'cdot': 'vezes',
    'div': 'dividido por',
    'leq': 'menor ou igual a',
    'le': 'menor ou igual a',
    'geq': 'maior ou igual a',
    'ge': 'maior ou igual a',
    'neq': 'diferente de',
    'ne': 'diferente de',
    'approx': 'aproximadamente igual a',
    'equiv': 'idêntico a',
    'cong': 'congruente a',
    'propto': 'proporcional a',
    'in': 'pertence a',
    'notin': 'não pertence a',
    'subset': 'está contido em',
    'subseteq': 'está contido ou é igual a',
    'supset': 'contém',
    'supseteq': 'contém ou é igual a',
    'cup': 'união',
    'cap': 'interseção',
    'setminus': 'menos',
    'emptyset': 'conjunto vazio',
    'varnothing': 'conjunto vazio',
    'forall': 'para todo',
    'exists': 'existe',
    'nexists': 'não existe',
    'partial': 'derivada parcial',
    'nabla': 'nabla',
    'to': 'tende a',
    'rightarrow': 'seta para',
    'leftarrow': 'seta de',
    'leftrightarrow': 'seta nos dois sentidos',
    'Rightarrow': 'implica',
    'Leftarrow': 'é implicado por',
    'Leftrightarrow': 'se e somente se',
    'mapsto': 'mapeia para',
    'perp': 'perpendicular a',
    'parallel': 'paralelo a',
    'angle': 'ângulo',
    'degree': 'graus',
    'therefore': 'portanto',
    'because': 'porque',
    'ldots': 'reticências',
    'cdots': 'reticências',
    'dots': 'reticências',
    'prime': 'linha',
    'circ': 'composta com',
    'ast': 'asterisco',
    'star': 'estrela',
    'oplus': 'soma direta',
    'otimes': 'produto tensorial',
    'sim': 'semelhante a',
    'simeq': 'aproximadamente igual a',
    'll': 'muito menor que',
    'gg': 'muito maior que',
    'mid': 'divide',
    'nmid': 'não divide',
    'land': 'e',
    'lor': 'ou',
    'neg': 'não',
    'lnot': 'não',
  };

  static const Map<String, String> _functions = <String, String>{
    'sin': 'seno',
    'sen': 'seno',
    'cos': 'cosseno',
    'tan': 'tangente',
    'tg': 'tangente',
    'cot': 'cotangente',
    'sec': 'secante',
    'csc': 'cossecante',
    'arcsin': 'arco seno',
    'arccos': 'arco cosseno',
    'arctan': 'arco tangente',
    'sinh': 'seno hiperbólico',
    'cosh': 'cosseno hiperbólico',
    'tanh': 'tangente hiperbólica',
    'log': 'logaritmo',
    'ln': 'logaritmo natural',
    'exp': 'exponencial',
    'det': 'determinante',
    'max': 'máximo',
    'min': 'mínimo',
    'sup': 'supremo',
    'inf': 'ínfimo',
    'lim': 'limite',
    'gcd': 'máximo divisor comum',
    'mdc': 'máximo divisor comum',
    'mmc': 'mínimo múltiplo comum',
  };

  static const Map<String, String> _symbols = <String, String>{
    '=': 'igual a',
    '≠': 'diferente de',
    '≤': 'menor ou igual a',
    '≥': 'maior ou igual a',
    '<': 'menor que',
    '>': 'maior que',
    '+': 'mais',
    '−': 'menos',
    '–': 'menos',
    '×': 'vezes',
    '·': 'vezes',
    '÷': 'dividido por',
    '±': 'mais ou menos',
    '∓': 'menos ou mais',
    '≈': 'aproximadamente igual a',
    '≡': 'idêntico a',
    '≅': 'congruente a',
    '∝': 'proporcional a',
    '∈': 'pertence a',
    '∉': 'não pertence a',
    '⊂': 'está contido em',
    '⊆': 'está contido ou é igual a',
    '⊃': 'contém',
    '⊇': 'contém ou é igual a',
    '∪': 'união',
    '∩': 'interseção',
    '∅': 'conjunto vazio',
    '∀': 'para todo',
    '∃': 'existe',
    '∄': 'não existe',
    '∞': 'infinito',
    'π': 'pi',
    '∂': 'derivada parcial',
    '∇': 'nabla',
    '→': 'tende a',
    '←': 'seta de',
    '↔': 'seta nos dois sentidos',
    '⇒': 'implica',
    '⇐': 'é implicado por',
    '⇔': 'se e somente se',
    '⊥': 'perpendicular a',
    '∥': 'paralelo a',
    '∠': 'ângulo',
    '°': 'graus',
    '∴': 'portanto',
    '∵': 'porque',
    '∑': 'somatório',
    '∏': 'produtório',
    '∫': 'integral',
    '∮': 'integral de linha',
    'α': 'alfa',
    'β': 'beta',
    'γ': 'gama',
    'δ': 'delta',
    'ε': 'épsilon',
    'ζ': 'zeta',
    'η': 'eta',
    'θ': 'teta',
    'ι': 'iota',
    'κ': 'capa',
    'λ': 'lambda',
    'μ': 'mi',
    'ν': 'ni',
    'ξ': 'csi',
    'ρ': 'rô',
    'σ': 'sigma',
    'τ': 'tau',
    'υ': 'ípsilon',
    'φ': 'fi',
    'χ': 'qui',
    'ψ': 'psi',
    'ω': 'ômega',
    'Γ': 'gama maiúsculo',
    'Δ': 'delta maiúsculo',
    'Θ': 'teta maiúsculo',
    'Λ': 'lambda maiúsculo',
    'Ξ': 'csi maiúsculo',
    'Π': 'pi maiúsculo',
    'Σ': 'sigma maiúsculo',
    'Φ': 'fi maiúsculo',
    'Ψ': 'psi maiúsculo',
    'Ω': 'ômega maiúsculo',
  };

  static const Map<String, String> _superscripts = <String, String>{
    '⁰': '0',
    '¹': '1',
    '²': '2',
    '³': '3',
    '⁴': '4',
    '⁵': '5',
    '⁶': '6',
    '⁷': '7',
    '⁸': '8',
    '⁹': '9',
    '⁻': '-',
    '⁺': '+',
    'ⁿ': 'n',
    'ⁱ': 'i',
  };

  static const Map<String, String> _subscripts = <String, String>{
    '₀': '0',
    '₁': '1',
    '₂': '2',
    '₃': '3',
    '₄': '4',
    '₅': '5',
    '₆': '6',
    '₇': '7',
    '₈': '8',
    '₉': '9',
    '₋': '-',
    '₊': '+',
    'ₐ': 'a',
    'ₑ': 'e',
    'ₕ': 'h',
    'ᵢ': 'i',
    'ⱼ': 'j',
    'ₖ': 'k',
    'ₗ': 'l',
    'ₘ': 'm',
    'ₙ': 'n',
    'ₒ': 'o',
    'ₚ': 'p',
    'ᵣ': 'r',
    'ₛ': 's',
    'ₜ': 't',
    'ᵤ': 'u',
    'ᵥ': 'v',
    'ₓ': 'x',
  };

  /// Leitura falada da fórmula em pt-BR. Entrada vazia -> vazio.
  String verbalize(String input) {
    var text = input.trim();
    if (text.isEmpty) return '';
    // Cercas de exibição/inline não são conteúdo.
    text = text
        .replaceAll(r'$$', ' ')
        .replaceAll(r'\[', ' ')
        .replaceAll(r'\]', ' ')
        .replaceAll(r'\(', ' ')
        .replaceAll(r'\)', ' ');
    if (text.startsWith(r'$') && text.endsWith(r'$') && text.length > 2) {
      text = text.substring(1, text.length - 1);
    }
    final parser = _MathParser(text);
    final spoken = parser.parseSequence();
    return spoken
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(' ,', ',')
        .replaceAll(' ;', ';')
        .trim();
  }

  /// A linha é uma fórmula verbalizável (não prosa, não código)?
  bool isFormulaLine(String line) {
    final clean = line.trim();
    if (clean.isEmpty || clean.length > 300) return false;
    if (clean == r'$$' || clean == r'\[' || clean == r'\]') return false;
    // Caminho Windows / escape de prosa nunca é matemática.
    if (RegExp(r'^[A-Za-z]:\\').hasMatch(clean)) return false;
    // Código: ponto e vírgula com palavra de código, seta de
    // função, comentário ou atribuição de chamada.
    if (RegExp(
      r'\b(return|function|class|import|def|print|var|final|const|let|if|for|while)\b',
    ).hasMatch(clean)) {
      return false;
    }
    if (clean.contains('=>') || clean.contains('//')) return false;
    if (clean.endsWith(';') && clean.contains('=')) return false;

    final words = clean.split(RegExp(r'\s+'));
    bool isProseWord(String word) {
      final normalized = word.toLowerCase().replaceAll(
        RegExp(r'^[^a-zà-öø-ÿ]+|[^a-zà-öø-ÿ]+$'),
        '',
      );
      return normalized.length >= 3 && !_functions.containsKey(normalized);
    }

    final proseWords = words.where(isProseWord).length;

    // LaTeX com comandos matemáticos conhecidos, fora de frase.
    final latexCommands = RegExp(
      r'\\([a-zA-Z]+)',
    ).allMatches(clean).map((m) => m.group(1)!).toList();
    if (latexCommands.isNotEmpty) {
      const mathCommands = <String>{
        'frac',
        'dfrac',
        'tfrac',
        'sqrt',
        'sum',
        'prod',
        'int',
        'lim',
        'binom',
        'overline',
        'hat',
        'vec',
        'text',
        'mathrm',
        'mathbf',
        'left',
        'right',
        'begin',
        'end',
      };
      final allMath = latexCommands.every(
        (c) =>
            mathCommands.contains(c) ||
            _greek.containsKey(c) ||
            _commands.containsKey(c) ||
            _functions.containsKey(c),
      );
      if (!allMath) return false;
      return proseWords <= 3 && words.length <= 20;
    }
    // Cerca de fórmula sozinha na linha.
    if (clean.startsWith(r'$$') || clean.startsWith(r'\[')) return true;

    bool sideIsMathy(String side) {
      final s = side.trim();
      if (s.isEmpty) return false;
      if (RegExp(r'\d').hasMatch(s)) return true;
      if (RegExp(r'[π∞√∫∑∏≤≥≠≈±×÷→←↔^_²³α-ωΑ-Ω]').hasMatch(s)) {
        return true;
      }
      if (RegExp(r'^[A-Za-z](\s*\(.*\))?$').hasMatch(s)) return true;
      if (RegExp(r'^[A-Za-z]{1,3}\s*\(').hasMatch(s)) return true;
      if (RegExp(r'^[A-Za-z0-9\s+\-*/().,|]+$').hasMatch(s) &&
          RegExp(r'[+\-*/()]').hasMatch(s) &&
          !s.split(RegExp(r'\s+')).any(isProseWord)) {
        return true;
      }
      return false;
    }

    if (RegExp(r'[=<>≤≥≠≈]').hasMatch(clean)) {
      if (words.length > 16 || proseWords > 4) return false;
      final sides = clean.split(RegExp(r'[=<>≤≥≠≈]+'));
      if (sides.length < 2 || sides.any((s) => s.trim().isEmpty)) {
        return false;
      }
      // Os dois lados verbais ("Amor = respeito") é prosa; um lado
      // matemático contra rótulo verbal curto é fórmula.
      return sides.where(sideIsMathy).isNotEmpty;
    }

    final hasMathSymbol = RegExp(r'[√∫∑∏π∞±×÷→←↔^²³₀-₉]').hasMatch(clean);
    if (hasMathSymbol &&
        words.length <= 14 &&
        proseWords <= 3 &&
        !(proseWords >= 2 && RegExp(r'[.!?…]$').hasMatch(clean)) &&
        (RegExp(r'\d').hasMatch(clean) ||
            RegExp(r'(^|\s)[A-Za-z](\s|$|\(|²|³)').hasMatch(clean) ||
            RegExp(r'[π∞√∫∑∏]').hasMatch(clean))) {
      return true;
    }
    // Função sem relação: "f(x)", "sen(x) + cos(x)".
    if (RegExp(
          r'^[A-Za-z]{1,3}\s*\([^)]*\)(\s*[+\-*/]\s*\S+)*$',
        ).hasMatch(clean) &&
        proseWords == 0) {
      return true;
    }
    return false;
  }
}

/// Parser recursivo da fórmula: consome a entrada e emite a leitura.
/// Agrupamentos `{...}` são transparentes; estruturas com dois
/// argumentos (fração, binômio) e limites de somatório/integral/
/// limite têm leitura própria, porque "sobre"/"até" não saem de
/// substituição símbolo a símbolo.
class _MathParser {
  _MathParser(this.input);

  final String input;
  int _pos = 0;

  bool get _atEnd => _pos >= input.length;
  String get _peek => _atEnd ? '' : input[_pos];

  void _skipSpaces() {
    while (!_atEnd && RegExp(r'\s').hasMatch(_peek)) {
      _pos++;
    }
  }

  /// Lê até o fim (ou até `}`/`)`/`]` de fechamento, sem consumir).
  String parseSequence({bool stopAtPipe = false}) {
    final parts = <String>[];
    var previousWasOperand = false;
    var previousImplicitAfter = false;
    while (true) {
      _skipSpaces();
      if (_atEnd || _peek == '}' || _peek == ')' || _peek == ']') break;
      if (stopAtPipe && _peek == '|') break;
      final token = _parseToken(previousWasOperand: previousWasOperand);
      if (token.text.isEmpty) {
        // Token vazio operando = estrutura muda (\end, \quad,
        // espaçamento): só pula. Caractere não reconhecido:
        // avança para não travar e o mantém visível na leitura
        // em vez de engolir conteúdo.
        if (token.isOperand) continue;
        if (!_atEnd && _peek != '}' && _peek != ')' && _peek != ']') {
          parts.add(_peek);
          _pos++;
          previousWasOperand = false;
        }
        continue;
      }
      // Multiplicação implícita: "2x", ")(", "x y" em fórmula —
      // nunca entre palavras verbais ("área do círculo").
      if (previousImplicitAfter &&
          token.isOperand &&
          !token.startsWithOperator &&
          token.implicitBefore) {
        parts.add('vezes');
      }
      parts.add(token.text);
      previousWasOperand = token.isOperand;
      previousImplicitAfter = token.isOperand && token.implicitAfter;
    }
    return parts.join(' ');
  }

  _Token _parseToken({required bool previousWasOperand}) {
    _skipSpaces();
    if (_atEnd) return const _Token('');
    final char = _peek;

    // Ambiente LaTeX (cases, matrix...): linhas separadas por \\,
    // colunas por &. O nome do ambiente orienta a abertura.
    if (input.startsWith(r'\begin{', _pos)) {
      final close = input.indexOf('}', _pos);
      final env = close < 0 ? '' : input.substring(_pos + 7, close);
      _pos = close < 0 ? input.length : close + 1;
      final opening = switch (env) {
        'cases' => 'sistema:',
        'pmatrix' || 'bmatrix' || 'matrix' || 'array' => 'matriz:',
        _ => '',
      };
      return _Token(opening, isOperand: false);
    }
    if (input.startsWith(r'\end{', _pos)) {
      final close = input.indexOf('}', _pos);
      _pos = close < 0 ? input.length : close + 1;
      return const _Token('', isOperand: true);
    }
    if (input.startsWith(r'\\', _pos)) {
      _pos += 2;
      return const _Token(';', isOperand: false, startsWithOperator: true);
    }

    if (char == r'\') return _parseCommand();
    if (char == '{') {
      _pos++;
      final inner = parseSequence();
      if (_peek == '}') _pos++;
      return _Token(inner, isOperand: true);
    }
    if (char == '(' || char == '[') {
      final close = char == '(' ? ')' : ']';
      final openName = char == '(' ? 'abre parênteses' : 'abre colchete';
      final closeName = char == '(' ? 'fecha parênteses' : 'fecha colchete';
      _pos++;
      final inner = parseSequence();
      if (_peek == close) _pos++;
      return _Token('$openName $inner $closeName', isOperand: true);
    }
    if (char == '|') {
      // Módulo |...| quando há fechamento na mesma sequência.
      final closing = input.indexOf('|', _pos + 1);
      if (closing > _pos + 1) {
        _pos++;
        final inner = parseSequence(stopAtPipe: true);
        if (_peek == '|') _pos++;
        return _Token('módulo de $inner', isOperand: true);
      }
      _pos++;
      return const _Token(
        'tal que',
        isOperand: false,
        startsWithOperator: true,
      );
    }
    if (char == '^' || char == '_') {
      final isSuper = char == '^';
      _pos++;
      final argument = _parseArgument();
      return _Token(
        isSuper ? _powerText(argument) : 'subscrito $argument',
        isOperand: false,
        startsWithOperator: true,
      );
    }
    if (MathSpeech._superscripts.containsKey(char)) {
      final digits = StringBuffer();
      while (!_atEnd && MathSpeech._superscripts.containsKey(_peek)) {
        digits.write(MathSpeech._superscripts[_peek]);
        _pos++;
      }
      return _Token(
        _powerText(const MathSpeech().verbalize(digits.toString())),
        isOperand: false,
        startsWithOperator: true,
      );
    }
    if (MathSpeech._subscripts.containsKey(char)) {
      final digits = StringBuffer();
      while (!_atEnd && MathSpeech._subscripts.containsKey(_peek)) {
        digits.write(MathSpeech._subscripts[_peek]);
        _pos++;
      }
      return _Token(
        'subscrito ${digits.toString()}',
        isOperand: false,
        startsWithOperator: true,
      );
    }
    if (char == '√') {
      _pos++;
      final argument = _parseArgument();
      return _Token('raiz quadrada de $argument', isOperand: true);
    }
    if (RegExp(r'\d').hasMatch(char)) return _parseNumber();
    if (RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').hasMatch(char)) {
      return _parseWord(previousWasOperand: previousWasOperand);
    }
    if (char == '-') {
      _pos++;
      return const _Token('menos', isOperand: false, startsWithOperator: true);
    }
    if (char == '/') {
      _pos++;
      return const _Token('sobre', isOperand: false, startsWithOperator: true);
    }
    if (char == '*') {
      _pos++;
      return const _Token('vezes', isOperand: false, startsWithOperator: true);
    }
    if (char == '%') {
      _pos++;
      return const _Token(
        'por cento',
        isOperand: false,
        startsWithOperator: true,
      );
    }
    if (char == '!') {
      _pos++;
      // "!=" já virou símbolo próprio quando unicode; aqui é fatorial
      // (ou negação em "x != y", tratado abaixo).
      if (_peek == '=') {
        _pos++;
        return const _Token(
          'diferente de',
          isOperand: false,
          startsWithOperator: true,
        );
      }
      return const _Token(
        'fatorial',
        isOperand: false,
        startsWithOperator: true,
      );
    }
    if (char == '&') {
      _pos++;
      return const _Token(',', isOperand: false, startsWithOperator: true);
    }
    if (char == ';' || char == ':') {
      _pos++;
      return _Token(
        char == ';' ? ';' : 'tal que',
        isOperand: false,
        startsWithOperator: true,
      );
    }
    if (char == ',') {
      // Vírgula decimal já foi consumida no número; aqui é separador.
      _pos++;
      return const _Token(',', isOperand: false, startsWithOperator: true);
    }
    if (char == "'") {
      _pos++;
      return const _Token('linha', isOperand: false, startsWithOperator: true);
    }
    final symbol = MathSpeech._symbols[char];
    if (symbol != null) {
      _pos++;
      final isOperand = const {
        'infinito',
        'pi',
        'conjunto vazio',
      }.contains(symbol);
      return _Token(
        symbol,
        isOperand: isOperand,
        startsWithOperator: !isOperand,
      );
    }
    return const _Token('');
  }

  String _powerText(String exponent) {
    final clean = exponent.trim();
    if (clean == '2') return 'ao quadrado';
    if (clean == '3') return 'ao cubo';
    return 'elevado a $clean';
  }

  /// Argumento de comando/potência: `{...}`, comando, número ou
  /// uma letra só — como o LaTeX lê `x^2`, `\sqrt2`, `\frac12`.
  String _parseArgument() {
    _skipSpaces();
    if (_atEnd) return '';
    if (_peek == '{') {
      _pos++;
      final inner = parseSequence();
      if (_peek == '}') _pos++;
      return inner;
    }
    if (_peek == r'\') return _parseCommand().text;
    if (RegExp(r'\d').hasMatch(_peek)) {
      // Um dígito só: \frac12 é 1 sobre 2, não 12.
      final digit = _peek;
      _pos++;
      return digit;
    }
    if (RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').hasMatch(_peek)) {
      final letter = _peek;
      _pos++;
      return letter;
    }
    if (_peek == '-' || _peek == '+') {
      final sign = _peek == '-' ? 'menos' : 'mais';
      _pos++;
      return '$sign ${_parseArgument()}';
    }
    if (_peek == '(') {
      _pos++;
      final inner = parseSequence();
      if (_peek == ')') _pos++;
      return inner;
    }
    final token = _parseToken(previousWasOperand: false);
    return token.text;
  }

  _Token _parseCommand() {
    // \% \$ \{ \} e afins: o caractere escapado é o conteúdo.
    if (_pos + 1 < input.length &&
        !RegExp(r'[A-Za-z]').hasMatch(input[_pos + 1])) {
      final escaped = input[_pos + 1];
      _pos += 2;
      if (escaped == '%') {
        return const _Token(
          'por cento',
          isOperand: false,
          startsWithOperator: true,
        );
      }
      if (escaped == ',' || escaped == ';' || escaped == ' ') {
        return const _Token('', isOperand: true);
      }
      return _Token(escaped, isOperand: true);
    }
    final match = RegExp(r'\\([A-Za-z]+)').matchAsPrefix(input, _pos);
    if (match == null) {
      _pos++;
      return const _Token('');
    }
    final name = match.group(1)!;
    _pos = match.end;

    switch (name) {
      case 'frac':
      case 'dfrac':
      case 'tfrac':
        final numerator = _parseArgument();
        final denominator = _parseArgument();
        return _Token('$numerator sobre $denominator', isOperand: true);
      case 'binom':
        final n = _parseArgument();
        final k = _parseArgument();
        return _Token(
          'combinação de $n elementos tomados $k a $k',
          isOperand: true,
        );
      case 'sqrt':
        _skipSpaces();
        if (_peek == '[') {
          _pos++;
          final index = parseSequence();
          if (_peek == ']') _pos++;
          final radicand = _parseArgument();
          return _Token('raiz de índice $index de $radicand', isOperand: true);
        }
        return _Token('raiz quadrada de ${_parseArgument()}', isOperand: true);
      case 'lim':
        // \lim_{x \to 0} f(x): "limite, quando x tende a 0, de f de x"
        _skipSpaces();
        if (_peek == '_') {
          _pos++;
          final condition = _parseArgument();
          return _Token('limite, quando $condition, de', isOperand: false);
        }
        return const _Token('limite de', isOperand: false);
      case 'sum':
      case 'prod':
      case 'int':
      case 'oint':
        final label = switch (name) {
          'sum' => 'somatório',
          'prod' => 'produtório',
          'oint' => 'integral de linha',
          _ => 'integral',
        };
        return _Token(_boundedOperator(label), isOperand: false);
      case 'text':
      case 'mathrm':
      case 'mathbf':
      case 'mathit':
      case 'operatorname':
      case 'textbf':
      case 'textit':
        return _Token(_parseArgument(), isOperand: true);
      case 'overline':
        return _Token('${_parseArgument()} barra', isOperand: true);
      case 'hat':
        return _Token('${_parseArgument()} chapéu', isOperand: true);
      case 'tilde':
        return _Token('${_parseArgument()} til', isOperand: true);
      case 'dot':
        return _Token('${_parseArgument()} ponto', isOperand: true);
      case 'vec':
        return _Token('vetor ${_parseArgument()}', isOperand: true);
      case 'left':
      case 'right':
      case 'big':
      case 'Big':
      case 'bigg':
      case 'Bigg':
        // Tamanho do delimitador não se fala; o delimitador, sim.
        _skipSpaces();
        if (!_atEnd && '()[]|'.contains(_peek)) {
          return _parseToken(previousWasOperand: false);
        }
        if (_peek == '.') _pos++;
        return const _Token('', isOperand: true);
      case 'quad':
      case 'qquad':
      case 'displaystyle':
        return const _Token('', isOperand: true);
    }

    final greek = MathSpeech._greek[name];
    if (greek != null) return _Token(greek, isOperand: true);
    final command = MathSpeech._commands[name];
    if (command != null) {
      final isOperand = const {'infinito', 'conjunto vazio'}.contains(command);
      return _Token(
        command,
        isOperand: isOperand,
        startsWithOperator: !isOperand,
      );
    }
    final function = MathSpeech._functions[name];
    if (function != null) return _functionToken(function, name);
    // Comando desconhecido: fala o nome, não engole o conteúdo.
    return _Token(name, isOperand: true);
  }

  /// `\sum_{i=1}^{n}` / `\int_{a}^{b}` (ordem dos limites livre):
  /// "somatório de i igual a 1 até n de".
  String _boundedOperator(String label) {
    String? lower;
    String? upper;
    for (var i = 0; i < 2; i++) {
      _skipSpaces();
      if (_peek == '_') {
        _pos++;
        lower = _parseArgument();
      } else if (_peek == '^') {
        _pos++;
        upper = _parseArgument();
      } else {
        break;
      }
    }
    if (lower == null && upper == null) return '$label de';
    if (lower != null && upper != null) {
      return '$label de $lower até $upper de';
    }
    if (lower != null) return '$label de $lower de';
    return '$label até $upper de';
  }

  /// Função com argumento: `sen(x)`, `\log_2 x`, `log x`.
  _Token _functionToken(String spokenName, String rawName) {
    _skipSpaces();
    var prefix = spokenName;
    if (_peek == '_' && (rawName == 'log' || rawName == 'ln')) {
      _pos++;
      prefix = '$spokenName na base ${_parseArgument()}';
      _skipSpaces();
    } else if (_peek == '^') {
      // sen²(x): potência da função antes do argumento.
      _pos++;
      prefix = '$spokenName ${_powerText(_parseArgument())}';
      _skipSpaces();
    }
    if (_peek == '(') {
      _pos++;
      final inner = parseSequence();
      if (_peek == ')') _pos++;
      return _Token('$prefix de $inner', isOperand: true);
    }
    return _Token('$prefix de', isOperand: false);
  }

  _Token _parseWord({required bool previousWasOperand}) {
    final match = RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]+').matchAsPrefix(input, _pos)!;
    final word = match.group(0)!;
    _pos = match.end;
    final lower = word.toLowerCase();

    final function = MathSpeech._functions[lower];
    if (function != null && word.length > 1) {
      return _functionToken(function, lower);
    }
    // f(x): letra única seguida de parênteses é função aplicada —
    // exceto produto tipo n(n+1)/x(x-1), onde o parêntese tem
    // operação e a letra não é nome usual de função (f, g, h).
    _skipSpaces();
    if (word.length == 1 && _peek == '(') {
      final close = input.indexOf(')', _pos);
      final innerRaw = close < 0 ? '' : input.substring(_pos + 1, close);
      final isProduct =
          !'fgh'.contains(word.toLowerCase()) &&
          RegExp(r'[+\-*/=]').hasMatch(innerRaw);
      if (!isProduct) {
        _pos++;
        final inner = parseSequence();
        if (_peek == ')') _pos++;
        return _Token('$word de $inner', isOperand: true);
      }
      // Produto: devolve a variável; o parêntese vira próximo
      // token e a multiplicação implícita liga os dois.
      return _Token(word, isOperand: true);
    }
    // Diferencial "dx", "dy": lê "d x", não "d vezes x".
    if (RegExp(r'^d[xyztuvrs]$').hasMatch(word)) {
      return _Token('d ${word[1]}', isOperand: true);
    }
    // Letras grudadas ("xy", "ac") são produto de variáveis.
    if (word.length > 1 &&
        word == word.toLowerCase() &&
        !RegExp(r'[à-öø-ÿ]').hasMatch(word) &&
        word.length <= 3 &&
        RegExp(r'^[a-z]+$').hasMatch(word) &&
        _looksLikeVariables(word)) {
      return _Token(word.split('').join(' vezes '), isOperand: true);
    }
    // Palavra verbal ("área", "círculo"): fala como está e não
    // dispara multiplicação implícita com os vizinhos.
    if (word.length > 1) {
      return _Token(
        word,
        isOperand: true,
        implicitBefore: false,
        implicitAfter: false,
      );
    }
    return _Token(word, isOperand: true);
  }

  bool _looksLikeVariables(String word) {
    // "xy", "abc" em fórmula são variáveis; palavras portuguesas
    // curtas ("de", "se", "ao") não são.
    const portuguese = <String>{
      'de',
      'do',
      'da',
      'dos',
      'das',
      'se',
      'ao',
      'aos',
      'ou',
      'em',
      'no',
      'na',
      'nos',
      'nas',
      'um',
      'uma',
      'por',
      'com',
      'sem',
      'que',
      'vez',
      'ser',
      'ter',
      'foi',
      'sao',
      'era',
    };
    return !portuguese.contains(word) && !RegExp(r'[aeiou]{2}').hasMatch(word);
  }

  _Token _parseNumber() {
    final match = RegExp(
      r'\d{1,3}(?:\.\d{3})+(?:,\d+)?|\d+(?:[.,]\d+)?',
    ).matchAsPrefix(input, _pos)!;
    var raw = match.group(0)!;
    _pos = match.end;
    // Milhar com ponto some; decimal vira "vírgula".
    if (RegExp(r'^\d{1,3}(\.\d{3})+').hasMatch(raw)) {
      raw = raw.replaceAll('.', '');
    }
    final spoken = raw.replaceAll(RegExp(r'[.,]'), ' vírgula ');
    return _Token(spoken, isOperand: true);
  }
}

class _Token {
  const _Token(
    this.text, {
    this.isOperand = false,
    this.startsWithOperator = false,
    this.implicitBefore = true,
    this.implicitAfter = true,
  });

  final String text;
  final bool isOperand;

  /// Operador/pós-fixo: não dispara multiplicação implícita antes.
  final bool startsWithOperator;

  /// Palavra verbal não participa de multiplicação implícita.
  final bool implicitBefore;
  final bool implicitAfter;
}
