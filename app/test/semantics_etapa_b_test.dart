import 'dart:convert';
import 'dart:ui' as ui;

import 'package:acessilia_app/src/data/api_service.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// Etapa B de acessibilidade:
/// - SnackBar operável: mensagem importante persistente até fechar
///   (botão/Esc), mensagem comum com prazo ajustável de verdade
///   ("Manter mensagem" alcançável por Alt+M, sem reanunciar);
/// - listas longas (materiais, fila/revisões, notificações, jobs):
///   título de cada item é cabeçalho nível 3 navegável, uma vez só;
/// - AppBar no começo da ordem de Tab (skip link, AppBar,
///   preferências, conteúdo), não enterrada depois da lista, e o
///   skip link continua pulando direto para o conteúdo.

String? _focusedDebugLabel() => FocusManager.instance.primaryFocus?.debugLabel;

Future<void> _altKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.pumpAndSettle();
}

/// Descrição da parada de Tab atual: debugLabel, tooltip do
/// IconButton ancestral ou primeiro texto dentro do elemento focado.
String _focusedDescription() {
  final node = FocusManager.instance.primaryFocus;
  if (node == null) return '<sem foco>';
  if (node.debugLabel != null) return node.debugLabel!;
  final context = node.context;
  if (context == null) return '<foco sem contexto>';
  String? description;
  context.visitAncestorElements((Element element) {
    final widget = element.widget;
    if (widget is IconButton && widget.tooltip != null) {
      description = widget.tooltip;
      return false;
    }
    return true;
  });
  if (description != null) return description!;
  void visit(Element element) {
    if (description != null) return;
    final widget = element.widget;
    if (widget is Text && (widget.data?.trim().isNotEmpty ?? false)) {
      description = widget.data!.trim();
      return;
    }
    element.visitChildElements(visit);
  }

  (context as Element).visitChildElements(visit);
  return description ?? '<foco sem texto>';
}

/// Tab (sem Alt+M) até o nó de foco com [debugLabel]; falha se a
/// parada não aparecer na ordem de Tab.
Future<void> _tabUntilLabel(WidgetTester tester, String debugLabel) async {
  for (var i = 0; i < 15; i++) {
    if (_focusedDebugLabel() == debugLabel) return;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
  }
  expect(
    _focusedDebugLabel(),
    debugLabel,
    reason: 'Tab deveria alcançar $debugLabel',
  );
}

/// Toque pela semântica (ação do leitor de tela), sem mover o foco
/// de teclado: é assim que uma mensagem nova pode substituir a
/// atual com o foco de teclado ainda nos botões da antiga.
Future<void> _semanticsTap(WidgetTester tester, String text) async {
  final node = tester.semantics.find(find.text(text));
  node.owner!.performAction(node.id, SemanticsAction.tap);
  await tester.pumpAndSettle();
}

List<SemanticsData> _headings(WidgetTester tester, int level) =>
    allSemantics(tester)
        .where(
          (SemanticsData d) =>
              d.flagsCollection.isHeader && d.headingLevel == level,
        )
        .toList();

RfwRepository _submitSuccessRepository({String message = 'Recebido!'}) {
  final mockClient = MockClient((http.Request request) async {
    if (request.url.path == '/api/v1/screens/materials') {
      final payload = fixturePayload('materials');
      return http.Response(
        jsonEncode(<String, dynamic>{
          'screenId': payload.screenId,
          'title': payload.title,
          'rfwtxt': payload.rfwtxt,
          'initialData': payload.initialData,
        }),
        200,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    }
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
  AccessibleButton(
    label: "Baixar",
    onPressed: event "download" {},
  ),
  AccessibleButton(
    label: "Ir para materiais",
    onPressed: event "navigate" { screenId: "materials" },
  ),
]);
''',
        }),
        200,
      );
    }
    if (request.url.path == '/api/v1/actions/submit') {
      return http.Response(
        jsonEncode(<String, dynamic>{'ok': true, 'message': message}),
        200,
      );
    }
    return http.Response('Not found', 404);
  });
  return RfwRepository(
    baseUrl: 'http://localhost:8080',
    httpClient: mockClient,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('SnackBar operável por teclado/leitor', () {
    testWidgets(
      'mensagem importante persiste até fechar; Esc fecha e devolve o foco',
      (WidgetTester tester) async {
        ensureSemantics(tester);
        final announcements = captureAnnouncements(tester);
        await pumpScreenPage(tester, 'login');
        announcements.clear();

        // Login vazio: resumo de erro (importante) + foco no campo.
        await tester.tap(find.text('Entrar'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.textContaining('campos com erro'), findsOneWidget);
        expectSpokenOnce(
          tester,
          announcements,
          'campos com erro',
          'resumo de erro do login vazio',
        );
        // Persistente: sem "Manter" (não há prazo para cancelar) e
        // continua na tela muito depois dos antigos 10s.
        expect(find.text('Manter mensagem'), findsNothing);
        expect(find.text('Fechar mensagem'), findsOneWidget);
        await tester.pump(const Duration(seconds: 60));
        await tester.pump();
        expect(
          find.textContaining('campos com erro'),
          findsOneWidget,
          reason: 'mensagem importante não pode expirar sozinha',
        );

        // Alt+M alcança o botão de fechar de qualquer ponto da tela.
        await _altKey(tester, LogicalKeyboardKey.keyM);
        expect(_focusedDebugLabel(), 'fechar-mensagem');

        // Esc fecha e o foco volta ao campo de e-mail (onde estava).
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.textContaining('campos com erro'), findsNothing);
        final context = FocusManager.instance.primaryFocus?.context;
        String? fieldLabel;
        context?.visitAncestorElements((Element element) {
          final widget = element.widget;
          if (widget is TextField) {
            fieldLabel = widget.decoration?.labelText;
            return false;
          }
          return true;
        });
        expect(
          fieldLabel,
          contains('E-mail'),
          reason: 'fechar a mensagem deveria devolver o foco ao campo',
        );
      },
    );

    testWidgets('mensagem comum: Manter cancela o prazo sem reanunciar; '
        'Fechar devolve o foco ao conteúdo', (WidgetTester tester) async {
      ensureSemantics(tester);
      final announcements = captureAnnouncements(tester);
      await pumpScreenPage(
        tester,
        'home',
        repository: _submitSuccessRepository(),
      );
      announcements.clear();
      await tester.tap(find.text('Enviar'));
      await tester.pumpAndSettle();
      expect(find.text('Recebido!'), findsOneWidget);
      expectSpokenOnce(tester, announcements, 'Recebido!', 'sucesso');
      expect(find.text('Manter mensagem'), findsOneWidget);
      // O teto de altura é máximo, não altura fixa: mensagem curta
      // em tela normal continua curta (não estica até 60% da tela).
      expect(
        tester.getRect(find.byType(SnackBar)).height,
        lessThan(300),
        reason: 'mensagem curta não pode esticar até o teto',
      );

      // Alt+M + Enter mantém: sem reexibir, sem falar de novo.
      await _altKey(tester, LogicalKeyboardKey.keyM);
      expect(_focusedDebugLabel(), 'manter-mensagem');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Manter mensagem'), findsNothing);
      expect(_focusedDebugLabel(), 'fechar-mensagem');
      expect(
        announcements.any((String a) => a.contains('Mensagem mantida')),
        isTrue,
        reason: 'manter precisa ser confirmado ao leitor de tela',
      );
      expectSpokenOnce(
        tester,
        announcements,
        'Recebido!',
        'sucesso mantido não pode ser reanunciado',
      );

      // Mantida: não expira nem depois de 60s.
      await tester.pump(const Duration(seconds: 60));
      await tester.pump();
      expect(find.text('Recebido!'), findsOneWidget);

      // Enter em Fechar dispensa e devolve o foco ao conteúdo
      // (para onde o sucesso do envio tinha levado o foco).
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Recebido!'), findsNothing);
      expect(_focusedDebugLabel(), 'conteudo-principal');
    });

    testWidgets('mensagem comum sem Manter expira no prazo', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      await pumpScreenPage(
        tester,
        'home',
        repository: _submitSuccessRepository(),
      );
      await tester.tap(find.text('Enviar'));
      await tester.pumpAndSettle();
      expect(find.text('Recebido!'), findsOneWidget);

      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(find.text('Recebido!'), findsNothing);
    });

    testWidgets(
      '320px com fonte a 200%: Manter e Fechar empilham sem overflow',
      (WidgetTester tester) async {
        ensureSemantics(tester);
        await pumpScreenPage(
          tester,
          'home',
          repository: _submitSuccessRepository(),
          viewportSize: const Size(320, 640),
          textScale: 2.0,
        );
        await tester.ensureVisible(find.text('Enviar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enviar'));
        await tester.pumpAndSettle();

        expect(find.text('Recebido!'), findsOneWidget);
        expect(find.text('Manter mensagem'), findsOneWidget);
        expect(find.text('Fechar mensagem'), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason: 'botões da mensagem não podem transbordar a 320px/200%',
        );
        final manter = tester.getRect(find.text('Manter mensagem'));
        final fechar = tester.getRect(find.text('Fechar mensagem'));
        expect(manter.left, greaterThanOrEqualTo(0));
        expect(manter.right, lessThanOrEqualTo(320));
        expect(fechar.left, greaterThanOrEqualTo(0));
        expect(fechar.right, lessThanOrEqualTo(320));
        expect(
          fechar.top,
          greaterThanOrEqualTo(manter.bottom),
          reason: 'a 320px/200% os botões têm de empilhar, não espremer',
        );
        // Mesmo curta, a 320px/200% botões empilhados + dica passam
        // do teto: o SnackBar para no teto (+ padding) em vez de
        // crescer sem limite, e a dica rola com o texto.
        expect(
          tester.getRect(find.byType(SnackBar)).height,
          lessThanOrEqualTo(640 * 0.65),
        );
      },
    );

    testWidgets(
      'fechar por Tab (sem Alt+M): foco volta ao conteúdo, não ao skip link',
      (WidgetTester tester) async {
        ensureSemantics(tester);
        await pumpScreenPage(
          tester,
          'home',
          repository: _submitSuccessRepository(),
        );
        await tester.tap(find.text('Enviar'));
        await tester.pumpAndSettle();
        expect(find.text('Recebido!'), findsOneWidget);

        await _tabUntilLabel(tester, 'fechar-mensagem');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(find.text('Recebido!'), findsNothing);
        expect(
          _focusedDebugLabel(),
          'conteudo-principal',
          reason:
              'fechar sem Alt+M não pode largar o foco no início da '
              'ordem de Tab (skip link)',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(_focusedDescription(), 'Enviar');
      },
    );

    testWidgets(
      'expirar com foco nos botões (via Tab): foco volta ao conteúdo',
      (WidgetTester tester) async {
        ensureSemantics(tester);
        await pumpScreenPage(
          tester,
          'home',
          repository: _submitSuccessRepository(),
        );
        await tester.tap(find.text('Enviar'));
        await tester.pumpAndSettle();
        expect(find.text('Recebido!'), findsOneWidget);

        await _tabUntilLabel(tester, 'manter-mensagem');
        await tester.pump(const Duration(seconds: 21));
        await tester.pumpAndSettle();

        expect(find.text('Recebido!'), findsNothing);
        expect(
          _focusedDebugLabel(),
          'conteudo-principal',
          reason:
              'expirar com o foco em Manter não pode largar o foco no '
              'início da ordem de Tab (skip link)',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(_focusedDescription(), 'Enviar');
      },
    );

    testWidgets(
      'substituir com foco em Manter (via Tab): foco volta ao conteúdo',
      (WidgetTester tester) async {
        ensureSemantics(tester);
        await pumpScreenPage(
          tester,
          'home',
          repository: _submitSuccessRepository(),
        );
        await tester.tap(find.text('Enviar'));
        await tester.pumpAndSettle();
        expect(find.text('Recebido!'), findsOneWidget);

        await _tabUntilLabel(tester, 'manter-mensagem');
        // Mensagem persistente nova (sem Manter) substitui a comum
        // com o foco de teclado ainda no botão que vai sumir.
        await _semanticsTap(tester, 'Baixar');

        expect(find.text('Manter mensagem'), findsNothing);
        expect(find.text('Fechar mensagem'), findsOneWidget);
        expect(
          _focusedDebugLabel(),
          'conteudo-principal',
          reason:
              'substituir a mensagem não pode largar o foco no início '
              'da ordem de Tab (skip link)',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(_focusedDescription(), 'Enviar');
      },
    );

    // O ScaffoldMessenger MOVE o SnackBar para o Scaffold da tela
    // nova: o conteúdo antigo é descartado e um novo nasce. O estado
    // estático não pode morrer nesse descarte — senão Fechar/Esc/
    // Alt+M/expiração ficam mortos na tela nova e uma persistente
    // fica presa para sempre (login -> dashboard).
    testWidgets('login -> dashboard: Alt+M e Esc funcionam na tela nova e o '
        'foco volta ao conteúdo do dashboard', (WidgetTester tester) async {
      ensureSemantics(tester);
      useTallViewport(tester);
      const baseUrl = 'http://localhost:8080';
      await tester.pumpWidget(
        MaterialApp(
          theme: acessiliaTestTheme(platform: TargetPlatform.linux),
          home: RfwScreenPage(
            screenId: 'login',
            repository: repositoryServingFixtures(),
            apiService: ApiService(
              baseUrl: baseUrl,
              httpClient: MockClient((http.Request request) async {
                return http.Response(
                  jsonEncode(<String, Object?>{
                    'success': true,
                    'token': 'token-de-teste',
                    'ok': true,
                    'userId': '7',
                    'userName': 'Maria Silva',
                    'email': 'maria@ufg.br',
                    'role': 'DISCENTE',
                    'message': 'Autenticação bem-sucedida.',
                  }),
                  200,
                  headers: const <String, String>{
                    'content-type': 'application/json; charset=utf-8',
                  },
                );
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'maria@ufg.br');
      await tester.enterText(fields.at(1), 'senha-certa');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();

      expect(find.text('Bem-vindo, Maria Silva'), findsOneWidget);
      expect(find.text('Autenticação bem-sucedida.'), findsOneWidget);
      expect(find.text('Manter mensagem'), findsOneWidget);

      // Na tela nova (dashboard, pilha substituída): Alt+M alcança
      // os botões e Esc fecha devolvendo o foco ao conteúdo DESTA
      // tela — não ao login descartado nem ao skip link.
      await _altKey(tester, LogicalKeyboardKey.keyM);
      expect(
        _focusedDebugLabel(),
        'manter-mensagem',
        reason: 'Alt+M morreu ao navegar login -> dashboard',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.text('Autenticação bem-sucedida.'),
        findsNothing,
        reason: 'Esc morreu ao navegar login -> dashboard',
      );
      expect(_focusedDebugLabel(), 'conteudo-principal');
    });

    testWidgets('mensagem -> push: Fechar fecha na tela nova e devolve o foco '
        'ao conteúdo dela', (WidgetTester tester) async {
      ensureSemantics(tester);
      await pumpScreenPage(
        tester,
        'home',
        repository: _submitSuccessRepository(),
      );
      await tester.tap(find.text('Enviar'));
      await tester.pumpAndSettle();
      expect(find.text('Recebido!'), findsOneWidget);

      await tester.tap(find.text('Ir para materiais'));
      await tester.pumpAndSettle();
      expect(find.text('Recebido!'), findsOneWidget);
      expect(find.text('Abrir Cálculo Diferencial e Integral'), findsOneWidget);

      await _altKey(tester, LogicalKeyboardKey.keyM);
      expect(_focusedDebugLabel(), 'manter-mensagem');
      await tester.tap(find.text('Fechar mensagem'));
      await tester.pumpAndSettle();
      expect(
        find.text('Recebido!'),
        findsNothing,
        reason: 'botão Fechar morreu ao navegar para outra tela',
      );
      expect(
        _focusedDebugLabel(),
        'conteudo-principal',
        reason: 'fechar na tela nova tem de devolver o foco a ela',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(_focusedDescription(), 'Abrir Cálculo Diferencial e Integral');
    });

    testWidgets('mensagem -> push: expiração continua valendo na tela nova e '
        'devolve o foco ao conteúdo dela', (WidgetTester tester) async {
      ensureSemantics(tester);
      await pumpScreenPage(
        tester,
        'home',
        repository: _submitSuccessRepository(),
      );
      await tester.tap(find.text('Enviar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ir para materiais'));
      await tester.pumpAndSettle();
      expect(find.text('Recebido!'), findsOneWidget);

      await _altKey(tester, LogicalKeyboardKey.keyM);
      expect(_focusedDebugLabel(), 'manter-mensagem');
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(
        find.text('Recebido!'),
        findsNothing,
        reason: 'timer da mensagem morreu ao navegar',
      );
      expect(_focusedDebugLabel(), 'conteudo-principal');
    });

    testWidgets('mensagem persistente -> push: não fica presa; Alt+M + Enter '
        'em Fechar dispensa na tela nova', (WidgetTester tester) async {
      ensureSemantics(tester);
      await pumpScreenPage(
        tester,
        'home',
        repository: _submitSuccessRepository(),
      );
      // Baixar sem arquivo: mensagem importante/persistente.
      await tester.tap(find.text('Baixar'));
      await tester.pumpAndSettle();
      expect(find.text('Manter mensagem'), findsNothing);
      expect(find.text('Fechar mensagem'), findsOneWidget);

      await tester.tap(find.text('Ir para materiais'));
      await tester.pumpAndSettle();
      expect(find.text('Fechar mensagem'), findsOneWidget);
      await tester.pump(const Duration(seconds: 60));
      await tester.pump();
      expect(
        find.text('Fechar mensagem'),
        findsOneWidget,
        reason: 'persistente continua persistente depois do push',
      );

      await _altKey(tester, LogicalKeyboardKey.keyM);
      expect(_focusedDebugLabel(), 'fechar-mensagem');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.text('Fechar mensagem'),
        findsNothing,
        reason: 'persistente ficou presa depois do push',
      );
      expect(_focusedDebugLabel(), 'conteudo-principal');
    });

    testWidgets('manter -> push -> pop: mantida não expira nem reexibe Manter, '
        'e Esc fecha de volta na tela original', (WidgetTester tester) async {
      ensureSemantics(tester);
      await pumpScreenPage(
        tester,
        'home',
        repository: _submitSuccessRepository(),
      );
      await tester.tap(find.text('Enviar'));
      await tester.pumpAndSettle();
      await _altKey(tester, LogicalKeyboardKey.keyM);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Manter mensagem'), findsNothing);

      await tester.tap(find.text('Ir para materiais'));
      await tester.pumpAndSettle();
      expect(find.text('Recebido!'), findsOneWidget);
      expect(
        find.text('Manter mensagem'),
        findsNothing,
        reason: 'mensagem já mantida não pode reexibir Manter ao navegar',
      );
      await tester.pump(const Duration(seconds: 60));
      await tester.pump();
      expect(find.text('Recebido!'), findsOneWidget);

      // Volta (pop): a mensagem atravessa de volta e continua viva.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('Enviar'), findsOneWidget);
      expect(find.text('Recebido!'), findsOneWidget);

      await _altKey(tester, LogicalKeyboardKey.keyM);
      expect(_focusedDebugLabel(), 'fechar-mensagem');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Recebido!'), findsNothing);
      expect(_focusedDebugLabel(), 'conteudo-principal');
    });

    testWidgets('mensagem longa 320x640 a 200%: altura com teto, texto rolável '
        'e botões alcançáveis dentro da tela', (WidgetTester tester) async {
      ensureSemantics(tester);
      final longMessage = List<String>.filled(
        12,
        'O material foi recebido e entrou na fila de processamento '
        'da instituição, com previsão de conclusão informada na '
        'lista de materiais.',
      ).join(' ');
      await pumpScreenPage(
        tester,
        'home',
        repository: _submitSuccessRepository(message: longMessage),
        viewportSize: const Size(320, 640),
        textScale: 2.0,
      );
      await tester.ensureVisible(find.text('Enviar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enviar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final snack = tester.getRect(find.byType(SnackBar));
      expect(
        snack.height,
        lessThanOrEqualTo(640 * 0.65),
        reason: 'mensagem longa não pode cobrir a tela inteira: $snack',
      );
      expect(snack.bottom, lessThanOrEqualTo(640));
      for (final label in <String>['Manter mensagem', 'Fechar mensagem']) {
        final rect = tester.getRect(find.text(label));
        expect(rect.top, greaterThanOrEqualTo(0), reason: label);
        expect(rect.bottom, lessThanOrEqualTo(640), reason: label);
        expect(rect.left, greaterThanOrEqualTo(0), reason: label);
        expect(rect.right, lessThanOrEqualTo(320), reason: label);
      }
      // O texto rola dentro do teto (não é cortado): há extent de
      // rolagem e arrastar move o conteúdo.
      final scrollable = find.descendant(
        of: find.byType(SnackBar),
        matching: find.byType(Scrollable),
      );
      expect(scrollable, findsOneWidget);
      final position = tester.state<ScrollableState>(scrollable).position;
      expect(position.maxScrollExtent, greaterThan(0));
      await tester.drag(scrollable, const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
      // Botões continuam alcançáveis depois de rolar o texto.
      await _altKey(tester, LogicalKeyboardKey.keyM);
      expect(_focusedDebugLabel(), 'manter-mensagem');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('heading nível 3 por item nas listas longas', () {
    const expected = <String, List<String>>{
      'materials': <String>[
        'Abrir Cálculo Diferencial e Integral',
        'Abrir História do Brasil Colonial',
      ],
      'reviews': <String>[
        // Fila: o botão de iniciar é o H3 (título uma vez só).
        // Histórico: título do item é o H3. Em andamento fica fora:
        // os botões de conclusão já nomeiam o material.
        'Iniciar revisão de Cálculo Diferencial e Integral',
        'Iniciar revisão de História do Brasil Colonial',
        'Geometria Analítica',
        'Física Experimental',
      ],
      'notifications': <String>['Material processado', 'Nova turma disponível'],
      'admin_processing_jobs': <String>[
        'Processamento job-externo-111',
        'Processamento job-externo-112',
      ],
    };

    for (final entry in expected.entries) {
      testWidgets('${entry.key}: um H3 por item, título uma vez só', (
        WidgetTester tester,
      ) async {
        ensureSemantics(tester);
        await pumpFixture(
          tester,
          fixturePayload(entry.key),
          theme: acessiliaTestTheme(),
        );

        final h3 = _headings(tester, 3);
        expect(
          h3.map((SemanticsData d) => d.label).toList(),
          entry.value,
          reason:
              '${entry.key}: títulos dos itens deveriam ser os '
              'cabeçalhos nível 3, na ordem da lista',
        );
        // O título não é repetido fora do cabeçalho (nem fundido com
        // subtítulo/mensagem dentro dele).
        expectNoDuplicateAnnouncements(tester, entry.key);
        expectHeadersWellFormed(tester, entry.key);
      });
    }

    testWidgets('materials: H3 do item também é o botão Abrir', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      final events = await pumpFixture(
        tester,
        fixturePayload('materials'),
        theme: acessiliaTestTheme(),
      );
      final heading = _headings(tester, 3).first;
      expect(heading.flagsCollection.isButton, isTrue);
      expect(heading.hasAction(SemanticsAction.tap), isTrue);
      expect(heading.hasAction(SemanticsAction.focus), isTrue);

      // Sentido inverso: o leitor pousando no nó (ação semântica de
      // foco) leva o foco de teclado ao mesmo botão.
      final node = tester.semantics.find(
        find.text('Abrir Cálculo Diferencial e Integral'),
      );
      node.owner!.performAction(node.id, SemanticsAction.focus);
      await tester.pump();
      expect(_focusedDescription(), startsWith('Abrir Cálculo'));

      // Teclado continua acionando: Tab até o botão e Enter navega.
      FocusManager.instance.primaryFocus?.unfocus();
      for (var i = 0; i < 10; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (_focusedDescription().startsWith('Abrir Cálculo')) break;
      }
      expect(_focusedDescription(), startsWith('Abrir Cálculo'));
      // O nó nomeado (H3+botão) é quem recebe o foco semântico: sem
      // isFocused nele o leitor de tela fica silencioso no Tab, mesmo
      // com o foco de teclado no botão interno excluído da semântica.
      await tester.pump();
      final focusedHeadings = _headings(tester, 3)
          .where(
            (SemanticsData d) =>
                d.flagsCollection.isFocused == ui.Tristate.isTrue,
          )
          .toList();
      expect(
        focusedHeadings.map((SemanticsData d) => d.label).toList(),
        <String>['Abrir Cálculo Diferencial e Integral'],
        reason: 'o H3 focado por Tab tem de estar isFocused na semântica',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        events.any(
          (CapturedEvent e) =>
              e.$1 == 'navigate' && e.$2['screenId'] == 'material_detail',
        ),
        isTrue,
        reason: 'Enter no botão-cabeçalho deveria abrir o material',
      );
    });

    testWidgets('AccessibleListTile acionável com headingLevel: nó único '
        'cabeçalho+botão', (WidgetTester tester) async {
      ensureSemantics(tester);
      final events = await pumpFixture(
        tester,
        const SduiFixturePayload(
          screenId: 'tile-test',
          title: 'Tile',
          initialData: <String, Object>{},
          rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = Column(children: [
  SemanticHeader(text: "Itens", level: 2),
  AccessibleListTile(
    title: "Item acionável",
    subtitle: "Detalhe do item",
    headingLevel: 3,
    onTap: event "navigate" { screenId: "details" },
  ),
]);
''',
        ),
        theme: acessiliaTestTheme(),
      );
      final h3 = _headings(tester, 3);
      expect(h3, hasLength(1));
      expect(h3.single.label, contains('Item acionável'));
      expect(h3.single.flagsCollection.isButton, isTrue);
      expectNoDuplicateAnnouncements(tester, 'tile acionável');

      await tester.tap(find.text('Item acionável'));
      await tester.pump();
      expect(events.map((CapturedEvent e) => e.$1), contains('navigate'));
    });

    testWidgets('AccessibleListTile acionável + label + headingLevel: foco de '
        'teclado religado ao nó nomeado (Tab e leitor)', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      final events = await pumpFixture(
        tester,
        const SduiFixturePayload(
          screenId: 'tile-label-test',
          title: 'Tile',
          initialData: <String, Object>{},
          rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = Column(children: [
  SemanticHeader(text: "Itens", level: 2),
  AccessibleListTile(
    title: "Item acionável",
    subtitle: "Detalhe do item",
    label: "Abrir item acionável, detalhe do item",
    hint: "Toque para abrir o item",
    headingLevel: 3,
    onTap: event "navigate" { screenId: "details" },
  ),
]);
''',
        ),
        theme: acessiliaTestTheme(),
      );
      final h3 = _headings(tester, 3);
      expect(h3, hasLength(1));
      expect(h3.single.label, 'Abrir item acionável, detalhe do item');
      expect(h3.single.flagsCollection.isButton, isTrue);
      expect(h3.single.hasAction(SemanticsAction.tap), isTrue);
      expect(
        h3.single.hasAction(SemanticsAction.focus),
        isTrue,
        reason:
            'nó nomeado precisa aceitar foco do leitor de tela; sem '
            'isso o Tab pousa no tile excluído e o leitor silencia',
      );
      expectNoDuplicateAnnouncements(tester, 'tile rotulado');

      // Leitor pousando no nó leva o foco de teclado ao mesmo tile.
      final node = tester.semantics.find(find.text('Item acionável'));
      node.owner!.performAction(node.id, SemanticsAction.focus);
      await tester.pump();
      expect(_focusedDescription(), 'Item acionável');

      // Tab também: o nó H3+botão fica isFocused na semântica.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (_focusedDescription() == 'Item acionável') break;
      }
      expect(_focusedDescription(), 'Item acionável');
      await tester.pump();
      final focusedHeadings = _headings(tester, 3)
          .where(
            (SemanticsData d) =>
                d.flagsCollection.isFocused == ui.Tristate.isTrue,
          )
          .toList();
      expect(
        focusedHeadings.map((SemanticsData d) => d.label).toList(),
        <String>['Abrir item acionável, detalhe do item'],
        reason: 'o H3 focado por Tab tem de estar isFocused',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(events.map((CapturedEvent e) => e.$1), contains('navigate'));
    });
  });

  group('ordem de Tab: AppBar alcançável, skip link intacto', () {
    testWidgets(
      'Tab: skip link, AppBar, preferências, conteúdo (nesta ordem)',
      (WidgetTester tester) async {
        ensureSemantics(tester);
        await pumpScreenPage(tester, 'materials');

        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        final stops = <String>[];
        for (var i = 0; i < 5; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          stops.add(_focusedDescription());
        }
        expect(stops, <String>[
          'skip-link',
          'Atalhos de teclado (Alt+H)',
          'Recarregar tela (F5)',
          'preferencias-acessibilidade',
          // Primeiro interativo do conteúdo, sem tabular a lista.
          'Abrir Cálculo Diferencial e Integral',
        ], reason: 'ordem de Tab inesperada: $stops');
      },
    );

    testWidgets(
      'Enter no skip link pula AppBar/preferências e cai no conteúdo',
      (WidgetTester tester) async {
        ensureSemantics(tester);
        await pumpScreenPage(tester, 'materials');

        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(_focusedDebugLabel(), 'skip-link');

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(_focusedDebugLabel(), 'conteudo-principal');

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(
          _focusedDescription(),
          'Abrir Cálculo Diferencial e Integral',
          reason:
              'depois do skip link o Tab tem de ser o primeiro '
              'interativo do conteúdo, não voltar à AppBar',
        );
      },
    );
  });
}
