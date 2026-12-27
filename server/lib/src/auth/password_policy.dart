/// Política de senha da Acessília (etapa 11), aplicada em TODA
/// definição de senha: criação de usuário (admin e `/usuarios`),
/// edição/reset pelo admin e troca self-service.
///
/// Desenho (NIST SP 800-63B, sem regras de composição cegas):
/// * 10 a 128 caracteres — frase-senha longa é bem-vinda;
/// * abaixo de 16 caracteres, exige mistura (letra + número +
///   maiúscula ou símbolo), porque senha curta precisa de variedade;
/// * lista de senhas comuns/conhecidas recusada, incluindo a senha
///   de demonstração publicada — ela continua valendo só para as
///   contas demo existentes (intocadas), nunca para conta nova;
/// * senha não pode conter o trecho do e-mail antes do `@` nem o
///   nome da pessoa, nem ser um único caractere repetido;
/// * sem caracteres de controle; espaços internos são permitidos
///   (frase-senha), mas não só espaços nem nas pontas.
class PasswordPolicy {
  const PasswordPolicy();

  static const int minLength = 10;
  static const int maxLength = 128;
  static const int passphraseLength = 16;

  /// Texto curto da regra, para telas e mensagens de erro.
  static const String description =
      'Use pelo menos 10 caracteres, com letras, números e uma '
      'letra maiúscula ou símbolo — ou uma frase-senha de pelo '
      'menos 16 caracteres.';

  static const Set<String> _common = {
    'temp@123456',
    'senha12345',
    'senha123456',
    'password123',
    'password1234',
    'acessilia123',
    'acessilia2024',
    'acessilia2025',
    'acessilia2026',
    '1234567890',
    '12345678901',
    'qwerty12345',
    'admin12345',
    'administrador123',
    'ufg12345678',
    'mudar12345',
    'trocar12345',
    'bemvindo123',
    'welcome1234',
  };

  /// Erros de política em pt-BR (vazio = senha aceita). Nunca ecoa a
  /// senha recebida.
  List<String> validate(String password, {String? email, String? name}) {
    final errors = <String>[];
    final length = password.runes.length;
    if (length < minLength) {
      errors.add('A senha precisa ter pelo menos $minLength caracteres.');
    }
    if (length > maxLength) {
      errors.add('A senha pode ter no máximo $maxLength caracteres.');
    }
    if (password.trim() != password || password.trim().isEmpty) {
      errors.add('A senha não pode começar ou terminar com espaço.');
    }
    if (password.runes.any((r) => r < 0x20 || r == 0x7f)) {
      errors.add('A senha contém caracteres não permitidos.');
    }
    if (length >= minLength && length < passphraseLength) {
      final hasLetter = RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').hasMatch(password);
      final hasDigit = RegExp(r'[0-9]').hasMatch(password);
      final hasUpperOrSymbol =
          RegExp(r'[A-ZÀ-ÖØ-Þ]').hasMatch(password) ||
          RegExp(r'[^A-Za-zÀ-ÖØ-öø-ÿ0-9\s]').hasMatch(password);
      if (!hasLetter || !hasDigit || !hasUpperOrSymbol) {
        errors.add(
          'Senha com menos de $passphraseLength caracteres precisa '
          'misturar letras, números e uma letra maiúscula ou símbolo.',
        );
      }
    }
    final normalized = _normalize(password);
    if (_common.contains(password.toLowerCase()) ||
        _common.contains(normalized)) {
      errors.add('Essa senha é conhecida demais. Escolha outra, só sua.');
    }
    if (length > 0 && password.runes.toSet().length == 1) {
      errors.add('A senha não pode ser um único caractere repetido.');
    }
    final emailLocal = email?.split('@').first.trim().toLowerCase();
    if (emailLocal != null &&
        emailLocal.length >= 6 &&
        normalized.contains(_normalize(emailLocal))) {
      errors.add('A senha não pode conter o seu e-mail.');
    }
    final normalizedName = name == null ? '' : _normalize(name);
    if (normalizedName.length >= 5 && normalized.contains(normalizedName)) {
      errors.add('A senha não pode conter o seu nome.');
    }
    return errors;
  }

  bool isAcceptable(String password, {String? email, String? name}) =>
      validate(password, email: email, name: name).isEmpty;

  static String _normalize(String value) {
    const accents = {
      'á': 'a',
      'à': 'a',
      'â': 'a',
      'ã': 'a',
      'ä': 'a',
      'é': 'e',
      'è': 'e',
      'ê': 'e',
      'ë': 'e',
      'í': 'i',
      'ì': 'i',
      'î': 'i',
      'ï': 'i',
      'ó': 'o',
      'ò': 'o',
      'ô': 'o',
      'õ': 'o',
      'ö': 'o',
      'ú': 'u',
      'ù': 'u',
      'û': 'u',
      'ü': 'u',
      'ç': 'c',
      'ñ': 'n',
    };
    final buffer = StringBuffer();
    for (final rune in value.toLowerCase().runes) {
      final char = String.fromCharCode(rune);
      buffer.write(accents[char] ?? char);
    }
    return buffer.toString().replaceAll(RegExp(r'[^a-z0-9]'), '');
  }
}
