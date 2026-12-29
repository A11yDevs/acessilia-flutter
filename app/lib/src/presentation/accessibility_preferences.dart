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
    this.rulerFollowsMouse = true,
    this.contrastMode = 'normal',
    this.preferredDownloadFormat = 'HTML',
    this.keyboardShortcutsEnabled = true,
  });

  final bool highContrast;

  /// Tamanho base da fonte em px (12–28). Aplicado como fator do
  /// textScaler (não só do tema): texto com fontSize explícito da tela
  /// remota (ex.: metadado de 12px) também respeita a preferência.
  final double fontSize;

  /// Usa a fonte OpenDyslexic empacotada em `assets/fonts/`.
  final bool dyslexiaFont;

  /// Exibe a régua de leitura (overlay apenas visual, IgnorePointer:
  /// não bloqueia cliques; move por teclado e acompanha o foco).
  final bool readingRuler;

  /// A régua também acompanha o ponteiro do mouse. Desligada, só o
  /// teclado e o foco a movem. Preferência só local, como a dos atalhos
  /// (o servidor não tem esse campo no contrato).
  final bool rulerFollowsMouse;

  /// 'normal' ou 'high' (formato persistido no servidor).
  final String contrastMode;

  final String preferredDownloadFormat;

  /// Atalhos de tecla única/combinação do cliente (F5, F1, Alt+1,
  /// Alt+H, Alt+Seta, Alt+R da régua). Desligável nas preferências
  /// (WCAG 2.1.4): quem usa comando de voz ou outro software que
  /// conflita com essas teclas pode desativar; as mesmas ações
  /// continuam nos botões visíveis da AppBar. Preferência só local
  /// (o servidor não tem esse campo no contrato).
  final bool keyboardShortcutsEnabled;

  AccessibilityPreferences copyWith({
    bool? highContrast,
    double? fontSize,
    bool? dyslexiaFont,
    bool? readingRuler,
    bool? rulerFollowsMouse,
    String? contrastMode,
    String? preferredDownloadFormat,
    bool? keyboardShortcutsEnabled,
  }) {
    return AccessibilityPreferences(
      highContrast: highContrast ?? this.highContrast,
      fontSize: (fontSize ?? this.fontSize).clamp(12.0, 28.0),
      dyslexiaFont: dyslexiaFont ?? this.dyslexiaFont,
      readingRuler: readingRuler ?? this.readingRuler,
      rulerFollowsMouse: rulerFollowsMouse ?? this.rulerFollowsMouse,
      contrastMode: contrastMode ?? this.contrastMode,
      preferredDownloadFormat:
          preferredDownloadFormat ?? this.preferredDownloadFormat,
      keyboardShortcutsEnabled:
          keyboardShortcutsEnabled ?? this.keyboardShortcutsEnabled,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AccessibilityPreferences &&
      other.highContrast == highContrast &&
      other.fontSize == fontSize &&
      other.dyslexiaFont == dyslexiaFont &&
      other.readingRuler == readingRuler &&
      other.rulerFollowsMouse == rulerFollowsMouse &&
      other.contrastMode == contrastMode &&
      other.preferredDownloadFormat == preferredDownloadFormat &&
      other.keyboardShortcutsEnabled == keyboardShortcutsEnabled;

  @override
  int get hashCode => Object.hash(
        highContrast,
        fontSize,
        dyslexiaFont,
        readingRuler,
        rulerFollowsMouse,
        contrastMode,
        preferredDownloadFormat,
        keyboardShortcutsEnabled,
      );
}

/// Callback chamado sempre que uma preferência muda na interface, para
/// aplicação imediata (tempo real) e persistência local.
typedef AccessibilityPreferencesChanged = void Function(
  AccessibilityPreferences preferences,
);
