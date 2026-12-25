/// Preferências de acessibilidade aplicadas em tempo real pelo cliente.
///
/// Qualquer tela (inclusive as telas remotas RFW) que altere uma destas
/// preferências deve reportar o conjunto completo via
/// [AccessibilityPreferencesChanged]; o [MaterialApp] reconstrói o tema, a
/// fonte, o tamanho do texto e a régua de leitura imediatamente, sem exigir
/// salvar no servidor nem reiniciar o aplicativo.
class AccessibilityPreferences {
  const AccessibilityPreferences({
    this.highContrast = false,
    this.fontSize = 16.0,
    this.dyslexiaFont = false,
    this.readingRuler = false,
    this.contrastMode = 'normal',
    this.preferredDownloadFormat = 'HTML',
  });

  final bool highContrast;

  /// Tamanho base da fonte em px (12–28). Aplicado como fator sobre o tema.
  final double fontSize;

  /// Usa a fonte OpenDyslexic empacotada em `assets/fonts/`.
  final bool dyslexiaFont;

  /// Exibe a régua de leitura (controlável por mouse, toque e teclado).
  final bool readingRuler;

  /// 'normal' ou 'high' (formato persistido no servidor).
  final String contrastMode;

  final String preferredDownloadFormat;

  AccessibilityPreferences copyWith({
    bool? highContrast,
    double? fontSize,
    bool? dyslexiaFont,
    bool? readingRuler,
    String? contrastMode,
    String? preferredDownloadFormat,
  }) {
    return AccessibilityPreferences(
      highContrast: highContrast ?? this.highContrast,
      fontSize: (fontSize ?? this.fontSize).clamp(12.0, 28.0),
      dyslexiaFont: dyslexiaFont ?? this.dyslexiaFont,
      readingRuler: readingRuler ?? this.readingRuler,
      contrastMode: contrastMode ?? this.contrastMode,
      preferredDownloadFormat:
          preferredDownloadFormat ?? this.preferredDownloadFormat,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AccessibilityPreferences &&
      other.highContrast == highContrast &&
      other.fontSize == fontSize &&
      other.dyslexiaFont == dyslexiaFont &&
      other.readingRuler == readingRuler &&
      other.contrastMode == contrastMode &&
      other.preferredDownloadFormat == preferredDownloadFormat;

  @override
  int get hashCode => Object.hash(
        highContrast,
        fontSize,
        dyslexiaFont,
        readingRuler,
        contrastMode,
        preferredDownloadFormat,
      );
}

/// Callback chamado sempre que uma preferência muda na interface, para
/// aplicação imediata (tempo real) e persistência local.
typedef AccessibilityPreferencesChanged = void Function(
  AccessibilityPreferences preferences,
);
