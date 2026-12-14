import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Client para integração com o serviço externo de processamento do Core (bot-acess).
///
/// Portado do `acessilia-ufg` (src/integrations/bot-acess/client.js).
///
/// Suporta:
/// - Envio de documentos para processamento (`sendDocumentForProcessing`)
/// - Consulta de status de job (`checkJobStatus`)
/// - Cancelamento de job (`cancelJob`)
/// - Health check do serviço (`checkHealth`)
/// - Download do arquivo processado (`fetchProcessedFile`)
/// - Retry automático em resposta 429 (rate limit)
/// - Modo teste com dados simulados (quando BOT_ACESS_TEST_MODE=true)
class BotAcessClient {
  /// URL base da API do Core (bot-acess).
  final String baseUrl;

  /// Chave de API para autenticação no Core.
  final String? apiKey;

  /// Se verdadeiro, usa dados simulados em vez de chamar a API real.
  final bool testMode;

  final http.Client _httpClient;

  BotAcessClient({
    required this.baseUrl,
    this.apiKey,
    this.testMode = false,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  /// Cabeçalhos de autenticação para requisições ao Core.
  Map<String, String> get _headers {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (apiKey != null && apiKey!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $apiKey';
    }
    return headers;
  }

  /// Envia um documento para processamento no Core.
  ///
  /// Retorna um mapa com `jobId`, `status` e outros metadados do job.
  ///
  /// Em modo teste, retorna dados simulados.
  Future<Map<String, dynamic>> sendDocumentForProcessing({
    required String documentId,
    required String filePath,
    required String mimeType,
    Map<String, dynamic>? metadata,
  }) async {
    if (testMode) {
      return _simulatedJobResponse(documentId, 'PENDING');
    }

    final uri = Uri.parse('$baseUrl/api/v1/documents/process');
    final body = <String, dynamic>{
      'documentId': documentId,
      'filePath': filePath,
      'mimeType': mimeType,
      if (metadata != null) 'metadata': metadata,
    };

    return _postWithRetry(uri, body: body);
  }

  /// Consulta o status de um job de processamento.
  ///
  /// Retorna um mapa com `jobId`, `status`, `progress`, `resultUrl` etc.
  Future<Map<String, dynamic>> checkJobStatus(String jobId) async {
    if (testMode) {
      return _simulatedJobResponse(jobId, 'COMPLETED');
    }

    final uri = Uri.parse('$baseUrl/api/v1/jobs/$jobId');
    return _getWithRetry(uri);
  }

  /// Cancela um job de processamento em andamento.
  Future<Map<String, dynamic>> cancelJob(String jobId) async {
    if (testMode) {
      return {'jobId': jobId, 'status': 'CANCELLED', 'cancelled': true};
    }

    final uri = Uri.parse('$baseUrl/api/v1/jobs/$jobId/cancel');
    return _postWithRetry(uri, body: {});
  }

  /// Verifica se o serviço do Core está saudável.
  Future<Map<String, dynamic>> checkHealth() async {
    if (testMode) {
      return {'status': 'healthy', 'service': 'bot-acess', 'testMode': true};
    }

    final uri = Uri.parse('$baseUrl/health');
    final response = await _httpClient.get(uri, headers: _headers);
    return _parseResponse(response);
  }

  /// Busca o arquivo processado de um job concluído.
  ///
  /// Retorna os bytes do arquivo processado.
  Future<Uint8List> fetchProcessedFile(String jobId) async {
    if (testMode) {
      // Retorna um pequeno arquivo de texto simulado
      return utf8.encode('Conteúdo processado simulado para o job $jobId');
    }

    final downloadUrl = getDownloadUrl(jobId);
    final uri = Uri.parse(downloadUrl);
    final response = await _httpClient.get(uri, headers: _headers);

    if (response.statusCode != 200) {
      throw StateError('Falha ao baixar arquivo processado: ${response.statusCode}');
    }

    return response.bodyBytes;
  }

  /// Extrai o token de download da resposta de um job concluído.
  String? extractDownloadToken(Map<String, dynamic> jobData) {
    return jobData['downloadToken'] as String? ??
        jobData['token'] as String? ??
        jobData['resultUrl'] as String?;
  }

  /// Monta a URL de download para um job concluído.
  String getDownloadUrl(String jobId) {
    return '$baseUrl/api/v1/jobs/$jobId/download';
  }

  // ──────────────────────────────────────────────────────────────
  // Helpers privados
  // ──────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> _getWithRetry(Uri uri,
      {int maxRetries = 3}) async {
    Object? lastException;
    for (var attempt = 0; attempt < maxRetries; attempt++) {
      try {
        final response = await _httpClient.get(uri, headers: _headers);
        if (response.statusCode == 429) {
          await _sleep(Duration(seconds: 2 * (attempt + 1)));
          continue;
        }
        return _parseResponse(response);
      } catch (e) {
        lastException = e;
        if (attempt < maxRetries - 1) {
          await _sleep(Duration(seconds: 2 * (attempt + 1)));
        }
      }
    }
    throw lastException!;
  }

  Future<Map<String, dynamic>> _postWithRetry(Uri uri,
      {required Map<String, dynamic> body, int maxRetries = 3}) async {
    Object? lastException;
    for (var attempt = 0; attempt < maxRetries; attempt++) {
      try {
        final response =
            await _httpClient.post(uri, headers: _headers, body: jsonEncode(body));
        if (response.statusCode == 429) {
          await _sleep(Duration(seconds: 2 * (attempt + 1)));
          continue;
        }
        return _parseResponse(response);
      } catch (e) {
        lastException = e;
        if (attempt < maxRetries - 1) {
          await _sleep(Duration(seconds: 2 * (attempt + 1)));
        }
      }
    }
    throw lastException!;
  }

  Map<String, dynamic> _parseResponse(http.Response response) {
    if (response.statusCode >= 400) {
      throw StateError(
          'Requisição falhou com status ${response.statusCode}: ${response.body}');
    }
    final body = jsonDecode(response.body);
    if (body is Map) {
      return Map<String, dynamic>.from(body);
    }
    return {'data': body};
  }

  Future<void> _sleep(Duration duration) async {
    await Future.delayed(duration);
  }

  Map<String, dynamic> _simulatedJobResponse(String documentId, String status) {
    final jobId = 'job_test_${documentId.hashCode.abs()}';
    return {
      'jobId': jobId,
      'documentId': documentId,
      'status': status,
      'progress': status == 'COMPLETED' ? 100 : 0,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'downloadToken': status == 'COMPLETED' ? 'token_$jobId' : null,
      'resultUrl': status == 'COMPLETED' ? '$baseUrl/api/v1/jobs/$jobId/download' : null,
      'testMode': true,
    };
  }
}
