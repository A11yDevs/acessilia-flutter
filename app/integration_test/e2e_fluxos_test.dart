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
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/sdui_test_harness.dart';

/// E2E (Etapa 7) dos fluxos principais no app REAL rodando num
/// dispositivo (Linux desktop sob Xvfb no CI/VM, ou aparelho físico):
/// home -> login errado -> login certo -> painel -> materiais ->
/// voltar -> preferências -> sair. O servidor é falso, mas fala o
/// contrato real de produção (mesmas fixtures geradas do
/// `ScreenBuilders` e mesma resposta de auth de `sdui_routes.dart`),
/// para o teste não depender de rede nem tocar em conta demo de
/// produção.
///
/// LIMITE HONESTO: isto prova fluxo, foco e árvore de semântica no
/// app de verdade. NÃO prova a fala de NVDA/TalkBack/VoiceOver/Orca —
/// isso é o roteiro manual em
/// `docs/guides/roteiro-leitores-de-tela.md` (e, no Linux, a árvore
/// AT-SPI exposta ao Orca, verificada à parte na VM).
///
/// Rodar (mesmo comando do CI, job `app-e2e-linux`):
/// `dbus-run-session -- xvfb-run -a flutter test
/// integration_test/e2e_fluxos_test.dart -d linux`
/// A sessão D-Bus é obrigatória sem desktop: sem barramento o app
/// Linux (GTK/AT-SPI + portal do file_picker) nem sobe no
/// dispositivo ("Unable to start the app on the device"). Com tela
/// e sessão reais, o `flutter test ... -d linux` puro basta.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const baseUrl = 'http://localhost:8080';

  /// Servidor falso com estado de sessão: dashboard/materiais só vêm
  /// `ready` com o token do login certo; sem ele, `errorAnonymous`,
  /// como em produção.
  Future<http.Response> fakeServer(http.Request request) async {
    final path = request.url.path;
    http.Response json(Object? body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );
    if (request.method == 'POST' && path.endsWith('/api/v1/auth/login')) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['email'] == 'maria@ufg.br' &&
          body['password'] == 'senha-certa') {
        return json(<String, Object?>{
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
          'token': 'token-e2e',
          'csrfToken': 'csrf-e2e',
          'expiresAt': '2027-12-26T00:00:00.000Z',
          'method': 'bearer',
          'ok': true,
          'userId': '7',
          'userName': 'Maria Silva',
          'email': 'maria@ufg.br',
          'role': 'DISCENTE',
          'message': 'Autenticação bem-sucedida.',
        }, 200);
      }
      return json(<String, Object?>{
        'success': false,
        'error': 'invalid_credentials',
        'message': 'E-mail ou senha inválidos.',
        'ok': false,
      }, 401);
    }
    if (request.method == 'POST' && path.endsWith('/logout')) {
      return json(<String, Object?>{'success': true, 'ok': true}, 200);
    }
    final segments = request.url.pathSegments;
    final screenId = segments.isEmpty ? '' : segments.last;
    final authed = request.headers['authorization'] == 'Bearer token-e2e';
    var variant = 'ready';
    if (!authed && screenId != 'home' && screenId != 'login') {
      // Telas autenticadas sem sessão: estado anônimo real. Telas sem
      // essa variante (details/form) caem no ready público.
      try {
        fixturePayload(screenId, 'errorAnonymous');
        variant = 'errorAnonymous';
      } on StateError {
        variant = 'ready';
      }
    }
    final payload = fixturePayload(screenId, variant);
    return json(<String, Object?>{
      'screenId': payload.screenId,
      'title': payload.title,
      'rfwtxt': payload.rfwtxt,
      'initialData': payload.initialData,
    }, 200);
  }

  Future<void> pumpApp(WidgetTester tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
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
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text);
    if (finder.evaluate().isEmpty) {
      // Janela real (não viewport alta de widget test): item de menu
      // abaixo da dobra só é construído ao rolar.
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  setUp(() {
    // Em dispositivo real não há mock de SharedPreferences: o
    // pumpApp limpa as preferências reais do app de teste.
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('E2E: login errado, login certo, materiais, voltar, '
      'preferências e sair', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(find.text('Bem-vindo à Acessília'), findsOneWidget);
    expectSingleH1(tester, 'E2E home');
    expectInteractiveLabelled(tester, 'E2E home');

    await tapText(tester, 'Entrar na sua conta');
    expect(find.text('Acesse sua conta'), findsOneWidget);
    expectSingleH1(tester, 'E2E login');

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.at(0), 'maria@ufg.br');
    await tester.enterText(fields.at(1), 'senha-errada');
    await tester.pumpAndSettle();
    await tapText(tester, 'Entrar');

    // Senha errada: continua no login e o erro existe na semântica
    // (é o que o leitor anuncia), sem vazar para o painel.
    expect(find.text('Acesse sua conta'), findsOneWidget);
    expect(find.text('Bem-vindo, Maria Silva'), findsNothing);
    expect(
      announcementCount(tester, 'E-mail ou senha inválidos'),
      greaterThanOrEqualTo(1),
      reason: 'erro de login precisa estar na árvore de semântica',
    );

    await tester.enterText(fields.at(1), 'senha-certa');
    await tester.pumpAndSettle();
    await tapText(tester, 'Entrar');
    expect(find.text('Bem-vindo, Maria Silva'), findsOneWidget);
    expectSingleH1(tester, 'E2E painel');
    expectInteractiveLabelled(tester, 'E2E painel');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ApiService.tokenPrefsKey), 'token-e2e');

    await tapText(tester, 'Materiais Acadêmicos');
    expect(find.textContaining('Cálculo Diferencial e Integral'), findsWidgets);
    expectSingleH1(tester, 'E2E materiais');
    expectInteractiveLabelled(tester, 'E2E materiais');

    // Voltar pelo atalho do app (Alt+Seta esquerda): o botão
    // "Voltar" da tela pode estar sob a SnackBar de login na
    // janela real.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    // Voltou ao painel (menu visível na posição de rolagem mantida;
    // o cabeçalho pode estar acima da dobra na janela real).
    expect(find.text('Materiais Acadêmicos'), findsWidgets);
    expect(find.textContaining('Cálculo Diferencial'), findsNothing);

    await tapText(tester, 'Preferências de acessibilidade');
    expect(find.byType(AlertDialog), findsOneWidget);
    expectDialogHeading(tester, 'E2E diálogo de preferências');
    await tapText(tester, 'Fechar');
    expect(find.byType(AlertDialog), findsNothing);
    expectSingleH1(tester, 'E2E painel após fechar preferências');

    await tester.tap(find.byTooltip('Sair da conta'));
    await tester.pumpAndSettle();
    expect(find.text('Acesse sua conta'), findsOneWidget);
    expect(find.byTooltip('Sair da conta'), findsNothing);
    expect(prefs.getString(ApiService.tokenPrefsKey), isNull);
  });

  testWidgets('E2E: sessão salva abre direto no painel', (
    WidgetTester tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await prefs.setString(ApiService.tokenPrefsKey, 'token-e2e');
    // Sem acessilia_user_id: o AcessiliaApp criaria um ApiService
    // próprio e tentaria buscar preferências na rede real.
    addTearDown(prefs.clear);

    await tester.pumpWidget(
      AcessiliaApp(
        initialScreenId: initialScreenIdForToken(
          prefs.getString(ApiService.tokenPrefsKey),
        ),
        repository: RfwRepository(
          baseUrl: baseUrl,
          httpClient: MockClient(fakeServer),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bem-vindo, Maria Silva'), findsOneWidget);
    expect(find.text('Bem-vindo à Acessília'), findsNothing);
  });
}
