import 'dart:convert';

import 'package:acessilia_app/src/data/api_service.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('Enviar material sem disciplina mostra dialogo visivel',
      (tester) async {
    useTallViewport(tester);
    Future<http.Response> fake(http.Request request) async {
      if (request.url.path.endsWith('/materials/upload-subjects')) {
        return http.Response(jsonEncode({'subjects': []}), 200,
            headers: {'content-type': 'application/json'});
      }
      final payload = fixturePayload('materials', 'empty');
      final data = Map<String, Object>.from(payload.initialData)
        ..['canUploadState'] = 'ready';
      return http.Response(
        jsonEncode({
          'screenId': payload.screenId,
          'title': payload.title,
          'rfwtxt': payload.rfwtxt,
          'initialData': data,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    const base = 'http://localhost:8080';
    await tester.pumpWidget(MaterialApp(
      theme: acessiliaTestTheme(platform: TargetPlatform.linux),
      home: RfwScreenPage(
        screenId: 'materials',
        focusContentOnLoad: false,
        repository: RfwRepository(baseUrl: base, httpClient: MockClient(fake)),
        apiService: ApiService(baseUrl: base, httpClient: MockClient(fake)),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar material'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
        find.textContaining('não tem disciplina vinculada'), findsOneWidget);
    expect(find.text('Fechar'), findsOneWidget);
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
