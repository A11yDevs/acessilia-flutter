import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

/// Client do Acessilia Core real (A11yDevs/acessilia), contrato conferido
/// em produção (https://www.acessilia3.inf.ufg.br) e no código do Core
/// (`frontend/clients/api_client.py`, `backend/api/routes/jobs.py`):
///
/// - `POST /api/v1/jobs` multipart: `document_file`, `mode=normal`,
///   `thinking_mode=false`, `source`, `email` opcional → 202
///   `{task_id, job_token, position, message}`.
/// - `GET /api/v1/jobs/{task_id}` com header `X-Job-Token` →
///   `{task_id, arquivo, status, progresso, etapa_atual, erros,
///   download_url, ...}`; status: queued|processing|cancelling|done|
///   error|cancelled. `download_url` = `{web}/download/{token}`.
/// - `POST /api/v1/jobs/{task_id}/cancel` com `X-Job-Token`.
/// - `GET /api/v1/download/{token}` → formatos; 
///   `GET /api/v1/download/{token}/{format}` → arquivo (html, txt, ...).
/// - `GET /api/v1/health`.
/// - Autenticação opcional da API: header `X-API-Key`.
class BotAcessClient {
  BotAcessClient({
    required String baseUrl,
    this.apiKey,
    this.testMode = false,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 60),
  })  : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        _httpClient = httpClient ?? http.Client();

  /// Origem do Core, sem barra final (ex.: https://www.acessilia3.inf.ufg.br).
  final String baseUrl;
  final String? apiKey;
  final bool testMode;
  final Duration timeout;
  final http.Client _httpClient;

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        if (apiKey != null && apiKey!.isNotEmpty) 'X-API-Key': apiKey!,
      };

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  /// Envia o arquivo ao Core e devolve o recibo `{task_id, job_token, ...}`.
  Future<Map<String, dynamic>> submitJob({
    required List<int> fileBytes,
    required String filename,
    String? mimeType,
    String? email,
    String source = 'acessilia-flutter',
  }) async {
    if (testMode) {
      final taskId = 'test${filename.hashCode.abs()}';
      return {
        'task_id': taskId,
        'job_token': 'test-token-$taskId',
        'position': 1,
        'message': 'Job enfileirado (modo teste)',
      };
    }
    final request = http.MultipartRequest('POST', _uri('/api/v1/jobs'))
      ..headers.addAll(_headers)
      ..fields['mode'] = 'normal'
      ..fields['thinking_mode'] = 'false'
      ..fields['source'] = source;
    if (email != null && email.isNotEmpty) request.fields['email'] = email;
    request.files.add(http.MultipartFile.fromBytes(
      'document_file',
      fileBytes,
      filename: filename,
      contentType: _mediaType(mimeType, filename),
    ));
    final streamed = await _httpClient.send(request).timeout(timeout);
    final response = await http.Response.fromStream(streamed);
    return _parse(response);
  }

  /// Como [submitJob], mas o arquivo vai em streaming do disco:
  /// material de 50 MB não é carregado inteiro na memória.
  Future<Map<String, dynamic>> submitJobFile({
    required File file,
    required String filename,
    String? mimeType,
    String? email,
    String source = 'acessilia-flutter',
  }) async {
    if (testMode) {
      return submitJob(
        fileBytes: const [],
        filename: filename,
        mimeType: mimeType,
        email: email,
        source: source,
      );
    }
    final request = http.MultipartRequest('POST', _uri('/api/v1/jobs'))
      ..headers.addAll(_headers)
      ..fields['mode'] = 'normal'
      ..fields['thinking_mode'] = 'false'
      ..fields['source'] = source;
    if (email != null && email.isNotEmpty) request.fields['email'] = email;
    request.files.add(http.MultipartFile(
      'document_file',
      file.openRead(),
      await file.length(),
      filename: filename,
      contentType: _mediaType(mimeType, filename),
    ));
    final streamed = await _httpClient.send(request).timeout(timeout);
    final response = await http.Response.fromStream(streamed);
    return _parse(response);
  }

  /// Compat: lê o arquivo local e submete ao Core.
  Future<Map<String, dynamic>> sendDocumentForProcessing({
    required String documentId,
    required String filePath,
    required String mimeType,
    String? email,
    Map<String, dynamic>? metadata,
  }) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw StateError('Arquivo do material não encontrado para envio ao Core.');
    }
    return submitJob(
      fileBytes: await file.readAsBytes(),
      filename: filePath.split(RegExp(r'[/\\]')).last,
      mimeType: mimeType,
      email: email,
    );
  }

  Future<Map<String, dynamic>> checkJobStatus(String taskId,
      {String? jobToken}) async {
    if (testMode) {
      return {
        'task_id': taskId,
        'arquivo': 'teste.pdf',
        'status': 'done',
        'progresso': 100.0,
        'etapa_atual': 'Concluído (modo teste)',
        'erros': <String>[],
        'download_url': '$baseUrl/download/test-token-$taskId',
      };
    }
    final response = await _httpClient
        .get(_uri('/api/v1/jobs/${Uri.encodeComponent(taskId)}'),
            headers: _jobHeaders(jobToken))
        .timeout(timeout);
    return _parse(response);
  }

  Future<Map<String, dynamic>> cancelJob(String taskId,
      {String? jobToken}) async {
    if (testMode) return {'task_id': taskId, 'status': 'cancelled'};
    final response = await _httpClient
        .post(_uri('/api/v1/jobs/${Uri.encodeComponent(taskId)}/cancel'),
            headers: _jobHeaders(jobToken))
        .timeout(timeout);
    return _parse(response);
  }

  Future<Map<String, dynamic>> checkHealth() async {
    if (testMode) return {'status': 'ok', 'testMode': true};
    final response =
        await _httpClient.get(_uri('/api/v1/health'), headers: _headers).timeout(timeout);
    return _parse(response);
  }

  /// Baixa um formato do resultado. [tokenOrUrl] aceita o token puro ou a
  /// `download_url` devolvida pelo job (`.../download/{token}`).
  Future<Uint8List> fetchProcessedFile(String tokenOrUrl,
      {String format = 'html'}) async {
    final token = extractDownloadToken({'download_url': tokenOrUrl}) ?? tokenOrUrl;
    if (testMode) {
      return utf8.encode(
          '<html lang="pt-BR"><body><h1>Conteúdo processado (modo teste)</h1>'
          '<p>Token: $token</p></body></html>');
    }
    final response = await _httpClient
        .get(
            _uri('/api/v1/download/${Uri.encodeComponent(token)}/'
                '${Uri.encodeComponent(format)}'),
            headers: _headers)
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw StateError(
          'Falha ao baixar arquivo processado do Core: ${response.statusCode}');
    }
    return response.bodyBytes;
  }

  /// Extrai o token de download de `download_url`/`downloadUrl`/`token`.
  String? extractDownloadToken(Map<String, dynamic> jobData) {
    final direct = jobData['download_token'] ?? jobData['token'];
    if (direct is String && direct.isNotEmpty) return direct;
    final url = jobData['download_url'] ?? jobData['downloadUrl'] ?? jobData['resultUrl'];
    if (url is String && url.isNotEmpty) {
      final match = RegExp(r'/download/([A-Za-z0-9_-]+)').firstMatch(url);
      if (match != null) return match.group(1);
    }
    return null;
  }

  String getDownloadUrl(String token, {String format = 'html'}) =>
      '$baseUrl/api/v1/download/$token/$format';

  Map<String, String> _jobHeaders(String? jobToken) => {
        ..._headers,
        if (jobToken != null && jobToken.isNotEmpty) 'X-Job-Token': jobToken,
      };

  MediaType? _mediaType(String? mimeType, String filename) {
    if (mimeType != null && mimeType.contains('/')) {
      try {
        return MediaType.parse(mimeType);
      } catch (_) {}
    }
    return null;
  }

  Map<String, dynamic> _parse(http.Response response) {
    if (response.statusCode >= 400) {
      throw StateError(
          'Core respondeu ${response.statusCode}: ${response.body}');
    }
    final body = jsonDecode(response.body);
    if (body is Map) return Map<String, dynamic>.from(body);
    return {'data': body};
  }
}
