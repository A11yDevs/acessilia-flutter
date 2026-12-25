import 'package:acessilia_app/main.dart';
import 'package:acessilia_app/src/presentation/accessibility_preferences.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// P1/P2 do cliente (5º re-julgamento): mostrar senha e esqueci minha
/// senha no login (consistente com a web), preferências em telas
/// profundas autenticadas, metadado com fontSize explícito respeitando
/// a preferência de tamanho, contagem de lista anunciada e opção de
/// desligar atalhos de tecla única (WCAG 2.1.4).
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('login: mostrar/ocultar senha alterna obscureText e rótulo', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    await pumpScreenPage(tester, 'login');

    TextField passwordField() => tester
        .widgetList<TextField>(find.byType(TextField))
        .firstWhere(
          (TextField f) =>
              f.decoration?.labelText?.contains('Senha') ?? false,
        );

    expect(passwordField().obscureText, isTrue);
    expect(find.byTooltip('Mostrar senha'), findsOneWidget);

    await tester.tap(find.byTooltip('Mostrar senha'));
    await tester.pumpAndSettle();
    expect(passwordField().obscureText, isFalse);
    expect(find.byTooltip('Ocultar senha'), findsOneWidget);

    await tester.tap(find.byTooltip('Ocultar senha'));
    await tester.pumpAndSettle();
    expect(passwordField().obscureText, isTrue);
  });

  testWidgets('login: esqueci minha senha explica a recuperação via '
      'administração, como na web', (WidgetTester tester) async {
    ensureSemantics(tester);
    await pumpScreenPage(tester, 'login');

    expect(find.text('Esqueci minha senha'), findsOneWidget);
    await tester.tap(find.text('Esqueci minha senha'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('recuperação de senha automática'),
      findsOneWidget,
    );
    expect(find.textContaining('senha temporária'), findsOneWidget);

    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('recuperação de senha automática'),
      findsNothing,
    );
  });

  testWidgets('tela profunda autenticada: preferências acessíveis, com '
      'interruptor de atalhos', (WidgetTester tester) async {
    ensureSemantics(tester);
    await pumpScreenPage(tester, 'materials');

    expect(find.text('Preferências de acessibilidade'), findsOneWidget);
    await tester.tap(find.text('Preferências de acessibilidade'));
    await tester.pumpAndSettle();

    expect(find.text('Atalhos de teclado'), findsOneWidget);
    final SwitchListTile shortcuts = tester
        .widgetList<SwitchListTile>(find.byType(SwitchListTile))
        .firstWhere(
          (SwitchListTile t) =>
              (t.title as Text?)?.data == 'Atalhos de teclado',
        );
    expect(shortcuts.value, isTrue);
  });

  testWidgets('lista: contagem de itens anunciada ao carregar', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    final List<String> announcements = captureAnnouncements(tester);
    await pumpScreenPage(tester, 'materials');

    expect(
      announcements.any((String a) => a.contains('2 itens na lista')),
      isTrue,
      reason: 'anúncios: $announcements',
    );
  });

  testWidgets('atalhos desligados: F5 não recarrega nem é interceptado', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    useTallViewport(tester);
    final List<String> announcements = captureAnnouncements(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: acessiliaTestTheme(platform: TargetPlatform.linux),
        home: RfwScreenPage(
          screenId: 'materials',
          repository: repositoryServingFixtures(),
          preferences: const AccessibilityPreferences(
            keyboardShortcutsEnabled: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    announcements.clear();

    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();

    expect(
      announcements.any((String a) => a.contains('Tela atualizada')),
      isFalse,
      reason: 'F5 recarregou com atalhos desligados: $announcements',
    );
    // Tooltip honesto: sem anunciar um atalho que não funciona.
    expect(find.byTooltip('Recarregar tela (F5)'), findsNothing);
    expect(find.byTooltip('Recarregar tela'), findsOneWidget);
  });

  testWidgets('tamanho da fonte: textScaler escala fontSize explícito '
      '(metadado de 12px)', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'fontSize': 28.0,
    });
    ensureSemantics(tester);
    useTallViewport(tester);
    await tester.pumpWidget(
      AcessiliaApp(repository: repositoryServingFixtures()),
    );
    await tester.pumpAndSettle();

    final BuildContext context = tester.element(find.byType(RfwScreenPage));
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    // 28/16 = 1,75: metadado de 12px vira 21px, não fica em 12.
    expect(scaler.scale(12), closeTo(21, 0.01));
    expect(scaler.scale(16), closeTo(28, 0.01));
  });
}
