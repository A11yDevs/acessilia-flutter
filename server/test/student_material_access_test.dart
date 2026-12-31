import 'dart:convert';
import 'dart:io';

import 'package:acessilia_sdui_server/src/auth/middleware.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa 1: aluno acessar o material processado.
///
/// O upload não pede turma, a revisão aprovada parava em APROVADO e
/// o escopo do aluno exige turma + PUBLICADO — o material processado
/// nunca chegava ao aluno. Aqui: upload sem classId infere a turma
/// única, classId de outra disciplina é recusado, backfill vincula
/// legados sem turma, concluir APROVADO publica (publish_at futuro
/// continua barrando) e versions/diff seguem o mesmo gate do detalhe.
void main() {
  late AcessiliaDatabase database;
  late Handler handler;
  late MaterialRepository materials;
  late Directory tmp;

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    handler = createSduiRouter(database: database).call;
    materials = MaterialRepository(database.db);
    tmp = Directory.systemTemp.createTempSync('student_access_');
  });
  tearDown(() {
    database.close();
    tmp.deleteSync(recursive: true);
  });

  int idOf(String sql, [List<Object?> params = const []]) =>
      database.db.select(sql, params).first['id'] as int;

  int demoSubjectId() =>
      idOf("SELECT id FROM subjects WHERE code = 'ACESS101'");
  int demoClassId() => idOf(
    'SELECT c.id FROM classes c WHERE c.subject_id = ?',
    [demoSubjectId()],
  );
  int profId() => idOf(
    "SELECT id FROM users WHERE email = 'carlos.professor@acessilia.ufg.br'",
  );

  Map<String, Object> ctxFor(
    int id,
    String name,
    String email,
    String role,
    List<String> permissions,
  ) => <String, Object>{
    AcessiliaContext.identity: AuthIdentity(
      user: AppUser(
        id: id,
        name: name,
        email: email,
        status: 'ACTIVE',
        passwordHash: 'x',
        roles: <String>[role],
        permissions: permissions,
      ),
      session: SessionInfo(
        id: 's',
        userId: id,
        csrfToken: 'c',
        isBearer: true,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
    ),
  };

  Map<String, Object> ctx(String email, String role, List<String> permissions) {
    final row = database.db.select(
      'SELECT id, name FROM users WHERE email = ?',
      [email],
    ).first;
    return ctxFor(
      row['id'] as int,
      row['name'] as String,
      email,
      role,
      permissions,
    );
  }

  Map<String, Object> professorCtx() => ctx(
    'carlos.professor@acessilia.ufg.br',
    'PROFESSOR',
    const ['materiais.enviar', 'materiais.visualizar'],
  );
  Map<String, Object> alunoCtx() => ctx(
    'lucas.aluno@acessilia.ufg.br',
    'ALUNO',
    const ['materiais.visualizar', 'materiais.baixar'],
  );
  Map<String, Object> revisoraCtx() => ctx(
    'ana.revisora@acessilia.ufg.br',
    'REVISOR',
    // Como o papel REVISOR do seed: avaliar + aprovar (etapa 3
    // exige revisoes.aprovar para aprovar/reprovar).
    const ['revisoes.avaliar', 'revisoes.aprovar', 'materiais.visualizar'],
  );

  /// Aluno sem matrícula na turma demo.
  Map<String, Object> otherStudent() {
    database.db.execute(
      "INSERT INTO users (name, email, password_hash, status) "
      "VALUES ('Outra Aluna', 'outra.aluna@acessilia.ufg.br', 'x', 'ACTIVE')",
    );
    final id = database.db.lastInsertRowId;
    database.db.execute(
      'INSERT INTO user_roles (user_id, role_id) '
      "SELECT ?, id FROM roles WHERE code = 'ALUNO'",
      [id],
    );
    return ctxFor(
      id,
      'Outra Aluna',
      'outra.aluna@acessilia.ufg.br',
      'ALUNO',
      const ['materiais.visualizar', 'materiais.baixar'],
    );
  }

  Future<Response> upload({
    int? forSubjectId,
    int? withClassId,
    String? publishAt,
  }) async {
    const boundary = '----testboundary';
    final body = StringBuffer()
      ..write(
        '--$boundary\r\nContent-Disposition: form-data; name="title"\r\n\r\nAula OCR\r\n',
      )
      ..write(
        '--$boundary\r\nContent-Disposition: form-data; name="subjectId"\r\n\r\n${forSubjectId ?? demoSubjectId()}\r\n',
      )
      ..write(
        '--$boundary\r\nContent-Disposition: form-data; name="category"\r\n\r\nOUTRO\r\n',
      );
    if (withClassId != null) {
      body.write(
        '--$boundary\r\nContent-Disposition: form-data; name="classId"\r\n\r\n$withClassId\r\n',
      );
    }
    if (publishAt != null) {
      body.write(
        '--$boundary\r\nContent-Disposition: form-data; name="publishAt"\r\n\r\n$publishAt\r\n',
      );
    }
    body
      ..write(
        '--$boundary\r\nContent-Disposition: form-data; name="file"; filename="a.pdf"\r\nContent-Type: application/pdf\r\n\r\n%PDF-1.4 fake\r\n',
      )
      ..write('--$boundary--\r\n');
    return handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/materials'),
        body: body.toString(),
        headers: const <String, String>{
          'content-type': 'multipart/form-data; boundary=$boundary',
        },
        context: professorCtx(),
      ),
    );
  }

  Future<Map<String, dynamic>> uploadOk({
    int? withClassId,
    String? publishAt,
  }) async {
    final res = await upload(withClassId: withClassId, publishAt: publishAt);
    final text = await res.readAsString();
    expect(res.statusCode, 202, reason: text);
    return jsonDecode(text) as Map<String, dynamic>;
  }

  Future<Response> get(Map<String, Object> context, String path) async =>
      handler(
        Request('GET', Uri.parse('http://localhost$path'), context: context),
      );

  Future<void> concludeReview(int versionId, String status) async {
    final start = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/reviews/iniciar'),
        body: jsonEncode({'materialVersionId': versionId}),
        headers: const {'content-type': 'application/json'},
        context: revisoraCtx(),
      ),
    );
    final startText = await start.readAsString();
    expect(start.statusCode, 201, reason: startText);
    final reviewId =
        ((jsonDecode(startText) as Map)['review'] as Map)['id'] as int;
    final done = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/reviews/$reviewId/concluir'),
        body: jsonEncode({'status': status, 'notes': 'Revisão concluída.'}),
        headers: const {'content-type': 'application/json'},
        context: revisoraCtx(),
      ),
    );
    expect(done.statusCode, 200, reason: await done.readAsString());
  }

  /// Simula o Core terminando: versão PROCESSADO_BOT + PROCESSADO.
  /// Devolve a versão do bot: é ela (a processada mais recente) que
  /// entra em revisão, nunca a ORIGINAL do upload.
  int markProcessed(int materialId) {
    final html = File('${tmp.path}/processado-$materialId.html')
      ..writeAsStringSync(
        '<html lang="pt-BR"><body><h1>Aula OCR</h1>'
        '<p>Texto processado acessível.</p></body></html>',
      );
    final botVersion = materials.createVersion(
      materialId: materialId,
      storageKey: 'processed/$materialId.html',
      storagePath: html.path,
      originalFilename: 'processado.html',
      mimeType: 'text/html',
      fileSizeBytes: html.lengthSync(),
      sha256Hash: 'y',
      versionType: 'PROCESSADO_BOT',
      uploadedByUserId: profId(),
    );
    materials.update(materialId, currentStatus: 'PROCESSADO');
    return botVersion.id;
  }

  int addClass(int forSubjectId, String code) {
    database.db.execute(
      'INSERT INTO classes (course_id, subject_id, academic_period_id, code) '
      'VALUES (1, ?, 1, ?)',
      [forSubjectId, code],
    );
    final id = database.db.lastInsertRowId;
    database.db.execute(
      "INSERT INTO class_teachers (class_id, teacher_user_id, role_in_class) "
      "VALUES (?, ?, 'TITULAR')",
      [id, profId()],
    );
    return id;
  }

  test(
    'E2E: upload sem classId infere turma única, revisão aprovada '
    'publica e aluno matriculado acessa detalhe/versions/diff/download',
    () async {
      final body = await uploadOk();
      final material = body['material'] as Map<String, dynamic>;
      final materialId = material['id'] as int;
      expect(
        material['classId'],
        demoClassId(),
        reason: 'turma única do professor na disciplina',
      );

      final botVersionId = markProcessed(materialId);

      // Processado mas ainda não publicado: aluno não acessa em
      // nenhuma rota (versions/diff alinhados ao detalhe), professor sim.
      for (final path in [
        '/api/v1/materials/$materialId',
        '/api/v1/materials/$materialId/versions',
        '/api/v1/materials/$materialId/diff?v1=1&v2=2',
        '/api/v1/materials/$materialId/download?format=txt',
      ]) {
        expect((await get(alunoCtx(), path)).statusCode, 403, reason: path);
      }
      expect(
        (await get(
          professorCtx(),
          '/api/v1/materials/$materialId/versions',
        )).statusCode,
        200,
      );
      expect(
        (await get(
          professorCtx(),
          '/api/v1/materials/$materialId/diff?v1=1&v2=2',
        )).statusCode,
        200,
      );

      await concludeReview(botVersionId, 'APROVADO');
      expect(materials.findById(materialId)!.currentStatus, 'PUBLICADO');

      final detail = await get(alunoCtx(), '/api/v1/materials/$materialId');
      expect(detail.statusCode, 200, reason: await detail.readAsString());

      final versions = await get(
        alunoCtx(),
        '/api/v1/materials/$materialId/versions',
      );
      expect(versions.statusCode, 200);
      final versionsBody =
          jsonDecode(await versions.readAsString()) as Map<String, dynamic>;
      expect(
        (versionsBody['versions'] as List).map(
          (v) => (v as Map)['versionType'],
        ),
        contains('PROCESSADO_BOT'),
      );

      expect(
        (await get(
          alunoCtx(),
          '/api/v1/materials/$materialId/diff?v1=1&v2=2',
        )).statusCode,
        200,
      );

      final download = await get(
        alunoCtx(),
        '/api/v1/materials/$materialId/download?format=txt',
      );
      expect(download.statusCode, 200);
      expect(
        await download.readAsString(),
        contains('Texto processado acessível.'),
      );
    },
  );

  test('aluno não matriculado não acessa nem publicado', () async {
    final body = await uploadOk();
    final materialId = (body['material'] as Map)['id'] as int;
    await concludeReview(markProcessed(materialId), 'APROVADO');
    expect(materials.findById(materialId)!.currentStatus, 'PUBLICADO');

    final outsider = otherStudent();
    for (final path in [
      '/api/v1/materials/$materialId',
      '/api/v1/materials/$materialId/versions',
      '/api/v1/materials/$materialId/diff?v1=1&v2=2',
      '/api/v1/materials/$materialId/download?format=txt',
    ]) {
      expect((await get(outsider, path)).statusCode, 403, reason: path);
    }
  });

  test('publish_at futuro continua barrando o aluno após publicar', () async {
    final future = DateTime.now()
        .toUtc()
        .add(const Duration(days: 7))
        .toIso8601String();
    final body = await uploadOk(publishAt: future);
    final materialId = (body['material'] as Map)['id'] as int;
    await concludeReview(markProcessed(materialId), 'APROVADO');
    expect(materials.findById(materialId)!.currentStatus, 'PUBLICADO');

    for (final path in [
      '/api/v1/materials/$materialId',
      '/api/v1/materials/$materialId/versions',
      '/api/v1/materials/$materialId/diff?v1=1&v2=2',
    ]) {
      expect((await get(alunoCtx(), path)).statusCode, 403, reason: path);
    }

    // Chegou a data: libera sem nova revisão.
    database.db.execute(
      "UPDATE materials SET publish_at = datetime('now', '-1 hour') "
      'WHERE id = ?',
      [materialId],
    );
    expect(
      (await get(alunoCtx(), '/api/v1/materials/$materialId')).statusCode,
      200,
    );
    expect(
      (await get(
        alunoCtx(),
        '/api/v1/materials/$materialId/versions',
      )).statusCode,
      200,
    );
  });

  // Lista e acesso direto usam caminhos diferentes (SQL e Dart) e
  // precisam concordar em qualquer formato gravado e em qualquer fuso
  // do servidor (#47).
  test('publish_at: lista e acesso direto concordam em todo formato', () async {
    final body = await uploadOk();
    final materialId = (body['material'] as Map)['id'] as int;
    await concludeReview(markProcessed(materialId), 'APROVADO');

    final now = DateTime.now().toUtc();
    String naive(DateTime t) => t.toIso8601String().substring(0, 19);
    String withOffset(DateTime t) =>
        '${naive(t.subtract(const Duration(hours: 3)))}-03:00';
    for (final (moment, visible) in [
      (now.subtract(const Duration(minutes: 5)), true),
      (now.subtract(const Duration(hours: 2)), true),
      (now.add(const Duration(minutes: 5)), false),
      (now.add(const Duration(hours: 2)), false),
    ]) {
      for (final stored in [
        naive(moment).replaceFirst('T', ' '),
        naive(moment),
        moment.toIso8601String(),
        withOffset(moment),
      ]) {
        database.db.execute(
          'UPDATE materials SET publish_at = ? WHERE id = ?',
          [stored, materialId],
        );
        final list = await get(alunoCtx(), '/api/v1/materials');
        final listText = await list.readAsString();
        expect(list.statusCode, 200, reason: listText);
        final ids = (jsonDecode(listText)['materials'] as List)
            .map((m) => (m as Map)['id']);
        expect(ids.contains(materialId), visible, reason: 'lista: $stored');
        expect(
          (await get(alunoCtx(), '/api/v1/materials/$materialId')).statusCode,
          visible ? 200 : 403,
          reason: 'acesso direto: $stored',
        );
      }
    }
  });

  test('publishAt com fuso é gravado em UTC; sem fuso ou inválido, 400', () async {
    final ok = await uploadOk(publishAt: '2099-02-01T08:00:00-03:00');
    final id = (ok['material'] as Map)['id'] as int;
    expect(
      database.db
          .select('SELECT publish_at FROM materials WHERE id = ?', [id])
          .first['publish_at'],
      '2099-02-01T11:00:00.000Z',
    );
    expect((ok['material'] as Map)['publishAt'], '2099-02-01T11:00:00.000Z');

    final before = materials.count();
    for (final bad in ['2099-02-01T08:00:00', '2099-02-01', 'amanhã']) {
      final res = await upload(publishAt: bad);
      final text = await res.readAsString();
      expect(res.statusCode, 400, reason: '$bad: $text');
      expect(text, contains('fuso'), reason: bad);
    }
    expect(materials.count(), before, reason: 'nenhum material criado');
  });

  test('revisão reprovada não publica', () async {
    final body = await uploadOk();
    final materialId = (body['material'] as Map)['id'] as int;
    await concludeReview(markProcessed(materialId), 'REPROVADO');
    expect(materials.findById(materialId)!.currentStatus, 'REPROVADO');
    expect(
      (await get(alunoCtx(), '/api/v1/materials/$materialId')).statusCode,
      403,
    );
  });

  test('upload com classId da disciplina vincula; de outra, 400', () async {
    final ok = await uploadOk(withClassId: demoClassId());
    expect((ok['material'] as Map)['classId'], demoClassId());

    // Outra disciplina em que o professor também leciona: o erro é a
    // turma não pertencer à disciplina do upload, não escopo.
    database.db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, "
      "status) VALUES (1, 'OUTRA101', 'Outra', 60, 'ACTIVE')",
    );
    final otherClassId = addClass(database.db.lastInsertRowId, 'OUTRA-A');
    final before = materials.count();
    final res = await upload(withClassId: otherClassId);
    expect(res.statusCode, 400, reason: await res.readAsString());
    expect(materials.count(), before, reason: 'nenhum material criado');

    final missing = await upload(withClassId: 9999);
    expect(missing.statusCode, 400, reason: await missing.readAsString());
  });

  test(
    'professor com duas turmas na disciplina: upload não adivinha',
    () async {
      addClass(demoSubjectId(), 'DEMO-B');
      final body = await uploadOk();
      expect((body['material'] as Map)['classId'], isNull);
    },
  );

  test('backfill idempotente vincula legado sem turma quando única', () async {
    final legacy = materials.create(
      subjectId: demoSubjectId(),
      teacherUserId: profId(),
      title: 'Legado sem turma',
      category: 'OUTRO',
    );
    materials.update(legacy.id, currentStatus: 'PUBLICADO');
    expect(materials.findById(legacy.id)!.classId, isNull);

    expect(materials.backfillUniqueClassIds(), 1);
    expect(materials.findById(legacy.id)!.classId, demoClassId());
    // Idempotente: rodar de novo não muda nem conta nada.
    expect(materials.backfillUniqueClassIds(), 0);
    expect(materials.findById(legacy.id)!.classId, demoClassId());

    expect(
      (await get(alunoCtx(), '/api/v1/materials/${legacy.id}')).statusCode,
      200,
    );
  });

  test(
    'backfill não vincula quando há duas turmas; aluno segue sem acesso',
    () async {
      addClass(demoSubjectId(), 'DEMO-B');
      final legacy = materials.create(
        subjectId: demoSubjectId(),
        teacherUserId: profId(),
        title: 'Legado ambíguo',
        category: 'OUTRO',
      );
      materials.update(legacy.id, currentStatus: 'PUBLICADO');

      expect(materials.backfillUniqueClassIds(), 0);
      expect(materials.findById(legacy.id)!.classId, isNull);
      expect(
        (await get(alunoCtx(), '/api/v1/materials/${legacy.id}')).statusCode,
        403,
      );
    },
  );

  test(
    'legado sem turma: concluir revisão aprovada vincula e publica',
    () async {
      final legacy = materials.create(
        subjectId: demoSubjectId(),
        teacherUserId: profId(),
        title: 'Legado em revisão',
        category: 'OUTRO',
      );
      // Legado é o material sem turma; a revisão, como sempre, é
      // sobre a versão PROCESSADO_BOT mais recente.
      final version = materials.createVersion(
        materialId: legacy.id,
        storageKey: 'processed/legado.html',
        storagePath: '${tmp.path}/legado.html',
        originalFilename: 'legado.html',
        mimeType: 'text/html',
        fileSizeBytes: 4,
        sha256Hash: 'z',
        versionType: 'PROCESSADO_BOT',
        uploadedByUserId: profId(),
      );
      materials.update(legacy.id, currentStatus: 'PROCESSADO');

      await concludeReview(version.id, 'APROVADO');

      final after = materials.findById(legacy.id)!;
      expect(after.currentStatus, 'PUBLICADO');
      expect(after.classId, demoClassId());
      expect(
        (await get(alunoCtx(), '/api/v1/materials/${legacy.id}')).statusCode,
        200,
      );
    },
  );
}
