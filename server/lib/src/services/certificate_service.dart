import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:qr/qr.dart';
import 'package:sqlite3/sqlite3.dart';

import '../data/repositories/certificate_repository.dart';
import '../data/repositories/material_repository.dart';
import '../data/repositories/review_repository.dart';

/// Certificate service for generating compliance certificates with QR codes.
class CertificateService {
  CertificateService(
    this._db, {
    this.baseUrl = 'https://www.acessilia3.inf.ufg.br',
    this.qrSize = 200,
  });

  final Database _db;
  final String baseUrl;
  final int qrSize;

  late final CertificateRepository _certRepo = CertificateRepository(_db);
  late final MaterialRepository _materialRepo = MaterialRepository(_db);
  late final ReviewRepository _reviewRepo = ReviewRepository(_db);

  // ──────────────────────────────────────────────────────────────
  // Certificate Generation
  // ──────────────────────────────────────────────────────────────

  /// Generate a certificate for an approved material version after review.
  Future<Certificate> generateCertificate({
    required int materialId,
    required int materialVersionId,
    required int reviewId,
    required int reviewerUserId,
    int validityDays = 365,
  }) async {
    // Verify review is approved
    final review = _reviewRepo.findById(reviewId);
    if (review == null) {
      throw ArgumentError('Review not found');
    }
    if (review.status != ReviewStatus.aprovado) {
      throw StateError('Cannot generate certificate for non-approved review (status: ${review.status.value})');
    }

    // Get material and version
    final material = _materialRepo.findById(materialId);
    if (material == null) {
      throw ArgumentError('Material not found');
    }

    // Busca a versão pelo id exato (material_versions.id), não pelo material_id.
    MaterialVersion? version;
    for (final v in _materialRepo.versions(materialId)) {
      if (v.id == materialVersionId) {
        version = v;
        break;
      }
    }
    version ??= _materialRepo.latestVersion(materialId);
    if (version == null) {
      throw ArgumentError('Material version not found');
    }

    // Generate certificate hash (SHA-256 of material + version + review + timestamp)
    final timestamp = DateTime.now().toUtc().toIso8601String();
    final hashInput = '${material.id}:${version.id}:${review.id}:$reviewerUserId:$timestamp';
    final certificateHash = _generateHash(hashInput).toUpperCase();

    // Generate QR code URL
    final qrCodeUrl = '$baseUrl/certificados/$certificateHash';

    // Generate QR code SVG
    final qrSvg = _generateQrSvg(qrCodeUrl);

    // Compliance metadata
    final complianceMetadata = {
      'materialId': material.id,
      'materialTitle': material.title,
      'materialSha256': version.sha256Hash,
      'versionNumber': version.versionNumber,
      'versionType': version.versionType,
      'versionSha256': version.sha256Hash,
      'reviewId': review.id,
      'reviewStatus': review.status.value,
      'reviewJustification': review.generalNotes,
      'reviewerUserId': reviewerUserId,
      'reviewerName': _getReviewerName(reviewerUserId),
      'issuedAt': timestamp,
      'validityDays': validityDays,
      'qrCodeUrl': qrCodeUrl,
      'qrCodeSvg': qrSvg,
      'standard': 'LBI (Lei Brasileira de Inclusão - Lei nº 13.146/2015)',
      'wcagVersion': 'WCAG 2.2 AAA',
      'generator': 'Acessília Server',
    };

    final issuedAt = DateTime.now();
    final expiresAt = issuedAt.add(Duration(days: validityDays));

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
        'EMITIDO',
        issuedAt.toIso8601String(),
        expiresAt.toIso8601String(),
        jsonEncode(complianceMetadata),
      ],
    );

    return Certificate(
      id: _db.lastInsertRowId,
      materialId: materialId,
      materialVersionId: materialVersionId,
      reviewId: reviewId,
      certificateHash: certificateHash,
      qrCodeUrl: qrCodeUrl,
      status: 'EMITIDO',
      issuedAt: issuedAt,
      expiresAt: expiresAt,
      complianceMetadata: complianceMetadata,
      reviewerName: complianceMetadata['reviewerName'] as String?,
      materialTitle: material.title,
    );
  }

  String _generateHash(String input) {
    // SHA-256 hash (compliant with LBI Art. 67 requirement for certificate hash).
    final bytes = sha256.convert(utf8.encode(input)).bytes;
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
  }

  String _generateQrSvg(String data) {
    final payload = QrPayload.fromString(data);
    final qr = QrCode(
      payload: payload,
      errorCorrectLevel: QrErrorCorrectLevel.medium,
      minTypeNumber: 1,
    );
    final image = QrImage(qr);
    final moduleCount = image.moduleCount;
    final cellSize = qrSize / moduleCount;

    final sb = StringBuffer();
    sb.writeln('<svg xmlns="http://www.w3.org/2000/svg" width="$qrSize" height="$qrSize" viewBox="0 0 $qrSize $qrSize">');
    sb.writeln('  <rect width="100%" height="100%" fill="white"/>');
    sb.writeln('  <g fill="black">');

    for (int r = 0; r < moduleCount; r++) {
      for (int c = 0; c < moduleCount; c++) {
        if (image.isDark(r, c)) {
          final x = c * cellSize;
          final y = r * cellSize;
          sb.writeln('    <rect x="$x" y="$y" width="$cellSize" height="$cellSize"/>');
        }
      }
    }

    sb.writeln('  </g>');
    sb.writeln('</svg>');
    return sb.toString();
  }

  String _getReviewerName(int userId) {
    final rows = _db.select('SELECT name FROM users WHERE id = ?', [userId]);
    return rows.isNotEmpty ? rows.first['name'] as String : 'Desconhecido';
  }

  // ──────────────────────────────────────────────────────────────
  // Certificate Validation
  // ──────────────────────────────────────────────────────────────

  /// Validate a certificate by hash (public endpoint).
  Map<String, Object?> validateCertificate(String hash) {
    final cert = _certRepo.findByHash(hash);
    if (cert == null) {
      return {
        'valid': false,
        'error': 'Certificado não encontrado',
        'hash': hash,
      };
    }

    final now = DateTime.now();
    final isExpired = cert.expiresAt != null && cert.expiresAt!.isBefore(now);
    final isRevoked = cert.status == 'REVOGADO';
    final isValid = cert.status == 'VALIDO' || cert.status == 'EMITIDO';

    if (!isValid) {
      return {
        'valid': false,
        'error': 'Certificado inválido ou revogado',
        'hash': hash,
        'status': cert.status,
      };
    }

    if (isExpired) {
      return {
        'valid': false,
        'error': 'Certificado expirado',
        'hash': hash,
        'expiresAt': cert.expiresAt?.toIso8601String(),
      };
    }

    if (isRevoked) {
      return {
        'valid': false,
        'error': 'Certificado revogado',
        'hash': hash,
      };
    }

    return {
      'valid': true,
      'hash': hash,
      'certificate': {
        'id': cert.id,
        'materialTitle': cert.materialTitle,
        'issuedAt': cert.issuedAt.toIso8601String(),
        'expiresAt': cert.expiresAt?.toIso8601String(),
        'reviewerName': cert.reviewerName,
        'status': cert.status,
      },
      'verificationUrl': '$baseUrl/certificados/$hash',
    };
  }

  /// Get certificate page data for public HTML page.
  Map<String, Object?> getCertificatePageData(String hash) {
    final cert = _certRepo.findByHash(hash);
    if (cert == null) return {};

    final validation = validateCertificate(hash);
    final material = _materialRepo.findById(cert.materialId);
    MaterialVersion? version;
    for (final v in _materialRepo.versions(cert.materialId)) {
      if (v.id == cert.materialVersionId) {
        version = v;
        break;
      }
    }
    final review = _reviewRepo.findById(cert.reviewId);

    return {
      'certificate': cert.toJson(),
      'validation': validation,
      'material': material?.toJson(),
      'version': version?.toJson(),
      'review': review?.toJson(),
      'qrCodeUrl': cert.qrCodeUrl,
      'baseUrl': baseUrl,
    };
  }

  // ──────────────────────────────────────────────────────────────
  // Certificate Management
  // ──────────────────────────────────────────────────────────────

  void revokeCertificate(int id, String reason) {
    _db.execute(
      'UPDATE certificates SET status = \'REVOGADO\', updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [id],
    );
    // Log audit
    _db.execute(
      'INSERT INTO audit_logs (user_id, action, resource, resource_id, details, timestamp) VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)',
      [0, 'revoke', 'certificate', id, 'Revogado: $reason'],
    );
  }

  void renewCertificate(int id, int additionalDays) {
    final cert = _certRepo.findById(id);
    if (cert == null) throw ArgumentError('Certificate not found');

    final newExpiresAt = (cert.expiresAt ?? DateTime.now()).add(Duration(days: additionalDays));
    _db.execute(
      'UPDATE certificates SET expires_at = ?, status = \'VALIDO\', updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [newExpiresAt.toIso8601String(), id],
    );
  }

  List<Certificate> listCertificatesForMaterial(int materialId) {
    return _certRepo.listCertificates(materialId: materialId);
  }

  Map<String, int> getCertificateStats() {
    return _certRepo.getCertificateStats();
  }
}