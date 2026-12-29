part of 'api_service.dart';

// Endpoints, modelos e resultados do cliente de API.
// Etapa 12: extraídos de api_service.dart sem mudar comportamento
// (mesma biblioteca via part). Modelos/endpoints usados só pelos
// métodos mortos removidos na etapa 12 saíram junto.

/// Endpoints do backend Dart Shelf do Acessilia Gestor.
abstract class AppApiEndpoints {
  static const authLogin = '/api/v1/auth/login';
  static const authLogout = '/api/v1/auth/logout';
  static const usuariosPreferencias = '/api/v1/usuarios/preferencias';
  static const materiais = '/api/v1/materials';
  static const materialUploadSubjects = '/api/v1/materials/upload-subjects';
  static const ttsSynthesize = '/api/v1/tts/synthesize';
  static const accessibilityRequests = '/api/v1/accessibility-requests';
  static const adminBackups = '/api/v1/admin/backups';
  static const adminSystemConfig = '/api/v1/admin/system-config';

  // Review endpoints
  static const reviews = '/api/v1/reviews';
  static const reviewsQueue = '/api/v1/reviews/fila';
  static const reviewsStart = '/api/v1/reviews/iniciar';
}

/// Resposta do login autenticado.
class AuthResult {
  const AuthResult({
    required this.ok,
    required this.userId,
    required this.email,
    required this.role,
    this.userName,
    this.message,
  });

  final bool ok;
  final String userId;
  final String email;
  final String role;
  final String? userName;
  final String? message;

  factory AuthResult.fromJson(Map<String, dynamic> json) => AuthResult(
    ok: json['ok'] as bool? ?? false,
    userId: json['userId'] as String? ?? '',
    email: json['email'] as String? ?? '',
    role: json['role'] as String? ?? '',
    userName: json['userName'] as String?,
    message: json['message'] as String?,
  );
}

/// Preferências de acessibilidade como trafegam na API
/// (`/api/v1/usuarios/preferencias`).
///
/// Não confundir com `AccessibilityPreferences` de
/// `presentation/accessibility_preferences.dart` (estado aplicado em
/// tempo real na interface): os dois nomes iguais tornavam os imports
/// ambíguos em `main.dart`/`rfw_screen_page.dart`.
class ApiAccessibilityPreferences {
  const ApiAccessibilityPreferences({
    this.contrastMode = 'normal',
    this.fontSize = 16,
    this.dyslexiaFont = false,
    this.readingRuler = false,
    this.preferredDownloadFormat = 'HTML',
  });

  /// 'normal' ou 'high' (derivado do interruptor `highContrast` da tela).
  final String contrastMode;
  final int fontSize;
  final bool dyslexiaFont;
  final bool readingRuler;
  final String preferredDownloadFormat;

  bool get highContrast => contrastMode == 'high';

  factory ApiAccessibilityPreferences.fromJson(Map<String, dynamic> json) =>
      ApiAccessibilityPreferences(
        contrastMode:
            json['contrastMode'] as String? ??
            (json['highContrast'] == true ? 'high' : 'normal'),
        fontSize: (json['fontSize'] as num?)?.toInt() ?? 16,
        dyslexiaFont: json['dyslexiaFont'] as bool? ?? false,
        readingRuler: json['readingRuler'] as bool? ?? false,
        preferredDownloadFormat:
            json['preferredDownloadFormat'] as String? ?? 'HTML',
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'contrastMode': contrastMode,
    'highContrast': highContrast,
    'fontSize': fontSize,
    'dyslexiaFont': dyslexiaFont,
    'readingRuler': readingRuler,
    'preferredDownloadFormat': preferredDownloadFormat,
  };
}

/// Decisão ao concluir uma revisão (códigos da API).
enum ReviewConclusionStatus {
  aprovado('APROVADO'),
  reprovado('REPROVADO'),
  correcaoSolicitada('CORRECAO_SOLICITADA'),
  // Encerrar revisão superada por reprocessamento (sem publicar
  // nem reprovar, sem justificativa obrigatória).
  superada('SUPERADA');

  const ReviewConclusionStatus(this.code);
  final String code;
}

/// Revisão humana de um material, como trafega na API.
class ReviewItem {
  const ReviewItem({
    required this.id,
    required this.materialVersionId,
    this.materialId,
    required this.reviewerUserId,
    required this.status,
    this.generalNotes,
    this.materialTitle,
    this.reviewerName,
    this.createdAt,
    this.finishedAt,
    this.message,
  });

  final int id;
  final int materialVersionId;
  final int? materialId;
  final int reviewerUserId;
  final String status;
  final String? generalNotes;
  final String? materialTitle;
  final String? reviewerName;
  final DateTime? createdAt;
  final DateTime? finishedAt;

  /// Mensagem humana do servidor ao iniciar/concluir (anúncio).
  final String? message;

  factory ReviewItem.fromJson(Map<String, dynamic> json, {String? message}) =>
      ReviewItem(
        id: (json['id'] as num?)?.toInt() ?? 0,
        materialVersionId: (json['materialVersionId'] as num?)?.toInt() ?? 0,
        materialId: (json['materialId'] as num?)?.toInt(),
        reviewerUserId: (json['reviewerUserId'] as num?)?.toInt() ?? 0,
        status: json['status'] as String? ?? '',
        generalNotes: json['generalNotes'] as String?,
        materialTitle: json['materialTitle'] as String?,
        reviewerName: json['reviewerName'] as String?,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
        finishedAt: DateTime.tryParse(json['finishedAt'] as String? ?? ''),
        message: message,
      );
}

/// Material PROCESSADO na fila do revisor.
class ReviewQueueItem {
  const ReviewQueueItem({
    required this.materialId,
    required this.materialVersionId,
    required this.title,
    required this.status,
    this.subjectName,
    this.teacherName,
  });

  final int materialId;
  final int materialVersionId;
  final String title;
  final String status;
  final String? subjectName;
  final String? teacherName;

  factory ReviewQueueItem.fromJson(Map<String, dynamic> json) =>
      ReviewQueueItem(
        materialId: (json['materialId'] as num?)?.toInt() ?? 0,
        materialVersionId: (json['materialVersionId'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        status: json['status'] as String? ?? '',
        subjectName: json['subjectName'] as String?,
        teacherName: json['teacherName'] as String?,
      );
}

/// Exceção lançada quando a API retorna erro.
class ApiException implements Exception {
  const ApiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() => 'ApiException(statusCode: $statusCode, $message)';
}

/// Resultado da síntese de fala (TTS).
class TtsSynthesizeResult {
  const TtsSynthesizeResult({
    required this.audioBytes,
    required this.contentType,
  });

  final Uint8List audioBytes;
  final String contentType;
}

/// Resultado da criação de solicitação de acessibilidade.
class AccessibilityRequestResult {
  const AccessibilityRequestResult({
    required this.success,
    required this.message,
    this.requestId,
  });

  final bool success;
  final String message;
  final String? requestId;

  factory AccessibilityRequestResult.fromJson(Map<String, dynamic> json) =>
      AccessibilityRequestResult(
        success: json['success'] as bool? ?? false,
        message: json['message'] as String? ?? '',
        requestId: json['requestId'] as String?,
      );
}

/// Resultado da criação de backup.
class BackupResult {
  const BackupResult({
    required this.success,
    required this.message,
    this.backupId,
  });

  final bool success;
  final String message;
  final String? backupId;

  factory BackupResult.fromJson(Map<String, dynamic> json) => BackupResult(
    success: json['success'] as bool? ?? false,
    message: json['message'] as String? ?? '',
    backupId: json['backupId'] as String?,
  );
}

/// Resultado da atualização de configuração do sistema.
class SystemConfigResult {
  const SystemConfigResult({required this.success, required this.config});

  final bool success;
  final Map<String, dynamic> config;

  factory SystemConfigResult.fromJson(Map<String, dynamic> json) =>
      SystemConfigResult(
        success: json['success'] as bool? ?? false,
        config: (json['config'] as Map?) != null
            ? Map<String, dynamic>.from(json['config'] as Map)
            : const <String, dynamic>{},
      );
}
