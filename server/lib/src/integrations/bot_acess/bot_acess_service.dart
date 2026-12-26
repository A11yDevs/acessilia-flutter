import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../data/repositories/material_repository.dart';
import 'bot_acess_client.dart';

/// Integração com o Acessilia Core real: dispatch do arquivo original,
/// acompanhamento do job (polling) e criação da versão PROCESSADO_BOT
/// com o HTML acessível baixado do Core.
///
/// Status do Core: queued|processing|cancelling|done|error|cancelled.
/// Status locais do job: PENDING|QUEUED|PROCESSING|COMPLETED|FAILED|CANCELLED.
/// Status do material: AGUARDANDO_PROCESSAMENTO → PROCESSANDO →
/// PROCESSADO | FALHA_PROCESSAMENTO.
class BotAcessService {
  BotAcessService({
    required this.client,
    required this.materials,
    this.pollIntervalSeconds = 10,
    this.uploadDir = 'uploads',
  });

  final BotAcessClient client;
  final MaterialRepository materials;
  final int pollIntervalSeconds;
  final String uploadDir;

  Timer? _pollerTimer;
  bool _polling = false;
  // Travas em processo: dispatch/sync concorrentes do mesmo material/job
  // (upload + /process + poller) não podem duplicar job nem versão.
  final Map<int, Future<Map<String, dynamic>>> _dispatchInFlight = {};
  final Map<int, Future<Map<String, dynamic>>> _syncInFlight = {};

  /// Dispara o processamento da versão ORIGINAL mais recente do material.
  /// Idempotente enquanto houver job ativo. Nunca lança por falha do Core:
  /// marca job/material como falha e devolve success=false com a mensagem.
  Future<Map<String, dynamic>> dispatchJob({
    required int materialId,
    String? email,
  }) {
    final inFlight = _dispatchInFlight[materialId];
    if (inFlight != null) return inFlight;
    final future = _dispatchJob(materialId: materialId, email: email)
        .whenComplete(() { _dispatchInFlight.remove(materialId); });
    _dispatchInFlight[materialId] = future;
    return future;
  }

  Future<Map<String, dynamic>> _dispatchJob({
    required int materialId,
    String? email,
  }) async {
    final material = materials.findById(materialId);
    if (material == null) {
      return {'success': false, 'error': 'material_not_found', 'materialId': materialId};
    }
    final active = materials.findProcessingJobByMaterial(materialId);
    if (active != null) {
      return {
        'success': true,
        'alreadyActive': true,
        'jobId': active['id'],
        'externalJobId': active['external_job_id'],
        'status': active['status'],
        'materialId': materialId,
      };
    }
    final originals = materials
        .versions(materialId)
        .where((v) => v.versionType == 'ORIGINAL')
        .toList();
    if (originals.isEmpty) {
      return {'success': false, 'error': 'no_original_version', 'materialId': materialId};
    }
    final version = originals.first;
    final jobId = materials.createProcessingJob(
      materialVersionId: version.id,
      externalJobId: null,
      status: 'PENDING',
    );
    materials.update(materialId, currentStatus: 'PROCESSANDO');
    try {
      final file = File(version.storagePath);
      if (!file.existsSync()) {
        throw StateError('Arquivo original não encontrado no servidor.');
      }
      final receipt = await client.submitJob(
        fileBytes: await file.readAsBytes(),
        filename: version.originalFilename,
        mimeType: version.mimeType,
        email: email,
      );
      final taskId = receipt['task_id'] as String?;
      final jobToken = receipt['job_token'] as String?;
      if (taskId == null || taskId.isEmpty) {
        throw StateError('Core não devolveu task_id.');
      }
      materials.updateJob(
        jobId: jobId,
        status: 'QUEUED',
        externalJobId: taskId,
        jobToken: jobToken,
        startedAt: DateTime.now().toUtc(),
      );
      // Acompanha já (sem bloquear quem chamou além do dispatch).
      unawaited(syncJob(jobId).catchError((_) => <String, dynamic>{}));
      return {
        'success': true,
        'jobId': jobId,
        'externalJobId': taskId,
        'status': 'QUEUED',
        'position': receipt['position'],
        'materialId': materialId,
      };
    } catch (e) {
      materials.updateJob(
        jobId: jobId,
        status: 'FAILED',
        finishedAt: DateTime.now().toUtc(),
        errorMessage: '$e',
      );
      materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
      return {
        'success': false,
        'error': 'dispatch_failed',
        'message': 'Não foi possível enviar ao processamento: $e',
        'jobId': jobId,
        'materialId': materialId,
      };
    }
  }

  /// Sincroniza um job local com o Core; ao concluir, baixa o HTML e cria
  /// a versão PROCESSADO_BOT (uma única vez).
  Future<Map<String, dynamic>> syncJob(int jobId) {
    final inFlight = _syncInFlight[jobId];
    if (inFlight != null) return inFlight;
    final future =
        _syncJob(jobId).whenComplete(() { _syncInFlight.remove(jobId); });
    _syncInFlight[jobId] = future;
    return future;
  }

  Future<Map<String, dynamic>> _syncJob(int jobId) async {
    final job = materials.findProcessingJobById(jobId);
    if (job == null) return {'success': false, 'error': 'job_not_found'};
    final materialId = materials.findMaterialIdByVersionId(
        job['material_version_id'] as int);
    if (materialId == null) return {'success': false, 'error': 'version_not_found'};
    if (job['status'] == 'COMPLETED' || job['status'] == 'FAILED' ||
        job['status'] == 'CANCELLED') {
      return {'success': true, 'jobId': jobId, 'status': job['status'],
          'materialId': materialId,
          if (job['status'] == 'COMPLETED')
            'message': 'Job já concluído anteriormente'};
    }
    final taskId = job['external_job_id'] as String?;
    if (taskId == null || taskId.isEmpty) {
      // Dispatch morreu antes do recibo: falha definitiva, reprocessável.
      materials.updateJob(jobId: jobId, status: 'FAILED',
          finishedAt: DateTime.now().toUtc(),
          errorMessage: 'Job sem task_id do Core (dispatch interrompido).');
      materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
      return {'success': false, 'error': 'no_external_job_id', 'jobId': jobId,
          'materialId': materialId};
    }
    final remote = await client.checkJobStatus(taskId,
        jobToken: job['job_token'] as String?);
    final coreStatus = (remote['status'] as String? ?? '').toLowerCase();
    switch (coreStatus) {
      case 'queued':
        materials.updateJob(jobId: jobId, status: 'QUEUED');
        materials.update(materialId, currentStatus: 'PROCESSANDO');
        return _result(jobId, materialId, 'QUEUED', remote);
      case 'processing':
      case 'cancelling':
        materials.updateJob(jobId: jobId, status: 'PROCESSING');
        materials.update(materialId, currentStatus: 'PROCESSANDO');
        return _result(jobId, materialId, 'PROCESSING', remote);
      case 'done':
        return _complete(jobId, materialId, taskId, remote);
      case 'error':
        final erros = (remote['erros'] as List?)?.join('; ');
        materials.updateJob(jobId: jobId, status: 'FAILED',
            finishedAt: DateTime.now().toUtc(),
            errorMessage: erros?.isNotEmpty == true ? erros : 'Erro no Core.');
        materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
        return _result(jobId, materialId, 'FAILED', remote);
      case 'cancelled':
        materials.updateJob(jobId: jobId, status: 'CANCELLED',
            finishedAt: DateTime.now().toUtc());
        materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
        return _result(jobId, materialId, 'CANCELLED', remote);
      default:
        return _result(jobId, materialId, job['status'] as String? ?? 'PENDING', remote);
    }
  }

  Future<Map<String, dynamic>> _complete(int jobId, int materialId,
      String taskId, Map<String, dynamic> remote) async {
    // Idempotência: versão processada deste job já existe?
    final existing = materials.versions(materialId).where((v) =>
        v.versionType == 'PROCESSADO_BOT' &&
        v.storageKey == 'processed_bot_$taskId');
    if (existing.isNotEmpty) {
      materials.updateJob(jobId: jobId, status: 'COMPLETED',
          finishedAt: DateTime.now().toUtc());
      materials.update(materialId, currentStatus: 'PROCESSADO');
      return {'success': true, 'jobId': jobId, 'status': 'COMPLETED',
          'materialId': materialId, 'versionId': existing.first.id};
    }
    final downloadUrl = remote['download_url'] as String?;
    if (downloadUrl == null || downloadUrl.isEmpty) {
      throw StateError('Core concluiu sem download_url.');
    }
    final bytes = await client.fetchProcessedFile(downloadUrl, format: 'html');
    return _storeProcessed(jobId, materialId, taskId, bytes);
  }

  Future<Map<String, dynamic>> _storeProcessed(int jobId, int materialId,
      String taskId, List<int> bytes) async {
    final dir = Directory('$uploadDir/processed')..createSync(recursive: true);
    final path = '${dir.path}/$taskId.html';
    await File(path).writeAsBytes(bytes, flush: true);
    final material = materials.findById(materialId);
    final version = materials.createVersion(
      materialId: materialId,
      storageKey: 'processed_bot_$taskId',
      storagePath: path,
      originalFilename: '${material?.title ?? 'material'}.html',
      mimeType: 'text/html',
      fileSizeBytes: bytes.length,
      sha256Hash: sha256.convert(bytes).toString(),
      versionType: 'PROCESSADO_BOT',
      uploadedByUserId: material?.teacherUserId ?? 0,
    );
    materials.updateJob(jobId: jobId, status: 'COMPLETED',
        finishedAt: DateTime.now().toUtc());
    materials.update(materialId, currentStatus: 'PROCESSADO');
    return {'success': true, 'jobId': jobId, 'status': 'COMPLETED',
        'materialId': materialId, 'versionId': version.id,
        'versionType': 'PROCESSADO_BOT'};
  }

  /// Compat com webhook/testes antigos: conclui/falha pelo id externo.
  /// Sem conteúdo no payload, sincroniza com o Core (fonte da verdade).
  Future<Map<String, dynamic>> handleJobCompleted({
    required String externalJobId,
    required String status,
    Map<String, dynamic>? resultData,
  }) async {
    final job = materials.findProcessingJobByExternalId(externalJobId);
    if (job == null) {
      return {'success': false, 'error': 'job_not_found',
          'externalJobId': externalJobId};
    }
    // Mesma trava do sync: webhook concorrente com poller não duplica
    // versão nem sobrescreve status terminal.
    final jobId = job['id'] as int;
    final inFlight = _syncInFlight[jobId];
    if (inFlight != null) return inFlight;
    final future = _handleJobCompleted(job, status, resultData)
        .whenComplete(() { _syncInFlight.remove(jobId); });
    _syncInFlight[jobId] = future;
    return future;
  }

  Future<Map<String, dynamic>> _handleJobCompleted(
    Map<String, Object?> job,
    String status,
    Map<String, dynamic>? resultData,
  ) async {
    final externalJobId = job['external_job_id'] as String;
    // Re-lê dentro da trava: outro caminho pode ter concluído o job.
    final fresh = materials.findProcessingJobById(job['id'] as int) ?? job;
    if (fresh['status'] == 'COMPLETED' ||
        fresh['status'] == 'FAILED' ||
        fresh['status'] == 'CANCELLED') {
      // Status terminal nunca é sobrescrito por webhook tardio.
      final materialId = materials.findMaterialIdByVersionId(
          fresh['material_version_id'] as int);
      return {'success': true, 'jobId': fresh['id'],
          'status': fresh['status'], 'materialId': materialId,
          'message': fresh['status'] == 'COMPLETED'
              ? 'Job já concluído anteriormente'
              : 'Job já encerrado anteriormente'};
    }
    if (status == 'FAILED') {
      final materialId = materials.findMaterialIdByVersionId(
          job['material_version_id'] as int);
      materials.updateJob(jobId: job['id'] as int, status: 'FAILED',
          finishedAt: DateTime.now().toUtc(),
          errorMessage: resultData?['error']?.toString());
      if (materialId != null) {
        materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
      }
      return {'success': true, 'jobId': job['id'], 'status': 'FAILED',
          'materialId': materialId};
    }
    // COMPLETED: se o payload traz o HTML, grava direto; senão busca no Core.
    final content = resultData?['processedContent'] as String?;
    if (content != null && content.isNotEmpty) {
      final materialId = materials.findMaterialIdByVersionId(
          job['material_version_id'] as int)!;
      final existing = materials.versions(materialId).where((v) =>
          v.versionType == 'PROCESSADO_BOT' &&
          v.storageKey == 'processed_bot_$externalJobId');
      if (existing.isNotEmpty) {
        return {'success': true, 'jobId': job['id'], 'status': 'COMPLETED',
            'materialId': materialId, 'versionId': existing.first.id,
            'versionType': 'PROCESSADO_BOT'};
      }
      return _storeProcessed(
          job['id'] as int, materialId, externalJobId, utf8.encode(content));
    }
    return _syncJob(job['id'] as int);
  }

  Future<Map<String, dynamic>> syncActiveJobForMaterial(int materialId) async {
    final job = materials.findProcessingJobByMaterial(materialId);
    if (job == null) {
      return {'success': false, 'error': 'no_active_job', 'materialId': materialId};
    }
    return syncJob(job['id'] as int);
  }

  /// Poller: varre o banco (sobrevive a restart) e sincroniza jobs ativos.
  void startBackgroundPoller({int? intervalSeconds}) {
    _pollerTimer?.cancel();
    _pollerTimer = Timer.periodic(
        Duration(seconds: intervalSeconds ?? pollIntervalSeconds), (_) async {
      if (_polling) return;
      _polling = true;
      try {
        for (final job in materials.listActiveProcessingJobs()) {
          try {
            await syncJob(job['id'] as int);
          } catch (_) {
            // Core fora do ar: tenta de novo no próximo ciclo.
          }
        }
      } finally {
        _polling = false;
      }
    });
  }

  void stopBackgroundPoller() {
    _pollerTimer?.cancel();
    _pollerTimer = null;
  }

  Map<String, dynamic> _result(int jobId, int materialId, String status,
          Map<String, dynamic> remote) =>
      {'success': true, 'jobId': jobId, 'status': status,
       'materialId': materialId, 'coreStatus': remote['status'],
       'progresso': remote['progresso'], 'etapaAtual': remote['etapa_atual']};
}
