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
    this.jobDeadline = const Duration(hours: 2),
    this.maxPollBackoff = const Duration(minutes: 5),
    DateTime Function()? clock,
  }) : _now = clock ?? (() => DateTime.now().toUtc());

  final BotAcessClient client;
  final MaterialRepository materials;
  final int pollIntervalSeconds;
  final String uploadDir;

  /// Prazo máximo de um job ativo (etapa 6): passou disso, o
  /// poller cancela no Core e encerra como falha, em vez de
  /// acompanhar para sempre um job travado.
  final Duration jobDeadline;

  /// Teto do backoff exponencial entre tentativas de um job que
  /// está falhando (Core fora do ar, erro de rede…).
  final Duration maxPollBackoff;

  final DateTime Function() _now;

  Timer? _pollerTimer;
  bool _polling = false;
  bool _pollerStopped = false;
  // Backoff por job: quando pode tentar de novo e quantas falhas
  // seguidas já teve. Job saudável não espera pelo doente.
  final Map<int, DateTime> _nextPollAt = {};
  final Map<int, int> _pollFailures = {};
  // Travas em processo: dispatch/sync concorrentes do mesmo material/job
  // (upload + /process + poller) não podem duplicar job nem versão.
  final Map<int, Future<Map<String, dynamic>>> _dispatchInFlight = {};
  final Map<int, Future<Map<String, dynamic>>> _syncInFlight = {};

  /// Status ativos/terminais. TODA mudança de status depois de um
  /// `await` passa por [MaterialRepository.transitionJob] a partir
  /// dos ativos (corrida de cancelamento, juiz etapa 6): quem
  /// transiciona primeiro vence; terminal nunca é sobrescrito e
  /// o material só muda junto da transição vencedora — os dois
  /// updates são síncronos e adjacentes, sem `await` no meio.
  static const _activeStatuses = ['PENDING', 'QUEUED', 'PROCESSING'];
  static const _terminalStatuses = {'COMPLETED', 'FAILED', 'CANCELLED'};

  bool _isTerminal(Object? status) => _terminalStatuses.contains(status);

  /// Resultado refletindo o estado real após perder uma corrida:
  /// re-lê o job e devolve o status que venceu, sem tocar em
  /// job/material/versão.
  Map<String, dynamic> _currentStateResult(int jobId, int materialId) {
    final current = materials.findProcessingJobById(jobId);
    return {
      'success': true,
      'jobId': jobId,
      'status': current?['status'],
      'materialId': materialId,
      'message': current?['status'] == 'COMPLETED'
          ? 'Job já concluído anteriormente'
          : 'Job já encerrado anteriormente',
    };
  }

  /// Agenda o dispatch e devolve na hora (etapa 6): quem chamou
  /// (upload/`/process`) responde 202 sem esperar o Core, então
  /// timeout de proxy não vira 502 com o job andando. O job nasce
  /// PENDING no banco antes da resposta — restart não o perde: o
  /// poller o encontra e submete. Validações síncronas (material
  /// inexistente, sem ORIGINAL, já ativo) respondem de imediato.
  Map<String, dynamic> scheduleDispatch({
    required int materialId,
    String? email,
  }) {
    final material = materials.findById(materialId);
    if (material == null) {
      return {
        'success': false,
        'error': 'material_not_found',
        'materialId': materialId,
      };
    }
    final active = materials.findProcessingJobByMaterial(materialId);
    if (active != null) {
      // Job PENDING sem recibo (restart entre agendar e submeter):
      // garante que alguém submeta, sem duplicar.
      if ((active['external_job_id'] as String?)?.isEmpty ?? true) {
        _runDispatchInBackground(
          materialId,
          email,
          expectedJobId: active['id'] as int,
        );
      }
      return {
        'success': true,
        'alreadyActive': true,
        'queued': true,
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
      return {
        'success': false,
        'error': 'no_original_version',
        'materialId': materialId,
      };
    }
    final jobId = materials.createProcessingJob(
      materialVersionId: originals.first.id,
      externalJobId: null,
      status: 'PENDING',
    );
    materials.update(materialId, currentStatus: 'PROCESSANDO');
    _runDispatchInBackground(materialId, email, expectedJobId: jobId);
    return {
      'success': true,
      'queued': true,
      'jobId': jobId,
      'status': 'PENDING',
      'materialId': materialId,
    };
  }

  void _runDispatchInBackground(
    int materialId,
    String? email, {
    int? expectedJobId,
  }) {
    unawaited(
      dispatchJob(
        materialId: materialId,
        email: email,
        expectedJobId: expectedJobId,
      ).then(
        (_) {},
        onError: (Object e) {
          // dispatchJob já converte falha do Core em FAILED; aqui
          // só sobra erro inesperado (ex.: banco fechando no
          // shutdown), que não pode derrubar o processo.
          stderr.writeln('[core] dispatch assíncrono falhou: $e');
        },
      ),
    );
  }

  /// Dispara o processamento da versão ORIGINAL mais recente do material.
  /// Idempotente enquanto houver job ativo. Nunca lança por falha do Core:
  /// marca job/material como falha e devolve success=false com a mensagem.
  Future<Map<String, dynamic>> dispatchJob({
    required int materialId,
    String? email,
    int? expectedJobId,
  }) {
    final inFlight = _dispatchInFlight[materialId];
    if (inFlight != null) return inFlight;
    final future =
        _dispatchJob(
          materialId: materialId,
          email: email,
          expectedJobId: expectedJobId,
        ).whenComplete(() {
          _dispatchInFlight.remove(materialId);
        });
    _dispatchInFlight[materialId] = future;
    return future;
  }

  Future<Map<String, dynamic>> _dispatchJob({
    required int materialId,
    String? email,
    int? expectedJobId,
  }) async {
    final material = materials.findById(materialId);
    if (material == null) {
      return {
        'success': false,
        'error': 'material_not_found',
        'materialId': materialId,
      };
    }
    // Dispatch agendado para um job específico (scheduleDispatch/
    // poller): se ele já encerrou (cancelado antes de submeter),
    // NÃO cria outro — cancelar prevalece e nada revive.
    if (expectedJobId != null) {
      final expected = materials.findProcessingJobById(expectedJobId);
      if (expected == null || _isTerminal(expected['status'])) {
        return {
          'success': false,
          'error': 'cancelled',
          'jobId': expectedJobId,
          'status': expected?['status'],
          'materialId': materialId,
        };
      }
    }
    final active = materials.findProcessingJobByMaterial(materialId);
    if (active != null &&
        ((active['external_job_id'] as String?)?.isNotEmpty ?? false)) {
      // Já submetido ao Core: idempotente. Job ativo SEM recibo
      // (PENDING do scheduleDispatch/restart) cai para a submissão
      // abaixo reaproveitando a mesma linha.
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
      return {
        'success': false,
        'error': 'no_original_version',
        'materialId': materialId,
      };
    }
    final version = originals.first;
    // Reaproveita o job PENDING criado pelo scheduleDispatch (ou
    // por um restart no meio do caminho); só cria se não houver.
    final pending = materials.findProcessingJobByMaterial(materialId);
    final jobId =
        pending != null &&
            ((pending['external_job_id'] as String?)?.isEmpty ?? true)
        ? pending['id'] as int
        : materials.createProcessingJob(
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
      final receipt = await client.submitJobFile(
        file: file,
        filename: version.originalFilename,
        mimeType: version.mimeType,
        email: email,
      );
      final taskId = receipt['task_id'] as String?;
      final jobToken = receipt['job_token'] as String?;
      if (taskId == null || taskId.isEmpty) {
        throw StateError('Core não devolveu task_id.');
      }
      // Cancelado/deadline enquanto submetia: a transição
      // condicional falha, o recibo tardio não revive o job e
      // cancela também no Core (job recém-criado lá).
      final queued = materials.transitionJob(
        jobId: jobId,
        fromStatuses: _activeStatuses,
        status: 'QUEUED',
        externalJobId: taskId,
        jobToken: jobToken,
        startedAt: DateTime.now().toUtc(),
      );
      if (!queued) {
        try {
          await client.cancelJob(taskId, jobToken: jobToken);
        } catch (_) {}
        final current = materials.findProcessingJobById(jobId);
        return {
          'success': false,
          'error': 'cancelled',
          'jobId': jobId,
          'status': current?['status'],
          'materialId': materialId,
        };
      }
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
      // Idem na falha: se outro caminho já encerrou o job durante
      // a submissão (cancel/deadline), ele prevalece — nem o job
      // nem o material são sobrescritos.
      final failed = materials.transitionJob(
        jobId: jobId,
        fromStatuses: _activeStatuses,
        status: 'FAILED',
        finishedAt: DateTime.now().toUtc(),
        errorMessage: '$e',
      );
      if (!failed) {
        final current = materials.findProcessingJobById(jobId);
        return {
          'success': false,
          'error': 'cancelled',
          'jobId': jobId,
          'status': current?['status'],
          'materialId': materialId,
        };
      }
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
    final future = _syncJob(jobId).whenComplete(() {
      _syncInFlight.remove(jobId);
    });
    _syncInFlight[jobId] = future;
    return future;
  }

  Future<Map<String, dynamic>> _syncJob(int jobId) async {
    final job = materials.findProcessingJobById(jobId);
    if (job == null) return {'success': false, 'error': 'job_not_found'};
    final materialId = materials.findMaterialIdByVersionId(
      job['material_version_id'] as int,
    );
    if (materialId == null) {
      return {'success': false, 'error': 'version_not_found'};
    }
    if (job['status'] == 'COMPLETED' ||
        job['status'] == 'FAILED' ||
        job['status'] == 'CANCELLED') {
      return {
        'success': true,
        'jobId': jobId,
        'status': job['status'],
        'materialId': materialId,
        if (job['status'] == 'COMPLETED')
          'message': 'Job já concluído anteriormente',
      };
    }
    // Deadline (etapa 6): job ativo velho demais é cancelado no
    // Core e encerrado, não acompanhado para sempre.
    final deadlineResult = await _enforceDeadline(job, materialId);
    if (deadlineResult != null) return deadlineResult;
    final taskId = job['external_job_id'] as String?;
    if (taskId == null || taskId.isEmpty) {
      // PENDING sem recibo: o dispatch foi agendado mas o processo
      // caiu antes de submeter (ou ainda não submeteu). Submete
      // agora reaproveitando o job, em vez de falhar o material.
      return dispatchJob(materialId: materialId, expectedJobId: jobId);
    }
    final remote = await client.checkJobStatus(
      taskId,
      jobToken: job['job_token'] as String?,
    );
    // Pós-await: cancel/deadline/conclusão concorrentes podem ter
    // encerrado o job enquanto o Core respondia. Toda transição
    // abaixo é condicional a partir dos ativos; perdendo a
    // corrida, devolve o estado real sem tocar em nada (ex.:
    // cancel durante o check não volta a PROCESSING).
    final coreStatus = (remote['status'] as String? ?? '').toLowerCase();
    switch (coreStatus) {
      case 'queued':
        if (!materials.transitionJob(
          jobId: jobId,
          fromStatuses: _activeStatuses,
          status: 'QUEUED',
        )) {
          return _currentStateResult(jobId, materialId);
        }
        materials.update(materialId, currentStatus: 'PROCESSANDO');
        return _result(jobId, materialId, 'QUEUED', remote);
      case 'processing':
      case 'cancelling':
        if (!materials.transitionJob(
          jobId: jobId,
          fromStatuses: _activeStatuses,
          status: 'PROCESSING',
        )) {
          return _currentStateResult(jobId, materialId);
        }
        materials.update(materialId, currentStatus: 'PROCESSANDO');
        return _result(jobId, materialId, 'PROCESSING', remote);
      case 'done':
        return _complete(jobId, materialId, taskId, remote);
      case 'error':
        final erros = (remote['erros'] as List?)?.join('; ');
        if (!materials.transitionJob(
          jobId: jobId,
          fromStatuses: _activeStatuses,
          status: 'FAILED',
          finishedAt: DateTime.now().toUtc(),
          errorMessage: erros?.isNotEmpty == true ? erros : 'Erro no Core.',
        )) {
          return _currentStateResult(jobId, materialId);
        }
        materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
        return _result(jobId, materialId, 'FAILED', remote);
      case 'cancelled':
        if (!materials.transitionJob(
          jobId: jobId,
          fromStatuses: _activeStatuses,
          status: 'CANCELLED',
          finishedAt: DateTime.now().toUtc(),
        )) {
          return _currentStateResult(jobId, materialId);
        }
        materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
        return _result(jobId, materialId, 'CANCELLED', remote);
      default:
        // Status remoto desconhecido: nada muda; devolve o estado
        // local re-lido (pode ter encerrado durante o check).
        final current = materials.findProcessingJobById(jobId);
        return _result(
          jobId,
          materialId,
          current?['status'] as String? ?? 'PENDING',
          remote,
        );
    }
  }

  Future<Map<String, dynamic>> _complete(
    int jobId,
    int materialId,
    String taskId,
    Map<String, dynamic> remote,
  ) async {
    // Idempotência: versão processada deste job já existe?
    final existing = materials
        .versions(materialId)
        .where(
          (v) =>
              v.versionType == 'PROCESSADO_BOT' &&
              v.storageKey == 'processed_bot_$taskId',
        );
    if (existing.isNotEmpty) {
      // Condicional: se cancelou no caminho, a versão existente
      // não revive job/material.
      if (!materials.transitionJob(
        jobId: jobId,
        fromStatuses: _activeStatuses,
        status: 'COMPLETED',
        finishedAt: DateTime.now().toUtc(),
      )) {
        return _currentStateResult(jobId, materialId);
      }
      materials.update(materialId, currentStatus: 'PROCESSADO');
      return {
        'success': true,
        'jobId': jobId,
        'status': 'COMPLETED',
        'materialId': materialId,
        'versionId': existing.first.id,
      };
    }
    final downloadUrl = remote['download_url'] as String?;
    if (downloadUrl == null || downloadUrl.isEmpty) {
      throw StateError('Core concluiu sem download_url.');
    }
    final bytes = await client.fetchProcessedFile(downloadUrl, format: 'html');
    return _storeProcessed(jobId, materialId, taskId, bytes);
  }

  Future<Map<String, dynamic>> _storeProcessed(
    int jobId,
    int materialId,
    String taskId,
    List<int> bytes,
  ) async {
    // Cancel durante o download: nem arquivo nem versão nascem.
    final before = materials.findProcessingJobById(jobId);
    if (before == null || _isTerminal(before['status'])) {
      return _currentStateResult(jobId, materialId);
    }
    final dir = Directory('$uploadDir/processed')..createSync(recursive: true);
    final path = '${dir.path}/$taskId.html';
    await File(path).writeAsBytes(bytes, flush: true);
    // Daqui em diante NADA de await: re-leitura, criação da
    // versão, transição condicional e status do material são um
    // bloco síncrono — cancel concorrente ou já venceu antes
    // (job terminal: compensa arquivo e não cria versão) ou só
    // roda depois (e aí perde para o COMPLETED).
    final current = materials.findProcessingJobById(jobId);
    if (current == null || _isTerminal(current['status'])) {
      try {
        File(path).deleteSync();
      } catch (_) {}
      return _currentStateResult(jobId, materialId);
    }
    final existing = materials
        .versions(materialId)
        .where(
          (v) =>
              v.versionType == 'PROCESSADO_BOT' &&
              v.storageKey == 'processed_bot_$taskId',
        );
    if (existing.isNotEmpty) {
      if (!materials.transitionJob(
        jobId: jobId,
        fromStatuses: _activeStatuses,
        status: 'COMPLETED',
        finishedAt: DateTime.now().toUtc(),
      )) {
        return _currentStateResult(jobId, materialId);
      }
      materials.update(materialId, currentStatus: 'PROCESSADO');
      return {
        'success': true,
        'jobId': jobId,
        'status': 'COMPLETED',
        'materialId': materialId,
        'versionId': existing.first.id,
        'versionType': 'PROCESSADO_BOT',
      };
    }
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
    final completed = materials.transitionJob(
      jobId: jobId,
      fromStatuses: _activeStatuses,
      status: 'COMPLETED',
      finishedAt: DateTime.now().toUtc(),
    );
    if (!completed) {
      // Corrida perdida no último instante: versão e arquivo da
      // conclusão perdedora são compensados, nada fica órfão nem
      // inconsistente com o job/material do vencedor.
      materials.deleteVersion(version.id);
      try {
        File(path).deleteSync();
      } catch (_) {}
      return _currentStateResult(jobId, materialId);
    }
    materials.update(materialId, currentStatus: 'PROCESSADO');
    return {
      'success': true,
      'jobId': jobId,
      'status': 'COMPLETED',
      'materialId': materialId,
      'versionId': version.id,
      'versionType': 'PROCESSADO_BOT',
    };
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
      return {
        'success': false,
        'error': 'job_not_found',
        'externalJobId': externalJobId,
      };
    }
    // Mesma trava do sync: webhook concorrente com poller não duplica
    // versão nem sobrescreve status terminal.
    final jobId = job['id'] as int;
    final inFlight = _syncInFlight[jobId];
    if (inFlight != null) return inFlight;
    final future = _handleJobCompleted(job, status, resultData).whenComplete(
      () {
        _syncInFlight.remove(jobId);
      },
    );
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
        fresh['material_version_id'] as int,
      );
      return {
        'success': true,
        'jobId': fresh['id'],
        'status': fresh['status'],
        'materialId': materialId,
        'message': fresh['status'] == 'COMPLETED'
            ? 'Job já concluído anteriormente'
            : 'Job já encerrado anteriormente',
      };
    }
    if (status == 'FAILED') {
      final materialId = materials.findMaterialIdByVersionId(
        job['material_version_id'] as int,
      );
      if (!materials.transitionJob(
        jobId: job['id'] as int,
        fromStatuses: _activeStatuses,
        status: 'FAILED',
        finishedAt: DateTime.now().toUtc(),
        errorMessage: resultData?['error']?.toString(),
      )) {
        return materialId == null
            ? {
                'success': true,
                'jobId': job['id'],
                'status': materials.findProcessingJobById(
                  job['id'] as int,
                )?['status'],
              }
            : _currentStateResult(job['id'] as int, materialId);
      }
      if (materialId != null) {
        materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
      }
      return {
        'success': true,
        'jobId': job['id'],
        'status': 'FAILED',
        'materialId': materialId,
      };
    }
    // COMPLETED: se o payload traz o HTML, grava direto; senão busca no Core.
    final content = resultData?['processedContent'] as String?;
    if (content != null && content.isNotEmpty) {
      final materialId = materials.findMaterialIdByVersionId(
        job['material_version_id'] as int,
      )!;
      final existing = materials
          .versions(materialId)
          .where(
            (v) =>
                v.versionType == 'PROCESSADO_BOT' &&
                v.storageKey == 'processed_bot_$externalJobId',
          );
      if (existing.isNotEmpty) {
        if (!materials.transitionJob(
          jobId: job['id'] as int,
          fromStatuses: _activeStatuses,
          status: 'COMPLETED',
          finishedAt: DateTime.now().toUtc(),
        )) {
          return _currentStateResult(job['id'] as int, materialId);
        }
        materials.update(materialId, currentStatus: 'PROCESSADO');
        return {
          'success': true,
          'jobId': job['id'],
          'status': 'COMPLETED',
          'materialId': materialId,
          'versionId': existing.first.id,
          'versionType': 'PROCESSADO_BOT',
        };
      }
      return _storeProcessed(
        job['id'] as int,
        materialId,
        externalJobId,
        utf8.encode(content),
      );
    }
    return _syncJob(job['id'] as int);
  }

  DateTime? _jobCreatedAt(Map<String, Object?> job) {
    final raw = job['created_at'] as String?;
    if (raw == null || raw.isEmpty) return null;
    // SQLite CURRENT_TIMESTAMP: 'YYYY-MM-DD HH:MM:SS' em UTC.
    return DateTime.tryParse('${raw.replaceFirst(' ', 'T')}Z');
  }

  bool _pastDeadline(Map<String, Object?> job) {
    final created = _jobCreatedAt(job);
    if (created == null) return false;
    return _now().difference(created) > jobDeadline;
  }

  /// Se o job passou do deadline, cancela no Core (best effort) e
  /// encerra como FAILED reprocessável. Null = dentro do prazo.
  Future<Map<String, dynamic>?> _enforceDeadline(
    Map<String, Object?> job,
    int materialId,
  ) async {
    if (!_pastDeadline(job)) return null;
    final jobId = job['id'] as int;
    final taskId = job['external_job_id'] as String?;
    if (taskId != null && taskId.isNotEmpty) {
      try {
        await client.cancelJob(taskId, jobToken: job['job_token'] as String?);
      } catch (_) {
        // Core inacessível não impede encerrar localmente.
      }
    }
    // Pós-await: conclusão/cancel concorrentes vencem o deadline.
    final failed = materials.transitionJob(
      jobId: jobId,
      fromStatuses: _activeStatuses,
      status: 'FAILED',
      finishedAt: _now(),
      errorMessage:
          'Processamento excedeu o prazo de '
          '${jobDeadline.inMinutes} minutos e foi cancelado. '
          'Reprocesse o material.',
    );
    if (!failed) {
      _nextPollAt.remove(jobId);
      _pollFailures.remove(jobId);
      return _currentStateResult(jobId, materialId);
    }
    materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
    _nextPollAt.remove(jobId);
    _pollFailures.remove(jobId);
    return {
      'success': false,
      'error': 'deadline_exceeded',
      'jobId': jobId,
      'status': 'FAILED',
      'materialId': materialId,
    };
  }

  /// Cancela o job ativo do material no Core e localmente.
  /// Job terminal/inexistente devolve o estado atual sem efeito.
  Future<Map<String, dynamic>> cancelActiveJobForMaterial(
    int materialId,
  ) async {
    final job = materials.findProcessingJobByMaterial(materialId);
    if (job == null) {
      return {
        'success': false,
        'error': 'no_active_job',
        'materialId': materialId,
      };
    }
    final jobId = job['id'] as int;
    final taskId = job['external_job_id'] as String?;
    if (taskId != null && taskId.isNotEmpty) {
      try {
        await client.cancelJob(taskId, jobToken: job['job_token'] as String?);
      } catch (_) {
        // Mesmo com o Core fora, o cancelamento local vale; o
        // poller não acompanha mais e webhook tardio não revive
        // status terminal.
      }
    }
    // Pós-await: se o sync concluiu enquanto o cancel ia ao
    // Core, COMPLETED/PROCESSADO/versão prevalecem — cancel
    // lento não sobrescreve conclusão rápida.
    final cancelled = materials.transitionJob(
      jobId: jobId,
      fromStatuses: _activeStatuses,
      status: 'CANCELLED',
      finishedAt: _now(),
      errorMessage: 'Cancelado pelo usuário.',
    );
    if (!cancelled) {
      final current = materials.findProcessingJobById(jobId);
      return {
        'success': false,
        'error': 'already_finished',
        'jobId': jobId,
        'status': current?['status'],
        'materialId': materialId,
      };
    }
    materials.update(materialId, currentStatus: 'FALHA_PROCESSAMENTO');
    _nextPollAt.remove(jobId);
    _pollFailures.remove(jobId);
    return {
      'success': true,
      'jobId': jobId,
      'status': 'CANCELLED',
      'materialId': materialId,
    };
  }

  Future<Map<String, dynamic>> syncActiveJobForMaterial(int materialId) async {
    final job = materials.findProcessingJobByMaterial(materialId);
    if (job == null) {
      return {
        'success': false,
        'error': 'no_active_job',
        'materialId': materialId,
      };
    }
    return syncJob(job['id'] as int);
  }

  /// Um ciclo do poller: sincroniza os jobs ativos vencidos para
  /// tentativa. Job que falha (Core fora, rede) entra em backoff
  /// exponencial próprio — base [pollIntervalSeconds], dobrando
  /// até [maxPollBackoff] — sem atrasar os demais nem martelar o
  /// Core. Deadline é aplicado dentro do sync. Público para teste.
  Future<void> pollOnce() async {
    if (_polling) return;
    _polling = true;
    try {
      for (final job in materials.listActiveProcessingJobs()) {
        if (_pollerStopped) return;
        final jobId = job['id'] as int;
        final nextAt = _nextPollAt[jobId];
        if (nextAt != null && _now().isBefore(nextAt)) continue;
        try {
          await syncJob(jobId);
          _pollFailures.remove(jobId);
          _nextPollAt.remove(jobId);
        } catch (_) {
          final failures = (_pollFailures[jobId] ?? 0) + 1;
          _pollFailures[jobId] = failures;
          var delay =
              Duration(seconds: pollIntervalSeconds) *
              (1 << (failures - 1).clamp(0, 10));
          if (delay > maxPollBackoff) delay = maxPollBackoff;
          _nextPollAt[jobId] = _now().add(delay);
        }
      }
    } finally {
      _polling = false;
    }
  }

  /// Quando o job pode ser tentado de novo (backoff), se estiver
  /// esperando. Exposto para teste/observabilidade.
  DateTime? nextPollAtFor(int jobId) => _nextPollAt[jobId];

  /// Poller: varre o banco (sobrevive a restart) e sincroniza jobs
  /// ativos, reagendando a cada ciclo. Parar cancela o timer e
  /// interrompe o ciclo em andamento entre jobs.
  void startBackgroundPoller({int? intervalSeconds}) {
    _pollerTimer?.cancel();
    _pollerStopped = false;
    final interval = Duration(seconds: intervalSeconds ?? pollIntervalSeconds);
    void schedule() {
      if (_pollerStopped) return;
      _pollerTimer = Timer(interval, () async {
        await pollOnce();
        schedule();
      });
    }

    schedule();
  }

  void stopBackgroundPoller() {
    _pollerStopped = true;
    _pollerTimer?.cancel();
    _pollerTimer = null;
  }

  Map<String, dynamic> _result(
    int jobId,
    int materialId,
    String status,
    Map<String, dynamic> remote,
  ) => {
    'success': true,
    'jobId': jobId,
    'status': status,
    'materialId': materialId,
    'coreStatus': remote['status'],
    'progresso': remote['progresso'],
    'etapaAtual': remote['etapa_atual'],
  };
}
