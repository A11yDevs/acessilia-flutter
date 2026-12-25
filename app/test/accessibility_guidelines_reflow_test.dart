import 'dart:convert';
import 'dart:io';

import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// Re-julgamento 65/100 — o que faltava provar:
///
/// - H1 ÚNICO na página completa (AppBar + conteúdo) em TODAS as 36
///   telas e em todos os estados servidos (ready/loading/error/
///   errorAnonymous/empty/listEmpty), mais erro de carga do cliente,
///   offline e diálogos (preferências e ajuda de teclado);
/// - contraste de texto (textContrastGuideline, WCAG) nas telas
///   principais na página completa, nos diálogos e no erro/offline
///   (o conteúdo de todas as variantes já é medido em
///   semantics_sdui_screens_test.dart);
/// - reflow: viewport estreita 360x640 com texto a 200% sem overflow
///   em todas as telas (ready) e no erro anônimo das principais —
///   a viewport alta 1200x5000 do harness mascara corte;
/// - anúncio NÃO duplicado somando os dois canais de fala: anúncio
///   pelo canal de acessibilidade (`sendAnnouncement`) + nós
///   liveRegion. Um aviso = uma fala.
///
/// Se algo reprovar, é a tela/cliente que corrige — não afrouxar.

/// Telas principais para contraste/reflow de erro na página completa
/// (todas as 36 já entram no H1 e no reflow ready).
const List<String> _mainScreens = <String>[
  'home',
  'dashboard',
  'login',
  'materials',
  'preferences',
  'courses',
  'notifications',
  'admin_users',
];

void main() {
  final screens = loadSduiFixtures();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('H1 único na página completa', () {
    for (final screen in screens) {
      for (final variant in screen.variants.keys) {
        testWidgets('${screen.screenId}/$variant', (WidgetTester tester) async {
          ensureSemantics(tester);
          await pumpScreenPage(
            tester,
            screen.screenId,
            variant: variant,
            // Loading anima para sempre: não assenta.
            settle: variant != 'loading',
          );
          expectSingleH1(tester, 'página ${screen.screenId}/$variant');
          expectHeadersWellFormed(tester, 'página ${screen.screenId}/$variant');
        });
      }
    }

    testWidgets('erro de carga do cliente (servidor fora)', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      final announcements = captureAnnouncements(tester);
      final repository = RfwRepository(
        baseUrl: 'http://localhost:8080',
        httpClient: MockClient((http.Request request) async {
          throw const SocketException('Connection refused');
        }),
      );
      await pumpScreenPage(tester, 'materials', repository: repository);

      expectSingleH1(tester, 'página de erro de carga');
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      // O aviso de erro é falado UMA vez: canal + liveRegion somados.
      expectSpokenOnce(
        tester,
        announcements,
        'Não foi possível carregar a tela',
        'erro de carga',
      );
    });

    testWidgets('diálogo de preferências: um H1 e contraste', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      final announcements = captureAnnouncements(tester);
      await pumpScreenPage(tester, 'home');

      await tester.tap(find.text('Preferências de acessibilidade'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expectSingleH1(tester, 'diálogo de preferências');
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      announcements.clear();
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expectSingleH1(tester, 'página home após fechar o diálogo');
      expectSpokenOnce(
        tester,
        announcements,
        'Preferências de acessibilidade fechadas',
        'fechamento do diálogo de preferências',
      );
    });

    testWidgets('diálogo de atalhos de teclado: um H1 e contraste', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      await pumpScreenPage(tester, 'home');

      await tester.tap(find.byTooltip('Atalhos de teclado (Alt+H)'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Atalhos de teclado'), findsWidgets);
      expectSingleH1(tester, 'diálogo de atalhos de teclado');
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('contraste na página completa (telas principais)', () {
    for (final screenId in _mainScreens) {
      testWidgets('$screenId: textContrastGuideline', (
        WidgetTester tester,
      ) async {
        ensureSemantics(tester);
        await pumpScreenPage(tester, screenId);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        // Tema escuro também: contraste não pode depender do modo.
        await pumpScreenPage(
          tester,
          screenId,
          theme: acessiliaTestTheme(
            brightness: Brightness.dark,
            platform: TargetPlatform.linux,
          ),
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      });
    }
  });

  group('reflow 360x640 com texto a 200%', () {
    for (final screen in screens) {
      testWidgets('${screen.screenId}/ready sem overflow', (
        WidgetTester tester,
      ) async {
        ensureSemantics(tester);
        await pumpScreenPage(
          tester,
          screen.screenId,
          viewportSize: const Size(360, 640),
          textScale: 2.0,
        );
        await expectNoOverflowScrolling(
          tester,
          '${screen.screenId}/ready 360x640@200%',
        );
        // Reflow não pode quebrar a estrutura de títulos.
        expectSingleH1(tester, '${screen.screenId}/ready 360x640@200%');
      });
    }

    for (final screenId in _mainScreens) {
      final hasAnonymousError = screens.any(
        (SduiFixtureScreen s) =>
            s.screenId == screenId && s.variants.containsKey('errorAnonymous'),
      );
      if (!hasAnonymousError) continue;
      testWidgets('$screenId/errorAnonymous sem overflow', (
        WidgetTester tester,
      ) async {
        ensureSemantics(tester);
        await pumpScreenPage(
          tester,
          screenId,
          variant: 'errorAnonymous',
          viewportSize: const Size(360, 640),
          textScale: 2.0,
        );
        await expectNoOverflowScrolling(
          tester,
          '$screenId/errorAnonymous 360x640@200%',
        );
        expectSingleH1(tester, '$screenId/errorAnonymous 360x640@200%');
        // O botão de entrada continua alcançável e nomeado.
        final entrar = exactAnnouncement(tester, 'Entrar');
        expect(entrar.hasAction(SemanticsAction.tap), isTrue);
      });
    }
  });

  group('anúncio não duplicado (canal + liveRegion)', () {
    testWidgets('mensagem de sucesso do envio é falada uma vez', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      final announcements = captureAnnouncements(tester);
      final mockClient = MockClient((http.Request request) async {
        if (request.url.path == '/api/v1/screens/home') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'screenId': 'home',
              'title': 'Feedback',
              'initialData': <String, dynamic>{
                'form': <String, dynamic>{'name': 'Maria'},
              },
              'rfwtxt': r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = Column(children: [
  SemanticHeader(text: "Feedback", level: 2),
  AccessibleButton(
    label: "Enviar",
    onPressed: event "submit" { endpoint: "/api/v1/actions/submit" },
  ),
]);
''',
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/actions/submit') {
          return http.Response(
            jsonEncode(<String, dynamic>{'ok': true, 'message': 'Recebido!'}),
            200,
          );
        }
        return http.Response('Not found', 404);
      });
      final repository = RfwRepository(
        baseUrl: 'http://localhost:8080',
        httpClient: mockClient,
      );

      await pumpScreenPage(tester, 'home', repository: repository);
      announcements.clear();
      await tester.tap(find.text('Enviar'));
      await tester.pumpAndSettle();

      // SnackBar liveRegion E sendAnnouncement com o mesmo texto
      // falam duas vezes: aqui a soma tem de ser exatamente uma.
      expectSpokenOnce(tester, announcements, 'Recebido!', 'sucesso do envio');

      // Deixa o SnackBar expirar para não vazar timer do teste.
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
    });

    testWidgets('resumo de erro do formulário é falado uma vez', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      final announcements = captureAnnouncements(tester);
      await pumpScreenPage(tester, 'login');
      announcements.clear();

      await tester.tap(find.text('Entrar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expectSpokenOnce(
        tester,
        announcements,
        'com erro',
        'resumo de erro do login vazio',
      );
      await tester.pump(const Duration(seconds: 7));
    });
  });
}
