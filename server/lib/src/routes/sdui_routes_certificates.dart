part of 'sdui_routes.dart';

// Rotas de certificados.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas de certificados.
void _registerCertificateRoutes(_SduiContext c) {
  final router = c.router;
  final admin = c.admin;
  final certificates = c.certificates;
  final certificateService = c.certificateService;
  final unauthorizedResponse = c.unauthorizedResponse;

  // ==================== PHASE 3: CERTIFICATE ROUTES ====================

  // Generate certificate for approved material version
  router.post('/api/v1/certificates/generate', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'certificate_manage')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar certificados',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final materialId = int.tryParse(data['materialId']?.toString() ?? '');
    final materialVersionId = int.tryParse(
      data['materialVersionId']?.toString() ?? '',
    );
    final reviewId = int.tryParse(data['reviewId']?.toString() ?? '');
    final validityDays =
        int.tryParse(data['validityDays']?.toString() ?? '365') ?? 365;
    if (materialId == null || materialVersionId == null || reviewId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'materialId, materialVersionId e reviewId são obrigatórios',
      });
    }
    try {
      final cert = await certificateService.generateCertificate(
        materialId: materialId,
        materialVersionId: materialVersionId,
        reviewId: reviewId,
        reviewerUserId: identity.user.id,
        validityDays: validityDays,
      );
      return _jsonResponse(201, {
        'success': true,
        'certificate': cert.toJson(),
      });
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } on StateError catch (e) {
      return _jsonResponse(409, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    } catch (e) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message': 'Erro ao gerar certificado: $e',
      });
    }
  });

  // Validate certificate by hash (public endpoint)
  router.get('/api/v1/certificates/validate/<hash>', (
    Request request,
    String hash,
  ) {
    final result = certificateService.validateCertificate(hash);
    final isValid = result['valid'] as bool? ?? false;
    return _jsonResponse(isValid ? 200 : 404, result);
  });

  // Public certificate page
  router.get('/certificados/<hash>', (Request request, String hash) {
    final data = certificateService.getCertificatePageData(hash);
    if (data.isEmpty) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Certificado não encontrado',
      });
    }
    return _jsonResponse(200, {'success': true, ...data});
  });

  // List certificates
  router.get('/api/v1/certificates', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'certificate_access')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final materialId = int.tryParse(
      request.url.queryParameters['materialId'] ?? '',
    );
    final status = request.url.queryParameters['status'];
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final certs = certificates.listCertificates(
      materialId: materialId,
      status: status,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'certificates': certs.map((c) => c.toJson()).toList(),
    });
  });

  // Certificate stats
  router.get('/api/v1/certificates/stats', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('certificate_access'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar certificados',
      });
    }
    final stats = certificates.getCertificateStats();
    return _jsonResponse(200, {'success': true, 'stats': stats});
  });

  // Revoke certificate
  router.post('/api/v1/certificates/<id>/revoke', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'certificate_manage')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final certId = int.tryParse(id);
    if (certId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    final reason = data?['reason'] as String? ?? 'Revogado por administrador';
    certificateService.revokeCertificate(certId, reason);
    return _jsonResponse(200, {'success': true});
  });

  // Renew certificate
  router.post('/api/v1/certificates/<id>/renew', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'certificate_manage')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final certId = int.tryParse(id);
    if (certId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    final additionalDays =
        int.tryParse(data?['additionalDays']?.toString() ?? '365') ?? 365;
    certificateService.renewCertificate(certId, additionalDays);
    return _jsonResponse(200, {'success': true});
  });
}
