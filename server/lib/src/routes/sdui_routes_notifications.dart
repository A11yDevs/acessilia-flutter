part of 'sdui_routes.dart';

// Registradores de rota SDUI deste domínio.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Stream SSE de notificações.
void _registerNotificationStreamRoute(_SduiContext c) {
  final router = c.router;
  final notificationsStream = c.notificationsStream;

  // Notifications stream

  router.get('/api/v1/notifications/stream', (Request request) {
    // SSE exige identidade autenticada (sessão/bearer); sem ela, não
    // abrir o stream.
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
    }
    final userId = identity.user.id;

    final controller = StreamController<List<int>>();
    late final StreamSubscription<NotificationSseEvent> sub;
    late final Timer heartbeat;

    controller.add(
      utf8.encode(
        NotificationSseEvent(
          type: 'CONNECTED',
          recipientUserIds: {userId},
          message: 'Canal de notificações conectado',
        ).encode(),
      ),
    );

    // Filtro por usuário no servidor: evento de outra pessoa nem
    // entra neste stream (título/mensagem/dados não vazam para
    // quem só está autenticado). Codificação única via encode().
    sub = notificationsStream.stream
        .where((event) => event.recipientUserIds.contains(userId))
        .listen(
          (event) {
            if (!controller.isClosed) {
              controller.add(utf8.encode(event.encode()));
            }
          },
          onDone: () {
            heartbeat.cancel();
            if (!controller.isClosed) controller.close();
          },
        );

    heartbeat = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (controller.isClosed) {
        timer.cancel();
        return;
      }
      controller.add(utf8.encode(': keep-alive\n\n'));
    });

    controller.onCancel = () {
      heartbeat.cancel();
      sub.cancel();
    };

    return Response.ok(
      controller.stream,
      headers: const <String, String>{
        'content-type': 'text/event-stream; charset=utf-8',
        'cache-control': 'no-cache',
        'connection': 'keep-alive',
        // Proxy reverso não pode segurar o stream em buffer.
        'x-accel-buffering': 'no',
      },
    );
  });
}

// Rotas de notificações.
void _registerNotificationRoutes(_SduiContext c) {
  final router = c.router;
  final reqNotifService = c.reqNotifService;
  final unauthorizedResponse = c.unauthorizedResponse;

  // ==================== PHASE 2: NOTIFICATIONS ROUTES ====================

  // GET /api/v1/notificacoes - List user notifications
  router.get('/api/v1/notificacoes', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final unreadOnly = request.url.queryParameters['unread'] == 'true';
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '50') ?? 50;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final notifications = reqNotifService.listNotifications(
      userId: identity.user.id,
      unreadOnly: unreadOnly,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'notifications': notifications.map((n) => n.toJson()).toList(),
    });
  });

  // GET /api/v1/notificacoes/nao-lidas - Count unread notifications
  router.get('/api/v1/notificacoes/nao-lidas', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final count = reqNotifService.countUnread(identity.user.id);
    return _jsonResponse(200, {'success': true, 'unreadCount': count});
  });

  // POST /api/v1/notificacoes/<id>/ler - Mark notification as read
  router.post('/api/v1/notificacoes/<id>/ler', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final notificationId = int.tryParse(id);
    if (notificationId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    if (!reqNotifService.markAsRead(notificationId, userId: identity.user.id)) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Notificação não encontrada',
      });
    }
    return _jsonResponse(200, {
      'success': true,
      'message': 'Marcada como lida',
    });
  });

  // POST /api/v1/notificacoes/ler-todas - Mark all as read
  router.post('/api/v1/notificacoes/ler-todas', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    reqNotifService.markAllAsRead(identity.user.id);
    return _jsonResponse(200, {
      'success': true,
      'message': 'Todas marcadas como lidas',
    });
  });
}
