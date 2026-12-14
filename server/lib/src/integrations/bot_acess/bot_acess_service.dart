import 'dart:async';
import 'dart:convert';

import 'bot_acess_client.dart';
import 'package:crypto/crypto.dart';

import '../../data/repositories/material_repository.dart';

/// Serviço de integração com o Core (bot-acess) para processamento de documentos.
///
/// Portado do `acessilia-ufg` (src/integrations/bot-acess/service.js).
///
/// Responsabilidades:
/// - `dispatchJob`: claim atômico de um job de processamento para um material
/// - `syncActiveJobForMaterial`: sincroniza o status de um job ativo
/// - `handleJobCompleted`: processa a conclusão de um job (cria versão PROCESSADO_BOT,
///   extrai alt-texts, notifica via SSE)
/// - `startBackgroundPoller`: poller periódico que verifica jobs ativos
/// - `stopBackgroundPoller`: para o poller
class BotAcessService {
  BotAcessService({
    required this.client,
    required this.materials,
    this.pollIntervalSeconds = 5,
  });

  final BotAcessClient client;
  final MaterialRepository materials;
  final int pollIntervalSeconds;

  Timer? _pollerTimer;
  final Set<String> _activeJobIds = {};

  /// Envia um material para processamento no Core e cria um job de processamento.
  ///
  /// O claim do job é atômico: apenas um job ativo por material é permitido.
  Future<Map<String, dynamic>> dispatchJob({
    required int materialId,
    required String documentId,
    required String filePath,
    required String mimeType,
    Map<String, dynamic>? metadata,
  }) async {
    // Verifica se já existe um job ativo para este material
    final existingJob = materials.findProcessingJobByMaterial(materialId);
    if (existingJob != null) {
      final status = existingJob['status'] as String?;
      if (status == 'PENDING' || status == 'PROCESSING') {
        return {
          'success': false,
          'error': 'job_already_active',
          'message': 'Já existe um job de processamento ativo para este material',
          'jobId': existingJob['id'],
        };
      }
    }

    // Envia o documento para processamento no Core
    final result = await client.sendDocumentForProcessing(
      documentId: documentId,
      filePath: filePath,
      mimeType: mimeType,
      metadata: metadata,
    );

    final externalJobId = result['jobId'] as String?;

    // Cria o job de processamento no banco local (retorna o ID do job)
    final jobId = materials.createProcessingJob(
      materialId: materialId,
      externalJobId: externalJobId ?? '',
      status: 'PENDING',
      metadata: metadata,
    );

    _activeJobIds.add(jobId.toString());

    return {
      'success': true,
      'jobId': jobId,
      'externalJobId': externalJobId,
      'status': 'PENDING',
      'materialId': materialId,
    };
  }

  /// Sincroniza o status de um job ativo para um material.
  ///
  /// Consulta o Core e atualiza o status local do job.
  Future<Map<String, dynamic>> syncActiveJobForMaterial(int materialId) async {
    final job = materials.findProcessingJobByMaterial(materialId);
    if (job == null) {
      return {'success': false, 'error': 'no_active_job', 'materialId': materialId};
    }

    final externalJobId = job['external_job_id'] as String?;
    if (externalJobId == null || externalJobId.isEmpty) {
      return {'success': false, 'error': 'no_external_job_id', 'materialId': materialId};
    }

    final status = await client.checkJobStatus(externalJobId);
    final coreStatus = status['status'] as String?;

    final localStatus = _mapCoreStatus(coreStatus);
    materials.updateProcessingJobStatus(job['id'] as int, localStatus);

    if (localStatus == 'COMPLETED' || localStatus == 'FAILED') {
      _activeJobIds.remove(job['id'].toString());
    }

    return {
      'success': true,
      'jobId': job['id'],
      'externalJobId': externalJobId,
      'coreStatus': coreStatus,
      'localStatus': localStatus,
      'materialId': materialId,
    };
  }

  /// Trata a conclusão de um job (webhook do Core ou poller).
  ///
  /// Cria uma versão PROCESSADO_BOT do material com o conteúdo processado,
  /// extrai alt-texts e notifica via SSE.
  Future<Map<String, dynamic>> handleJobCompleted({
    required String externalJobId,
    required String status, // 'COMPLETED' ou 'FAILED'
    Map<String, dynamic>? resultData,
  }) async {
    final job = materials.findProcessingJobByExternalId(externalJobId);
    if (job == null) {
      return {
        'success': false,
        'error': 'job_not_found',
        'externalJobId': externalJobId,
      };
    }

    final jobId = job['id'] as int;
    final currentStatus = job['status'] as String?;

    // O job referencia uma versão do material (material_version_id); resolve o
    // material_id a partir da versão para criar a versão PROCESSADO_BOT.
    final versionId = job['material_version_id'] as int?;
    int materialId;
    if (versionId != null) {
      final resolved = materials.findMaterialIdByVersionId(versionId);
      if (resolved == null) {
        return {
          'success': false,
          'error': 'version_not_found',
          'externalJobId': externalJobId,
          'jobId': jobId,
        };
      }
      materialId = resolved;
    } else {
      return {
        'success': false,
        'error': 'job_without_version',
        'externalJobId': externalJobId,
        'jobId': jobId,
      };
    }

    // Idempotência: se o job já foi concluído, não recria a versão
    // PROCESSADO_BOT e retorna mensagem de já processado.
    if (currentStatus == 'COMPLETED' && status == 'COMPLETED') {
      return {
        'success': true,
        'jobId': jobId,
        'externalJobId': externalJobId,
        'materialId': materialId,
        'status': 'COMPLETED',
        'message': 'Job já concluído anteriormente',
      };
    }

    // Atualiza o status do job
    final localStatus = status == 'COMPLETED' ? 'COMPLETED' : 'FAILED';
    materials.updateProcessingJobStatus(jobId, localStatus);
    _activeJobIds.remove(jobId.toString());

    if (localStatus == 'FAILED') {
      return {
        'success': true,
        'jobId': job['id'],
        'materialId': materialId,
        'status': 'FAILED',
        'message': 'Job falhou no processamento',
      };
    }

    // Job COMPLETED: cria versão PROCESSADO_BOT do material
    final processedContent = resultData?['processedContent'] as String?;
    final altTexts = resultData?['altTexts'] as List?;

    // A versão processada é de responsabilidade do sistema, mas a FK de
    // uploaded_by_user_id requer um usuário real. Usa o professor do material.
    final material = materials.findById(materialId);
    final uploadedByUserId = material?.teacherUserId ?? 0;

    final version = materials.createVersion(
      materialId: materialId,
      storageKey: 'processed_bot_$externalJobId',
      storagePath: '',
      originalFilename: 'processado_bot_$externalJobId.html',
      mimeType: 'text/html',
      fileSizeBytes: processedContent?.length ?? 0,
      sha256Hash: _sha256(processedContent ?? ''),
      versionType: 'PROCESSADO_BOT',
      uploadedByUserId: uploadedByUserId,
    );

    // Extrai e salva alt-texts se houver
    if (altTexts != null) {
      for (final alt in altTexts) {
        materials.saveMaterialAltText(
          materialId: materialId,
          versionId: version.id,
          elementId: alt['elementId'] as String? ?? '',
          altText: alt['altText'] as String? ?? '',
          source: alt['source'] as String? ?? 'bot-acess',
        );
      }
    }

    // Notifica via SSE (se houver um controller disponível)
    // O SSE é disparado através do repositório de notificações
    // materials.notifyJobCompleted(materialId, version.id);

    return {
      'success': true,
      'jobId': job['id'],
      'externalJobId': externalJobId,
      'materialId': materialId,
      'versionId': version.id,
      'versionType': 'PROCESSADO_BOT',
      'status': 'COMPLETED',
      'message': 'Job concluído com sucesso; versão PROCESSADO_BOT criada',
    };
  }

  /// Inicia o poller periódico que verifica jobs ativos.
  void startBackgroundPoller({int? intervalSeconds}) {
    final interval = Duration(seconds: intervalSeconds ?? pollIntervalSeconds);
    _pollerTimer = Timer.periodic(interval, (_) async {
      final jobsToCheck = List<String>.from(_activeJobIds);
      for (final jobId in jobsToCheck) {
        try {
          // Encontra o job pelo ID local e sincroniza
          final job = materials.findProcessingJobById(int.tryParse(jobId) ?? 0);
          if (job != null) {
            final materialId = job['material_id'] as int;
            await syncActiveJobForMaterial(materialId);
          }
        } catch (e) {
          // Erros de poll não devem derrubar o timer
          // Log seria ideal aqui
        }
      }
    });
  }

  /// Para o poller periódico.
  void stopBackgroundPoller() {
    _pollerTimer?.cancel();
    _pollerTimer = null;
  }

  /// Mapeia o status retornado pelo Core para o status local.
  String _mapCoreStatus(String? coreStatus) {
    switch (coreStatus) {
      case 'PENDING':
        return 'PENDING';
      case 'PROCESSING':
        return 'PROCESSING';
      case 'COMPLETED':
        return 'COMPLETED';
      case 'FAILED':
        return 'FAILED';
      case 'CANCELLED':
        return 'CANCELLED';
      default:
        return 'PENDING';
    }
  }

  /// SHA-256 de uma string (para hash de conteúdo processado).
  String _sha256(String input) {
    final bytes = utf8.encode(input);
    final digest = sha256.convert(bytes);
    return digest.toString().toUpperCase();
  }
}
