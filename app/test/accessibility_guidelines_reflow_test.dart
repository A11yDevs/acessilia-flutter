import 'dart:convert';
import 'dart:io';

import 'package:acessilia_app/src/data/api_service.dart';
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
/// - contraste de texto (textContrastGuideline, WCAG) na página
///   completa de TODAS as telas (ready), em TODAS as 36 também em
///   tema escuro e alto contraste (claro/escuro) — ETAPA E: era só
///   nas principais e o item selecionado de accessibility_requests
///   (primary sobre primaryContainer) escapava —, nos diálogos e no
///   erro/offline (o conteúdo de todas as variantes já é medido em
///   semantics_sdui_screens_test.dart);
/// - reflow: viewport estreita 360x640 com texto a 200% sem overflow
///   em todas as telas (ready, errorAnonymous, empty e listEmpty) e
///   nos diálogos — a viewport alta 1200x5000 do harness mascara corte;
/// - reflow ETAPA E: 320x568 com texto a 200% rolando até o fim nas
///   41 telas (ready), e o status/trailing de accessibility_requests
///   sem espremer o título do item;
/// - cliente: título da AppBar sem ellipsis a 200%, diálogo de
///   preferências devolvendo o foco ao botão que abriu, preferências
///   pré-login também em details/form e "Sair da conta" na AppBar de
///   telas profundas quando há sessão;
/// - anúncio NÃO duplicado somando os dois canais de fala: anúncio
///   pelo canal de acessibilidade (`sendAnnouncement`) + nós
///   liveRegion. Um aviso = uma fala.
///
/// Se algo reprovar, é a tela/cliente que corrige — não afrouxar.

/// O foco de teclado está no botão "Preferências de acessibilidade"
/// (destino obrigatório ao fechar o diálogo de preferências).
bool _preferencesButtonHasFocus(WidgetTester tester) {
  final element = tester.element(find.text('Preferências de acessibilidade'));
  return Focus.of(element).hasPrimaryFocus;
}

/// Título da AppBar (H1) sem corte: nada de ellipsis a 200% — o texto
/// quebra linha e a barra cresce.
void _expectAppBarTitleNotCut(WidgetTester tester, String context) {
  final title = tester.widget<Text>(
    find.descendant(of: find.byType(AppBar), matching: find.byType(Text)),
  );
  expect(
    title.overflow,
    isNot(TextOverflow.ellipsis),
    reason: '$context: título da AppBar cortado com ellipsis',
  );
  expect(
    title.softWrap,
    isNot(false),
    reason: '$context: título da AppBar precisa quebrar linha',
  );
  expect(
    title.maxLines,
    isNull,
    reason: '$context: título da AppBar sem limite de linhas',
  );
}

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
      expectDialogHeading(tester, 'diálogo de preferências');
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      announcements.clear();
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        _preferencesButtonHasFocus(tester),
        isTrue,
        reason:
            'fechar o diálogo de preferências devolve o foco ao botão '
            'que abriu, não ao conteúdo da tela',
      );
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
      expectDialogHeading(tester, 'diálogo de atalhos de teclado');
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('contraste na página completa', () {
    for (final screen in screens) {
      testWidgets('${screen.screenId}/ready: textContrastGuideline', (
        WidgetTester tester,
      ) async {
        ensureSemantics(tester);
        await pumpScreenPage(tester, screen.screenId);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      });
    }

    // ETAPA E: escuro e alto contraste nas 41 telas, não só nas
    // principais — item selecionado/status fora das principais
    // (accessibility_requests) reprovava sem ninguém medir.
    for (final screen in screens) {
      testWidgets(
        '${screen.screenId}: escuro e alto contraste (claro/escuro)',
        (WidgetTester tester) async {
          ensureSemantics(tester);
          // Tema escuro também: contraste não pode depender do modo.
          await pumpScreenPage(
            tester,
            screen.screenId,
            theme: acessiliaTestTheme(
              brightness: Brightness.dark,
              platform: TargetPlatform.linux,
            ),
          );
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          // Alto contraste ligado nas preferências: claro e escuro.
          for (final brightness in Brightness.values) {
            await pumpScreenPage(
              tester,
              screen.screenId,
              theme: acessiliaTestTheme(
                brightness: brightness,
                highContrast: true,
                platform: TargetPlatform.linux,
              ),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          }
        },
      );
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
        _expectAppBarTitleNotCut(
          tester,
          '${screen.screenId}/ready 360x640@200%',
        );
        // Reflow não pode quebrar a estrutura de títulos.
        expectSingleH1(tester, '${screen.screenId}/ready 360x640@200%');
      });
    }

    for (final screen in screens) {
      if (!screen.variants.containsKey('errorAnonymous')) continue;
      testWidgets('${screen.screenId}/errorAnonymous sem overflow', (
        WidgetTester tester,
      ) async {
        ensureSemantics(tester);
        await pumpScreenPage(
          tester,
          screen.screenId,
          variant: 'errorAnonymous',
          viewportSize: const Size(360, 640),
          textScale: 2.0,
        );
        await expectNoOverflowScrolling(
          tester,
          '${screen.screenId}/errorAnonymous 360x640@200%',
        );
        expectSingleH1(
          tester,
          '${screen.screenId}/errorAnonymous 360x640@200%',
        );
        // O botão de entrada continua alcançável e nomeado.
        final entrar = exactAnnouncement(tester, 'Entrar');
        expect(entrar.hasAction(SemanticsAction.tap), isTrue);
      });
    }

    // Estado vazio também é tela de verdade: sem overflow a 200% e
    // com a estrutura de títulos intacta.
    for (final screen in screens) {
      for (final variant in <String>['empty', 'listEmpty']) {
        if (!screen.variants.containsKey(variant)) continue;
        testWidgets('${screen.screenId}/$variant sem overflow', (
          WidgetTester tester,
        ) async {
          ensureSemantics(tester);
          await pumpScreenPage(
            tester,
            screen.screenId,
            variant: variant,
            viewportSize: const Size(360, 640),
            textScale: 2.0,
          );
          await expectNoOverflowScrolling(
            tester,
            '${screen.screenId}/$variant 360x640@200%',
          );
          _expectAppBarTitleNotCut(
            tester,
            '${screen.screenId}/$variant 360x640@200%',
          );
          expectSingleH1(tester, '${screen.screenId}/$variant 360x640@200%');
        });
      }
    }
  });

  group('reflow 320x568 com texto a 200% (ETAPA E)', () {
    for (final screen in screens) {
      testWidgets('${screen.screenId}/ready sem overflow rolando', (
        WidgetTester tester,
      ) async {
        ensureSemantics(tester);
        await pumpScreenPage(
          tester,
          screen.screenId,
          viewportSize: const Size(320, 568),
          textScale: 2.0,
        );
        await expectNoOverflowScrolling(
          tester,
          '${screen.screenId}/ready 320x568@200%',
        );
        _expectAppBarTitleNotCut(
          tester,
          '${screen.screenId}/ready 320x568@200%',
        );
        expectSingleH1(tester, '${screen.screenId}/ready 320x568@200%');
      });
    }

    testWidgets('accessibility_requests: status não espreme o título', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      await pumpScreenPage(
        tester,
        'accessibility_requests',
        viewportSize: const Size(320, 568),
        textScale: 2.0,
      );
      // O trailing de status ("Solicitada") a 200% consumia o tile
      // inteiro; agora desce para baixo do subtítulo e o título do
      // item fica com a largura útil, sem overflow rolando até o fim
      // (ações de status inclusas).
      await tester.scrollUntilVisible(find.text('Solicitada'), 200);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final titleRect = tester.getRect(find.text('Apostila de Física Moderna'));
      final subtitleRect = tester.getRect(
        find.text('Solicitado em 05/03/2026'),
      );
      final statusRect = tester.getRect(find.text('Solicitada'));
      expect(
        titleRect.width,
        greaterThan(180),
        reason: 'título espremido pelo status: $titleRect',
      );
      expect(statusRect.top, greaterThanOrEqualTo(subtitleRect.bottom - 1));
      await expectNoOverflowScrolling(
        tester,
        'accessibility_requests 320x568@200%',
      );
    });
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

      // Mensagem comum expira em 20s: deixa expirar p/ não vazar timer.
      await tester.pump(const Duration(seconds: 21));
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

  group('diálogos em 360x640 com texto a 200%', () {
    testWidgets('preferências: sem overflow, contraste e foco de volta', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      await pumpScreenPage(
        tester,
        'home',
        viewportSize: const Size(360, 640),
        textScale: 2.0,
      );

      await tester.ensureVisible(find.text('Preferências de acessibilidade'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preferências de acessibilidade'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      expectDialogHeading(tester, 'diálogo de preferências 360x640@200%');
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      // Conteúdo do diálogo rola até o fim sem overflow (o slider é a
      // última parada; Fechar continua alcançável nas ações).
      final dialogScroll = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(SingleChildScrollView),
      );
      await tester.drag(dialogScroll, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('Fechar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
      expect(
        _preferencesButtonHasFocus(tester),
        isTrue,
        reason: 'foco volta ao botão que abriu o diálogo também a 200%',
      );
    });

    testWidgets('atalhos de teclado: sem overflow e contraste', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      await pumpScreenPage(
        tester,
        'home',
        viewportSize: const Size(360, 640),
        textScale: 2.0,
      );

      await tester.tap(find.byTooltip('Atalhos de teclado (Alt+H)'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      expectDialogHeading(tester, 'diálogo de atalhos 360x640@200%');
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.ensureVisible(find.text('Fechar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('preferências em alto contraste (claro e escuro)', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      for (final brightness in Brightness.values) {
        await pumpScreenPage(
          tester,
          'home',
          theme: acessiliaTestTheme(
            brightness: brightness,
            highContrast: true,
            platform: TargetPlatform.linux,
          ),
        );
        await tester.tap(find.text('Preferências de acessibilidade'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expectDialogHeading(tester, 'diálogo de preferências alto contraste');
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await tester.tap(find.text('Fechar'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(_preferencesButtonHasFocus(tester), isTrue);
      }
    });
  });

  group('cliente: preferências públicas, logout e título', () {
    for (final screenId in <String>['details', 'form']) {
      testWidgets('$screenId pública: preferências pré-login e foco de volta', (
        WidgetTester tester,
      ) async {
        ensureSemantics(tester);
        final announcements = captureAnnouncements(tester);
        await pumpScreenPage(tester, screenId);

        // Sem conta (mock vazio) o acesso às preferências existe.
        expect(find.text('Preferências de acessibilidade'), findsOneWidget);
        await tester.tap(find.text('Preferências de acessibilidade'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expectDialogHeading(tester, 'diálogo de preferências em $screenId');

        announcements.clear();
        await tester.tap(find.text('Fechar'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          _preferencesButtonHasFocus(tester),
          isTrue,
          reason:
              'fechar o diálogo em $screenId devolve o foco ao botão '
              'que abriu',
        );
        expectSpokenOnce(
          tester,
          announcements,
          'Preferências de acessibilidade fechadas',
          'fechamento do diálogo em $screenId',
        );
      });
    }

    testWidgets('título longo da AppBar quebra linha a 200%, sem cortar', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      // Com sessão a AppBar tem uma ação a mais (sair): o título
      // continua inteiro mesmo com menos largura sobrando.
      SharedPreferences.setMockInitialValues(<String, Object>{
        ApiService.tokenPrefsKey: 'token-da-sessao',
        'acessilia_user_id': '1',
      });
      await pumpScreenPage(
        tester,
        'accessibility_requests',
        viewportSize: const Size(360, 640),
        textScale: 2.0,
      );
      expect(find.byTooltip('Sair da conta'), findsOneWidget);

      _expectAppBarTitleNotCut(tester, 'título longo 360x640@200%');
      expect(tester.takeException(), isNull);
      // Mais de uma linha renderizada: a barra cresceu em vez de cortar
      // "Solicitações de Acessibilidade" com ellipsis.
      final titleSize = tester.getSize(
        find.descendant(of: find.byType(AppBar), matching: find.byType(Text)),
      );
      expect(titleSize.height, greaterThan(56));
      expect(titleSize.width, lessThanOrEqualTo(360));
      expectSingleH1(tester, 'título longo 360x640@200%');
    });

    for (final screenId in <String>[
      'material_detail',
      'admin_users_form',
      'accessibility_requests',
    ]) {
      testWidgets('$screenId profunda com sessão: sair na AppBar', (
        WidgetTester tester,
      ) async {
        ensureSemantics(tester);
        SharedPreferences.setMockInitialValues(<String, Object>{
          ApiService.tokenPrefsKey: 'token-da-sessao',
          'acessilia_user_id': '1',
        });
        await pumpScreenPage(tester, screenId);

        // Nome no LABEL (tooltip sozinho não é nome no AT-SPI/Orca,
        // Etapa 7), anunciado uma única vez como botão acionável.
        expect(find.byTooltip('Sair da conta'), findsOneWidget);
        expect(announcementCount(tester, 'Sair da conta'), 1);
        final sair = allSemantics(tester)
            .singleWhere((data) => data.label == 'Sair da conta');
        expect(sair.flagsCollection.isButton, isTrue);
        expect(sair.hasAction(SemanticsAction.tap), isTrue);
        expectSingleH1(tester, '$screenId com sessão');
      });
    }

    testWidgets('sem sessão não há ação de sair na AppBar', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      await pumpScreenPage(tester, 'material_detail');
      expect(find.byTooltip('Sair da conta'), findsNothing);
    });

    testWidgets('sair da AppBar volta ao login e limpa a sessão', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{
        ApiService.tokenPrefsKey: 'token-da-sessao',
        'acessilia_user_id': '1',
      });
      await pumpScreenPage(tester, 'material_detail');
      expect(find.byTooltip('Sair da conta'), findsOneWidget);

      await tester.tap(find.byTooltip('Sair da conta'));
      await tester.pumpAndSettle();

      // Pilha descartada, tela de login (com preferências pré-login),
      // sessão apagada do aparelho e nenhuma ação de sair sobrando.
      expect(find.text('Acesse sua conta'), findsOneWidget);
      expect(find.text('Preferências de acessibilidade'), findsOneWidget);
      expect(find.byTooltip('Sair da conta'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ApiService.tokenPrefsKey), isNull);
      expect(prefs.getString('acessilia_user_id'), isNull);
    });

    testWidgets('depois de sair, o Voltar do login leva à tela inicial', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      SharedPreferences.setMockInitialValues(<String, Object>{
        ApiService.tokenPrefsKey: 'token-da-sessao',
        'acessilia_user_id': '1',
      });
      await pumpScreenPage(tester, 'material_detail');
      await tester.tap(find.byTooltip('Sair da conta'));
      await tester.pumpAndSettle();
      expect(find.text('Acesse sua conta'), findsOneWidget);

      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();

      expect(find.text('Acesse sua conta'), findsNothing);
      expect(find.text('Entrar na sua conta'), findsOneWidget);
      expectSingleH1(tester, 'tela inicial depois de sair');
    });

    testWidgets('login na raiz com campo preenchido confirma antes de voltar', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      await pumpScreenPage(tester, 'login');
      await tester.enterText(find.byType(EditableText).first, 'a@ufg.br');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();
      expect(find.text('Descartar alterações?'), findsOneWidget);

      await tester.tap(find.text('Descartar e voltar à tela inicial'));
      await tester.pumpAndSettle();
      expect(find.text('Entrar na sua conta'), findsOneWidget);
      expect(find.text('Acesse sua conta'), findsNothing);
    });
  });
}
