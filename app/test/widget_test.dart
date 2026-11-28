import 'dart:convert';
import 'dart:io';

import 'package:acessilia_app/main.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('AcessiliaApp renders RFW form and submits field values',
      (WidgetTester tester) async {
    Map<String, dynamic>? submittedPayload;

    final mockClient = MockClient((http.Request request) async {
      if (request.url.path == '/api/v1/screens/home') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'screenId': 'home',
            'title': 'Teste RFW',
            'initialData': <String, dynamic>{
              'form': <String, dynamic>{
                'name': '',
                'highContrast': false,
              },
            },
            'rfwtxt': r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = Column(
  crossAxisAlignment: "start",
  children: [
    SemanticHeader(text: "Formulário RFW"),
    AccessibleTextField(
      label: "Nome",
      initialValue: data.form.name,
      onChanged: event "fieldChanged" { key: "name" },
    ),
    AccessibleSwitchTile(
      title: "Alto contraste",
      value: data.form.highContrast,
      onChanged: event "fieldChanged" { key: "highContrast" },
    ),
    ElevatedButton(
      onPressed: event "submit" { endpoint: "/api/v1/actions/submit" },
      child: Text(text: "Enviar"),
    ),
  ],
);
''',
          }),
          200,
        );
      }

      if (request.url.path == '/api/v1/actions/submit') {
        submittedPayload =
            jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'message': 'Recebido com sucesso!',
          }),
          200,
        );
      }

      return http.Response('Not found', 404);
    });

    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: mockClient,
    );

    await tester.pumpWidget(AcessiliaApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('Formulário RFW'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Maria');
    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();

    await tester.tap(find.text('Enviar'));
    await tester.pumpAndSettle();

    expect(submittedPayload?['name'], 'Maria');
    expect(submittedPayload?['highContrast'], isTrue);
    expect(find.text('Recebido com sucesso!'), findsOneWidget);
  });

  testWidgets('AcessiliaApp falls back to offline RFW home when server fails',
      (WidgetTester tester) async {
    final failingClient = MockClient((http.Request request) async {
      throw const SocketException('Connection refused');
    });

    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: failingClient,
    );

    await tester.pumpWidget(AcessiliaApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('Modo Offline'), findsOneWidget);
    expect(find.text('Tentar Novamente'), findsOneWidget);
  });
}
