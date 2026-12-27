import 'package:acessilia_app/src/rfw/acessilia_local_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// Regressão da Etapa 7 (Orca/AT-SPI no app Linux real): botões só
/// de ícone com `tooltip` apareciam na árvore AT-SPI como
/// `push button ''` — o Orca anunciava só "botão". O nome tem de
/// estar no `label` da semântica, não só no tooltip.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('NamedIconButton: um nó, com label e tooltip iguais', (
    WidgetTester tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NamedIconButton(
            name: 'Recarregar tela (F5)',
            icon: const Icon(Icons.refresh),
            onPressed: () => taps++,
          ),
        ),
      ),
    );
    final node = exactAnnouncement(tester, 'Recarregar tela (F5)');
    expect(node.flagsCollection.isButton, isTrue);
    // Tooltip visual continua no IconButton; o nome do nó é o label.
    expectInteractiveLabelled(tester, 'NamedIconButton');
    await tester.tap(find.byType(IconButton));
    expect(taps, 1);
  });

  testWidgets('home: ações da AppBar têm label, não só tooltip', (
    WidgetTester tester,
  ) async {
    await pumpScreenPage(tester, 'home');
    expect(exactAnnouncement(tester, 'Atalhos de teclado (Alt+H)'), isNotNull);
    expect(exactAnnouncement(tester, 'Recarregar tela (F5)'), isNotNull);
    expectInteractiveLabelled(tester, 'home Etapa 7');
  });

  testWidgets('login: mostrar senha tem label', (WidgetTester tester) async {
    await pumpScreenPage(tester, 'login');
    expect(exactAnnouncement(tester, 'Mostrar senha'), isNotNull);
    expectInteractiveLabelled(tester, 'login Etapa 7');
    await tester.tap(find.byTooltip('Mostrar senha'));
    await tester.pumpAndSettle();
    expect(exactAnnouncement(tester, 'Ocultar senha'), isNotNull);
  });
}
