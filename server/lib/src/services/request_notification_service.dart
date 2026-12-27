import 'dart:async';
import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import '../data/repositories/request_notification_repository.dart';
import '../data/repositories/user_repository.dart';
import '../data/repositories/audit_repository.dart';

/// Service for accessibility requests and user notifications with SSE.
class RequestNotificationService {
  RequestNotificationService({
    required Database db,
    required UserRepository users,
    required RequestNotificationRepository repo,
    required AuditRepository audit,
    required StreamController<String>? sseController,
  })  : _db = db,
        _users = users,
        _repo = repo,
        _audit = audit,
        _sse = sseController;

  final Database _db;
  final UserRepository _users;
  final RequestNotificationRepository _repo;
  final AuditRepository _audit;
  final StreamController<String>? _sse;

  // ──────────────────────────────────────────────────────────────
  // Accessibility Requests
  // ──────────────────────────────────────────────────────────────

  AccessibilityRequest? findRequest(int id) {
    return _repo.findRequestById(id);
  }

  List<AccessibilityRequest> listRequests({
    String? status,
    String? priority,
    int? requesterId,
    int limit = 200,
    int offset = 0,
  }) {
    return _repo.listRequests(
      status: status,
      priority: priority,
      requesterId: requesterId,
      limit: limit,
      offset: offset,
    );
  }

  int countRequests({String? status, String? priority, int? requesterId}) {
    return _repo.countRequests(
      status: status,
      priority: priority,
      requesterId: requesterId,
    );
  }

  AccessibilityRequest createRequest({
    required int materialId,
    required int requesterUserId,
    String priority = 'NORMAL',
    String? specificNotes,
  }) {
    final user = _users.findById(requesterUserId);
    if (user == null || !user.isActive) {
      throw ArgumentError('Solicitante não encontrado ou inativo');
    }
    if (!user.can('solicitacoes.criar')) {
      throw ArgumentError('Usuário não tem permissão para criar solicitações');
    }

    final id = _repo.createRequest(
      materialId: materialId,
      requesterUserId: requesterUserId,
      priority: priority,
      specificNotes: specificNotes,
    );

    _audit.add(
      userId: requesterUserId,
      action: 'ACCESSIBILITY_REQUEST_CREATED',
      resource: 'accessibility_request',
      resourceId: id.toString(),
      details: {
        'materialId': materialId,
        'priority': priority,
        'notes': specificNotes,
      },
    );

    // Notify gestors/revisores
    _notifyGestors(
      title: 'Nova solicitação de acessibilidade',
      message: '${user.name} solicitou melhorias de acessibilidade (${priority.toLowerCase()})',
      targetResource: 'accessibility_request',
      targetResourceId: id,
    );

    return _repo.findRequestById(id)!;
  }

  void updateRequestStatus({
    required int id,
    required String status,
    String? notes,
    int? actorId,
  }) {
    final request = _repo.findRequestById(id);
    if (request == null) {
      throw ArgumentError('Solicitação não encontrada');
    }

    _repo.updateRequestStatus(id, status, notes: notes);

    _audit.add(
      userId: actorId,
      action: 'ACCESSIBILITY_REQUEST_STATUS',
      resource: 'accessibility_request',
      resourceId: id.toString(),
      details: {'status': status, 'notes': notes},
    );

    // Notify requester
    _repo.addNotification(
      userId: request.requesterUserId,
      title: 'Solicitação atualizada',
      message: 'Sua solicitação de acessibilidade foi ${status.toLowerCase()}',
      targetResource: 'accessibility_request',
      targetResourceId: id,
    );

    _broadcastSse('accessibility_request.status', {
      'id': id,
      'status': status,
    });
  }

  // ──────────────────────────────────────────────────────────────
  // Notifications
  // ──────────────────────────────────────────────────────────────

  List<Notification> listNotifications({
    required int userId,
    bool unreadOnly = false,
    int limit = 50,
    int offset = 0,
  }) {
    return _repo.listNotifications(
      userId: userId,
      unreadOnly: unreadOnly,
      limit: limit,
      offset: offset,
    );
  }

  int countUnread(int userId) {
    return _repo.countUnread(userId);
  }

  bool markAsRead(int notificationId, {required int userId}) {
    return _repo.markAsRead(notificationId, userId: userId);
  }

  void markAllAsRead(int userId) {
    _repo.markAllAsRead(userId);
  }

  // ──────────────────────────────────────────────────────────────
  // Helpers
  // ──────────────────────────────────────────────────────────────

  void _notifyGestors({
    required String title,
    required String message,
    required String targetResource,
    required int targetResourceId,
  }) {
    final gestors = _db.select(
      'SELECT DISTINCT u.id FROM users u '
      'JOIN user_roles ur ON ur.user_id = u.id '
      'JOIN roles r ON r.id = ur.role_id '
      "WHERE r.code IN ('ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'REVISOR') "
      "AND u.status = 'ACTIVE'",
    );
    for (final row in gestors) {
      _repo.addNotification(
        userId: row['id'] as int,
        title: title,
        message: message,
        targetResource: targetResource,
        targetResourceId: targetResourceId,
      );
    }
  }

  void _broadcastSse(String event, Map<String, Object?> data) {
    final controller = _sse;
    if (controller != null && !controller.isClosed) {
      controller.add('event: $event\ndata: ${jsonEncode(data)}\n\n');
    }
  }
}
