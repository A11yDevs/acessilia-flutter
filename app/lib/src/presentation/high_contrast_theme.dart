import 'package:flutter/material.dart';

const Color _brandBlue = Color(0xFF0B57D0);

/// Cores do app. O teste de contraste das telas usa esta mesma função.
///
/// O alto contraste não usa `ColorScheme.highContrast*` do Flutter: no
/// escuro ele quase não muda nada (fundo quase igual, botões até um pouco
/// mais escuros) e o texto de erro fica em 2,7:1, abaixo da WCAG. Aqui o
/// texto é preto ou branco puro sobre o oposto, e uma única cor forte
/// (amarelo no escuro, azul no claro) marca título, ação e foco.
ColorScheme acessiliaColorScheme({
  required Brightness brightness,
  required bool highContrast,
}) {
  if (!highContrast) {
    return ColorScheme.fromSeed(seedColor: _brandBlue, brightness: brightness);
  }
  return brightness == Brightness.dark
      ? _scheme(
          brightness: brightness,
          background: Colors.black,
          text: Colors.white,
          accent: const Color(0xFFFFFF00),
          // Item selecionado: tom escuro do destaque, onde tanto o texto
          // branco quanto o amarelo continuam legíveis.
          selected: const Color(0xFF2B2B00),
          raised: const Color(0xFF1F1F1F),
          error: const Color(0xFFFFB4AB),
          errorBackground: const Color(0xFF400000),
          accentOnInverse: const Color(0xFF00148C),
        )
      : _scheme(
          brightness: brightness,
          background: Colors.white,
          text: Colors.black,
          accent: const Color(0xFF00148C),
          selected: const Color(0xFFDCE6FF),
          raised: const Color(0xFFF0F0F0),
          error: const Color(0xFF8C0009),
          errorBackground: const Color(0xFFFFE5E2),
          accentOnInverse: const Color(0xFFFFFF00),
        );
}

ColorScheme _scheme({
  required Brightness brightness,
  required Color background,
  required Color text,
  required Color accent,
  required Color selected,
  required Color raised,
  required Color error,
  required Color errorBackground,
  required Color accentOnInverse,
}) => ColorScheme(
  brightness: brightness,
  primary: accent,
  onPrimary: background,
  primaryContainer: selected,
  onPrimaryContainer: accent,
  secondary: accent,
  onSecondary: background,
  secondaryContainer: raised,
  onSecondaryContainer: text,
  tertiary: accent,
  onTertiary: background,
  tertiaryContainer: raised,
  onTertiaryContainer: text,
  error: error,
  onError: background,
  errorContainer: errorBackground,
  onErrorContainer: text,
  surface: background,
  onSurface: text,
  onSurfaceVariant: text,
  surfaceDim: background,
  surfaceBright: raised,
  surfaceContainerLowest: background,
  surfaceContainerLow: background,
  surfaceContainer: raised,
  surfaceContainerHigh: background,
  surfaceContainerHighest: raised,
  outline: text,
  outlineVariant: text,
  inverseSurface: text,
  onInverseSurface: background,
  inversePrimary: accentOnInverse,
  surfaceTint: Colors.transparent,
);

/// Completa o tema com o que as cores sozinhas não resolvem: a cor das
/// fontes (o tema de texto traz a dele e ignorava o alto contraste), botão
/// principal preenchido, e borda em botões, cartões e diálogos, que sem ela
/// somem no fundo liso.
ThemeData applyHighContrast(ThemeData base) {
  final scheme = base.colorScheme;
  final line = BorderSide(color: scheme.outline, width: 2);
  final text = base.textTheme.apply(
    bodyColor: scheme.onSurface,
    displayColor: scheme.onSurface,
  );
  TextStyle? heading(TextStyle? style) =>
      style?.copyWith(color: scheme.primary);

  // O estilo do app só define a borda de foco; sem foco, vale esta.
  ButtonStyle bordered(ButtonStyle? style, BorderSide unfocused) {
    final focused = style?.side;
    return (style ?? const ButtonStyle()).copyWith(
      side: WidgetStateProperty.resolveWith<BorderSide?>(
        (states) => focused?.resolve(states) ?? unfocused,
      ),
    );
  }

  Color disabledText() => scheme.onSurface.withValues(alpha: 0.62);

  return base.copyWith(
    // Lista suspensa aberta: um tom acima, para se separar da tela.
    canvasColor: scheme.surfaceContainer,
    textTheme: text.copyWith(
      headlineLarge: heading(text.headlineLarge),
      headlineMedium: heading(text.headlineMedium),
      headlineSmall: heading(text.headlineSmall),
    ),
    appBarTheme: base.appBarTheme.copyWith(shape: Border(bottom: line)),
    cardTheme: base.cardTheme.copyWith(
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        side: line,
      ),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(28)),
        side: line,
      ),
    ),
    // Botão principal: preenchido. Com foco ele inverte, porque a borda de
    // foco tem a mesma cor do preenchimento e não apareceria.
    elevatedButtonTheme: ElevatedButtonThemeData(
      style:
          bordered(
            base.elevatedButtonTheme.style,
            BorderSide(color: scheme.primary, width: 2),
          ).copyWith(
            backgroundColor: WidgetStateProperty.resolveWith<Color?>(
              (states) =>
                  states.contains(WidgetState.disabled) ||
                      states.contains(WidgetState.focused)
                  ? scheme.surface
                  : scheme.primary,
            ),
            foregroundColor: WidgetStateProperty.resolveWith<Color?>((states) {
              if (states.contains(WidgetState.disabled)) return disabledText();
              return states.contains(WidgetState.focused)
                  ? scheme.primary
                  : scheme.onPrimary;
            }),
          ),
    ),
    // Botão secundário: fundo da tela, texto e borda na cor do texto. O de
    // texto puro já se distingue pela cor de destaque.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: bordered(base.outlinedButtonTheme.style, line).copyWith(
        foregroundColor: WidgetStateProperty.resolveWith<Color?>(
          (states) => states.contains(WidgetState.disabled)
              ? disabledText()
              : scheme.onSurface,
        ),
      ),
    ),
    sliderTheme: base.sliderTheme.copyWith(inactiveTrackColor: disabledText()),
  );
}
