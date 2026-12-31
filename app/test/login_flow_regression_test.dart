import 'dart:convert';

import 'package:acessilia_app/main.dart';
import 'package:acessilia_app/src/data/api_service.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// Regressão do bug relatado no Linux: digitar e-mail/senha, clicar
/// "Entrar" e voltar para a home de boas-vindas em vez de entrar.
///
/// O servidor falso reproduz o contrato REAL de produção
/// (`authResponse` em server/lib/src/routes/sdui_routes.dart):
/// sucesso devolve `success` + `user` + `token` E os campos de
/// compatibilidade `ok`/`userId`/`userName`/`email`/`role`; o
/// dashboard só vem `ready` com `Authorization: Bearer <token>`,
/// sem ele vem o estado anônimo ("Entre para continuar" + Entrar).
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<List<String>> pumpAppAtLogin(
    WidgetTester tester, {
    String password = 'senha-certa',
  }) async {
    useTallViewport(tester);
    final requests = <String>[];
    Future<http.Response> fakeServer(http.Request request) async {
      final path = request.url.path;
      final query = request.url.hasQuery ? '?${request.url.query}' : '';
      requests.add(
        '${request.method} $path$query '
        'auth=${request.headers['authorization']}',
      );
      if (request.method == 'POST' && path.endsWith('/api/v1/auth/login')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['email'] == 'maria@ufg.br' &&
            body['password'] == 'senha-certa') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'success': true,
              'user': <String, Object?>{
                'id': 7,
                'name': 'Maria Silva',
                'socialName': null,
                'email': 'maria@ufg.br',
                'status': 'ACTIVE',
                'roles': <String>['DISCENTE'],
                'permissions': <String>[],
              },
              'token': 'token-de-teste',
              'csrfToken': 'csrf-de-teste',
              'expiresAt': '2026-12-26T00:00:00.000Z',
              'method': 'bearer',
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
        }
        return http.Response(
          jsonEncode(<String, Object?>{
            'success': false,
            'error': 'invalid_credentials',
            'message': 'E-mail ou senha inválidos.',
            'ok': false,
          }),
          401,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      }
      final segments = request.url.pathSegments;
      final screenId = segments.isEmpty ? '' : segments.last;
      final variant =
          screenId == 'dashboard' &&
              request.headers['authorization'] != 'Bearer token-de-teste'
          ? 'errorAnonymous'
          : 'ready';
      final payload = fixturePayload(screenId, variant);
      return http.Response(
        jsonEncode(<String, Object?>{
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

    const baseUrl = 'https://www.acessilia3.inf.ufg.br/app';
    await tester.pumpWidget(
      MaterialApp(
        theme: acessiliaTestTheme(platform: TargetPlatform.linux),
        home: RfwScreenPage(
          screenId: 'home',
          focusContentOnLoad: false,
          repository: RfwRepository(
            baseUrl: baseUrl,
            httpClient: MockClient(fakeServer),
          ),
          apiService: ApiService(
            baseUrl: baseUrl,
            httpClient: MockClient(fakeServer),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bem-vindo à Acessília'), findsOneWidget);

    await tester.tap(find.text('Entrar na sua conta'));
    await tester.pumpAndSettle();
    expect(find.text('Acesse sua conta'), findsOneWidget);

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(2));
    // Digitação caractere a caractere, como no teclado real: cada
    // tecla dispara fieldChanged e reconstrói a tela remota.
    var typed = '';
    for (final char in 'maria@ufg.br'.split('')) {
      typed += char;
      await tester.enterText(fields.at(0), typed);
      await tester.pump();
    }
    typed = '';
    for (final char in password.split('')) {
      typed += char;
      await tester.enterText(fields.at(1), typed);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    return requests;
  }

  Future<void> expectDashboard(
    WidgetTester tester,
    List<String> requests,
  ) async {
    await tester.pumpAndSettle();
    expect(
      find.text('Bem-vindo à Acessília'),
      findsNothing,
      reason: 'voltou para a home de boas-vindas; pedidos: $requests',
    );
    expect(
      find.text('Acesse sua conta'),
      findsNothing,
      reason: 'continuou no login; pedidos: $requests',
    );
    expect(
      find.text('Bem-vindo, Maria Silva'),
      findsOneWidget,
      reason: 'dashboard autenticado não apareceu; pedidos: $requests',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ApiService.tokenPrefsKey), 'token-de-teste');
    expect(prefs.getString('acessilia_user_id'), '7');
  }

  testWidgets('login válido com clique/toque fica no dashboard', (
    WidgetTester tester,
  ) async {
    final requests = await pumpAppAtLogin(tester);
    await tester.tap(find.text('Entrar'));
    await expectDashboard(tester, requests);
  });

  // A URL vai para o log do servidor: nome, perfil e e-mail de quem
  // entrou não podem aparecer nela (#46).
  testWidgets('login não põe dados da pessoa na URL do painel', (
    WidgetTester tester,
  ) async {
    final requests = await pumpAppAtLogin(tester);
    await tester.tap(find.text('Entrar'));
    await expectDashboard(tester, requests);
    expect(
      requests.where((request) => request.contains('/screens/dashboard')),
      <String>[
        'GET /app/api/v1/screens/dashboard auth=Bearer token-de-teste',
      ],
    );
    for (final request in requests) {
      expect(request, isNot(contains('?')), reason: request);
    }
  });

  testWidgets('login apaga as telas em cache de quem usou antes', (
    WidgetTester tester,
  ) async {
    const oldKey = 'rfw_cache_dashboard_role=ADMIN&userName=Outra Pessoa';
    final requests = await pumpAppAtLogin(tester);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(oldKey, '{}');
    await prefs.setString('rfw_cache_materials', '{}');
    await tester.tap(find.text('Entrar'));
    await expectDashboard(tester, requests);
    expect(prefs.containsKey(oldKey), isFalse);
    expect(prefs.containsKey('rfw_cache_materials'), isFalse);
    // Só a cópia da pessoa atual fica.
    expect(prefs.getString('rfw_cache_dashboard'), contains('Maria Silva'));
  });

  testWidgets('login válido com Enter no botão Entrar fica no dashboard', (
    WidgetTester tester,
  ) async {
    final requests = await pumpAppAtLogin(tester);
    // Do campo de senha, Tab passa por "Mostrar senha" e cai no
    // botão Entrar (ordem real de teclado da tela).
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await expectDashboard(tester, requests);
  });

  testWidgets('login válido com Espaço no botão Entrar fica no dashboard', (
    WidgetTester tester,
  ) async {
    final requests = await pumpAppAtLogin(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await expectDashboard(tester, requests);
  });

  testWidgets('login válido com Enter no campo de senha fica no dashboard', (
    WidgetTester tester,
  ) async {
    final requests = await pumpAppAtLogin(tester);
    // enterText já deixou o foco no campo de senha; Enter ali é a
    // ação "done" do teclado (submitOnEnter do campo de senha).
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await expectDashboard(tester, requests);
  });

  testWidgets('depois do login, voltar não cai na home de boas-vindas', (
    WidgetTester tester,
  ) async {
    final requests = await pumpAppAtLogin(tester);
    await tester.tap(find.text('Entrar'));
    await expectDashboard(tester, requests);

    // Alt+Seta esquerda é o "voltar" do app: com o painel como raiz
    // da pilha, não há home anônima embaixo para cair.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();

    expect(find.text('Bem-vindo à Acessília'), findsNothing);
    expect(find.text('Entrar na sua conta'), findsNothing);
    expect(find.text('Bem-vindo, Maria Silva'), findsOneWidget);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(navigator.canPop(), isFalse);
  });

  testWidgets('senha errada fica no login, avisa e foca o campo de senha', (
    WidgetTester tester,
  ) async {
    await pumpAppAtLogin(tester, password: 'senha-errada');
    await tester.tap(find.text('Entrar'));
    // Sem pumpAndSettle: ele avança o relógio falso além dos 10s do
    // SnackBar assertivo e a mensagem some antes da asserção.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Bem-vindo à Acessília'), findsNothing);
    expect(find.text('Acesse sua conta'), findsOneWidget);
    expect(find.text('E-mail ou senha inválidos.'), findsOneWidget);
    final focusContext = FocusManager.instance.primaryFocus?.context;
    EditableText? focusedField;
    focusContext?.visitAncestorElements((element) {
      if (element.widget is EditableText) {
        focusedField = element.widget as EditableText;
        return false;
      }
      return true;
    });
    expect(
      focusedField?.controller.text,
      'senha-errada',
      reason: 'foco pós-erro deveria estar no campo de senha',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ApiService.tokenPrefsKey), isNull);
  });

  test('abertura do app: sessão salva abre no painel, sem sessão na home', () {
    expect(initialScreenIdForToken('token-de-teste'), 'dashboard');
    expect(initialScreenIdForToken(''), 'home');
    expect(initialScreenIdForToken(null), 'home');
  });

  testWidgets('app com sessão salva abre no painel, não nas boas-vindas', (
    WidgetTester tester,
  ) async {
    useTallViewport(tester);
    SharedPreferences.setMockInitialValues(<String, Object>{
      ApiService.tokenPrefsKey: 'token-de-teste',
    });
    await tester.pumpWidget(
      AcessiliaApp(
        repository: repositoryServingFixtures(),
        initialScreenId: initialScreenIdForToken('token-de-teste'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bem-vindo à Acessília'), findsNothing);
    expect(find.text('Entrar na sua conta'), findsNothing);
    expect(find.text('Bem-vindo, Maria Silva'), findsOneWidget);
  });

  testWidgets('painel anônimo com token expirado limpa a sessão salva', (
    WidgetTester tester,
  ) async {
    useTallViewport(tester);
    SharedPreferences.setMockInitialValues(<String, Object>{
      ApiService.tokenPrefsKey: 'token-expirado',
      'acessilia_user_id': '7',
    });
    // Servidor não reconhece o token: dashboard vem anônimo.
    final repository = RfwRepository(
      baseUrl: 'https://www.acessilia3.inf.ufg.br/app',
      httpClient: MockClient((http.Request request) async {
        final payload = fixturePayload('dashboard', 'errorAnonymous');
        return http.Response(
          jsonEncode(<String, Object?>{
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
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: acessiliaTestTheme(platform: TargetPlatform.linux),
        home: RfwScreenPage(screenId: 'dashboard', repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Entre para continuar'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ApiService.tokenPrefsKey), isNull);
    expect(prefs.getString('acessilia_user_id'), isNull);
  });
}
