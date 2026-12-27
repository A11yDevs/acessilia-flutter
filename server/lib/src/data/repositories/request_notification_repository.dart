import 'package:sqlite3/sqlite3.dart';

/// Accessibility request with joined data.
class AccessibilityRequest {
  AccessibilityRequest({
    required this.id,
    required this.materialId,
    required this.requesterUserId,
    required this.priority,
    required this.status,
    this.specificNotes,
    required this.createdAt,
    required this.updatedAt,
    this.materialTitle,
    this.requesterName,
  });

  final int id;
  final int materialId;
  final int requesterUserId;
  final String priority;
  final String status;
  final String? specificNotes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? materialTitle;
  final String? requesterName;

  Map<String, Object?> toJson() => {
        'id': id,
        'materialId': materialId,
        'requesterUserId': requesterUserId,
        'priority': priority,
        'status': status,
        'specificNotes': specificNotes,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (materialTitle != null) 'materialTitle': materialTitle,
        if (requesterName != null) 'requesterName': requesterName,
      };
}

/// Notification row.
class Notification {
  Notification({
    required this.id,
    required this.userId,
    required this.title,
    required this.message,
    required this.targetResource,
    required this.targetResourceId,
    required this.isRead,
    required this.createdAt,
  });

  final int id;
  final int userId;
  final String title;
  final String message;
  final String targetResource;
  final int targetResourceId;
  final bool isRead;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'userId': userId,
        'title': title,
        'message': message,
        'targetResource': targetResource,
        'targetResourceId': targetResourceId,
        'isRead': isRead,
        'createdAt': createdAt.toIso8601String(),
      };
}

/// Typed access to accessibility requests and notifications.
class RequestNotificationRepository {
  RequestNotificationRepository(this._db);

  final Database _db;

  // ──────────────────────────────────────────────────────────────
  // Accessibility Requests
  // ──────────────────────────────────────────────────────────────

  AccessibilityRequest? findRequestById(int id) {
    final rows = _db.select(
      'SELECT ar.*, m.title AS material_title, u.name AS requester_name '
      'FROM accessibility_requests ar '
      'JOIN materials m ON m.id = ar.material_id '
      'JOIN users u ON u.id = ar.requester_user_id '
      'WHERE ar.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _requestFromRow(rows.first);
  }

  List<AccessibilityRequest> listRequests({
    String? status,
    String? priority,
    int? requesterId,
    int? materialId,
    int limit = 200,
    int offset = 0,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('ar.status = ?');
      params.add(status);
    }
    if (priority != null) {
      where.add('ar.priority = ?');
      params.add(priority);
    }
    if (requesterId != null) {
      where.add('ar.requester_user_id = ?');
      params.add(requesterId);
    }
    if (materialId != null) {
      where.add('ar.material_id = ?');
      params.add(materialId);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT ar.*, m.title AS material_title, u.name AS requester_name '
      'FROM accessibility_requests ar '
      'JOIN materials m ON m.id = ar.material_id '
      'JOIN users u ON u.id = ar.requester_user_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY ar.created_at DESC LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_requestFromRow).toList();
  }

  int countRequests({String? status, String? priority, int? requesterId}) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('status = ?');
      params.add(status);
    }
    if (priority != null) {
      where.add('priority = ?');
      params.add(priority);
    }
    if (requesterId != null) {
      where.add('requester_user_id = ?');
      params.add(requesterId);
    }
    return _db.select(
      'SELECT COUNT(*) AS total FROM accessibility_requests '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      params,
    ).first['total'] as int;
  }

  int createRequest({
    required int materialId,
    required int requesterUserId,
    String priority = 'NORMAL',
    String? specificNotes,
  }) {
    _db.execute(
      'INSERT INTO accessibility_requests (material_id, requester_user_id, priority, status, specific_notes, created_at, updated_at) '
      'VALUES (?, ?, ?, \'SOLICITADA\', ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)',
      [materialId, requesterUserId, priority, specificNotes],
    );
    return _db.lastInsertRowId;
  }

  void updateRequestStatus(int id, String status, {String? notes}) {
    final sets = ['status = ?', 'updated_at = CURRENT_TIMESTAMP'];
    final params = <Object?>[status];
    if (notes != null) {
      sets.add('specific_notes = ?');
      params.add(notes);
    }
    params.add(id);
    _db.execute(
      'UPDATE accessibility_requests SET ${sets.join(', ')} WHERE id = ?',
      params,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Notifications
  // ──────────────────────────────────────────────────────────────

  void addNotification({
    required int userId,
    required String title,
    required String message,
    required String targetResource,
    required int targetResourceId,
  }) {
    _db.execute(
      'INSERT INTO notifications (user_id, title, message, target_resource, target_resource_id, is_read, created_at) '
      'VALUES (?, ?, ?, ?, ?, 0, CURRENT_TIMESTAMP)',
      [userId, title, message, targetResource, targetResourceId],
    );
  }

  List<Notification> listNotifications({
    required int userId,
    bool? unreadOnly,
    int limit = 50,
    int offset = 0,
  }) {
    final where = ['user_id = ?'];
    final params = <Object?>[userId];
    if (unreadOnly == true) {
      where.add('is_read = 0');
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT * FROM notifications WHERE ${where.join(' AND ')} ORDER BY created_at DESC LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_notificationFromRow).toList();
  }

  int countUnread(int userId) {
    return _db.select(
      'SELECT COUNT(*) AS total FROM notifications WHERE user_id = ? AND is_read = 0',
      [userId],
    ).first['total'] as int;
  }

  /// Marca como lida só se a notificação for do próprio usuário.
  /// Retorna false para id inexistente ou de outra pessoa (a rota
  /// responde 404 nos dois casos, sem confirmar existência alheia).
  bool markAsRead(int notificationId, {required int userId}) {
    _db.execute(
      'UPDATE notifications SET is_read = 1 WHERE id = ? AND user_id = ?',
      [notificationId, userId],
    );
    return _db.updatedRows > 0;
  }

  void markAllAsRead(int userId) {
    _db.execute(
      'UPDATE notifications SET is_read = 1 WHERE user_id = ?',
      [userId],
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Helpers
  // ──────────────────────────────────────────────────────────────

  AccessibilityRequest _requestFromRow(Row row) {
    return AccessibilityRequest(
      id: row['id'] as int,
      materialId: row['material_id'] as int,
      requesterUserId: row['requester_user_id'] as int,
      priority: row['priority'] as String,
      status: row['status'] as String,
      specificNotes: row['specific_notes'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      materialTitle: row['material_title'] as String?,
      requesterName: row['requester_name'] as String?,
    );
  }

  Notification _notificationFromRow(Row row) {
    return Notification(
      id: row['id'] as int,
      userId: row['user_id'] as int,
      title: row['title'] as String,
      message: row['message'] as String,
      targetResource: row['target_resource'] as String,
      targetResourceId: row['target_resource_id'] as int,
      isRead: (row['is_read'] as int) == 1,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }
}
