import 'dart:async';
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

/// Etapa C de acessibilidade (bloqueantes do juiz 87):
/// 6) upload: título obrigatório em texto, erro associado ao
///    campo/arquivo com foco no que falta, servidor amigável;
/// 7) botões submit/TTS/download com carregando/desabilitado
///    anunciado no próprio botão (isLoading do cliente);
/// 8) admin de funções nomeia o usuário (tela e confirmação),
///    valores fechados em seletores e datas validadas;
/// 10) F5/Alt+Seta não destroem formulário editado: ignorados com
///    foco em campo, confirmação fora dele.

const String _imports = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;
''';

String? _focusedDebugLabel() => FocusManager.instance.primaryFocus?.debugLabel;

/// Campo de texto pelo valor atual do controlador (o texto digitado
/// não é um widget Text descendente do TextField).
Finder _textFieldWithValue(String value) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.controller?.text == value,
);

/// Foco de teclado no botão pelo caminho do leitor de tela
/// (ação semântica de foco), para provar que ele é preservado
/// durante o andamento — toque não dá foco de teclado.
Future<void> _focusButton(WidgetTester tester, String label) async {
  final node = tester.semantics.find(find.text(label));
  node.owner!.performAction(node.id, SemanticsAction.focus);
  await tester.pump();
}

Future<void> _altLeft(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.pumpAndSettle();
}

/// Repositório que serve telas RFW escritas no teste e conta as
/// buscas de tela (para provar que F5 recarregou ou não).
class _FakeScreens {
  _FakeScreens(this.screens, {this.onPost, this.onGet});

  final Map<String, ({String title, String rfwtxt, Map<String, Object> data})>
  screens;
  final Future<http.Response> Function(http.Request request)? onPost;
  final Future<http.Response> Function(http.Request request)? onGet;
  int screenFetches = 0;
  int posts = 0;

  RfwRepository get repository => RfwRepository(
    baseUrl: 'http://localhost:8080',
    httpClient: MockClient((http.Request request) async {
      if (request.method == 'POST') {
        posts++;
        if (onPost != null) return onPost!(request);
        return http.Response(
          jsonEncode({'message': 'Enviado.'}),
          200,
          headers: const {'content-type': 'application/json'},
        );
      }
      final screenId = request.url.pathSegments.last;
      final screen = screens[screenId];
      if (screen != null) {
        screenFetches++;
        return http.Response(
          jsonEncode({
            'screenId': screenId,
            'title': screen.title,
            'rfwtxt': screen.rfwtxt,
            'initialData': screen.data,
          }),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (onGet != null) return onGet!(request);
      return http.Response('Not found', 404);
    }),
  );
}

Future<void> _pumpPage(
  WidgetTester tester,
  String screenId,
  RfwRepository repository, {
  ApiService? apiService,
}) async {
  useTallViewport(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: acessiliaTestTheme(platform: TargetPlatform.linux),
      home: RfwScreenPage(
        screenId: screenId,
        repository: repository,
        apiService: apiService,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('6) upload', () {
    Future<void> openUploadDialog(
      WidgetTester tester, {
      required Future<http.Response> Function(http.Request) apiHandler,
    }) async {
      const base = 'http://localhost:8080';
      final fake = _FakeScreens({
        'materials': (
          title: 'Materiais',
          rfwtxt:
              '''
$_imports
widget root = ListView(children: [
  ElevatedButton(
    onPressed: event "uploadMaterial" {},
    child: Text(text: "Enviar material"),
  ),
]);
''',
          data: const <String, Object>{},
        ),
      });
      await _pumpPage(
        tester,
        'materials',
        fake.repository,
        apiService: ApiService(
          baseUrl: base,
          httpClient: MockClient(apiHandler),
        ),
      );
      await tester.tap(find.text('Enviar material').first);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    }

    testWidgets('título obrigatório em texto e flag; erro associado ao '
        'campo e ao arquivo, com foco no que falta', (tester) async {
      ensureSemantics(tester);
      await openUploadDialog(
        tester,
        apiHandler: (request) async => http.Response(
          jsonEncode({
            'subjects': [
              {'id': 1, 'code': 'INF101', 'name': 'Algoritmos'},
            ],
          }),
          200,
          headers: const {'content-type': 'application/json'},
        ),
      );

      final title = singleAnnouncement(tester, 'Título do material');
      expect(title.label, contains('obrigatório'));
      expect(title.flagsCollection.isRequired, ui.Tristate.isTrue);
      expect(
        singleAnnouncement(tester, 'Selecionar arquivo').label,
        contains('obrigatório'),
      );
      expect(
        singleAnnouncement(tester, 'Disciplina').label,
        contains('obrigatório'),
      );

      // Enviar sem título e sem arquivo: os dois erros ficam
      // associados ao campo/botão deles, uma vez cada, e o foco
      // vai ao primeiro que falta (o título).
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.text('Enviar material'),
            )
            .last,
      );
      await tester.pumpAndSettle();

      final titleAfter = singleAnnouncement(tester, 'Título do material');
      expect(titleAfter.hint, contains('Preencha o título do material'));
      expect(titleAfter.validationResult, ui.SemanticsValidationResult.invalid);
      expect(announcementCount(tester, 'Preencha o título do material'), 1);
      final fileAfter = singleAnnouncement(tester, 'Selecionar arquivo');
      expect(fileAfter.hint, contains('Selecione o arquivo do material'));
      expect(fileAfter.validationResult, ui.SemanticsValidationResult.invalid);
      expect(announcementCount(tester, 'Selecione o arquivo do material'), 1);
      expect(_focusedDebugLabel(), 'titulo-do-material');

      // Título preenchido, arquivo faltando: o foco vai ao botão
      // do arquivo e o erro do título some.
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField).first,
        ),
        'Aula de grafos',
      );
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.text('Enviar material'),
            )
            .last,
      );
      await tester.pumpAndSettle();
      expect(announcementCount(tester, 'Preencha o título do material'), 0);
      expect(_focusedDebugLabel(), 'arquivo-do-material');
    });

    testWidgets('erro do servidor é amigável, sem Exception crua', (
      tester,
    ) async {
      ensureSemantics(tester);
      await openUploadDialog(
        tester,
        apiHandler: (request) async => http.Response(
          jsonEncode({
            'message': 'Suas disciplinas estão indisponíveis no momento.',
          }),
          503,
          headers: const {'content-type': 'application/json'},
        ),
      );
      expect(
        find.textContaining('disciplinas estão indisponíveis'),
        findsOneWidget,
      );
      expect(find.textContaining('Exception'), findsNothing);
    });

    test('uploadMaterial traduz a recusa do servidor sem Exception', () async {
      final api = ApiService(
        baseUrl: 'http://localhost:8080',
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({'message': 'Arquivo maior que o limite de 50 MB.'}),
            413,
            headers: const {'content-type': 'application/json'},
          ),
        ),
      );
      await expectLater(
        api.uploadMaterial(
          title: 'Aula',
          subjectId: 1,
          category: 'OUTRO',
          filename: 'aula.pdf',
          bytes: const [1, 2, 3],
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', contains('50 MB'))
              .having((e) => e.statusCode, 'statusCode', 413),
        ),
      );
    });
  });

  group('7) botões em andamento', () {
    testWidgets('submit/TTS/download: carregando e desabilitado no '
        'próprio botão, sem disparo duplicado', (tester) async {
      ensureSemantics(tester);
      final submitGate = Completer<http.Response>();
      final downloadGate = Completer<http.Response>();
      final ttsGate = Completer<http.Response>();
      final fake = _FakeScreens(
        {
          'busy': (
            title: 'Ações',
            rfwtxt:
                '''
$_imports
widget root = ListView(children: [
  AccessibleButton(
    label: "Salvar dados",
    isLoading: data.isSubmitting,
    busyKey: "/api/v1/actions/submit",
    onPressed: event "submit" { endpoint: "/api/v1/actions/submit", busyKey: "/api/v1/actions/submit" },
  ),
  AccessibleButton(
    label: "Ouvir o texto",
    isLoading: data.isGeneratingAudio,
    busyKey: "tts:texto",
    onPressed: event "tts" { text: "Texto do material", busyKey: "tts:texto" },
  ),
  AccessibleButton(
    label: "Baixar arquivo",
    isLoading: data.isDownloading,
    busyKey: "/api/v1/materials/42/download",
    onPressed: event "download" {
      url: "/api/v1/materials/42/download",
      filename: "material.html",
      busyKey: "/api/v1/materials/42/download"
    },
  ),
]);
''',
            data: const <String, Object>{},
          ),
        },
        onPost: (request) => submitGate.future,
        onGet: (request) => downloadGate.future,
      );
      final api = ApiService(
        baseUrl: 'http://localhost:8080',
        httpClient: MockClient((request) => ttsGate.future),
      );
      await _pumpPage(tester, 'busy', fake.repository, apiService: api);

      Future<void> expectBusy(String label) async {
        final node = singleAnnouncement(tester, label);
        expect(node.flagsCollection.isButton, isTrue, reason: label);
        expect(
          node.flagsCollection.isEnabled,
          ui.Tristate.isFalse,
          reason: '$label deveria estar desabilitado em andamento',
        );
        expect(node.hint, contains('Carregando, aguarde'), reason: label);
        expect(node.flagsCollection.isLiveRegion, isTrue, reason: label);
        // Aria-disabled focável: o foco de quem apertou NÃO some
        // durante o andamento (nó focado na semântica).
        expect(
          node.flagsCollection.isFocused,
          ui.Tristate.isTrue,
          reason: '$label perdeu o foco durante o carregamento',
        );
      }

      // Submit em andamento.
      await _focusButton(tester, 'Salvar dados');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await expectBusy('Salvar dados');
      await tester.tap(find.text('Salvar dados'), warnIfMissed: false);
      await tester.pump();
      expect(fake.posts, 1, reason: 'submit duplicado disparou de novo');
      submitGate.complete(
        http.Response(
          jsonEncode({'message': 'Dados salvos.'}),
          200,
          headers: const {'content-type': 'application/json'},
        ),
      );
      await tester.pumpAndSettle();
      expect(
        singleAnnouncement(tester, 'Salvar dados').flagsCollection.isEnabled,
        isNot(ui.Tristate.isFalse),
      );

      // TTS em andamento (servidor devolve vazio: erro tratado).
      await _focusButton(tester, 'Ouvir o texto');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await expectBusy('Ouvir o texto');
      ttsGate.complete(http.Response.bytes(const [], 200));
      await tester.pumpAndSettle();
      expect(find.textContaining('não devolveu áudio'), findsOneWidget);

      // Download em andamento (servidor recusa: mensagem tratada).
      await _focusButton(tester, 'Baixar arquivo');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await expectBusy('Baixar arquivo');
      downloadGate.complete(http.Response('erro', 500));
      await tester.pumpAndSettle();
      expect(
        singleAnnouncement(tester, 'Baixar arquivo').flagsCollection.isEnabled,
        isNot(ui.Tristate.isFalse),
      );
    });
    testWidgets('loading é só do botão apertado; os outros do mesmo '
        'tipo aguardam focáveis, sem spinner nem disparo', (tester) async {
      ensureSemantics(tester);
      final announcements = captureAnnouncements(tester);
      final gates = <String, Completer<http.Response>>{};
      var downloads = 0;
      final fake = _FakeScreens(
        {
          'downloads': (
            title: 'Downloads',
            rfwtxt:
                '''
$_imports
widget root = ListView(children: [
  AccessibleButton(
    label: "Baixar material A",
    variant: "outlined",
    isLoading: data.isDownloading,
    busyKey: "/api/v1/materials/1/download",
    onPressed: event "download" {
      url: "/api/v1/materials/1/download",
      filename: "a.html",
      busyKey: "/api/v1/materials/1/download"
    },
  ),
  AccessibleButton(
    label: "Baixar material B",
    variant: "outlined",
    isLoading: data.isDownloading,
    busyKey: "/api/v1/materials/2/download",
    onPressed: event "download" {
      url: "/api/v1/materials/2/download",
      filename: "b.html",
      busyKey: "/api/v1/materials/2/download"
    },
  ),
]);
''',
            data: const <String, Object>{},
          ),
        },
        onGet: (request) {
          downloads++;
          return (gates[request.url.path] ??= Completer<http.Response>())
              .future;
        },
      );
      await _pumpPage(tester, 'downloads', fake.repository);

      await _focusButton(tester, 'Baixar material A');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final a = singleAnnouncement(tester, 'Baixar material A');
      expect(a.hint, contains('Carregando, aguarde'));
      expect(a.flagsCollection.isEnabled, ui.Tristate.isFalse);
      expect(
        a.flagsCollection.isFocused,
        ui.Tristate.isTrue,
        reason: 'foco sumiu do botão em andamento',
      );
      final b = singleAnnouncement(tester, 'Baixar material B');
      expect(
        b.hint,
        isNot(contains('Carregando, aguarde')),
        reason: 'botão B fingiu carregar junto',
      );
      expect(b.hint, contains('Aguarde a ação em andamento'));
      expect(b.flagsCollection.isEnabled, ui.Tristate.isFalse);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Enter no botão em andamento: anuncia, não dispara de novo.
      announcements.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(downloads, 1);
      expect(
        announcements.any((m) => m.contains('já está em andamento')),
        isTrue,
        reason: 'Enter em andamento foi silêncio: $announcements',
      );

      gates['/api/v1/materials/1/download']!.complete(
        http.Response('erro', 500),
      );
      await tester.pumpAndSettle();
      final aAfter = singleAnnouncement(tester, 'Baixar material A');
      expect(aAfter.flagsCollection.isEnabled, isNot(ui.Tristate.isFalse));
      expect(
        aAfter.flagsCollection.isFocused,
        ui.Tristate.isTrue,
        reason: 'foco não ficou no botão ao terminar',
      );
      expect(
        singleAnnouncement(
          tester,
          'Baixar material B',
        ).flagsCollection.isEnabled,
        isNot(ui.Tristate.isFalse),
      );
    });
  });

  group('8) admin, seletores e datas', () {
    testWidgets('funções nomeiam a usuária na tela e na confirmação', (
      tester,
    ) async {
      ensureSemantics(tester);
      await pumpScreenPage(tester, 'admin_user_roles');

      expect(find.text('Funções de Maria Silva'), findsWidgets);
      expect(find.textContaining('maria.silva@ufg.br'), findsOneWidget);
      expect(
        find.text('Adicionar a função selecionada a Maria Silva'),
        findsOneWidget,
      );
      // Seletor fechado de função, obrigatório em texto.
      final select = singleAnnouncement(tester, 'Função a adicionar');
      expect(select.label, contains('obrigatório'));

      await tester.tap(find.text('Remover Estudante de Maria Silva'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.text('Remover a função Estudante de Maria Silva?'),
        findsOneWidget,
      );
      expect(find.textContaining('perderá o acesso'), findsOneWidget);
      // Cancelar focado: Enter acidental não remove.
      expect(FocusManager.instance.primaryFocus?.context?.widget, isA<Focus>());
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      // Adicionar sem selecionar: erro associado ao seletor.
      await tester.tap(
        find.text('Adicionar a função selecionada a Maria Silva'),
      );
      await tester.pumpAndSettle();
      expect(
        announcementCount(
          tester,
          'Selecione uma opção para o campo Função a adicionar',
        ),
        1,
      );
      // O erro mora no próprio nó do seletor (rótulo + hint +
      // inválido + obrigatório), que também recebe o foco.
      final selectAfter = allSemantics(tester)
          .singleWhere((d) => d.label.startsWith('Função a adicionar'));
      expect(selectAfter.hint, contains('Selecione uma opção'));
      expect(
        selectAfter.validationResult,
        ui.SemanticsValidationResult.invalid,
      );
      expect(selectAfter.flagsCollection.isRequired, ui.Tristate.isTrue);
      expect(selectAfter.flagsCollection.isFocused, ui.Tristate.isTrue);
    });

    testWidgets('seletor de formato emite o valor fechado escolhido', (
      tester,
    ) async {
      ensureSemantics(tester);
      final events = await pumpFixture(tester, fixturePayload('preferences'));
      expect(find.text('HTML'), findsWidgets);

      await tester.tap(find.text('HTML').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('PDF acessível').last);
      await tester.pumpAndSettle();

      final changed = events.where(
        (e) =>
            e.$1 == 'fieldChanged' && e.$2['key'] == 'preferredDownloadFormat',
      );
      expect(changed, isNotEmpty);
      expect(changed.last.$2['value'], 'PDF_UA');
    });

    testWidgets('funções do usuário são caixas marcáveis com resumo', (
      tester,
    ) async {
      ensureSemantics(tester);
      final events = await pumpFixture(
        tester,
        fixturePayload('admin_users_form'),
      );

      // Status também é seletor fechado.
      expect(
        singleAnnouncement(tester, 'Status do usuário').label,
        contains('obrigatório'),
      );
      // Professor e Revisor vêm marcados (códigos da rota).
      expect(
        find.textContaining('Selecionado em Funções do usuário:'),
        findsOneWidget,
      );
      expect(find.textContaining('Professor'), findsWidgets);

      await tester.tap(find.text('Monitor Acadêmico'));
      await tester.pumpAndSettle();
      final changed = events.where(
        (e) => e.$1 == 'fieldChanged' && e.$2['key'] == 'roleCodes',
      );
      expect(changed, isNotEmpty);
      expect(changed.last.$2['value'], contains('MONITOR'));
      expect(changed.last.$2['value'], contains('PROFESSOR'));
    });

    testWidgets('instituição, UF e campus são seletores fechados', (
      tester,
    ) async {
      ensureSemantics(tester);
      await pumpFixture(tester, fixturePayload('admin_campuses_form'));
      expect(find.text('Universidade Federal de Goiás (UFG)'), findsOneWidget);
      expect(find.textContaining('GO - Goiás'), findsOneWidget);

      await pumpFixture(tester, fixturePayload('admin_departments_form'));
      expect(find.text('Campus Goiânia (GOI)'), findsOneWidget);
    });

    testWidgets('data inválida e término antes do início são '
        'reprovados com erro associado', (tester) async {
      ensureSemantics(tester);
      await pumpScreenPage(tester, 'admin_academic_periods_form');

      // Valor inicial ISO da fixture é exibido em dia/mês/ano e há
      // botão de calendário nomeado para o campo.
      expect(find.text('01/02/2026'), findsOneWidget);
      expect(
        find.byTooltip('Escolher data no calendário: Data de início'),
        findsOneWidget,
      );
      // O calendário abre como alternativa a digitar.
      await tester.tap(
        find.byTooltip('Escolher data no calendário: Data de início'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text('Cancelar'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsNothing);

      // Campos de texto da tela: código, início, término.
      final startField = find.byType(TextField).at(1);
      await tester.enterText(startField, '31/02/2026');
      await tester.tap(find.textContaining('Salvar alterações'));
      await tester.pumpAndSettle();
      expect(
        announcementCount(tester, 'Informe uma data válida'),
        1,
        reason: '31/02 não existe e o erro fica associado ao campo',
      );

      await tester.enterText(startField, '01/02/2026');
      final endField = find.byType(TextField).at(2);
      await tester.enterText(endField, '01/01/2026');
      await tester.tap(find.textContaining('Salvar alterações'));
      await tester.pumpAndSettle();
      expect(find.textContaining('data de término é anterior'), findsWidgets);
      // O erro mora NO campo de término: hint + inválido +
      // obrigatório no próprio nó, uma vez só, com foco nele.
      final endNodes = allSemantics(tester)
          .where((d) => d.label.startsWith('Data de término'))
          .toList();
      expect(
        endNodes,
        hasLength(1),
        reason: 'nós: ${endNodes.map(describeNode).join(' | ')}',
      );
      final endNode = endNodes.single;
      expect(endNode.hint, contains('data de término é anterior'));
      expect(endNode.validationResult, ui.SemanticsValidationResult.invalid);
      expect(endNode.flagsCollection.isRequired, ui.Tristate.isTrue);
      expect(endNode.flagsCollection.isFocused, ui.Tristate.isTrue);
      expect(
        announcementCount(tester, 'data de término é anterior'),
        1,
        reason:
            'nós: ${allSemantics(tester).where((d) => d.hint.contains('anterior') || d.label.contains('anterior')).map(describeNode).join(' | ')}',
      );

      // Corrigir o término limpa o erro associado.
      await tester.enterText(endField, '30/06/2026');
      await tester.pumpAndSettle();
      final endFixed = allSemantics(tester)
          .singleWhere((d) => d.label.startsWith('Data de término'));
      expect(endFixed.hint, isNot(contains('anterior')));
      expect(
        endFixed.validationResult,
        isNot(ui.SemanticsValidationResult.invalid),
      );
    });

    testWidgets('multi-select obrigatório: erro no grupo com foco '
        'nele; Tab vai à primeira caixa e marcar limpa', (tester) async {
      ensureSemantics(tester);
      final fake = _FakeScreens({
        'multi': (
          title: 'Funções',
          rfwtxt:
              '''
$_imports
widget root = ListView(children: [
  AccessibleMultiSelectField(
    label: "Funções do usuário",
    required: true,
    helperText: "Marque todas as funções deste usuário.",
    options: data.roleOptions,
    initialValue: data.form.roleCodes,
    onChanged: event "fieldChanged" { key: "roleCodes" },
  ),
  SizedBox(height: 16.0),
  AccessibleButton(
    label: "Salvar usuário",
    isLoading: data.isSubmitting,
    busyKey: "/api/v1/actions/submit",
    onPressed: event "submit" {
      endpoint: "/api/v1/actions/submit",
      busyKey: "/api/v1/actions/submit"
    },
  ),
]);
''',
          data: const <String, Object>{
            'roleOptions': <Map<String, Object>>[
              {'value': 'PROFESSOR', 'label': 'Professor'},
              {'value': 'REVISOR', 'label': 'Revisor'},
            ],
            'form': <String, Object>{'roleCodes': ''},
          },
        ),
      });
      await _pumpPage(tester, 'multi', fake.repository);

      final groupBefore = singleAnnouncement(tester, 'Funções do usuário');
      expect(groupBefore.label, contains('obrigatório'));
      expect(groupBefore.flagsCollection.isRequired, ui.Tristate.isTrue);

      await tester.tap(find.text('Salvar usuário'));
      await tester.pumpAndSettle();
      expect(fake.posts, 0, reason: 'enviou sem nenhuma função marcada');
      final groupNodes = allSemantics(tester)
          .where((d) => d.label.startsWith('Funções do usuário'))
          .toList();
      expect(
        groupNodes,
        hasLength(1),
        reason: 'nós: ${groupNodes.map(describeNode).join(' | ')}',
      );
      final group = groupNodes.single;
      expect(group.hint, contains('Selecione pelo menos uma opção'));
      expect(group.validationResult, ui.SemanticsValidationResult.invalid);
      expect(
        group.flagsCollection.isFocused,
        ui.Tristate.isTrue,
        reason: 'foco do erro não pousou no grupo',
      );
      expect(
        announcementCount(tester, 'Selecione pelo menos uma opção'),
        1,
        reason:
            'nós: ${allSemantics(tester).where((d) => d.hint.contains('Selecione pelo menos') || d.label.contains('Selecione pelo menos')).map(describeNode).join(' | ')}',
      );

      // Tab do grupo vai à primeira caixa, anunciada com estado.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final firstBox = singleAnnouncement(tester, 'Professor');
      expect(firstBox.flagsCollection.isFocused, ui.Tristate.isTrue);
      expect(firstBox.flagsCollection.isChecked, ui.CheckedState.isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      final groupAfter = allSemantics(tester)
          .singleWhere((d) => d.label.startsWith('Funções do usuário'));
      expect(groupAfter.hint, isNot(contains('Selecione pelo menos')));
      expect(
        groupAfter.validationResult,
        isNot(ui.SemanticsValidationResult.invalid),
      );
    });
  });

  group('10) atalhos com formulário editado', () {
    _FakeScreens formScreens() => _FakeScreens({
      'home': (
        title: 'Início',
        rfwtxt:
            '''
$_imports
widget root = ListView(children: [
  ElevatedButton(
    onPressed: event "navigate" { screenId: "form" },
    child: Text(text: "Abrir formulário"),
  ),
]);
''',
        data: const <String, Object>{},
      ),
      'form': (
        title: 'Formulário',
        rfwtxt:
            '''
$_imports
widget root = ListView(children: [
  AccessibleTextField(
    label: "Nome",
    required: true,
    initialValue: data.form.name,
    onChanged: event "fieldChanged" { key: "name" },
  ),
  SizedBox(height: 16.0),
  OutlinedButton(
    onPressed: event "back" {},
    child: Text(text: "Voltar"),
  ),
  OutlinedButton(
    onPressed: event "navigate" { screenId: "home", discardForm: true },
    child: Text(text: "Cancelar"),
  ),
  AccessibleButton(
    label: "Salvar nome",
    isLoading: data.isSubmitting,
    busyKey: "/api/v1/actions/submit",
    onPressed: event "submit" { endpoint: "/api/v1/actions/submit", busyKey: "/api/v1/actions/submit" },
  ),
]);
''',
        data: const <String, Object>{
          'form': <String, Object>{'name': 'Maria'},
        },
      ),
    });

    testWidgets('F5 com foco no campo é ignorado; fora dele, '
        'confirma antes de descartar', (tester) async {
      ensureSemantics(tester);
      final announcements = captureAnnouncements(tester);
      final fake = formScreens();
      await _pumpPage(tester, 'form', fake.repository);
      final fetchesAfterLoad = fake.screenFetches;

      final field = _textFieldWithValue('Maria');
      await tester.enterText(field, 'Maria Editada');
      await tester.pumpAndSettle();
      announcements.clear();

      // Foco ainda no campo: F5 ignorado e anunciado, nada some.
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(fake.screenFetches, fetchesAfterLoad);
      expect(find.text('Maria Editada'), findsOneWidget);
      expect(
        announcements.any((a) => a.contains('Recarregar ignorado')),
        isTrue,
        reason: 'F5 ignorado precisa ser anunciado: $announcements',
      );

      // Fora do campo (Tab até o botão): F5 pede confirmação.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Descartar alterações?'), findsOneWidget);
      await tester.tap(find.text('Continuar editando'));
      await tester.pumpAndSettle();
      expect(fake.screenFetches, fetchesAfterLoad);
      expect(find.text('Maria Editada'), findsOneWidget);

      // Confirmando, recarrega e o formulário volta ao inicial.
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar e recarregar a tela'));
      await tester.pumpAndSettle();
      expect(fake.screenFetches, fetchesAfterLoad + 1);
      expect(find.text('Maria'), findsOneWidget);
      expect(find.text('Maria Editada'), findsNothing);
    });

    testWidgets('Alt+Seta com formulário editado confirma; limpo, '
        'volta direto', (tester) async {
      ensureSemantics(tester);
      final announcements = captureAnnouncements(tester);
      final fake = formScreens();
      await _pumpPage(tester, 'home', fake.repository);

      await tester.tap(find.text('Abrir formulário'));
      await tester.pumpAndSettle();
      expect(find.text('Salvar nome'), findsOneWidget);

      // Limpo: volta sem diálogo.
      await _altLeft(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Abrir formulário'), findsOneWidget);

      await tester.tap(find.text('Abrir formulário'));
      await tester.pumpAndSettle();
      final field = _textFieldWithValue('Maria');
      await tester.enterText(field, 'Maria Editada');
      await tester.pumpAndSettle();
      announcements.clear();

      // Com foco no campo: ignorado e anunciado, continua na tela.
      await _altLeft(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Salvar nome'), findsOneWidget);
      expect(
        announcements.any((a) => a.contains('Voltar ignorado')),
        isTrue,
        reason: 'Alt+Seta ignorado precisa ser anunciado: $announcements',
      );

      // Fora do campo: confirmação; cancelar mantém a edição.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await _altLeft(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Continuar editando'));
      await tester.pumpAndSettle();
      expect(find.text('Maria Editada'), findsOneWidget);

      // Confirmando o descarte, volta.
      await _altLeft(tester);
      await tester.tap(find.text('Descartar e voltar à tela anterior'));
      await tester.pumpAndSettle();
      expect(find.text('Abrir formulário'), findsOneWidget);
    });
    testWidgets('botão Voltar e voltar do sistema confirmam o '
        'descarte; limpo, voltam direto', (tester) async {
      ensureSemantics(tester);
      final fake = formScreens();
      await _pumpPage(tester, 'home', fake.repository);
      await tester.tap(find.text('Abrir formulário'));
      await tester.pumpAndSettle();

      // Limpo: voltar do sistema sai direto, sem diálogo.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Abrir formulário'), findsOneWidget);

      await tester.tap(find.text('Abrir formulário'));
      await tester.pumpAndSettle();
      await tester.enterText(_textFieldWithValue('Maria'), 'Maria Editada');
      await tester.pumpAndSettle();

      // Botão Voltar da tela confirma antes de descartar.
      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Descartar alterações?'), findsOneWidget);
      await tester.tap(find.text('Continuar editando'));
      await tester.pumpAndSettle();
      expect(find.text('Maria Editada'), findsOneWidget);

      // Voltar do sistema também confirma; cancelar mantém.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Continuar editando'));
      await tester.pumpAndSettle();
      expect(find.text('Maria Editada'), findsOneWidget);

      // Confirmando pelo voltar do sistema, sai.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar e voltar à tela anterior'));
      await tester.pumpAndSettle();
      expect(find.text('Abrir formulário'), findsOneWidget);

      // Cancelar (navigate com discardForm) também confirma.
      await tester.tap(find.text('Abrir formulário'));
      await tester.pumpAndSettle();
      await tester.enterText(_textFieldWithValue('Maria'), 'Maria Editada');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Continuar editando'));
      await tester.pumpAndSettle();
      expect(find.text('Maria Editada'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar e sair desta tela'));
      await tester.pumpAndSettle();
      expect(find.text('Abrir formulário'), findsOneWidget);
    });

    testWidgets('F5 e Alt+Seta com formulário limpo e foco no campo '
        'funcionam direto, sem mensagem de perda', (tester) async {
      ensureSemantics(tester);
      final announcements = captureAnnouncements(tester);
      final fake = formScreens();
      await _pumpPage(tester, 'home', fake.repository);
      await tester.tap(find.text('Abrir formulário'));
      await tester.pumpAndSettle();
      final fetchesAfterLoad = fake.screenFetches;

      // Foco no campo, nada editado: F5 recarrega.
      await tester.tap(_textFieldWithValue('Maria'));
      await tester.pumpAndSettle();
      announcements.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(fake.screenFetches, fetchesAfterLoad + 1);
      expect(
        announcements.any((a) => a.contains('ignorado')),
        isFalse,
        reason: 'F5 limpo não pode falar em perda: $announcements',
      );
      expect(
        announcements.any((a) => a.contains('Tela atualizada')),
        isTrue,
        reason: 'F5 limpo anuncia a tela atualizada: $announcements',
      );

      // Foco no campo, nada editado: Alt+Seta volta direto.
      await tester.tap(_textFieldWithValue('Maria'));
      await tester.pumpAndSettle();
      await _altLeft(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Abrir formulário'), findsOneWidget);
    });
  });
}
