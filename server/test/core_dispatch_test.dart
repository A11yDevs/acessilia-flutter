import 'dart:io';

import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/integrations/bot_acess/bot_acess_client.dart';
import 'package:acessilia_sdui_server/src/integrations/bot_acess/bot_acess_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Regressão: upload ficava AGUARDANDO_PROCESSAMENTO, /process 500 e o
/// client falava um contrato inexistente. Agora dispatch → Core real
/// (simulado no contrato) → versão PROCESSADO_BOT + material PROCESSADO.
void main() {
  late AcessiliaDatabase database;
  late Directory tmp;
  late MaterialRepository materials;
  var statusCalls = 0;

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    tmp = Directory.systemTemp.createTempSync('core_dispatch_');
    materials = MaterialRepository(database.db);
    statusCalls = 0;
  });
  tearDown(() {
    database.close();
    tmp.deleteSync(recursive: true);
  });

  BotAcessService service() {
    final mock = MockClient((request) async {
      if (request.url.path == '/api/v1/jobs') {
        expect(request.body, contains('name="document_file"'));
        return http.Response(
            '{"task_id":"task1","job_token":"tok1","position":1,'
            '"message":"fila"}',
            202);
      }
      if (request.url.path == '/api/v1/jobs/task1') {
        expect(request.headers['x-job-token'], 'tok1');
        statusCalls++;
        if (statusCalls == 1) {
          return http.Response(
              '{"task_id":"task1","status":"processing","progresso":40,'
              '"etapa_atual":"OCR","erros":[],"download_url":null}',
              200);
        }
        return http.Response(
            '{"task_id":"task1","status":"done","progresso":100,'
            '"etapa_atual":"ok","erros":[],'
            '"download_url":"https://core.exemplo/download/dltok"}',
            200);
      }
      if (request.url.path == '/api/v1/download/dltok/html') {
        return http.Response(
            '<html lang="pt-BR"><body>PROFESSOR OCR 125</body></html>', 200);
      }
      return http.Response('not found', 404);
    });
    return BotAcessService(
      client: BotAcessClient(
          baseUrl: 'https://core.exemplo', httpClient: mock),
      materials: materials,
      uploadDir: tmp.path,
    );
  }

  int seedMaterial() {
    final profId = database.db
        .select("SELECT id FROM users WHERE email LIKE 'carlos.%'")
        .first['id'] as int;
    final subjectId = database.db
        .select("SELECT id FROM subjects WHERE code = 'ACESS101'")
        .first['id'] as int;
    final material = materials.create(
        subjectId: subjectId,
        teacherUserId: profId,
        title: 'Teste OCR',
        category: 'OUTRO');
    final file = File('${tmp.path}/original.pdf')
      ..writeAsBytesSync([37, 80, 68, 70]);
    materials.createVersion(
        materialId: material.id,
        storageKey: 'materials/original.pdf',
        storagePath: file.path,
        originalFilename: 'original.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 4,
        sha256Hash: 'x',
        versionType: 'ORIGINAL',
        uploadedByUserId: profId);
    materials.update(material.id,
        currentStatus: 'AGUARDANDO_PROCESSAMENTO');
    return material.id;
  }

  test('dispatch + sync até done cria PROCESSADO_BOT', () async {
    final materialId = seedMaterial();
    final svc = service();
    final dispatched = await svc.dispatchJob(materialId: materialId);
    expect(dispatched['success'], isTrue, reason: '$dispatched');
    expect(dispatched['externalJobId'], 'task1');
    final jobId = dispatched['jobId'] as int;
    // dispatch já sincroniza uma vez (processing); sincroniza de novo (done)
    var result = await svc.syncJob(jobId);
    if (result['status'] != 'COMPLETED') {
      result = await svc.syncJob(jobId);
    }
    expect(result['status'], 'COMPLETED', reason: '$result');
    expect(materials.findById(materialId)!.currentStatus, 'PROCESSADO');
    final processed = materials
        .versions(materialId)
        .where((v) => v.versionType == 'PROCESSADO_BOT')
        .toList();
    expect(processed, hasLength(1));
    expect(File(processed.first.storagePath).readAsStringSync(),
        contains('PROFESSOR OCR 125'));
    // idempotente: sync de novo não duplica versão
    await svc.syncJob(jobId);
    expect(
        materials
            .versions(materialId)
            .where((v) => v.versionType == 'PROCESSADO_BOT'),
        hasLength(1));
  });

  test('dispatch e sync concorrentes não duplicam job nem versão', () async {
    final materialId = seedMaterial();
    final svc = service();
    final results = await Future.wait([
      svc.dispatchJob(materialId: materialId),
      svc.dispatchJob(materialId: materialId),
      svc.dispatchJob(materialId: materialId),
    ]);
    expect(results.map((r) => r['jobId']).toSet(), hasLength(1));
    final jobId = results.first['jobId'] as int;
    await Future.wait(
        [svc.syncJob(jobId), svc.syncJob(jobId), svc.syncJob(jobId)]);
    var result = await svc.syncJob(jobId);
    if (result['status'] != 'COMPLETED') result = await svc.syncJob(jobId);
    expect(result['status'], 'COMPLETED');
    expect(
        materials
            .versions(materialId)
            .where((v) => v.versionType == 'PROCESSADO_BOT'),
        hasLength(1));
    expect(materials.listActiveProcessingJobs(), isEmpty);
  });

  test('dispatch repetido com job ativo não duplica', () async {
    final materialId = seedMaterial();
    final svc = service();
    final first = await svc.dispatchJob(materialId: materialId);
    final second = await svc.dispatchJob(materialId: materialId);
    expect(second['jobId'], first['jobId']);
  });
}
