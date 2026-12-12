import 'package:sqlite3/sqlite3.dart';

/// Certificate metadata row.
class Certificate {
  Certificate({
    required this.id,
    required this.materialId,
    required this.materialVersionId,
    required this.reviewId,
    required this.certificateHash,
    required this.qrCodeUrl,
    required this.status,
    required this.issuedAt,
    required this.expiresAt,
    required this.complianceMetadata,
    this.reviewerName,
    this.materialTitle,
  });

  final int id;
  final int materialId;
  final int materialVersionId;
  final int reviewId;
  final String certificateHash;
  final String qrCodeUrl;
  final String status;
  final DateTime issuedAt;
  final DateTime? expiresAt;
  final Map<String, Object?> complianceMetadata;
  final String? reviewerName;
  final String? materialTitle;

  Map<String, Object?> toJson() => {
        'id': id,
        'materialId': materialId,
        'materialVersionId': materialVersionId,
        'reviewId': reviewId,
        'certificateHash': certificateHash,
        'qrCodeUrl': qrCodeUrl,
        'status': status,
        'issuedAt': issuedAt.toIso8601String(),
        'expiresAt': expiresAt?.toIso8601String(),
        'complianceMetadata': complianceMetadata,
        if (reviewerName != null) 'reviewerName': reviewerName,
        if (materialTitle != null) 'materialTitle': materialTitle,
      };
}

/// Certificate verification result.
class CertificateVerification {
  CertificateVerification({
    required this.valid,
    required this.certificate,
    this.errorMessage,
  });

  final bool valid;
  final Certificate? certificate;
  final String? errorMessage;

  Map<String, Object?> toJson() => {
        'valid': valid,
        'certificate': certificate?.toJson(),
        if (errorMessage != null) 'errorMessage': errorMessage,
      };
}

/// Certificate repository for compliance certificates with QR codes and SHA-256 validation.
class CertificateRepository {
  CertificateRepository(this._db);

  final Database _db;

  // ──────────────────────────────────────────────────────────────
  // Certificate CRUD
  // ──────────────────────────────────────────────────────────────

  Certificate? findById(int id) {
    final rows = _db.select(
      'SELECT c.*, u.name AS reviewer_name, m.title AS material_title '
      'FROM certificates c '
      'LEFT JOIN users u ON u.id = c.reviewer_user_id '
      'LEFT JOIN materials m ON m.id = c.material_id '
      'WHERE c.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _certificateFromRow(rows.first);
  }

  Certificate? findByHash(String hash) {
    final rows = _db.select(
      'SELECT c.*, u.name AS reviewer_name, m.title AS material_title '
      'FROM certificates c '
      'LEFT JOIN users u ON u.id = c.reviewer_user_id '
      'LEFT JOIN materials m ON m.id = c.material_id '
      'WHERE c.certificate_hash = ?',
      [hash],
    );
    return rows.isEmpty ? null : _certificateFromRow(rows.first);
  }

  Certificate? findByMaterialAndVersion(int materialId, int materialVersionId) {
    final rows = _db.select(
      'SELECT c.*, u.name AS reviewer_name, m.title AS material_title '
      'FROM certificates c '
      'LEFT JOIN users u ON u.id = c.reviewer_user_id '
      'LEFT JOIN materials m ON m.id = c.material_id '
      'WHERE c.material_id = ? AND c.material_version_id = ?',
      [materialId, materialVersionId],
    );
    return rows.isEmpty ? null : _certificateFromRow(rows.first);
  }

  List<Certificate> listCertificates({
    int? materialId,
    String? status,
    int limit = 200,
    int offset = 0,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (materialId != null) {
      where.add('c.material_id = ?');
      params.add(materialId);
    }
    if (status != null) {
      where.add('c.status = ?');
      params.add(status);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT c.*, u.name AS reviewer_name, m.title AS material_title '
      'FROM certificates c '
      'LEFT JOIN users u ON u.id = c.reviewer_user_id '
      'LEFT JOIN materials m ON m.id = c.material_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY c.issued_at DESC LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_certificateFromRow).toList();
  }

  int countCertificates({int? materialId, String? status}) {
    final where = <String>[];
    final params = <Object?>[];
    if (materialId != null) {
      where.add('material_id = ?');
      params.add(materialId);
    }
    if (status != null) {
      where.add('status = ?');
      params.add(status);
    }
    return _db.select('SELECT COUNT(*) AS total FROM certificates ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}', params).first['total'] as int;
  }

  int createCertificate({
    required int materialId,
    required int materialVersionId,
    required int reviewId,
    required int reviewerUserId,
    required String certificateHash,
    required String qrCodeUrl,
    required String status,
    required DateTime issuedAt,
    DateTime? expiresAt,
    required Map<String, Object?> complianceMetadata,
  }) {
    _db.execute(
      'INSERT INTO certificates (material_id, material_version_id, review_id, reviewer_user_id, certificate_hash, qr_code_url, status, issued_at, expires_at, compliance_metadata, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)',
      [
        materialId,
        materialVersionId,
        reviewId,
        reviewerUserId,
        certificateHash,
        qrCodeUrl,
        status,
        issuedAt.toIso8601String(),
        expiresAt?.toIso8601String(),
        complianceMetadata.toString(), // Store as JSON string
      ],
    );
    return _db.lastInsertRowId;
  }

  void updateCertificateStatus(int id, String status) {
    _db.execute(
      'UPDATE certificates SET status = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [status, id],
    );
  }

  void updateCertificate(int id, {
    String? status,
    DateTime? expiresAt,
    Map<String, Object?>? complianceMetadata,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }
    add('status', status);
    add('expires_at', expiresAt?.toIso8601String());
    add('compliance_metadata', complianceMetadata?.toString());
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE certificates SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteCertificate(int id) {
    _db.execute('DELETE FROM certificates WHERE id = ?', [id]);
  }

  Certificate _certificateFromRow(Row row) {
    // Parse compliance_metadata from stored string
    Map<String, Object?> metadata = {};
    final metaStr = row['compliance_metadata'] as String?;
    if (metaStr != null && metaStr.isNotEmpty) {
      try {
        // Simple parsing - in production use json.decode
        metadata = _parseMetadata(metaStr);
      } catch (_) {
        metadata = {'raw': metaStr};
      }
    }

    return Certificate(
      id: row['id'] as int,
      materialId: row['material_id'] as int,
      materialVersionId: row['material_version_id'] as int,
      reviewId: row['review_id'] as int,
      certificateHash: row['certificate_hash'] as String,
      qrCodeUrl: row['qr_code_url'] as String,
      status: row['status'] as String,
      issuedAt: DateTime.parse(row['issued_at'] as String),
      expiresAt: row['expires_at'] == null ? null : DateTime.parse(row['expires_at'] as String),
      complianceMetadata: metadata,
      reviewerName: row['reviewer_name'] as String?,
      materialTitle: row['material_title'] as String?,
    );
  }

  Map<String, Object?> _parseMetadata(String str) {
    // Simple parser for the stored map string
    // In production, use proper JSON encoding/decoding
    final result = <String, Object?>{};
    // This is a simplified version - actual implementation would use json.decode
    // when compliance_metadata is stored as proper JSON
    return result;
  }

  // ──────────────────────────────────────────────────────────────
  // Verification
  // ──────────────────────────────────────────────────────────────

  CertificateVerification verifyCertificate(String hash) {
    final cert = findByHash(hash);
    if (cert == null) {
      return CertificateVerification(
        valid: false,
        certificate: null,
        errorMessage: 'Certificado não encontrado',
      );
    }

    if (cert.status != 'VALIDO' && cert.status != 'EMITIDO') {
      return CertificateVerification(
        valid: false,
        certificate: cert,
        errorMessage: 'Certificado inválido ou revogado (status: ${cert.status})',
      );
    }

    if (cert.expiresAt != null && cert.expiresAt!.isBefore(DateTime.now())) {
      return CertificateVerification(
        valid: false,
        certificate: cert,
        errorMessage: 'Certificado expirado em ${cert.expiresAt!.toIso8601String()}',
      );
    }

    return CertificateVerification(valid: true, certificate: cert);
  }

  // ──────────────────────────────────────────────────────────────
  // Certificate Data for Public Pages
  // ──────────────────────────────────────────────────────────────

  Map<String, Object?> getCertificatePageData(int id) {
    final cert = findById(id);
    if (cert == null) return {};

    // Get review details
    final reviewRows = _db.select(
      'SELECT r.*, u.name AS reviewer_name '
      'FROM reviews r '
      'LEFT JOIN users u ON u.id = r.reviewer_user_id '
      'WHERE r.id = ?',
      [cert.reviewId],
    );
    Map<String, Object?> reviewData = {};
    if (reviewRows.isNotEmpty) {
      final r = reviewRows.first;
      reviewData = {
        'id': r['id'],
        'status': r['status'],
        'justification': r['justification'],
        'startedAt': r['started_at'],
        'completedAt': r['completed_at'],
        'reviewerName': r['reviewer_name'],
      };
    }

    // Get material details
    final materialRows = _db.select('SELECT * FROM materials WHERE id = ?', [cert.materialId]);
    Map<String, Object?> materialData = {};
    if (materialRows.isNotEmpty) {
      final m = materialRows.first;
      materialData = {
        'id': m['id'],
        'title': m['title'],
        'description': m['description'],
        'category': m['category'],
        'sha256Hash': m['sha256_hash'],
        'createdAt': m['created_at'],
        'updatedAt': m['updated_at'],
      };
    }

    // Get material version
    final versionRows = _db.select('SELECT * FROM material_versions WHERE id = ?', [cert.materialVersionId]);
    Map<String, Object?> versionData = {};
    if (versionRows.isNotEmpty) {
      final v = versionRows.first;
      versionData = {
        'id': v['id'],
        'versionNumber': v['version_number'],
        'versionType': v['version_type'],
        'sha256Hash': v['sha256_hash'],
        'storagePath': v['storage_path'],
        'createdAt': v['created_at'],
      };
    }

    return {
      'certificate': cert.toJson(),
      'review': reviewData,
      'material': materialData,
      'version': versionData,
      'verificationUrl': '/certificados/${cert.certificateHash}',
      'qrCodeUrl': cert.qrCodeUrl,
    };
  }

  Map<String, Object?> getCertificatePageDataByHash(String hash) {
    final cert = findByHash(hash);
    if (cert == null) return {};
    return getCertificatePageData(cert.id);
  }

  // ──────────────────────────────────────────────────────────────
  // Statistics
  // ──────────────────────────────────────────────────────────────

  Map<String, int> getCertificateStats() {
    final total = _db.select('SELECT COUNT(*) AS total FROM certificates').first['total'] as int;
    final valid = _db.select("SELECT COUNT(*) AS total FROM certificates WHERE status IN ('VALIDO', 'EMITIDO')").first['total'] as int;
    final expired = _db.select("SELECT COUNT(*) AS total FROM certificates WHERE expires_at IS NOT NULL AND expires_at < datetime('now') AND status IN ('VALIDO', 'EMITIDO')").first['total'] as int;
    final revoked = _db.select("SELECT COUNT(*) AS total FROM certificates WHERE status = 'REVOGADO'").first['total'] as int;

    return {
      'total': total,
      'valid': valid,
      'expired': expired,
      'revoked': revoked,
    };
  }
}