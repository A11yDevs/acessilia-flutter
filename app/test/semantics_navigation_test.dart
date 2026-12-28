import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// Navegação por teclado/leitor de tela na página real (AppBar +
/// skip link + conteúdo SDUI das fixtures geradas do servidor):
/// - skip link é a PRIMEIRA parada de Tab (antes dos botões da
///   AppBar), anunciado uma vez, e Enter leva ao conteúdo principal;
/// - Alt+1 equivale ao skip link;
/// - a página inteira tem exatamente UM H1 (AppBar + conteúdo não
///   podem ter um cada) e nenhum texto anunciado duas vezes;
/// - trocar de tela anuncia a tela nova ou move o foco para dentro
///   dela (nunca deixa o usuário cego sem saber que mudou).

Future<void> _pumpPage(WidgetTester tester, String screenId) async {
  useTallViewport(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.linux, useMaterial3: true),
      home: RfwScreenPage(
        screenId: screenId,
        repository: repositoryServingFixtures(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String? _focusedDebugLabel() => FocusManager.instance.primaryFocus?.debugLabel;

bool _focusInsideScreen(WidgetTester tester, String screenId) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  var inside = false;
  context.visitAncestorElements((Element element) {
    final widget = element.widget;
    if (widget is RfwScreenPage && widget.screenId == screenId) {
      inside = true;
      return false;
    }
    return true;
  });
  return inside;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('skip link é a primeira parada de Tab', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    await _pumpPage(tester, 'home');

    // A página pode focar o conteúdo ao carregar (troca de tela);
    // o que se assert aqui é a ORDEM de Tab a partir do topo.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    expect(
      _focusedDebugLabel(),
      'skip-link',
      reason:
          'primeiro Tab deveria cair no skip link '
          '("Ir para o conteúdo principal"), não nos botões da '
          'AppBar; foco atual: ${_focusedDebugLabel()}',
    );
    // Visível ao focar e anunciado uma única vez como botão acionável.
    expect(find.text('Ir para o conteúdo principal'), findsOneWidget);
    final skipLink = singleAnnouncement(tester, 'Ir para o conteúdo principal');
    expect(skipLink.flagsCollection.isButton, isTrue);
    expect(skipLink.hasAction(SemanticsAction.tap), isTrue);
  });

  testWidgets(
    'Enter no skip link leva ao conteúdo; Tab seguinte é do conteúdo',
    (WidgetTester tester) async {
      ensureSemantics(tester);
      await _pumpPage(tester, 'home');

      // Alcança o skip link por Tab (a posição exata é assertada no
      // teste anterior; aqui o que importa é o destino do Enter).
      for (var i = 0; i < 6 && _focusedDebugLabel() != 'skip-link'; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(_focusedDebugLabel(), 'skip-link');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        _focusedDebugLabel(),
        'conteudo-principal',
        reason: 'Enter no skip link deveria focar o conteúdo principal',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final context = FocusManager.instance.primaryFocus?.context;
      expect(context, isNotNull);
      var insideContentButton = false;
      var insideAppBarButton = false;
      context!.visitAncestorElements((Element element) {
        // Nome do tipo, não `is`: os botões da tela remota vêm do
        // core.material do RFW, que usa package:material_ui — outra
        // classe ElevatedButton, que não casa com o ElevatedButton
        // do package:flutter/material importado aqui.
        final type = element.widget.runtimeType.toString();
        if (type == 'ElevatedButton') insideContentButton = true;
        if (type == 'IconButton') insideAppBarButton = true;
        return true;
      });
      expect(
        insideContentButton && !insideAppBarButton,
        isTrue,
        reason:
            'depois do skip link, o Tab tem de ir ao primeiro '
            'interativo do conteúdo, não voltar para a AppBar',
      );
    },
  );

  testWidgets('Alt+1 foca o conteúdo principal', (WidgetTester tester) async {
    ensureSemantics(tester);
    await _pumpPage(tester, 'home');

    // A página pode focar o conteúdo ao carregar (troca de tela);
    // o que se assert aqui é a ORDEM de Tab a partir do topo.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();

    expect(_focusedDebugLabel(), 'conteudo-principal');
  });

  for (final screenId in <String>[
    'home',
    'login',
    'materials',
    'preferences',
  ]) {
    testWidgets('página $screenId: um único H1 e sem leitura duplicada', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      await _pumpPage(tester, screenId);

      expectSingleH1(tester, 'página $screenId');
      expectHeadersWellFormed(tester, 'página $screenId');
      expectNoDuplicateAnnouncements(tester, 'página $screenId');
      expectInteractiveLabelled(tester, 'página $screenId');
      expectIconsLabelled(tester, 'página $screenId');
    });
  }

  testWidgets('trocar de tela anuncia a nova tela ou foca dentro dela', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    final announcements = captureAnnouncements(tester);
    await _pumpPage(tester, 'home');
    announcements.clear();

    await tester.tap(find.text('Entrar na sua conta'));
    await tester.pumpAndSettle();

    // Chegou na tela de login de verdade.
    expect(find.text('Acesse sua conta'), findsOneWidget);

    final announced = announcements.any(
      (String a) =>
          a.toLowerCase().contains('entrar') ||
          a.toLowerCase().contains('acesse sua conta'),
    );
    final focusedInside =
        _focusInsideScreen(tester, 'login') &&
        _focusedDebugLabel() != 'skip-link';
    expect(
      announced || focusedInside,
      isTrue,
      reason:
          'ao trocar de tela, o leitor precisa ser avisado '
          '(SemanticsService.announce com o título) ou o foco '
          'precisa ir para dentro da tela nova; anúncios: '
          '$announcements, foco: ${_focusedDebugLabel()}',
    );

    // E a tela nova continua com um único H1.
    expectSingleH1(tester, 'página login após navegação');

    // O título da tela nova é falado no máximo uma vez somando canal
    // de anúncio + liveRegion (anunciar nos dois = fala duplicada).
    expect(
      speechCount(tester, announcements, 'Entrar na sua conta'),
      lessThanOrEqualTo(1),
      reason:
          'título da tela nova falado mais de uma vez; canal: '
          '$announcements; liveRegions: ${liveRegionLabels(tester)}',
    );
  });
}
