import 'dart:convert';

import 'package:acessilia_sdui_server/src/integrations/bot_acess/bot_acess_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('BotAcessClient contrato real do Core', () {
    test('submitJob POST /api/v1/jobs multipart document_file', () async {
      final mock = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/jobs');
        expect(request.headers['content-type'],
            contains('multipart/form-data'));
        expect(request.body, contains('name="document_file"'));
        expect(request.body, contains('filename="doc.pdf"'));
        expect(request.body, contains('name="mode"'));
        expect(request.body, contains('acessilia-flutter'));
        return http.Response(
            '{"task_id":"abc123","job_token":"tok-1","position":2,'
            '"message":"na fila"}',
            202);
      });
      final client = BotAcessClient(
          baseUrl: 'https://core.exemplo/', httpClient: mock);
      final result = await client.submitJob(
          fileBytes: [1, 2, 3],
          filename: 'doc.pdf',
          mimeType: 'application/pdf',
          email: 'prof@ufg.br');
      expect(result['task_id'], 'abc123');
      expect(result['job_token'], 'tok-1');
    });

    test('checkJobStatus GET com X-Job-Token e status done', () async {
      final mock = MockClient((request) async {
        expect(request.url.path, '/api/v1/jobs/abc123');
        expect(request.headers['x-job-token'], 'tok-1');
        return http.Response(
            '{"task_id":"abc123","status":"done","progresso":100,'
            '"download_url":"https://core.exemplo/download/tokdl"}',
            200);
      });
      final client =
          BotAcessClient(baseUrl: 'https://core.exemplo', httpClient: mock);
      final result =
          await client.checkJobStatus('abc123', jobToken: 'tok-1');
      expect(result['status'], 'done');
      expect(client.extractDownloadToken(result), 'tokdl');
    });

    test('fetchProcessedFile baixa /api/v1/download/{token}/html', () async {
      final mock = MockClient((request) async {
        expect(request.url.path, '/api/v1/download/tokdl/html');
        return http.Response('<html>ocr</html>', 200);
      });
      final client =
          BotAcessClient(baseUrl: 'https://core.exemplo', httpClient: mock);
      final bytes = await client
          .fetchProcessedFile('https://core.exemplo/download/tokdl');
      expect(utf8.decode(bytes), contains('ocr'));
    });

    test('checkHealth /api/v1/health; erro >=400 lança StateError', () async {
      final ok = BotAcessClient(
          baseUrl: 'https://core.exemplo',
          httpClient: MockClient((r) async {
            expect(r.url.path, '/api/v1/health');
            return http.Response('{"status":"ok"}', 200);
          }));
      expect((await ok.checkHealth())['status'], 'ok');

      final bad = BotAcessClient(
          baseUrl: 'https://core.exemplo',
          httpClient: MockClient(
              (r) async => http.Response('{"detail":"Job not found"}', 404)));
      expect(() => bad.checkJobStatus('x'), throwsA(isA<StateError>()));
    });

    test('modo teste simula recibo e conclusão', () async {
      final client =
          BotAcessClient(baseUrl: 'https://core.exemplo', testMode: true);
      final receipt = await client.submitJob(
          fileBytes: [1], filename: 'a.pdf');
      expect(receipt['task_id'], isNotEmpty);
      expect(receipt['job_token'], isNotEmpty);
      final status = await client.checkJobStatus(receipt['task_id'] as String);
      expect(status['status'], 'done');
      expect(client.extractDownloadToken(status), isNotNull);
    });
  });
}
