import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acessilia_app/main.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Semântica da página que hospeda as telas SDUI (RfwScreenPage/AcessiliaApp):
/// loading anunciado, erro/offline legível uma vez, botões de recuperação
/// rotulados, envio anunciado e botão de áudio com nome acessível.
///
/// Mira o comportamento CORRETO pós-correção. Se algum teste aqui falhar
/// porque a correção da tela ainda não foi entregue, é pendência de
/// integração — não afrouxar o teste.

/// Ver `ensureSemantics` em support/sdui_test_harness.dart: o
/// testWidgets já liga a semântica e descarta o handle dele antes da
/// verificação de fim de teste; um segundo handle via addTearDown
/// reprova todo teste com "A SemanticsHandle was active at the end
/// of the test" (causa da falha em massa no CI).
void _ensureSemantics(WidgetTester tester) {
  assert(
    tester.binding.semanticsEnabled,
    'semântica desligada: testWidgets(semanticsEnabled: false) exige '
    'descartar o SemanticsHandle dentro do corpo do teste',
  );
}

List<SemanticsData> _allSemantics(WidgetTester tester) {
  SemanticsNode? root;
  void search(PipelineOwner owner) {
    root ??= owner.semanticsOwner?.rootSemanticsNode;
    owner.visitChildren(search);
  }

  search(tester.binding.rootPipelineOwner);
  final result = <SemanticsData>[];
  void visit(SemanticsNode node) {
    result.add(node.getSemanticsData());
    node.visitChildren((SemanticsNode child) {
      visit(child);
      return true;
    });
  }

  final rootNode = root;
  if (rootNode != null) visit(rootNode);
  return result;
}

int _announcementCount(WidgetTester tester, String needle) {
  return _allSemantics(tester)
      .where(
        (SemanticsData d) =>
            d.label.contains(needle) ||
            d.hint.contains(needle) ||
            d.value.contains(needle) ||
            d.tooltip.contains(needle),
      )
      .length;
}

SemanticsData _singleAnnouncement(WidgetTester tester, String needle) {
  final matches = _allSemantics(tester)
      .where(
        (SemanticsData d) =>
            d.label.contains(needle) ||
            d.hint.contains(needle) ||
            d.value.contains(needle) ||
            d.tooltip.contains(needle),
      )
      .toList();
  expect(
    matches,
    hasLength(1),
    reason:
        '"$needle" deveria ser anunciado uma vez; nós: '
        '${matches.map((SemanticsData d) => '[label=${d.label} hint=${d.hint} tooltip=${d.tooltip}]').join(' ')}',
  );
  return matches.single;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('loading da tela é anunciado (semanticsLabel no indicador)', (
    WidgetTester tester,
  ) async {
    _ensureSemantics(tester);
    final pending = Completer<http.Response>();
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((http.Request request) => pending.future),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RfwScreenPage(screenId: 'home', repository: repository),
      ),
    );
    await tester.pump();

    final indicator = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(
      indicator.semanticsLabel,
      isNotNull,
      reason:
          'CircularProgressIndicator de loading precisa de '
          'semanticsLabel (ex.: "Carregando tela") para o leitor de tela',
    );
    expect(indicator.semanticsLabel, contains('Carregando'));
    // Indicador + texto visível não podem anunciar a mesma frase duas
    // vezes: um dos dois sai da semântica (como em AccessibleLoading).
    expect(_announcementCount(tester, 'Carregando a tela'), 1);

    // Encerra o loading para não deixar timer/future pendente no teste.
    pending.complete(http.Response('indisponível', 503));
    await tester.pumpAndSettle();
  });

  testWidgets('offline: cabeçalho, aviso e botões anunciados uma vez', (
    WidgetTester tester,
  ) async {
    _ensureSemantics(tester);
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((http.Request request) async {
        throw const SocketException('Connection refused');
      }),
    );

    await tester.pumpWidget(AcessiliaApp(repository: repository));
    await tester.pumpAndSettle();

    final header = _singleAnnouncement(tester, 'Modo Offline');
    expect(header.flagsCollection.isHeader, isTrue);
    expect(header.headingLevel, greaterThanOrEqualTo(1));

    expect(
      _announcementCount(tester, 'Sem conexão no momento'),
      1,
      reason: 'banner offline não pode duplicar a leitura',
    );

    for (final label in <String>['Tentar novamente', 'Reconectar']) {
      final button = _singleAnnouncement(tester, label);
      expect(button.flagsCollection.isButton, isTrue, reason: label);
      expect(button.hasAction(SemanticsAction.tap), isTrue, reason: label);
    }
  });

  testWidgets('erro de tela: mensagem uma vez e recuperação rotulada', (
    WidgetTester tester,
  ) async {
    _ensureSemantics(tester);
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((http.Request request) async {
        throw const SocketException('Connection refused');
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RfwScreenPage(screenId: 'materials', repository: repository),
      ),
    );
    await tester.pumpAndSettle();

    expect(_announcementCount(tester, 'Não foi possível carregar a tela'), 1);
    final retry = _singleAnnouncement(tester, 'Tentar novamente');
    expect(retry.flagsCollection.isButton, isTrue);
    expect(retry.hasAction(SemanticsAction.tap), isTrue);
    // Ícone decorativo de erro não vira imagem sem nome na semântica.
    final unnamedImages = _allSemantics(tester).where(
      (SemanticsData d) => d.flagsCollection.isImage && d.label.trim().isEmpty,
    );
    expect(unnamedImages, isEmpty);
  });

  testWidgets('envio em andamento é anunciado (LinearProgressIndicator)', (
    WidgetTester tester,
  ) async {
    _ensureSemantics(tester);
    final submitPending = Completer<http.Response>();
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
  SemanticHeader(text: "Feedback", level: 1),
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
        return submitPending.future;
      }
      return http.Response('Not found', 404);
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: mockClient,
    );

    await tester.pumpWidget(AcessiliaApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar'));
    await tester.pump();

    final indicator = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(
      indicator.semanticsLabel,
      isNotNull,
      reason:
          'indicador de envio precisa de semanticsLabel '
          '(ex.: "Enviando…") — estado não pode ser só visual',
    );
    expect(
      indicator.semanticsLabel!.toLowerCase(),
      anyOf(contains('enviando'), contains('carregando')),
    );

    submitPending.complete(
      http.Response(
        jsonEncode(<String, dynamic>{'ok': true, 'message': 'Recebido!'}),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(_announcementCount(tester, 'Recebido!'), greaterThanOrEqualTo(1));
  });

  testWidgets('botão de reproduzir áudio tem nome acessível (tooltip/label)', (
    WidgetTester tester,
  ) async {
    _ensureSemantics(tester);
    final mockClient = MockClient((http.Request request) async {
      if (request.url.path == '/api/v1/screens/home') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'screenId': 'home',
            'title': 'Ouvir material',
            'initialData': <String, dynamic>{},
            'rfwtxt': r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = Column(children: [
  SemanticHeader(text: "Ouvir material", level: 1),
  AccessibleButton(
    label: "Carregar áudio",
    onPressed: event "playAudio" { url: "http://localhost:8080/audio.wav" },
  ),
]);
''',
          }),
          200,
        );
      }
      if (request.url.path == '/audio.wav') {
        return http.Response.bytes(<int>[1, 2, 3, 4], 200);
      }
      return http.Response('Not found', 404);
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: mockClient,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RfwScreenPage(screenId: 'home', repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Carregar áudio'));
    await tester.pumpAndSettle();

    final playButton = find.widgetWithIcon(IconButton, Icons.play_circle);
    expect(playButton, findsOneWidget);
    final iconButton = tester.widget<IconButton>(playButton);
    expect(
      iconButton.tooltip,
      isNotNull,
      reason:
          'IconButton de play/pause precisa de tooltip '
          '(ex.: "Reproduzir áudio") — ícone sozinho não tem nome',
    );
    expect(iconButton.tooltip!.trim(), isNotEmpty);
    // Nenhum IconButton da página (AppBar inclusa) pode ficar sem nome.
    for (final button in tester.widgetList<IconButton>(
      find.byType(IconButton),
    )) {
      expect(button.tooltip, isNotNull);
      expect(button.tooltip!.trim(), isNotEmpty);
    }

    // E o nome chega à árvore de semântica como botão acionável.
    final namedButtons = _allSemantics(tester).where(
      (SemanticsData d) =>
          d.flagsCollection.isButton &&
          (d.label.toLowerCase().contains('reproduzir') ||
              d.label.toLowerCase().contains('ouvir') ||
              d.tooltip.toLowerCase().contains('reproduzir') ||
              d.tooltip.toLowerCase().contains('ouvir')),
    );
    expect(
      namedButtons,
      isNotEmpty,
      reason: 'nenhum botão de áudio com nome acessível na semântica',
    );
    expect(namedButtons.first.hasAction(SemanticsAction.tap), isTrue);
  });
}
