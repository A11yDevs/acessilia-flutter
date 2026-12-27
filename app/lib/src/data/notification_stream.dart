import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';

/// Evento de notificação recebido pelo stream SSE do servidor
/// (`GET /api/v1/notifications/stream`), já filtrado no servidor
/// para o usuário da sessão.
class NotificationEvent {
  const NotificationEvent({
    required this.type,
    this.id,
    this.title,
    this.message,
    this.data = const <String, dynamic>{},
  });

  factory NotificationEvent.fromJson(
    String eventType,
    Map<String, dynamic> json,
  ) {
    return NotificationEvent(
      // O campo `type` do payload e a linha `event:` dizem o mesmo;
      // aceitar qualquer um dos dois.
      type: (json['type'] as String?) ?? eventType,
      id: json['id']?.toString(),
      title: json['title'] as String?,
      message: json['message'] as String?,
      data: json,
    );
  }

  final String type;
  final String? id;
  final String? title;
  final String? message;
  final Map<String, dynamic> data;

  /// Texto pronto para anúncio ao leitor de tela, ou `null` quando
  /// não há o que anunciar (ex.: `CONNECTED`, heartbeat).
  String? get announcement {
    if (type == 'CONNECTED') return null;
    final parts = <String>[
      if (title != null && title!.trim().isNotEmpty) title!.trim(),
      if (message != null && message!.trim().isNotEmpty) message!.trim(),
    ];
    if (parts.isEmpty) return null;
    return 'Nova notificação: ${parts.join('. ')}';
  }
}

/// Parser incremental de Server-Sent Events.
///
/// Alimentado com pedaços de texto conforme chegam da rede (um frame
/// pode vir partido em vários chunks, e vários frames podem vir num
/// chunk só). Regras do formato: linhas `event:`/`data:` (data pode
/// repetir, junta com `\n`), linha começando com `:` é comentário/
/// heartbeat, linha vazia despacha o evento. Payload que não é um
/// objeto JSON é ignorado — nunca vira anúncio nem quebra o stream.
class SseParser {
  String _buffer = '';
  String _eventType = 'message';
  final List<String> _dataLines = <String>[];

  List<NotificationEvent> addChunk(String chunk) {
    _buffer += chunk;
    final events = <NotificationEvent>[];
    while (true) {
      final newline = _buffer.indexOf('\n');
      if (newline < 0) break;
      var line = _buffer.substring(0, newline);
      _buffer = _buffer.substring(newline + 1);
      if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
      final event = _addLine(line);
      if (event != null) events.add(event);
    }
    return events;
  }

  NotificationEvent? _addLine(String line) {
    if (line.isEmpty) return _dispatch();
    if (line.startsWith(':')) return null; // heartbeat/comentário
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    switch (field) {
      case 'event':
        _eventType = value.isEmpty ? 'message' : value;
      case 'data':
        _dataLines.add(value);
      default:
        break; // id:/retry:/desconhecido: ignorar
    }
    return null;
  }

  NotificationEvent? _dispatch() {
    if (_dataLines.isEmpty) {
      _eventType = 'message';
      return null;
    }
    final raw = _dataLines.join('\n');
    final type = _eventType;
    _dataLines.clear();
    _eventType = 'message';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return NotificationEvent.fromJson(type, decoded);
      }
    } on FormatException {
      // Payload inválido (ex.: dupla codificação antiga): descartar
      // em silêncio, o próximo evento válido continua chegando.
    }
    return null;
  }
}

/// Cliente do stream SSE de notificações: uma conexão por app,
/// autenticada com o mesmo Bearer da sessão, com reconexão e
/// backoff. Sem sessão salva, não conecta (fica aguardando login);
/// se o token mudar ou sumir (login/logout/troca de conta), a
/// conexão atual cai e a próxima usa o token novo — evento de outra
/// conta nunca é anunciado nesta.
///
/// O servidor já filtra por usuário; aqui só deduplicamos por id
/// (reentrega após reconexão não anuncia duas vezes).
class NotificationStreamClient {
  NotificationStreamClient({
    required this.baseUrl,
    http.Client? httpClient,
    Future<String?> Function()? tokenProvider,
    this.tokenCheckInterval = const Duration(seconds: 10),
    this.idleRetryDelay = const Duration(seconds: 5),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _tokenProvider = tokenProvider ?? _tokenFromPrefs;

  final String baseUrl;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final Future<String?> Function() _tokenProvider;
  final Duration tokenCheckInterval;
  final Duration idleRetryDelay;

  static Future<String?> _tokenFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(ApiService.tokenPrefsKey);
    } catch (_) {
      return null;
    }
  }

  bool _running = false;
  StreamSubscription<String>? _subscription;
  Timer? _retryTimer;
  Timer? _tokenTimer;
  String? _connectedToken;
  int _failures = 0;
  final Set<String> _seenIds = <String>{};
  void Function(NotificationEvent event)? _onEvent;

  bool get isRunning => _running;

  void start(void Function(NotificationEvent event) onEvent) {
    if (_running) return;
    _running = true;
    _onEvent = onEvent;
    unawaited(_connect());
  }

  void stop() {
    _running = false;
    _retryTimer?.cancel();
    _tokenTimer?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    _connectedToken = null;
    if (_ownsHttpClient) _httpClient.close();
  }

  void _scheduleRetry() {
    if (!_running) return;
    _retryTimer?.cancel();
    // Backoff com teto: servidor fora não vira martelada, e a
    // notificação também fica salva no banco (tela Notificações).
    final seconds = switch (_failures) {
      0 => 2,
      1 => 5,
      2 => 10,
      _ => 30,
    };
    _retryTimer = Timer(Duration(seconds: seconds), () {
      if (_running) unawaited(_connect());
    });
  }

  Future<void> _connect() async {
    if (!_running || _subscription != null) return;
    final token = await _tokenProvider();
    if (!_running) return;
    if (token == null || token.isEmpty) {
      // Sem login: aguardar sem gastar conexão; o login salva o
      // token e a próxima tentativa já conecta.
      _retryTimer?.cancel();
      _retryTimer = Timer(idleRetryDelay, () {
        if (_running) unawaited(_connect());
      });
      return;
    }
    _connectedToken = token;
    final request = http.Request(
      'GET',
      Uri.parse('$baseUrl/api/v1/notifications/stream'),
    );
    request.headers['accept'] = 'text/event-stream';
    request.headers['authorization'] = 'Bearer $token';
    request.headers['cache-control'] = 'no-cache';
    try {
      final response = await _httpClient.send(request);
      if (!_running) return;
      if (response.statusCode != 200) {
        // 401 (sessão expirada/revogada) ou erro do servidor:
        // drenar e tentar de novo com backoff; se foi logout, o
        // token some e o laço volta a aguardar login.
        unawaited(response.stream.drain<void>().catchError((_) {}));
        _connectedToken = null;
        _failures++;
        _scheduleRetry();
        return;
      }
      _failures = 0;
      final parser = SseParser();
      // utf8.decoder (não decode por chunk): caractere multibyte
      // partido entre chunks não pode quebrar o stream.
      _subscription = response.stream
          .transform(utf8.decoder)
          .listen(
            (chunk) {
              for (final event in parser.addChunk(chunk)) {
                _deliver(event);
              }
            },
            onError: (_) {
              _subscription = null;
              _connectedToken = null;
              _failures++;
              _scheduleRetry();
            },
            onDone: () {
              _subscription = null;
              _connectedToken = null;
              _scheduleRetry();
            },
            cancelOnError: true,
          );
      _watchToken();
    } catch (_) {
      _connectedToken = null;
      _failures++;
      _scheduleRetry();
    }
  }

  /// Logout/troca de conta com o stream aberto: o servidor não
  /// fecha a conexão sozinho, então conferimos o token salvo e
  /// derrubamos a conexão se ele não for mais o conectado.
  void _watchToken() {
    _tokenTimer?.cancel();
    _tokenTimer = Timer.periodic(tokenCheckInterval, (_) async {
      if (!_running || _subscription == null) return;
      final token = await _tokenProvider();
      if (token != _connectedToken) {
        await _subscription?.cancel();
        _subscription = null;
        _connectedToken = null;
        if (_running) unawaited(_connect());
      }
    });
  }

  void _deliver(NotificationEvent event) {
    final id = event.id;
    if (id != null) {
      if (!_seenIds.add(id)) return; // reentrega: não anuncia de novo
      if (_seenIds.length > 200) {
        _seenIds.remove(_seenIds.first);
      }
    }
    _onEvent?.call(event);
  }
}
