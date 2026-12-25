import 'dart:async';

import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Regra de Jonathan: nada de seta de voltar na barra superior (o
/// leitor de tela lê só "botão", sem rótulo); voltar é sempre o
/// botão "Voltar" com texto no conteúdo da tela (servidor).
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('tela empilhada não mostra seta de voltar na AppBar', (
    WidgetTester tester,
  ) async {
    final pending = Completer<http.Response>();
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((http.Request request) => pending.future),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => RfwScreenPage(
                    screenId: 'admin_institutions',
                    repository: repository,
                  ),
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Com a rota empilhada (canPop), o AppBar padrão mostraria a
    // seta; aqui ela não pode existir.
    expect(find.byType(BackButton), findsNothing);
    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.automaticallyImplyLeading, isFalse);
    expect(appBar.leading, isNull);

    // Encerra o loading para não deixar timer pendente no teste.
    pending.complete(http.Response('indisponível', 503));
    await tester.pumpAndSettle();
  });

  testWidgets('erro do cliente tem Voltar com texto e ele desempilha', (
    WidgetTester tester,
  ) async {
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient(
        (http.Request request) async => http.Response('indisponível', 503),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => RfwScreenPage(
                    screenId: 'admin_institutions',
                    repository: repository,
                  ),
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.byType(BackButton), findsNothing);
    expect(find.text('Voltar'), findsOneWidget);
    await tester.tap(find.text('Voltar'));
    await tester.pumpAndSettle();
    expect(find.text('abrir'), findsOneWidget);
  });
}
