import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// Depois de "Sair da conta" o login fica sem nenhuma tela embaixo. O voltar
/// do Android (botão ou gesto) fechava o app; agora leva à tela inicial, como
/// o botão "Voltar" da tela.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  final onLogin = find.text('Acesse sua conta');
  final onHome = find.text('Entrar na sua conta');

  /// O que o Android manda quando a pessoa conclui o gesto de voltar.
  Future<void> backGesture(WidgetTester tester) async {
    Future<void> send(String method, [Object? arguments]) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/backgesture',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, arguments),
          ),
          (_) {},
        );
    await send('startBackGesture', <String, Object?>{
      'touchOffset': <double>[5, 300],
      'progress': 0.0,
      'swipeEdge': 0,
    });
    await send('commitBackGesture');
    await tester.pumpAndSettle();
  }

  RoutePopDisposition disposition(WidgetTester tester) =>
      ModalRoute.of(tester.element(find.byType(Scaffold).last))!.popDisposition;

  testWidgets('botão voltar do sistema leva à tela inicial', (tester) async {
    await pumpScreenPage(tester, 'login');
    expect(onLogin, findsOneWidget);
    // É isto que faz o Android entregar o voltar ao app em vez de fechá-lo.
    expect(disposition(tester), RoutePopDisposition.doNotPop);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(onLogin, findsNothing);
    expect(onHome, findsOneWidget);
    // Na tela inicial o voltar é do sistema de novo: a pessoa sai do app.
    expect(disposition(tester), RoutePopDisposition.bubble);
  });

  testWidgets('gesto de voltar do Android leva à tela inicial', (tester) async {
    await pumpScreenPage(
      tester,
      'login',
      theme: acessiliaTestTheme(platform: TargetPlatform.android),
    );
    await backGesture(tester);
    expect(onLogin, findsNothing);
    expect(onHome, findsOneWidget);
  });

  testWidgets('com campo preenchido, o voltar do sistema confirma uma vez', (
    tester,
  ) async {
    await pumpScreenPage(tester, 'login');
    await tester.enterText(find.byType(EditableText).first, 'a@ufg.br');
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Descartar alterações?'), findsOneWidget);
    await tester.tap(find.text('Continuar editando'));
    await tester.pumpAndSettle();
    expect(find.text('a@ufg.br'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Descartar e voltar à tela inicial'));
    await tester.pumpAndSettle();
    expect(find.text('Descartar alterações?'), findsNothing);
    expect(onHome, findsOneWidget);
  });

  testWidgets('login aberto pela tela inicial volta para a mesma tela', (
    tester,
  ) async {
    await pumpScreenPage(tester, 'home');
    await tester.tap(onHome);
    await tester.pumpAndSettle();
    expect(onLogin, findsOneWidget);
    expect(disposition(tester), RoutePopDisposition.pop);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(onLogin, findsNothing);
    expect(onHome, findsOneWidget);
    // Voltou à que já existia; não empilhou outra.
    expect(find.byType(RfwScreenPage, skipOffstage: false), findsOneWidget);
  });
}
