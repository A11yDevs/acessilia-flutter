import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

/// Append-only audit trail ported from `acessilia-ufg/src/services/audit`.
class AuditRepository {
  AuditRepository(this._db);

  final Database _db;

  void add({
    int? userId,
    required String action,
    required String resource,
    Object? resourceId,
    String? ipAddress,
    String? userAgent,
    Map<String, Object?>? details,
  }) {
    _db.execute(
      'INSERT INTO audit_logs (user_id, action, resource, resource_id, '
      'ip_address, user_agent, details_json) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        userId,
        action,
        resource,
        resourceId?.toString(),
        ipAddress,
        userAgent,
        details == null ? null : jsonEncode(details),
      ],
    );
  }

  List<Map<String, Object?>> list({
    int limit = 100,
    int offset = 0,
    int? userId,
    String? action,
    String? resource,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (userId != null) {
      where.add('a.user_id = ?');
      params.add(userId);
    }
    if (action != null && action.isNotEmpty) {
      where.add('a.action = ?');
      params.add(action);
    }
    if (resource != null && resource.isNotEmpty) {
      where.add('a.resource = ?');
      params.add(resource);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT a.*, u.name AS user_name, u.email AS user_email '
      'FROM audit_logs a LEFT JOIN users u ON u.id = a.user_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY a.id DESC LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_toJson).toList();
  }

  int count({int? userId, String? action, String? resource}) {
    final where = <String>[];
    final params = <Object?>[];
    if (userId != null) {
      where.add('user_id = ?');
      params.add(userId);
    }
    if (action != null && action.isNotEmpty) {
      where.add('action = ?');
      params.add(action);
    }
    if (resource != null && resource.isNotEmpty) {
      where.add('resource = ?');
      params.add(resource);
    }
    return _db.select(
      'SELECT COUNT(*) AS total FROM audit_logs '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      params,
    ).first['total'] as int;
  }

  static Map<String, Object?> _toJson(Row row) => {
        'id': row['id'],
        'userId': row['user_id'],
        'userName': row['user_name'],
        'userEmail': row['user_email'],
        'action': row['action'],
        'resource': row['resource'],
        'resourceId': row['resource_id'],
        'ipAddress': row['ip_address'],
        'userAgent': row['user_agent'],
        'details': _decodeDetails(row['details_json'] as String?),
        'createdAt': row['created_at'],
      };

  static Object? _decodeDetails(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      return jsonDecode(raw);
    } catch (_) {
      return raw;
    }
  }
}
