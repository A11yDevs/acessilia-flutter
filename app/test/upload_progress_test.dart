import 'dart:convert';

import 'package:acessilia_app/src/data/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Etapa 6 (cliente): upload reporta progresso e aceita o 202
/// assíncrono do servidor (recebido, processamento agendado).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('uploadMaterial reporta progresso até 100% e aceita 202', () async {
    final progress = <double>[];
    String? contentType;
    final api = ApiService(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((request) async {
        contentType = request.headers['content-type'];
        expect(request.body, contains('name="file"'));
        expect(request.body, contains('aula.pdf'));
        return http.Response(
          jsonEncode({
            'success': true,
            'processing': {'queued': true},
          }),
          202,
          headers: const {'content-type': 'application/json'},
        );
      }),
    );

    await api.uploadMaterial(
      title: 'Aula',
      subjectId: 1,
      category: 'OUTRO',
      filename: 'aula.pdf',
      bytes: List.filled(256 * 1024, 0x20),
      onProgress: progress.add,
    );

    expect(contentType, startsWith('multipart/form-data; boundary='));
    expect(progress, isNotEmpty);
    expect(progress.last, 1.0);
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
    }
    expect(progress.first, greaterThan(0));
    expect(progress.first, lessThan(1));
  });

  test('uploadMaterial sem onProgress continua funcionando', () async {
    final api = ApiService(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient(
        (request) async => http.Response('{"success":true}', 202),
      ),
    );
    await api.uploadMaterial(
      title: 'Aula',
      subjectId: 1,
      category: 'OUTRO',
      filename: 'aula.pdf',
      bytes: const [1, 2, 3],
    );
  });
}
