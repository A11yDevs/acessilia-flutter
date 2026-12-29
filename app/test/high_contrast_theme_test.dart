import 'package:acessilia_app/src/presentation/high_contrast_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sdui_test_harness.dart';

double _ratio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (hi, lo) = la > lb ? (la, lb) : (lb, la);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  const none = <WidgetState>{};
  const focused = <WidgetState>{WidgetState.focused};

  for (final brightness in Brightness.values) {
    group('alto contraste, ${brightness.name}', () {
      final scheme = acessiliaColorScheme(
        brightness: brightness,
        highContrast: true,
      );
      final theme = acessiliaTestTheme(
        brightness: brightness,
        highContrast: true,
      );

      test('pares de texto e fundo têm 7:1 ou mais (WCAG AAA)', () {
        final pairs = <String, (Color, Color)>{
          'texto': (scheme.onSurface, scheme.surface),
          'texto secundário': (scheme.onSurfaceVariant, scheme.surface),
          'destaque': (scheme.primary, scheme.surface),
          'botão principal': (scheme.onPrimary, scheme.primary),
          'selecionado': (scheme.onPrimaryContainer, scheme.primaryContainer),
          'texto no selecionado': (scheme.onSurface, scheme.primaryContainer),
          'erro': (scheme.error, scheme.surface),
          'aviso de erro': (scheme.onErrorContainer, scheme.errorContainer),
          'aviso': (scheme.onSecondaryContainer, scheme.secondaryContainer),
          'mensagem': (scheme.onInverseSurface, scheme.inverseSurface),
          'ação da mensagem': (scheme.inversePrimary, scheme.inverseSurface),
          'borda': (scheme.outline, scheme.surface),
        };
        pairs.forEach((name, pair) {
          expect(
            _ratio(pair.$1, pair.$2),
            greaterThanOrEqualTo(7),
            reason: name,
          );
        });
      });

      test('as fontes seguem o alto contraste', () {
        expect(theme.textTheme.bodyMedium!.color, scheme.onSurface);
        expect(theme.textTheme.headlineMedium!.color, scheme.primary);
      });

      test('botão principal é preenchido e o foco nele aparece', () {
        final style = theme.elevatedButtonTheme.style!;
        expect(style.backgroundColor!.resolve(none), scheme.primary);
        expect(style.foregroundColor!.resolve(none), scheme.onPrimary);
        expect(style.backgroundColor!.resolve(focused), scheme.surface);
        expect(style.foregroundColor!.resolve(focused), scheme.primary);
        expect(style.side!.resolve(focused)!.width, 3);
      });

      test('botão secundário tem borda sem foco e outra com foco', () {
        final side = theme.outlinedButtonTheme.style!.side!;
        expect(side.resolve(none)!.color, scheme.outline);
        expect(side.resolve(focused)!.color, scheme.primary);
        expect(side.resolve(focused)!.width, 3);
      });
    });
  }
}
