import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';
import 'notification_stream.dart';

Object? _sanitizeValue(Object? value) {
  if (value is Map) {
    final result = <String, Object>{};
    for (final entry in value.entries) {
      final sanitized = _sanitizeValue(entry.value);
      if (sanitized != null) {
        result[entry.key.toString()] = sanitized;
      }
    }
    return result;
  }
  if (value is List) {
    return value.map(_sanitizeValue).whereType<Object>().toList();
  }
  return value;
}

/// Parsed RFW screen payload returned by the Dart Shelf server.
class RfwScreenData {
  const RfwScreenData({
    required this.screenId,
    required this.title,
    required this.rfwtxt,
    this.initialData = const <String, Object>{},
  });

  factory RfwScreenData.fromJson(Map<String, dynamic> json) {
    final rawInitialData = json['initialData'];
    final initialData = <String, Object>{};
    if (rawInitialData is Map) {
      for (final entry in rawInitialData.entries) {
        final sanitized = _sanitizeValue(entry.value);
        if (sanitized != null) {
          initialData[entry.key.toString()] = sanitized;
        }
      }
    }
    return RfwScreenData(
      screenId: json['screenId'] as String? ?? 'unknown',
      title: json['title'] as String? ?? '',
      rfwtxt: json['rfwtxt'] as String? ?? '',
      initialData: initialData,
    );
  }

  final String screenId;
  final String title;
  final String rfwtxt;
  final Map<String, Object> initialData;
}

/// Result of fetching an [RfwScreenData], including cache/offline metadata.
class RfwFetchResult {
  const RfwFetchResult({
    required this.screen,
    this.isFromCache = false,
    this.isOfflineFallback = false,
  });

  final RfwScreenData screen;
  final bool isFromCache;
  final bool isOfflineFallback;
}

/// Error returned by the backend when a form submission is rejected.
class RfwSubmitException implements Exception {
  const RfwSubmitException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Conclusão de revisão que a tela pode pedir (códigos da API).
enum ReviewConclusion {
  aprovado('APROVADO'),
  reprovado('REPROVADO'),
  correcaoSolicitada('CORRECAO_SOLICITADA'),
  // Encerrar revisão de versão superada por reprocessamento: não
  // publica nem reprova, dispensa justificativa e a versão nova
  // volta à fila. O servidor só aceita se estiver superada mesmo.
  superada('SUPERADA');

  const ReviewConclusion(this.code);
  final String code;

  static ReviewConclusion? fromCode(String code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// Ação de revisão pré-composta pela tela, já validada: iniciar
/// (versão da fila) ou concluir (revisão + decisão). O alvo vem só
/// da query estrita do endpoint, nunca dos valores do formulário.
sealed class ReviewSubmitAction {
  const ReviewSubmitAction();
}

class StartReviewAction extends ReviewSubmitAction {
  const StartReviewAction(this.materialVersionId);
  final int materialVersionId;
}

class ConcludeReviewAction extends ReviewSubmitAction {
  const ConcludeReviewAction(this.reviewId, this.conclusion);
  final int reviewId;
  final ReviewConclusion conclusion;
}

/// Fetches RFW templates from the backend with [SharedPreferences] cache
/// and offline fallback.
class RfwRepository {
  RfwRepository({
    String? baseUrl,
    http.Client? httpClient,
    Future<SharedPreferences> Function()? prefsProvider,
  }) : baseUrl = baseUrl ?? _defaultBaseUrl(),
       _httpClient = httpClient ?? http.Client(),
       _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  /// Endpoints que um formulário SDUI pode submeter. Qualquer outro
  /// caminho (inclusive URL absoluta vinda da tela) é rejeitado: a tela
  /// é conteúdo remoto e não pode apontar o cliente para onde quiser.
  static const allowedSubmitEndpoints = <String>{
    '/api/v1/actions/submit',
    '/api/v1/actions/login',
    '/api/v1/usuarios/preferencias',
    '/api/v1/accessibility-requests',
    // Botões de status da fila: endpoint pré-composto pela tela com
    // query estrita (?id=<n>&status=<código>), validada em
    // _resolveSubmitRoute como remover função.
    '/api/v1/solicitacoes/status',
    // Revisão: iniciar/concluir pré-compostos pela tela com query
    // estrita, validados em tryParseReviewEndpoint.
    '/api/v1/reviews/iniciar',
    '/api/v1/reviews/concluir',
    '/api/v1/admin/backups',
    '/api/v1/admin/system-config',
    // Formulários administrativos (criar = POST, editar = PUT /<id>).
    '/api/v1/admin/institutions',
    '/api/v1/admin/campuses',
    '/api/v1/admin/departments',
    '/api/v1/admin/academic-periods',
    '/api/v1/admin/roles',
    '/api/v1/admin/users',
    // Funções de um usuário: adicionar (valores do formulário) e
    // remover (endpoint pré-composto pela tela com query estrita,
    // validada em _resolveSubmitRoute).
    '/api/v1/admin/user-roles/add',
    '/api/v1/admin/user-roles/remove',
  };

  /// Formulários admin cuja edição a tela expressa como
  /// `<endpoint>?id=<n>`; o cliente traduz para `PUT <endpoint>/<n>`
  /// (a rota real do servidor). Sem `id`, é criação: `POST <endpoint>`.
  static const _adminFormEndpoints = <String>{
    '/api/v1/admin/institutions',
    '/api/v1/admin/campuses',
    '/api/v1/admin/departments',
    '/api/v1/admin/academic-periods',
    '/api/v1/admin/roles',
    '/api/v1/admin/users',
  };

  final String baseUrl;
  final http.Client _httpClient;
  final Future<SharedPreferences> Function() _prefsProvider;

  /// Eventos SSE de notificação republicados para as telas abertas
  /// (a tela de notificações se atualiza sem roubar foco; o anúncio
  /// ao leitor de tela é feito uma vez, no nível do app).
  final StreamController<NotificationEvent> _notificationEvents =
      StreamController<NotificationEvent>.broadcast();

  Stream<NotificationEvent> get notificationEvents =>
      _notificationEvents.stream;

  void publishNotificationEvent(NotificationEvent event) {
    if (!_notificationEvents.isClosed) _notificationEvents.add(event);
  }

  void dispose() {
    unawaited(_notificationEvents.close());
    _httpClient.close();
  }

  /// Apaga o cache de TODAS as telas SDUI, sem mexer na sessão.
  ///
  /// O login também chama: a chave do painel é a mesma para qualquer
  /// usuário, e a cópia de quem usou o aparelho antes não pode
  /// aparecer se a primeira carga do painel falhar.
  Future<void> clearCachedScreens() async {
    try {
      final prefs = await _prefsProvider();
      final cacheKeys = prefs
          .getKeys()
          .where((key) => key.startsWith('rfw_cache_'))
          .toList();
      for (final key in cacheKeys) {
        await prefs.remove(key);
      }
    } catch (_) {
      // Sem acesso às preferências: nada a limpar por aqui.
    }
  }

  /// Logout de verdade no cliente: apaga o cache de TODAS as telas SDUI
  /// (que podem conter dados do usuário) e a sessão salva (token/userId).
  /// As preferências de acessibilidade locais NÃO são apagadas: elas valem
  /// também antes do login e precisam sobreviver ao sair.
  Future<void> clearCachedScreensAndSession() async {
    await clearCachedScreens();
    try {
      final prefs = await _prefsProvider();
      await prefs.remove(ApiService.tokenPrefsKey);
      await prefs.remove('acessilia_user_id');
    } catch (_) {
      // Sem acesso às preferências: nada a limpar por aqui; o logout na
      // API já removeu o token pelo caminho dela.
    }
  }

  static String _defaultBaseUrl() {
    const defined = String.fromEnvironment('SDUI_BASE_URL');
    if (defined.isNotEmpty) {
      return defined;
    }
    // Default to production URL for all platforms (Android, iOS, Desktop, Web)
    // Use --dart-define=SDUI_BASE_URL=http://10.0.2.2:8080 for Android emulator development
    return 'https://www.acessilia3.inf.ufg.br/app';
  }

  Future<RfwFetchResult> fetchScreen(
    String screenId, {
    Map<String, String> queryParams = const <String, String>{},
  }) async {
    final uri = Uri.parse('$baseUrl/api/v1/screens/$screenId')
        .replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final cacheKey = _cacheKey(screenId, queryParams);

    try {
      // Telas protegidas resolvem a identidade pelo Bearer da sessão
      // (mesmo token do ApiService); sem ele a tela caía no estado de
      // "precisa entrar" mesmo com o usuário logado.
      final response = await _httpClient
          .get(uri, headers: await _authHeaders())
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 403 || response.statusCode == 404) {
        // Tela dedicada de erro (forbidden/not_found): o servidor
        // responde 403/404 COM a tela renderizável (heading,
        // mensagem e saída acessíveis). Mostrar essa tela, nunca
        // servir cache nem cair no erro genérico de conexão.
        final errorScreen = _parseErrorScreen(response.body);
        if (errorScreen != null) {
          return RfwFetchResult(screen: errorScreen);
        }
        // 404 sem tela dedicada: segue o caminho comum abaixo
        // (cache/offline ou erro genérico), como antes.
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        // Negativa explícita do servidor: não servir a cópia em cache
        // de uma sessão anterior/outro usuário.
        throw Exception('Você precisa entrar na sua conta para ver esta tela.');
      }
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final screen = RfwScreenData.fromJson(decoded);
          if (screen.screenId == screenId && screen.rfwtxt.isNotEmpty) {
            final prefs = await _prefsProvider();
            await prefs.setString(cacheKey, response.body);
            return RfwFetchResult(screen: screen);
          }
        }
      }
    } on Exception catch (error) {
      if (error.toString().contains('precisa entrar na sua conta')) rethrow;
      // Fallback to cache or bundled offline RFW template below.
    } catch (_) {
      // Fallback to cache or bundled offline RFW template below.
    }

    final cached = await _readCachedScreen(cacheKey);
    if (cached != null) {
      return cached;
    }

    if (screenId == 'home') {
      return RfwFetchResult(
        screen: _offlineHomeFallback(),
        isOfflineFallback: true,
      );
    }

    throw Exception(
      'Não foi possível carregar a tela. Verifique sua conexão com a '
      'internet e tente novamente.',
    );
  }

  /// Payload de tela dedicada de erro (`forbidden`/`not_found`)
  /// vindo com 403/404, ou `null` se o corpo não for essa tela
  /// (ex.: JSON de erro comum de um servidor antigo).
  RfwScreenData? _parseErrorScreen(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final screen = RfwScreenData.fromJson(decoded);
        if ((screen.screenId == 'forbidden' ||
                screen.screenId == 'not_found') &&
            screen.rfwtxt.isNotEmpty) {
          return screen;
        }
      }
    } on FormatException {
      // Corpo não-JSON: não é tela de erro.
    }
    return null;
  }

  Future<String> submitForm(
    String endpoint,
    Map<String, Object> payload,
  ) async {
    final route = _resolveSubmitRoute(endpoint, payload);
    final uri = Uri.parse('$baseUrl${route.path}');
    final headers = <String, String>{
      'content-type': 'application/json; charset=utf-8',
      ...await _authHeaders(),
    };
    // Endpoint pré-composto com query (remover função): o corpo é
    // exatamente o alvo da query. Mandar os valores do formulário
    // junto faria o campo "adicionar função" poder trocar o alvo da
    // remoção no servidor.
    final body = jsonEncode(
      _normalizePayload(route.payloadOverride ?? payload),
    );
    final response =
        await (route.isEdit
                ? _httpClient.put(uri, headers: headers, body: body)
                : _httpClient.post(uri, headers: headers, body: body))
            .timeout(const Duration(seconds: 5));

    final message = _serverMessage(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return message ?? 'Resposta recebida do servidor.';
    }
    throw RfwSubmitException(
      message ?? 'Não foi possível enviar os dados (${response.statusCode}).',
    );
  }

  /// Resolve a URL vinda da tela contra a base do servidor.
  ///
  /// Caminho absoluto (`/api/v1/...`) é juntado à base inteira
  /// (inclusive o prefixo `/app` de produção), não só à origem:
  /// `Uri.resolve` descartaria o prefixo e o download quebraria.
  Uri _resolveServerUrl(String url) {
    final parsed = Uri.parse(url);
    if (parsed.hasScheme) return parsed;
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse(parsed.path.startsWith('/') ? '$base$url' : '$base/$url');
  }

  bool _isSameOrigin(Uri uri) =>
      uri.hasScheme && uri.origin == Uri.parse(baseUrl).origin;

  /// Baixa o conteúdo de uma URL como bytes (útil para áudio TTS).
  ///
  /// Retorna `null` quando a requisição falhar. O Bearer só vai para
  /// a origem do próprio servidor: a URL vem da tela remota e não
  /// pode vazar o token para terceiros.
  Future<Uint8List?> downloadBytes(String url) async {
    try {
      final uri = _resolveServerUrl(url);
      final response = await _httpClient
          .get(uri, headers: _isSameOrigin(uri) ? await _authHeaders() : null)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Baixa um arquivo do evento `download` da tela (ex.: backup).
  ///
  /// Mais estrito que [downloadBytes]: só mesma origem do servidor
  /// (a tela é conteúdo remoto e não pode mandar o aplicativo baixar
  /// de onde quiser), sempre com o Bearer da sessão, e o erro volta
  /// como mensagem humana para a página anunciar — nunca código cru.
  Future<Uint8List> downloadFile(String url) async {
    final Uri uri;
    try {
      uri = _resolveServerUrl(url);
    } on FormatException {
      throw const RfwSubmitException(
        'Este download não é permitido pelo aplicativo.',
      );
    }
    if (!_isSameOrigin(uri) || uri.userInfo.isNotEmpty) {
      throw const RfwSubmitException(
        'Este download não é permitido pelo aplicativo.',
      );
    }
    final http.Response response;
    try {
      response = await _httpClient
          .get(uri, headers: await _authHeaders())
          .timeout(const Duration(minutes: 2));
    } catch (_) {
      throw const RfwSubmitException(
        'Sem conexão com o servidor ao baixar o arquivo. '
        'Verifique sua internet e tente novamente.',
      );
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.bodyBytes.isEmpty) {
        throw const RfwSubmitException(
          'O servidor devolveu um arquivo vazio. Tente novamente.',
        );
      }
      return response.bodyBytes;
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const RfwSubmitException(
        'Você não tem permissão para baixar este arquivo. '
        'Entre novamente e tente outra vez.',
      );
    }
    if (response.statusCode == 404) {
      throw const RfwSubmitException(
        'Este arquivo não foi encontrado no servidor.',
      );
    }
    throw RfwSubmitException(
      _serverMessage(response.body) ??
          'Não foi possível baixar o arquivo. Tente novamente.',
    );
  }

  /// Baixa o áudio de uma URL (ex: endpoint de TTS).
  Future<Uint8List?> downloadAudio(String url) => downloadBytes(url);

  /// Cabeçalho de autenticação da sessão, se houver login salvo.
  Future<Map<String, String>> _authHeaders() async {
    try {
      final prefs = await _prefsProvider();
      final token = prefs.getString(ApiService.tokenPrefsKey);
      if (token != null && token.isNotEmpty) {
        return <String, String>{'authorization': 'Bearer $token'};
      }
    } catch (_) {
      // Sem acesso às preferências: segue sem credenciais (telas
      // públicas continuam funcionando).
    }
    return const <String, String>{};
  }

  /// Valida o endpoint vindo da tela e resolve método + caminho.
  ///
  /// Valida um endpoint de revisão vindo da tela e devolve a ação
  /// tipada, ou `null` se não for endpoint de revisão. Endpoint de
  /// revisão malformado (query faltando, a mais, id inválido ou
  /// decisão fora da lista) lança [ArgumentError]: a tela é conteúdo
  /// remoto e não aponta o cliente para onde quiser.
  static ReviewSubmitAction? tryParseReviewEndpoint(String endpoint) {
    final parsed = Uri.tryParse(endpoint);
    if (parsed == null) return null;
    final isStart = parsed.path == '/api/v1/reviews/iniciar';
    final isConclude = parsed.path == '/api/v1/reviews/concluir';
    if (!isStart && !isConclude) return null;
    ArgumentError reject() =>
        ArgumentError.value(endpoint, 'endpoint', 'Endpoint não permitido');
    if (parsed.hasScheme || parsed.hasAuthority || parsed.hasFragment) {
      throw reject();
    }
    if (isStart) {
      final versionId = int.tryParse(
        parsed.queryParameters['materialVersionId'] ?? '',
      );
      if (parsed.queryParameters.length != 1 ||
          versionId == null ||
          versionId <= 0) {
        throw reject();
      }
      return StartReviewAction(versionId);
    }
    final reviewId = int.tryParse(parsed.queryParameters['reviewId'] ?? '');
    final conclusion = ReviewConclusion.fromCode(
      parsed.queryParameters['status'] ?? '',
    );
    if (parsed.queryParameters.length != 2 ||
        reviewId == null ||
        reviewId <= 0 ||
        conclusion == null) {
      throw reject();
    }
    return ConcludeReviewAction(reviewId, conclusion);
  }

  /// Só caminhos da allowlist, sem esquema/host/fragmento, e as
  /// únicas queries aceitas são `?id=<número>` nos formulários admin
  /// (edição via PUT), `?targetUserId=<número>&roleCode=<código>`
  /// ao remover uma função, `?id=<número>&status=<código>` nos
  /// botões de status da fila e as de revisão
  /// (`?materialVersionId=<número>` / `?reviewId=<número>&status=<decisão>`)
  /// — exatamente esses parâmetros, sem nada a mais que a tela
  /// possa contrabandear.
  ({String path, bool isEdit, Map<String, Object>? payloadOverride})
  _resolveSubmitRoute(String endpoint, Map<String, Object> payload) {
    final parsed = Uri.tryParse(endpoint);
    if (parsed == null ||
        parsed.hasScheme ||
        parsed.hasAuthority ||
        parsed.hasFragment ||
        !allowedSubmitEndpoints.contains(parsed.path)) {
      throw ArgumentError.value(endpoint, 'endpoint', 'Endpoint não permitido');
    }
    final reviewAction = tryParseReviewEndpoint(endpoint);
    if (reviewAction != null) {
      return switch (reviewAction) {
        StartReviewAction(:final materialVersionId) => (
          path: '/api/v1/reviews/iniciar',
          isEdit: false,
          // Corpo é exatamente a versão da query: o formulário não
          // troca o material que entra em revisão.
          payloadOverride: <String, Object>{
            'materialVersionId': materialVersionId,
          },
        ),
        ConcludeReviewAction(:final reviewId, :final conclusion) => (
          // A rota real leva o id no caminho; do formulário só sai
          // a justificativa (obrigatória), nunca alvo/decisão.
          path: '/api/v1/reviews/$reviewId/concluir',
          isEdit: false,
          payloadOverride: <String, Object>{
            'status': conclusion.code,
            'notes': _reviewNotes(payload, conclusion),
          },
        ),
      };
    }
    if (parsed.queryParameters.isEmpty) {
      // Remover função/status sem alvo não faz sentido: a tela
      // sempre pré-compõe os parâmetros no endpoint.
      if (parsed.path == '/api/v1/admin/user-roles/remove' ||
          parsed.path == '/api/v1/solicitacoes/status') {
        throw ArgumentError.value(
          endpoint,
          'endpoint',
          'Endpoint não permitido',
        );
      }
      return (path: parsed.path, isEdit: false, payloadOverride: null);
    }
    if (parsed.path == '/api/v1/admin/user-roles/remove') {
      final targetUserId = int.tryParse(
        parsed.queryParameters['targetUserId'] ?? '',
      );
      final roleCode = parsed.queryParameters['roleCode'] ?? '';
      final validRoleCode = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$')
          .hasMatch(roleCode);
      if (parsed.queryParameters.length != 2 ||
          targetUserId == null ||
          targetUserId <= 0 ||
          !validRoleCode) {
        throw ArgumentError.value(
          endpoint,
          'endpoint',
          'Endpoint não permitido',
        );
      }
      return (
        path:
            '${parsed.path}?targetUserId=$targetUserId'
            '&roleCode=${Uri.encodeQueryComponent(roleCode)}',
        isEdit: false,
        payloadOverride: <String, Object>{
          'targetUserId': targetUserId,
          'roleCode': roleCode,
        },
      );
    }
    if (parsed.path == '/api/v1/solicitacoes/status') {
      final id = int.tryParse(parsed.queryParameters['id'] ?? '');
      final status = parsed.queryParameters['status'] ?? '';
      const validStatuses = <String>{
        'SOLICITADA',
        'EM_ATENDIMENTO',
        'PROCESSANDO',
        'EM_REVISAO',
        'CONCLUIDA',
        'CANCELADA',
      };
      if (parsed.queryParameters.length != 2 ||
          id == null ||
          id <= 0 ||
          !validStatuses.contains(status)) {
        throw ArgumentError.value(
          endpoint,
          'endpoint',
          'Endpoint não permitido',
        );
      }
      return (
        path: '${parsed.path}?id=$id&status=$status',
        isEdit: false,
        // Corpo é exatamente o alvo da query: valores do formulário
        // da tela não podem trocar a solicitação/status no servidor.
        payloadOverride: <String, Object>{'id': id, 'status': status},
      );
    }
    final id = parsed.queryParameters['id'];
    final numericId = id == null ? null : int.tryParse(id);
    if (!_adminFormEndpoints.contains(parsed.path) ||
        parsed.queryParameters.length != 1 ||
        numericId == null ||
        numericId <= 0) {
      throw ArgumentError.value(endpoint, 'endpoint', 'Endpoint não permitido');
    }
    return (
      path: '${parsed.path}/$numericId',
      isEdit: true,
      payloadOverride: null,
    );
  }

  /// Justificativa da conclusão, do campo da tela. Vazia não sai do
  /// cliente: aprovar/reprovar/correção sem justificativa é recusado
  /// aqui com a mesma mensagem que o servidor daria.
  String _reviewNotes(
    Map<String, Object> payload,
    ReviewConclusion conclusion,
  ) {
    final raw = payload['reviewNotes'] ?? payload['notes'];
    final notes = raw is String ? raw.trim() : '';
    // Encerrar como superada não decide o conteúdo: sem
    // justificativa obrigatória.
    if (notes.isEmpty && conclusion != ReviewConclusion.superada) {
      throw const RfwSubmitException(
        'Informe a justificativa para aprovar, reprovar ou '
        'solicitar correção.',
      );
    }
    return notes;
  }

  /// Ajustes de contrato tela -> API antes de enviar.
  Map<String, Object> _normalizePayload(Map<String, Object> payload) {
    final normalized = Map<String, Object>.from(payload);
    // O formulário de usuário edita as roles como texto separado por
    // vírgula; o endpoint espera a lista de códigos.
    // Adicionar função: código único, normalizado como os demais.
    final roleCode = normalized['roleCode'];
    if (roleCode is String) {
      normalized['roleCode'] = roleCode.trim().toUpperCase();
    }
    final roleCodes = normalized['roleCodes'];
    if (roleCodes is String) {
      normalized['roleCodes'] = roleCodes
          .split(',')
          .map((code) => code.trim().toUpperCase())
          .where((code) => code.isNotEmpty)
          .toSet()
          .toList();
    } else if (roleCodes is List) {
      normalized['roleCodes'] = roleCodes
          .map((code) => code.toString().trim().toUpperCase())
          .where((code) => code.isNotEmpty)
          .toSet()
          .toList();
    }
    return normalized;
  }

  Future<RfwFetchResult?> _readCachedScreen(String cacheKey) async {
    try {
      final prefs = await _prefsProvider();
      final cachedRaw = prefs.getString(cacheKey);
      if (cachedRaw == null) return null;
      final decoded = jsonDecode(cachedRaw);
      if (decoded is! Map<String, dynamic>) return null;
      return RfwFetchResult(
        screen: RfwScreenData.fromJson(decoded),
        isFromCache: true,
      );
    } catch (_) {
      return null;
    }
  }

  String? _serverMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final value = decoded['message'] ?? decoded['error'];
        if (value is String && value.isNotEmpty) {
          return value;
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  String _cacheKey(String screenId, Map<String, String> queryParams) {
    if (queryParams.isEmpty) {
      return 'rfw_cache_$screenId';
    }
    final sorted = queryParams.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final suffix = sorted.map((e) => '${e.key}=${e.value}').join('&');
    return 'rfw_cache_${screenId}_$suffix';
  }

  RfwScreenData _offlineHomeFallback() {
    return const RfwScreenData(
      screenId: 'home',
      title: 'Acessilia (sem conexão)',
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = ListView(
  padding: [24.0],
  children: [
      SemanticHeader(text: "Modo Offline"),
      SizedBox(height: 12.0),
      Text(
        text: "Não foi possível conectar ao servidor. Verifique sua conexão com a internet e tente de novo.",
      ),
      SizedBox(height: 20.0),
      ElevatedButton(
        onPressed: event "refresh" {},
        child: Text(text: "Tentar novamente"),
      ),
  ],
);
''',
    );
  }
}
