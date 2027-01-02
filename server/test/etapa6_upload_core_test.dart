import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acessilia_sdui_server/src/auth/middleware.dart';
import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/rate_limiter.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/integrations/bot_acess/bot_acess_client.dart';
import 'package:acessilia_sdui_server/src/integrations/bot_acess/bot_acess_service.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:sqlite3/sqlite3.dart' show Database;
import 'package:test/test.dart';

/// Etapa 6 — upload/Core robusto, provado pelo pipeline HTTP real
/// (socket loopback + pipeline completo, não router direto):
/// limite por rota com contagem em streaming (chunked não fura),
/// magic bytes, nome aleatório, transação arquivo×banco sem
/// órfãos, dispatch assíncrono 202 e poller com
/// deadline/backoff/cancelamento.
void main() {
  group('constantes de limite', () {
    test('JSON 1 MB, arquivo 50 MB, corpo multipart 50 MB + folga', () {
      expect(defaultBodyLimitBytes, 1024 * 1024);
      expect(UploadConfig.defaultConfig.maxBytes, 50 * 1024 * 1024);
      expect(
        multipartUploadBodyLimitBytes,
        greaterThan(UploadConfig.defaultConfig.maxBytes),
      );
      expect(
        multipartUploadBodyLimitBytes,
        lessThanOrEqualTo(51 * 1024 * 1024),
      );
    });
  });

  group('pipeline HTTP real', () {
    late _Harness h;

    setUp(() async {
      h = await _Harness.start();
    });
    tearDown(() => h.close());

    test(
      'multipart >1 MB é aceito (202), nome aleatório, SHA confere',
      () async {
        final fileBytes = _pdfBytes(2 * 1024 * 1024);
        final res = await h.upload(fileBytes, filename: 'aula.pdf');
        expect(res.status, 202, reason: res.body);
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        expect(body['success'], isTrue);
        expect((body['processing'] as Map)['queued'], isTrue);

        final version = h.db.select('SELECT * FROM material_versions').single;
        expect(
          version['storage_key'] as String,
          matches(RegExp(r'^materials/[0-9a-f]{32}\.pdf$')),
        );
        expect(version['mime_type'], 'application/pdf');
        expect(version['file_size_bytes'], fileBytes.length);
        expect(version['sha256_hash'], sha256.convert(fileBytes).toString());
        final stored = File(version['storage_path'] as String);
        expect(stored.existsSync(), isTrue);
        expect(stored.lengthSync(), fileBytes.length);

        // Dispatch assíncrono conclui sozinho (Core em modo teste).
        await h.until(() {
          final job = h.db.select('SELECT status FROM processing_jobs');
          return job.isNotEmpty && job.first['status'] == 'COMPLETED';
        });
        final material = h.db.select('SELECT current_status FROM materials');
        expect(material.first['current_status'], 'PROCESSADO');
      },
    );

    test('dois uploads com mesmo nome geram chaves distintas', () async {
      await h.upload(_pdfBytes(1024), filename: 'mesmo.pdf');
      await h.upload(_pdfBytes(2048), filename: 'mesmo.pdf');
      final keys = h.db
          .select(
            "SELECT storage_key FROM material_versions WHERE version_type = 'ORIGINAL'",
          )
          .map((r) => r['storage_key'])
          .toSet();
      expect(keys, hasLength(2));
    });

    test('multipart chunked >1 MB é aceito', () async {
      final res = await h.upload(
        _pdfBytes(1536 * 1024),
        filename: 'chunked.pdf',
        chunked: true,
      );
      expect(res.status, 202, reason: res.body);
    });

    test('JSON >1 MB: 413 com Content-Length e chunked contado', () async {
      final big = jsonEncode({
        'email': 'a@b.com',
        'password': 'x' * (1024 * 1024),
      });
      final declared = await h.post(
        '/api/v1/auth/login',
        utf8.encode(big),
        contentType: 'application/json',
      );
      expect(declared.status, 413, reason: declared.body);
      expect(jsonDecode(declared.body)['error'], 'payload_too_large');

      // Sem Content-Length: a contagem em streaming pega igual.
      final chunked = await h.post(
        '/api/v1/auth/login',
        utf8.encode(big),
        contentType: 'application/json',
        chunked: true,
      );
      expect(chunked.status, 413, reason: chunked.body);
      expect(jsonDecode(chunked.body)['error'], 'payload_too_large');
    });

    test('magic bytes: disfarce é recusado, formato real passa', () async {
      final cases = <(String, List<int>, int)>[
        // Executável renomeado para PDF.
        ('virus.pdf', [0x4D, 0x5A, 0x90, 0x00, ...List.filled(512, 0)], 400),
        // PNG renomeado para JPG.
        (
          'foto.jpg',
          [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3],
          400,
        ),
        // Binário com NUL renomeado para TXT.
        ('nota.txt', [...utf8.encode('oi'), 0, 1, 2], 400),
        // ZIP qualquer renomeado para DOCX (sem estrutura OOXML).
        ('doc.docx', _zipBytes({'leiame.txt': 'oi'}), 400),
        // DOCX de verdade.
        (
          'doc.docx',
          _zipBytes({
            '[Content_Types].xml': '<Types/>',
            'word/document.xml': '<w:document/>',
          }),
          202,
        ),
        // PPTX de verdade.
        (
          'slides.pptx',
          _zipBytes({
            '[Content_Types].xml': '<Types/>',
            'ppt/presentation.xml': '<p:presentation/>',
          }),
          202,
        ),
        // DOC legado (OLE2).
        (
          'legado.doc',
          [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 9, 9],
          202,
        ),
        // TXT de verdade.
        ('nota.txt', utf8.encode('Aula de acessibilidade\n'), 202),
      ];
      var accepted = 0;
      for (final (filename, bytes, expected) in cases) {
        final res = await h.upload(bytes, filename: filename);
        expect(res.status, expected, reason: '$filename: ${res.body}');
        if (expected == 202) accepted++;
      }
      // Só os aceitos viraram material; recusados não deixaram arquivo.
      expect(
        h.db.select('SELECT COUNT(*) AS c FROM materials').first['c'],
        accepted,
      );
      await h.until(
        () =>
            h.db
                .select(
                  "SELECT COUNT(*) AS c FROM processing_jobs "
                  "WHERE status = 'COMPLETED'",
                )
                .first['c'] ==
            accepted,
      );
      final files = h.uploadDir
          .listSync(recursive: true)
          .whereType<File>()
          .toList();
      // 1 original + 1 processado por material aceito, nenhum órfão.
      expect(files, hasLength(accepted * 2), reason: '$files');
    });

    test('falha no banco não deixa material nem arquivo órfão', () async {
      h.db.execute(
        'CREATE TRIGGER etapa6_falha BEFORE INSERT ON material_versions '
        "BEGIN SELECT RAISE(ABORT, 'falha simulada'); END",
      );
      final res = await h.upload(_pdfBytes(4096), filename: 'aula.pdf');
      expect(res.status, 500, reason: res.body);
      expect(h.db.select('SELECT COUNT(*) AS c FROM materials').first['c'], 0);
      expect(
        h.db.select('SELECT COUNT(*) AS c FROM material_versions').first['c'],
        0,
      );
      final leftovers = h.uploadDir.existsSync()
          ? h.uploadDir.listSync(recursive: true).whereType<File>().toList()
          : <File>[];
      expect(leftovers, isEmpty, reason: 'órfãos: $leftovers');

      // Sem a falha, o mesmo upload funciona.
      h.db.execute('DROP TRIGGER etapa6_falha');
      final ok = await h.upload(_pdfBytes(4096), filename: 'aula.pdf');
      expect(ok.status, 202, reason: ok.body);
    });
  });

  group('limites injetados (mecanismo)', () {
    test('multipart chunked acima do limite da rota: 413 sem órfão', () async {
      final h = await _Harness.start(multipartLimit: 2 * 1024 * 1024);
      addTearDown(h.close);
      final res = await h.upload(
        _pdfBytes(3 * 1024 * 1024),
        filename: 'grande.pdf',
        chunked: true,
      );
      expect(res.status, 413, reason: res.body);
      expect(h.db.select('SELECT COUNT(*) AS c FROM materials').first['c'], 0);
      final leftovers = h.uploadDir.existsSync()
          ? h.uploadDir.listSync(recursive: true).whereType<File>().toList()
          : <File>[];
      expect(leftovers, isEmpty, reason: 'órfãos: $leftovers');
    });

    test('arquivo acima do teto de 50 MB (config): 413 sem órfão', () async {
      final h = await _Harness.start(fileLimit: 1024 * 1024);
      addTearDown(h.close);
      final res = await h.upload(
        _pdfBytes(1536 * 1024),
        filename: 'grande.pdf',
      );
      expect(res.status, 413, reason: res.body);
      expect(h.db.select('SELECT COUNT(*) AS c FROM materials').first['c'], 0);
      final leftovers = h.uploadDir.existsSync()
          ? h.uploadDir.listSync(recursive: true).whereType<File>().toList()
          : <File>[];
      expect(leftovers, isEmpty, reason: 'órfãos: $leftovers');
    });

    // Bem maior que os buffers do socket: se o servidor responder sem
    // ler o resto, o cliente recebe conexão encerrada em vez do 413.
    test('arquivo muito acima do teto: o cliente recebe o 413', () async {
      final h = await _Harness.start(fileLimit: 1024 * 1024);
      addTearDown(h.close);
      for (final chunked in [false, true]) {
        final res = await h.upload(
          _pdfBytes(8 * 1024 * 1024),
          filename: 'grande.pdf',
          chunked: chunked,
        );
        expect(res.status, 413, reason: res.body);
        expect(res.body, contains('excede o limite'));
      }
      expect(h.db.select('SELECT COUNT(*) AS c FROM materials').first['c'], 0);
      final leftovers = h.uploadDir
          .listSync(recursive: true)
          .whereType<File>()
          .toList();
      expect(leftovers, isEmpty, reason: 'órfãos: $leftovers');
    });
  });

  group('dispatch assíncrono e cancelamento', () {
    test('upload e /process respondem 202 sem esperar o Core; '
        'cancelar durante a submissão prevalece', () async {
      var submits = 0;
      final mock = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/v1/jobs') {
          submits++;
          await Future<void>.delayed(const Duration(milliseconds: 600));
          return http.Response(
            '{"task_id":"task$submits","job_token":"tok","position":1}',
            202,
          );
        }
        if (request.url.path.endsWith('/cancel')) {
          return http.Response('{"status":"cancelled"}', 200);
        }
        if (request.url.path.startsWith('/api/v1/jobs/')) {
          return http.Response(
            '{"task_id":"task$submits","status":"done","progresso":100,'
            '"download_url":"https://core.exemplo/download/dltok"}',
            200,
          );
        }
        if (request.url.path == '/api/v1/download/dltok/html') {
          return http.Response('<html><body>ok</body></html>', 200);
        }
        return http.Response('not found', 404);
      });
      final h = await _Harness.start(
        coreClient: BotAcessClient(
          baseUrl: 'https://core.exemplo',
          httpClient: mock,
        ),
      );
      addTearDown(h.close);

      final watch = Stopwatch()..start();
      final res = await h.upload(_pdfBytes(4096), filename: 'aula.pdf');
      watch.stop();
      expect(res.status, 202, reason: res.body);
      expect(
        watch.elapsedMilliseconds,
        lessThan(400),
        reason: 'upload esperou o Core',
      );
      final materialId = (jsonDecode(res.body)['material'] as Map)['id'] as int;

      await h.until(() {
        final job = h.db.select('SELECT status FROM processing_jobs');
        return job.isNotEmpty && job.first['status'] == 'COMPLETED';
      });

      // Reprocessar também é assíncrono; cancela no meio da
      // submissão lenta e o recibo tardio não revive o job.
      final watch2 = Stopwatch()..start();
      final again = await h.post(
        '/api/v1/materials/$materialId/process',
        const [],
        auth: true,
      );
      watch2.stop();
      expect(again.status, 202, reason: again.body);
      expect(watch2.elapsedMilliseconds, lessThan(400));

      final cancel = await h.post(
        '/api/v1/materials/$materialId/process/cancel',
        const [],
        auth: true,
      );
      expect(cancel.status, 200, reason: cancel.body);
      expect(jsonDecode(cancel.body)['status'], 'CANCELLED');

      await Future<void>.delayed(const Duration(milliseconds: 900));
      final jobs = h.db.select(
        'SELECT status FROM processing_jobs ORDER BY id',
      );
      expect(jobs.map((r) => r['status']), ['COMPLETED', 'CANCELLED']);
    });
  });

  group('poller: deadline e backoff', () {
    late AcessiliaDatabase database;
    late Directory tmp;
    late MaterialRepository materials;
    late int profId;
    late int subjectId;

    setUp(() {
      database = AcessiliaDatabase.inMemory();
      tmp = Directory.systemTemp.createTempSync('etapa6_poller_');
      materials = MaterialRepository(database.db);
      profId =
          database.db
                  .select(
                    "SELECT id FROM users WHERE email = 'carlos.professor@acessilia.ufg.br'",
                  )
                  .first['id']
              as int;
      subjectId =
          database.db
                  .select("SELECT id FROM subjects WHERE code = 'ACESS101'")
                  .first['id']
              as int;
    });
    tearDown(() {
      database.close();
      tmp.deleteSync(recursive: true);
    });

    int seedJob({required String externalId, String? createdAt}) {
      final material = materials.create(
        subjectId: subjectId,
        teacherUserId: profId,
        title: 'Poller',
        category: 'OUTRO',
      );
      final file = File('${tmp.path}/original-$externalId.pdf')
        ..writeAsBytesSync(_pdfBytes(64));
      final version = materials.createVersion(
        materialId: material.id,
        storageKey: 'materials/$externalId.pdf',
        storagePath: file.path,
        originalFilename: 'original.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 64,
        sha256Hash: 'x',
        versionType: 'ORIGINAL',
        uploadedByUserId: profId,
      );
      materials.update(material.id, currentStatus: 'PROCESSANDO');
      final jobId = materials.createProcessingJob(
        materialVersionId: version.id,
        externalJobId: externalId,
        status: 'QUEUED',
      );
      if (createdAt != null) {
        database.db.execute(
          'UPDATE processing_jobs SET created_at = ? WHERE id = ?',
          [createdAt, jobId],
        );
      }
      return jobId;
    }

    test('deadline: job velho é cancelado no Core e encerrado', () async {
      final calls = <String>[];
      final mock = MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        return http.Response('{"status":"cancelled"}', 200);
      });
      final old = DateTime.now().toUtc().subtract(const Duration(hours: 3));
      final stamp =
          '${old.toIso8601String().substring(0, 10)} '
          '${old.toIso8601String().substring(11, 19)}';
      final jobId = seedJob(externalId: 'task-old', createdAt: stamp);
      final service = BotAcessService(
        client: BotAcessClient(
          baseUrl: 'https://core.exemplo',
          httpClient: mock,
        ),
        materials: materials,
        uploadDir: tmp.path,
        jobDeadline: const Duration(hours: 2),
      );
      await service.pollOnce();
      final job = materials.findProcessingJobById(jobId)!;
      expect(job['status'], 'FAILED');
      expect(job['error_message'], contains('prazo'));
      expect(calls, ['POST /api/v1/jobs/task-old/cancel']);
      final materialId = materials.findMaterialIdByVersionId(
        job['material_version_id'] as int,
      )!;
      expect(
        materials.findById(materialId)!.currentStatus,
        'FALHA_PROCESSAMENTO',
      );
    });

    test('backoff exponencial por job que falha', () async {
      var statusCalls = 0;
      final mock = MockClient((request) async {
        statusCalls++;
        return http.Response('core fora do ar', 500);
      });
      var now = DateTime.now().toUtc();
      final jobId = seedJob(externalId: 'task-flaky');
      final service = BotAcessService(
        client: BotAcessClient(
          baseUrl: 'https://core.exemplo',
          httpClient: mock,
        ),
        materials: materials,
        uploadDir: tmp.path,
        pollIntervalSeconds: 10,
        clock: () => now,
      );

      await service.pollOnce();
      expect(statusCalls, 1);
      expect(
        service.nextPollAtFor(jobId),
        now.add(const Duration(seconds: 10)),
      );

      // Ainda em backoff: não martela o Core.
      await service.pollOnce();
      expect(statusCalls, 1);

      now = now.add(const Duration(seconds: 11));
      await service.pollOnce();
      expect(statusCalls, 2);
      expect(
        service.nextPollAtFor(jobId),
        now.add(const Duration(seconds: 20)),
      );

      now = now.add(const Duration(seconds: 21));
      await service.pollOnce();
      expect(statusCalls, 3);
      expect(
        service.nextPollAtFor(jobId),
        now.add(const Duration(seconds: 40)),
      );
    });
  });

  group('corrida de cancelamento (juiz etapa 6)', () {
    late AcessiliaDatabase database;
    late Directory tmp;
    late MaterialRepository materials;
    late int profId;
    late int subjectId;

    setUp(() {
      database = AcessiliaDatabase.inMemory();
      tmp = Directory.systemTemp.createTempSync('etapa6_corrida_');
      materials = MaterialRepository(database.db);
      database.db.execute(
        "INSERT INTO users (name, email, password_hash, status) "
        "VALUES ('Prof Corrida', 'corrida@acessilia.test', 'x', 'ACTIVE')",
      );
      profId = database.db.lastInsertRowId;
      subjectId =
          database.db
                  .select("SELECT id FROM subjects WHERE code = 'ACESS101'")
                  .first['id']
              as int;
    });
    tearDown(() {
      database.close();
      tmp.deleteSync(recursive: true);
    });

    ({int materialId, int jobId}) seed(String externalId, {String? createdAt}) {
      final material = materials.create(
        subjectId: subjectId,
        teacherUserId: profId,
        title: 'Corrida',
        category: 'OUTRO',
      );
      final file = File('${tmp.path}/original-$externalId.pdf')
        ..writeAsBytesSync(_pdfBytes(64));
      final version = materials.createVersion(
        materialId: material.id,
        storageKey: 'materials/$externalId.pdf',
        storagePath: file.path,
        originalFilename: 'original.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 64,
        sha256Hash: 'x',
        versionType: 'ORIGINAL',
        uploadedByUserId: profId,
      );
      materials.update(material.id, currentStatus: 'PROCESSANDO');
      final jobId = materials.createProcessingJob(
        materialVersionId: version.id,
        externalJobId: externalId,
        status: 'QUEUED',
      );
      if (createdAt != null) {
        database.db.execute(
          'UPDATE processing_jobs SET created_at = ? WHERE id = ?',
          [createdAt, jobId],
        );
      }
      return (materialId: material.id, jobId: jobId);
    }

    BotAcessService serviceWith(
      MockClient mock, {
      Duration deadline = const Duration(hours: 2),
    }) => BotAcessService(
      client: BotAcessClient(baseUrl: 'https://core.exemplo', httpClient: mock),
      materials: materials,
      uploadDir: tmp.path,
      jobDeadline: deadline,
    );

    int processedVersions(int materialId) => materials
        .versions(materialId)
        .where((v) => v.versionType == 'PROCESSADO_BOT')
        .length;

    test('A: cancel durante download do processado não revive', () async {
      final downloadStarted = Completer<void>();
      final releaseDownload = Completer<void>();
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/cancel')) {
          return http.Response('{"status":"cancelled"}', 200);
        }
        if (request.url.path == '/api/v1/download/dltok/html') {
          downloadStarted.complete();
          await releaseDownload.future;
          return http.Response('<html><body>ok</body></html>', 200);
        }
        return http.Response(
          '{"status":"done","progresso":100,'
          '"download_url":"https://core.exemplo/download/dltok"}',
          200,
        );
      });
      final s = seed('task-a');
      final service = serviceWith(mock);

      final syncing = service.syncJob(s.jobId);
      await downloadStarted.future;
      final cancel = await service.cancelActiveJobForMaterial(s.materialId);
      expect(cancel['status'], 'CANCELLED');
      releaseDownload.complete();
      final synced = await syncing;

      expect(synced['status'], 'CANCELLED');
      expect(materials.findProcessingJobById(s.jobId)!['status'], 'CANCELLED');
      expect(
        materials.findById(s.materialId)!.currentStatus,
        'FALHA_PROCESSAMENTO',
      );
      expect(processedVersions(s.materialId), 0);
      expect(File('${tmp.path}/processed/task-a.html').existsSync(), isFalse);
    });

    test('B: cancel lento x sync rápido não sobrescreve COMPLETED', () async {
      final cancelStarted = Completer<void>();
      final releaseCancel = Completer<void>();
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/cancel')) {
          cancelStarted.complete();
          await releaseCancel.future;
          return http.Response('{"status":"cancelled"}', 200);
        }
        if (request.url.path == '/api/v1/download/dltok/html') {
          return http.Response('<html><body>ok</body></html>', 200);
        }
        return http.Response(
          '{"status":"done","progresso":100,'
          '"download_url":"https://core.exemplo/download/dltok"}',
          200,
        );
      });
      final s = seed('task-b');
      final service = serviceWith(mock);

      final cancelling = service.cancelActiveJobForMaterial(s.materialId);
      await cancelStarted.future;
      final synced = await service.syncJob(s.jobId);
      expect(synced['status'], 'COMPLETED');
      releaseCancel.complete();
      final cancel = await cancelling;

      expect(cancel['success'], isFalse);
      expect(cancel['status'], 'COMPLETED');
      expect(materials.findProcessingJobById(s.jobId)!['status'], 'COMPLETED');
      expect(materials.findById(s.materialId)!.currentStatus, 'PROCESSADO');
      expect(processedVersions(s.materialId), 1);
    });

    test('C: cancel durante checkJobStatus não volta a PROCESSING', () async {
      final statusStarted = Completer<void>();
      final releaseStatus = Completer<void>();
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/cancel')) {
          return http.Response('{"status":"cancelled"}', 200);
        }
        statusStarted.complete();
        await releaseStatus.future;
        return http.Response('{"status":"processing","progresso":50}', 200);
      });
      final s = seed('task-c');
      final service = serviceWith(mock);

      final syncing = service.syncJob(s.jobId);
      await statusStarted.future;
      final cancel = await service.cancelActiveJobForMaterial(s.materialId);
      expect(cancel['status'], 'CANCELLED');
      releaseStatus.complete();
      final synced = await syncing;

      expect(synced['status'], 'CANCELLED');
      expect(materials.findProcessingJobById(s.jobId)!['status'], 'CANCELLED');
      expect(
        materials.findById(s.materialId)!.currentStatus,
        'FALHA_PROCESSAMENTO',
      );
    });

    test('D: cancel durante o cancel do deadline prevalece', () async {
      final deadlineCancelStarted = Completer<void>();
      final releaseDeadlineCancel = Completer<void>();
      var cancelCalls = 0;
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/cancel')) {
          cancelCalls++;
          if (cancelCalls == 1) {
            deadlineCancelStarted.complete();
            await releaseDeadlineCancel.future;
          }
          return http.Response('{"status":"cancelled"}', 200);
        }
        return http.Response('{"status":"processing"}', 200);
      });
      final old = DateTime.now().toUtc().subtract(const Duration(hours: 3));
      final stamp =
          '${old.toIso8601String().substring(0, 10)} '
          '${old.toIso8601String().substring(11, 19)}';
      final s = seed('task-d', createdAt: stamp);
      final service = serviceWith(mock);

      final syncing = service.syncJob(s.jobId);
      await deadlineCancelStarted.future;
      final cancel = await service.cancelActiveJobForMaterial(s.materialId);
      expect(cancel['status'], 'CANCELLED');
      releaseDeadlineCancel.complete();
      final synced = await syncing;

      expect(synced['status'], 'CANCELLED');
      expect(materials.findProcessingJobById(s.jobId)!['status'], 'CANCELLED');
      expect(
        materials.findById(s.materialId)!.currentStatus,
        'FALHA_PROCESSAMENTO',
      );
    });

    test(
      'scheduleDispatch pós-commit: 202 reprocessável, sem duplicar',
      () async {
        final h = await _Harness.start();
        addTearDown(h.close);
        h.db.execute(
          'CREATE TRIGGER etapa6_sem_job BEFORE INSERT ON processing_jobs '
          "BEGIN SELECT RAISE(ABORT, 'falha simulada'); END",
        );
        final res = await h.upload(_pdfBytes(4096), filename: 'aula.pdf');
        expect(res.status, 202, reason: res.body);
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final processing = body['processing'] as Map;
        expect(processing['reprocessable'], isTrue, reason: res.body);
        expect(processing['queued'], isFalse);
        final materialId = (body['material'] as Map)['id'] as int;
        expect(
          h.db.select('SELECT COUNT(*) AS c FROM materials').first['c'],
          1,
        );

        // /process com a falha ativa: também 202 reprocessável.
        final again = await h.post(
          '/api/v1/materials/$materialId/process',
          const [],
          auth: true,
        );
        expect(again.status, 202, reason: again.body);
        expect(jsonDecode(again.body)['reprocessable'], isTrue);

        // Sem a falha, reprocessa o MESMO material até concluir.
        h.db.execute('DROP TRIGGER etapa6_sem_job');
        final ok = await h.post(
          '/api/v1/materials/$materialId/process',
          const [],
          auth: true,
        );
        expect(ok.status, 202, reason: ok.body);
        await h.until(() {
          final job = h.db.select('SELECT status FROM processing_jobs');
          return job.isNotEmpty && job.first['status'] == 'COMPLETED';
        });
        expect(
          h.db.select('SELECT COUNT(*) AS c FROM materials').first['c'],
          1,
        );
        expect(
          h.db.select('SELECT COUNT(*) AS c FROM processing_jobs').first['c'],
          1,
        );
      },
    );
  });
}

List<int> _pdfBytes(int size) {
  final head = utf8.encode('%PDF-1.4\n');
  return [...head, ...List.filled(size - head.length, 0x20)];
}

List<int> _zipBytes(Map<String, String> entries) {
  final archive = Archive();
  entries.forEach((name, content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return ZipEncoder().encode(archive);
}

class _Response {
  _Response(this.status, this.body);
  final int status;
  final String body;
}

/// Servidor real (loopback) com pipeline completo e usuário
/// professor próprio do teste (contas demo intocadas).
class _Harness {
  _Harness._(this.database, this.uploadDir, this.server, this.subjectId);

  final AcessiliaDatabase database;
  final Directory uploadDir;
  final HttpServer server;
  final int subjectId;
  final HttpClient _client = HttpClient();
  String? _token;

  Database get db => database.db;
  Uri get _base => Uri.parse('http://127.0.0.1:${server.port}');

  static Future<_Harness> start({
    int? multipartLimit,
    int? fileLimit,
    BotAcessClient? coreClient,
  }) async {
    final database = AcessiliaDatabase.inMemory();
    final uploadDir = Directory.systemTemp.createTempSync('etapa6_upload_');
    final db = database.db;
    final hash = db
        .select(
          "SELECT password_hash FROM users WHERE email = 'admin@acessilia.ufg.br'",
        )
        .first['password_hash'];
    db.execute(
      "INSERT INTO users (name, email, password_hash, status) "
      "VALUES ('Prof Etapa6', 'etapa6@acessilia.test', ?, 'ACTIVE')",
      [hash],
    );
    final profId = db.lastInsertRowId;
    db.execute(
      'INSERT INTO user_roles (user_id, role_id, is_primary) '
      "SELECT ?, id, 1 FROM roles WHERE code = 'PROFESSOR'",
      [profId],
    );
    final classId =
        db.select("SELECT id FROM classes WHERE code = 'DEMO-A'").first['id']
            as int;
    final subjectId =
        db.select("SELECT id FROM subjects WHERE code = 'ACESS101'").first['id']
            as int;
    db.execute(
      'INSERT OR IGNORE INTO class_teachers '
      "(class_id, teacher_user_id, role_in_class) VALUES (?, ?, 'TITULAR')",
      [classId, profId],
    );

    final sessions = SessionManager(db);
    final handler = buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
        uploadDir: uploadDir.path,
        uploadConfig: fileLimit == null
            ? null
            : UploadConfig(maxBytes: fileLimit, uploadDir: uploadDir.path),
        coreClient: coreClient,
      ).call,
      users: UserRepository(db),
      sessions: sessions,
      rateLimiter: RateLimiter(limit: 100000),
      multipartMaxBodyBytes: multipartLimit ?? multipartUploadBodyLimitBytes,
    );
    final server = await shelf_io.serve(handler, '127.0.0.1', 0);
    final harness = _Harness._(database, uploadDir, server, subjectId);
    final login = await harness.post(
      '/api/v1/auth/login',
      utf8.encode(
        jsonEncode({
          'email': 'etapa6@acessilia.test',
          'password': 'Temp@123456',
        }),
      ),
      contentType: 'application/json',
    );
    expect(login.status, 200, reason: login.body);
    harness._token = (jsonDecode(login.body) as Map)['token'] as String;
    return harness;
  }

  /// O envio ao Core segue em segundo plano depois do 202. Espera ele
  /// terminar antes de fechar o banco e apagar a pasta: o Windows não
  /// apaga arquivo aberto.
  Future<void> close() async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (_hasActiveJob && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    _client.close(force: true);
    await server.close(force: true);
    database.close();
    await _deleteUploadDir();
  }

  bool get _hasActiveJob => db
      .select(
        'SELECT 1 FROM processing_jobs '
        "WHERE status NOT IN ('COMPLETED', 'FAILED', 'CANCELLED') LIMIT 1",
      )
      .isNotEmpty;

  /// Antivírus e indexador do Windows também seguram o arquivo por um
  /// instante; tenta de novo antes de desistir.
  Future<void> _deleteUploadDir() async {
    for (var attempt = 1; uploadDir.existsSync(); attempt++) {
      try {
        uploadDir.deleteSync(recursive: true);
      } on FileSystemException {
        if (attempt == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  Future<void> until(bool Function() condition) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!condition()) {
      if (DateTime.now().isAfter(deadline)) {
        fail('condição não atingida em 10s');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<_Response> upload(
    List<int> fileBytes, {
    required String filename,
    bool chunked = false,
  }) {
    const boundary = '----etapa6boundary';
    final head = utf8.encode(
      '--$boundary\r\nContent-Disposition: form-data; name="title"\r\n\r\n'
      'Aula etapa 6\r\n'
      '--$boundary\r\nContent-Disposition: form-data; name="subjectId"\r\n\r\n'
      '$subjectId\r\n'
      '--$boundary\r\nContent-Disposition: form-data; name="category"\r\n\r\n'
      'OUTRO\r\n'
      '--$boundary\r\nContent-Disposition: form-data; name="file"; '
      'filename="$filename"\r\nContent-Type: application/octet-stream\r\n\r\n',
    );
    final tail = utf8.encode('\r\n--$boundary--\r\n');
    return post(
      '/api/v1/materials',
      [...head, ...fileBytes, ...tail],
      contentType: 'multipart/form-data; boundary=$boundary',
      chunked: chunked,
      auth: true,
    );
  }

  Future<_Response> post(
    String path,
    List<int> body, {
    String? contentType,
    bool chunked = false,
    bool auth = false,
  }) async {
    final request = await _client.postUrl(_base.resolve(path));
    if (contentType != null) {
      request.headers.contentType = ContentType.parse(contentType);
    }
    if (auth) {
      request.headers.set('authorization', 'Bearer $_token');
    }
    if (chunked) {
      request.headers.chunkedTransferEncoding = true;
    } else {
      request.contentLength = body.length;
    }
    try {
      const slice = 64 * 1024;
      for (var i = 0; i < body.length; i += slice) {
        request.add(
          body.sublist(i, i + slice > body.length ? body.length : i + slice),
        );
        if (chunked) await request.flush();
      }
    } catch (_) {
      // Servidor pode responder 413 e fechar no meio do envio.
    }
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    return _Response(response.statusCode, text);
  }
}
