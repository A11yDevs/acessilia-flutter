import 'package:acessilia_app/main.dart';
import 'package:acessilia_app/src/presentation/accessibility_preferences.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// Preferência "Régua segue o mouse": ligada por padrão, desliga só o mouse
/// (a régua continua) e fica salva neste aparelho.
void main() {
  bool overlayFollowsMouse(WidgetTester tester) => tester
      .widget<ReadingRulerOverlay>(find.byType(ReadingRulerOverlay))
      .followMouse;

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      AcessiliaApp(repository: repositoryServingFixtures()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('ligada por padrão; desligar vale na hora e fica salvo', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'readingRuler': true,
    });
    await pumpApp(tester);
    expect(overlayFollowsMouse(tester), isTrue);

    final page = tester.widget<RfwScreenPage>(find.byType(RfwScreenPage));
    page.onPreferencesChanged!(
      page.preferences.copyWith(rulerFollowsMouse: false),
    );
    await tester.pumpAndSettle();

    final overlay = tester.widget<ReadingRulerOverlay>(
      find.byType(ReadingRulerOverlay),
    );
    expect(overlay.followMouse, isFalse);
    expect(overlay.enabled, isTrue, reason: 'só o mouse é desligado');
    final saved = await SharedPreferences.getInstance();
    expect(saved.getBool('rulerFollowsMouse'), isFalse);
  });

  testWidgets('escolha salva vale ao abrir o app de novo', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'readingRuler': true,
      'rulerFollowsMouse': false,
    });
    await pumpApp(tester);
    expect(overlayFollowsMouse(tester), isFalse);
  });

  testWidgets('o interruptor do diálogo muda só essa preferência', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    useTallViewport(tester);
    const before = AccessibilityPreferences(readingRuler: true);
    AccessibilityPreferences? changed;
    await tester.pumpWidget(
      MaterialApp(
        theme: acessiliaTestTheme(platform: TargetPlatform.linux),
        home: RfwScreenPage(
          screenId: 'home',
          repository: repositoryServingFixtures(),
          preferences: before,
          onPreferencesChanged: (next) => changed = next,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preferências de acessibilidade'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Régua segue o mouse'));
    await tester.pumpAndSettle();

    expect(changed, before.copyWith(rulerFollowsMouse: false));
    expect(changed, isNot(before));
  });
}
