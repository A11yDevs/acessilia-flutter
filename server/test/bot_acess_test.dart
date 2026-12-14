import 'dart:convert';

import 'package:acessilia_sdui_server/src/integrations/bot_acess/bot_acess_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('BotAcessClient (modo teste)', () {
    late BotAcessClient client;

    setUp(() {
      client = BotAcessClient(
        baseUrl: 'http://localhost:9999',
        testMode: true,
      );
    });

    test('sendDocumentForProcessing retorna job PENDING em modo teste', () async {
      final result = await client.sendDocumentForProcessing(
        documentId: 'doc-1',
        filePath: '/tmp/doc-1.pdf',
        mimeType: 'application/pdf',
      );

      expect(result['jobId'], isNotNull);
      expect(result['status'], 'PENDING');
      expect(result['documentId'], 'doc-1');
      expect(result['testMode'], isTrue);
    });

    test('checkJobStatus retorna job COMPLETED em modo teste', () async {
      final result = await client.checkJobStatus('job-abc');

      expect(result['status'], 'COMPLETED');
      expect(result['progress'], 100);
      expect(result['testMode'], isTrue);
      expect(result['jobId'], isNotEmpty);
    });

    test('cancelJob retorna job CANCELLED em modo teste', () async {
      final result = await client.cancelJob('job-abc');

      expect(result['jobId'], 'job-abc');
      expect(result['status'], 'CANCELLED');
      expect(result['cancelled'], isTrue);
    });

    test('checkHealth retorna healthy em modo teste', () async {
      final result = await client.checkHealth();

      expect(result['status'], 'healthy');
      expect(result['service'], 'bot-acess');
      expect(result['testMode'], isTrue);
    });

    test('fetchProcessedFile retorna bytes simulados em modo teste', () async {
      final bytes = await client.fetchProcessedFile('job-abc');

      expect(bytes, isNotEmpty);
      final text = utf8.decode(bytes);
      expect(text, contains('processado simulado'));
      expect(text, contains('job-abc'));
    });

    test('extractDownloadToken extrai downloadToken', () {
      final token = client.extractDownloadToken({
        'downloadToken': 'tok_123',
        'jobId': 'job-1',
      });
      expect(token, 'tok_123');
    });

    test('extractDownloadToken fallback para token', () {
      final token = client.extractDownloadToken({
        'token': 'tok_fallback',
        'jobId': 'job-1',
      });
      expect(token, 'tok_fallback');
    });

    test('extractDownloadToken fallback para resultUrl', () {
      final token = client.extractDownloadToken({
        'resultUrl': 'http://localhost:9999/api/v1/jobs/job-1/download',
        'jobId': 'job-1',
      });
      expect(token, contains('job-1/download'));
    });

    test('extractDownloadToken retorna null quando não há dados', () {
      final token = client.extractDownloadToken({'jobId': 'job-1'});
      expect(token, isNull);
    });

    test('getDownloadUrl monta URL correta', () {
      final url = client.getDownloadUrl('job-42');
      expect(url, 'http://localhost:9999/api/v1/jobs/job-42/download');
    });
  });

  group('BotAcessClient (modo real com MockClient)', () {
    late BotAcessClient client;

    test('sendDocumentForProcessing envia POST e retorna job', () async {
      final mock = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/documents/process');
        return http.Response(
          '{"jobId":"job_real","status":"PENDING","documentId":"doc-x"}',
          200,
        );
      });
      client = BotAcessClient(
        baseUrl: 'http://localhost:9999',
        testMode: false,
        httpClient: mock,
      );

      final result = await client.sendDocumentForProcessing(
        documentId: 'doc-x',
        filePath: '/tmp/doc-x.pdf',
        mimeType: 'application/pdf',
      );

      expect(result['jobId'], 'job_real');
      expect(result['status'], 'PENDING');
    });

    test('checkJobStatus envia GET e retorna status', () async {
      final mock = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/jobs/job-real');
        return http.Response(
          '{"jobId":"job-real","status":"COMPLETED","progress":100}',
          200,
        );
      });
      client = BotAcessClient(
        baseUrl: 'http://localhost:9999',
        testMode: false,
        httpClient: mock,
      );

      final result = await client.checkJobStatus('job-real');

      expect(result['jobId'], 'job-real');
      expect(result['status'], 'COMPLETED');
      expect(result['progress'], 100);
    });

    test('fetchProcessedFile baixa arquivo processado', () async {
      final mock = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/jobs/job-real/download');
        return http.Response('conteúdo do arquivo', 200);
      });
      client = BotAcessClient(
        baseUrl: 'http://localhost:9999',
        testMode: false,
        httpClient: mock,
      );

      final bytes = await client.fetchProcessedFile('job-real');
      expect(String.fromCharCodes(bytes), 'conteúdo do arquivo');
    });

    test('checkJobStatus lança StateError em status >= 400', () async {
      final mock = MockClient((request) async {
        return http.Response('Not found', 404);
      });
      client = BotAcessClient(
        baseUrl: 'http://localhost:9999',
        testMode: false,
        httpClient: mock,
      );

      expect(() => client.checkJobStatus('job-missing'), throwsA(isA<StateError>()));
    });
  });
}
