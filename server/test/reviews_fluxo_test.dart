import 'dart:convert';

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa 3 — revisor inicia/aprova revisão na UI: tela `reviews`
/// com fila de materiais PROCESSADO e botão Iniciar revisão,
/// concluir aprovar/reprovar/correção com justificativa, versão
/// inexistente é 400 (não 500 da FK), iniciar põe o material
/// EM_REVISAO e aprovar/reprovar exige `revisoes.aprovar`.
/// Reprocessar durante a revisão supera a versão revisada:
/// concluir (qualquer decisão) encerra como SUPERADA sem
/// publicar/reprovar, o material volta PROCESSADO e a versão
/// nova entra na fila; a tela avisa e não oferece conclusão
/// normal, só encerrar a revisão superada.
void main() {
  late AcessiliaDatabase database;
  late Handler handler;
  late MaterialRepository materials;
  final ids = <String, int>{};

  const emails = <String, String>{
    'professor': 'carlos.professor@acessilia.ufg.br',
    'revisora': 'ana.revisora@acessilia.ufg.br',
    'aluno': 'lucas.aluno@acessilia.ufg.br',
    'avaliador': 'avaliador@teste.br',
  };

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    final db = database.db;
    materials = MaterialRepository(db);

    // Papel só com visualizar+avaliar (sem aprovar): separa a
    // permissão de decidir da de avaliar.
    db.execute(
      "INSERT INTO roles (code, name) VALUES ('AVALIADOR', 'Avaliador')",
    );
    final roleId = db.lastInsertRowId;
    for (final code in ['revisoes.visualizar', 'revisoes.avaliar']) {
      final permissionId = db.select(
        'SELECT id FROM permissions WHERE code = ?',
        [code],
      ).first['id'];
      db.execute(
        'INSERT INTO role_permissions (role_id, permission_id) VALUES (?, ?)',
        [roleId, permissionId],
      );
    }
    final hash = db.select('SELECT password_hash FROM users WHERE email = ?', [
      emails['revisora'],
    ]).first['password_hash'];
    db.execute(
      'INSERT INTO users (name, email, registration_number, '
      "password_hash, status) VALUES ('Avaliador', ?, 'TST-AV', ?, 'ACTIVE')",
      [emails['avaliador'], hash],
    );
    db.execute(
      'INSERT INTO user_roles (user_id, role_id, is_primary) VALUES (?, ?, 1)',
      [db.lastInsertRowId, roleId],
    );
    for (final entry in emails.entries) {
      ids[entry.key] =
          db.select('SELECT id FROM users WHERE email = ?', [
                entry.value,
              ]).first['id']
              as int;
    }

    db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, "
      "status) VALUES (1, 'DISC', 'Disciplina', 60, 'ACTIVE')",
    );
    ids['subject'] = db.lastInsertRowId;

    final sessions = SessionManager(db);
    handler = buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
      ).call,
      users: UserRepository(db),
      sessions: sessions,
    );
  });

  tearDown(() => database.close());

  /// Material com versão; [processed] simula o Core terminando
  /// (versão PROCESSADO_BOT + status PROCESSADO).
  ({int materialId, int versionId, int originalVersionId}) addMaterial(
    String title, {
    bool processed = true,
    String? status,
  }) {
    final material = materials.create(
      subjectId: ids['subject']!,
      teacherUserId: ids['professor']!,
      title: title,
      category: 'APOSTILA',
    );
    final version = materials.createVersion(
      materialId: material.id,
      storageKey: 'materials/${material.id}.pdf',
      storagePath: '/tmp/${material.id}.pdf',
      originalFilename: 'material.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: 4,
      sha256Hash: 'x${material.id}',
      versionType: 'ORIGINAL',
      uploadedByUserId: ids['professor']!,
    );
    var reviewVersionId = version.id;
    if (processed) {
      reviewVersionId = materials
          .createVersion(
            materialId: material.id,
            storageKey: 'processed/${material.id}.html',
            storagePath: '/tmp/${material.id}.html',
            originalFilename: 'processado.html',
            mimeType: 'text/html',
            fileSizeBytes: 4,
            sha256Hash: 'y${material.id}',
            versionType: 'PROCESSADO_BOT',
            uploadedByUserId: ids['professor']!,
          )
          .id;
      materials.update(material.id, currentStatus: 'PROCESSADO');
    }
    if (status != null) {
      materials.update(material.id, currentStatus: status);
    }
    return (
      materialId: material.id,
      versionId: reviewVersionId,
      originalVersionId: version.id,
    );
  }

  /// Nova versão PROCESSADO_BOT (reprocessamento do Core).
  int addBotVersion(int materialId, String suffix) => materials
      .createVersion(
        materialId: materialId,
        storageKey: 'processed/$materialId-$suffix.html',
        storagePath: '/tmp/$materialId-$suffix.html',
        originalFilename: 'processado-$suffix.html',
        mimeType: 'text/html',
        fileSizeBytes: 4,
        sha256Hash: 'z$materialId$suffix',
        versionType: 'PROCESSADO_BOT',
        uploadedByUserId: ids['professor']!,
      )
      .id;

  Future<String> tokenFor(String key) async {
    final response = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/auth/login'),
        body: jsonEncode({'email': emails[key], 'password': 'Temp@123456'}),
        headers: {'content-type': 'application/json'},
      ),
    );
    expect(response.statusCode, 200, reason: 'login de $key');
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    return body['token'] as String;
  }

  Future<Response> call(
    String method,
    String path, {
    String? token,
    Map<String, Object?>? body,
  }) async => handler(
    Request(
      method,
      Uri.parse('http://localhost$path'),
      body: body == null ? null : jsonEncode(body),
      headers: {
        'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
      },
    ),
  );

  Future<Map<String, dynamic>> jsonBody(Response response) async =>
      jsonDecode(await response.readAsString()) as Map<String, dynamic>;

  Future<Map<String, dynamic>> screenBody(String token) async {
    final response = await call('GET', '/api/v1/screens/reviews', token: token);
    expect(response.statusCode, 200);
    final body = await jsonBody(response);
    expect(body['rfwtxt'], contains('Materiais aguardando revisão'));
    expect(body['rfwtxt'], contains('Justificativa da conclusão'));
    return body;
  }

  Future<Map<String, dynamic>> screenData(String token) async =>
      (await screenBody(token))['initialData'] as Map<String, dynamic>;

  test('fila: só PROCESSADO com versão do bot, só para quem avalia', () async {
    final a = addMaterial('Material A');
    final b = addMaterial('Material B');
    addMaterial('Ainda enviado', processed: false);
    // PROCESSADO sem versão PROCESSADO_BOT não tem o que revisar.
    addMaterial('Processado sem bot', processed: false, status: 'PROCESSADO');
    addMaterial('Já publicado', status: 'PUBLICADO');

    final revisora = await tokenFor('revisora');
    final queueResponse = await call(
      'GET',
      '/api/v1/reviews/fila',
      token: revisora,
    );
    expect(queueResponse.statusCode, 200);
    final queue = (await jsonBody(queueResponse))['queue'] as List;
    expect(queue.map((q) => (q as Map)['materialId']).toList(), [
      a.materialId,
      b.materialId,
    ]);
    expect(queue.map((q) => (q as Map)['materialVersionId']).toList(), [
      a.versionId,
      b.versionId,
    ]);

    // Professor visualiza revisões, mas não a fila nem o botão.
    final professor = await tokenFor('professor');
    expect(
      (await call('GET', '/api/v1/reviews/fila', token: professor)).statusCode,
      403,
    );
    final professorBody = await screenBody(professor);
    final professorScreen =
        professorBody['initialData'] as Map<String, dynamic>;
    expect(professorScreen['queueItems'], isEmpty);
    expect(professorScreen['canEvaluateState'], 'none');
    expect(professorScreen['canConcludeState'], 'none');
    // Fila oculta por permissão não é fila vazia: o texto do
    // visualizador diz isso, e o template gateia fila/campo.
    expect(
      professorScreen['emptyMessage'],
      contains('só aparece para quem tem permissão para avaliar'),
    );
    expect(professorBody['rfwtxt'], contains('somente leitura'));
    expect(professorBody['rfwtxt'], contains('switch data.canEvaluateState'));
    expect(professorBody['rfwtxt'], contains('switch data.canConcludeState'));

    // Tela do revisor: fila com botão pré-composto por material.
    final screen = await screenData(revisora);
    expect(screen['state'], 'ready');
    final queueItems = screen['queueItems'] as List;
    expect(queueItems, hasLength(2));
    expect(
      (queueItems.first as Map)['startLabel'],
      'Iniciar revisão de Material A',
    );
    expect(
      (queueItems.first as Map)['startEndpoint'],
      '/api/v1/reviews/iniciar?materialVersionId=${a.versionId}',
    );
    expect(screen['activeItems'], isEmpty);

    // Aluno nem visualizar tem: 403 com a tela dedicada forbidden,
    // sem fila nem dado de revisão vazando no payload.
    final aluno = await tokenFor('aluno');
    final alunoResponse = await call(
      'GET',
      '/api/v1/screens/reviews',
      token: aluno,
    );
    expect(alunoResponse.statusCode, 403);
    final alunoBody = await jsonBody(alunoResponse);
    expect(alunoBody['screenId'], 'forbidden');
    expect(
      (alunoBody['initialData'] as Map)['state'],
      'error',
    );
    expect(alunoBody['rfwtxt'], isNot(contains('Materiais aguardando')));
  });

  test('iniciar: versão inexistente 400, sem permissão 403, '
      'material EM_REVISAO e fora da fila', () async {
    final a = addMaterial('Material A');
    final revisora = await tokenFor('revisora');
    final professor = await tokenFor('professor');

    final missing = await call(
      'POST',
      '/api/v1/reviews/iniciar',
      token: revisora,
      body: {'materialVersionId': 999999},
    );
    expect(missing.statusCode, 400, reason: 'nunca 500 da FK');
    expect((await jsonBody(missing))['message'], contains('não encontrada'));

    expect(
      (await call(
        'POST',
        '/api/v1/reviews/iniciar',
        token: professor,
        body: {'materialVersionId': a.versionId},
      )).statusCode,
      403,
    );

    final started = await call(
      'POST',
      '/api/v1/reviews/iniciar',
      token: revisora,
      body: {'materialVersionId': a.versionId},
    );
    expect(started.statusCode, 201);
    final startedBody = await jsonBody(started);
    expect(startedBody['message'], contains('em revisão'));
    expect(materials.findById(a.materialId)!.currentStatus, 'EM_REVISAO');

    // Segunda vez na mesma versão: conflito, não revisão duplicada.
    expect(
      (await call(
        'POST',
        '/api/v1/reviews/iniciar',
        token: revisora,
        body: {'materialVersionId': a.versionId},
      )).statusCode,
      409,
    );

    // Saiu da fila e entrou em andamento com as três conclusões.
    final screen = await screenData(revisora);
    expect(screen['queueItems'], isEmpty);
    final active = screen['activeItems'] as List;
    expect(active, hasLength(1));
    final actions = (active.first as Map)['concludeActions'] as List;
    expect(actions.map((x) => (x as Map)['label']).toList(), [
      'Aprovar Material A',
      'Reprovar Material A',
      'Solicitar correção de Material A',
    ]);
    final reviewId = (startedBody['review'] as Map)['id'];
    expect(
      (actions.first as Map)['endpoint'],
      '/api/v1/reviews/concluir?reviewId=$reviewId&status=APROVADO',
    );
    // Rótulos da confirmação (material + decisão + justificativa).
    expect(actions.map((x) => (x as Map)['decisionLabel']).toList(), [
      'aprovar e publicar',
      'reprovar',
      'solicitar correção de',
    ]);
    expect(screen['canConcludeState'], 'ready');
  });

  test('iniciar material não processado é conflito', () async {
    final enviado = addMaterial('Ainda enviado', processed: false);
    final revisora = await tokenFor('revisora');
    final response = await call(
      'POST',
      '/api/v1/reviews/iniciar',
      token: revisora,
      body: {'materialVersionId': enviado.versionId},
    );
    expect(response.statusCode, 409);
    expect(materials.findById(enviado.materialId)!.currentStatus, 'ENVIADO');
  });

  test('concluir: justificativa obrigatória e aprovar/reprovar '
      'exige revisoes.aprovar', () async {
    final b = addMaterial('Material B');
    final avaliador = await tokenFor('avaliador');

    final started = await call(
      'POST',
      '/api/v1/reviews/iniciar',
      token: avaliador,
      body: {'materialVersionId': b.versionId},
    );
    expect(started.statusCode, 201);
    final reviewId = ((await jsonBody(started))['review'] as Map)['id'];

    // Na tela de quem só avalia, só a correção é oferecida.
    final screen = await screenData(avaliador);
    final actions =
        ((screen['activeItems'] as List).first as Map)['concludeActions']
            as List;
    expect(actions, hasLength(1));
    expect((actions.first as Map)['label'], 'Solicitar correção de Material B');

    for (final status in ['APROVADO', 'REPROVADO']) {
      final denied = await call(
        'POST',
        '/api/v1/reviews/$reviewId/concluir',
        token: avaliador,
        body: {'status': status, 'notes': 'Justificativa válida.'},
      );
      expect(denied.statusCode, 403, reason: status);
    }
    // Revisão continua em andamento após as recusas.
    expect(materials.findById(b.materialId)!.currentStatus, 'EM_REVISAO');

    for (final notes in ['', '   ']) {
      final invalid = await call(
        'POST',
        '/api/v1/reviews/$reviewId/concluir',
        token: avaliador,
        body: {'status': 'CORRECAO_SOLICITADA', 'notes': notes},
      );
      expect(invalid.statusCode, 400, reason: 'justificativa vazia');
    }
    final notConclusion = await call(
      'POST',
      '/api/v1/reviews/$reviewId/concluir',
      token: avaliador,
      body: {'status': 'EM_ANDAMENTO', 'notes': 'Segue.'},
    );
    expect(notConclusion.statusCode, 400);

    final corrected = await call(
      'POST',
      '/api/v1/reviews/$reviewId/concluir',
      token: avaliador,
      body: {
        'status': 'CORRECAO_SOLICITADA',
        'notes': 'Faltam descrições nas figuras.',
      },
    );
    expect(corrected.statusCode, 200);
    expect(
      materials.findById(b.materialId)!.currentStatus,
      'CORRECAO_SOLICITADA',
    );
  });

  test('fluxo completo: aprovar publica, reprovar reprova', () async {
    final a = addMaterial('Material A');
    final f = addMaterial('Material F');
    final revisora = await tokenFor('revisora');

    Future<int> start(int versionId) async {
      final response = await call(
        'POST',
        '/api/v1/reviews/iniciar',
        token: revisora,
        body: {'materialVersionId': versionId},
      );
      expect(response.statusCode, 201);
      return ((await jsonBody(response))['review'] as Map)['id'] as int;
    }

    final reviewA = await start(a.versionId);
    // Sem justificativa nem aprovar sai.
    expect(
      (await call(
        'POST',
        '/api/v1/reviews/$reviewA/concluir',
        token: revisora,
        body: {'status': 'APROVADO', 'notes': ''},
      )).statusCode,
      400,
    );
    final approved = await call(
      'POST',
      '/api/v1/reviews/$reviewA/concluir',
      token: revisora,
      body: {'status': 'APROVADO', 'notes': 'Descrições conferidas.'},
    );
    expect(approved.statusCode, 200);
    expect((await jsonBody(approved))['message'], contains('publicado'));
    expect(materials.findById(a.materialId)!.currentStatus, 'PUBLICADO');

    final reviewF = await start(f.versionId);
    final rejected = await call(
      'POST',
      '/api/v1/reviews/$reviewF/concluir',
      token: revisora,
      body: {'status': 'REPROVADO', 'notes': 'Texto ilegível no OCR.'},
    );
    expect(rejected.statusCode, 200);
    expect(materials.findById(f.materialId)!.currentStatus, 'REPROVADO');

    // Histórico na tela, nada em andamento nem na fila.
    final screen = await screenData(revisora);
    expect(screen['queueItems'], isEmpty);
    expect(screen['activeItems'], isEmpty);
    final history = screen['items'] as List;
    expect(history.map((i) => (i as Map)['title']).toSet(), {
      'Material A',
      'Material F',
    });
    expect(history.map((i) => (i as Map)['comment']).toSet(), {
      'Descrições conferidas.',
      'Texto ilegível no OCR.',
    });
  });
  test('iniciar: só a versão PROCESSADO_BOT mais recente', () async {
    final a = addMaterial('Material A');
    final newerBotId = addBotVersion(a.materialId, 'v3');
    final revisora = await tokenFor('revisora');

    Future<Response> start(int versionId) => call(
      'POST',
      '/api/v1/reviews/iniciar',
      token: revisora,
      body: {'materialVersionId': versionId},
    );

    // ORIGINAL nunca entra em revisão.
    final original = await start(a.originalVersionId);
    expect(original.statusCode, 409);
    expect(
      (await jsonBody(original))['message'],
      contains('versão processada mais recente'),
    );
    // PROCESSADO_BOT antigo também não: o Core já reprocessou.
    final olderBot = await start(a.versionId);
    expect(olderBot.statusCode, 409);
    expect(
      (await jsonBody(olderBot))['message'],
      contains('versão processada mais recente'),
    );
    expect(materials.findById(a.materialId)!.currentStatus, 'PROCESSADO');

    // A fila aponta a versão nova, e ela inicia.
    final queue =
        (await jsonBody(
              await call('GET', '/api/v1/reviews/fila', token: revisora),
            ))['queue']
            as List;
    expect(queue, hasLength(1));
    expect((queue.first as Map)['materialVersionId'], newerBotId);
    expect((await start(newerBotId)).statusCode, 201);
    expect(materials.findById(a.materialId)!.currentStatus, 'EM_REVISAO');
  });

  test('revisão ativa em outra versão barra fila e novo início', () async {
    final a = addMaterial('Material A');
    final revisora = await tokenFor('revisora');

    Future<Response> start(int versionId) => call(
      'POST',
      '/api/v1/reviews/iniciar',
      token: revisora,
      body: {'materialVersionId': versionId},
    );

    expect((await start(a.versionId)).statusCode, 201);
    // Core reprocessa durante a revisão: versão nova + PROCESSADO.
    final newerBotId = addBotVersion(a.materialId, 'v3');
    materials.update(a.materialId, currentStatus: 'PROCESSADO');

    // Não volta para a fila com revisão ativa na versão antiga...
    final queue =
        (await jsonBody(
              await call('GET', '/api/v1/reviews/fila', token: revisora),
            ))['queue']
            as List;
    expect(queue, isEmpty);
    final screen = await screenData(revisora);
    expect(screen['queueItems'], isEmpty);
    expect(screen['activeItems'] as List, hasLength(1));

    // ...nem inicia revisão paralela na versão nova ou na antiga.
    for (final versionId in [newerBotId, a.versionId]) {
      final response = await start(versionId);
      expect(response.statusCode, 409, reason: 'versão $versionId');
      expect(
        (await jsonBody(response))['message'],
        contains('Já existe uma revisão em andamento para este material'),
      );
    }
    expect(
      (await screenData(revisora))['activeItems'] as List,
      hasLength(1),
      reason: 'continua uma única revisão ativa',
    );
  });

  test('visualizador e avaliador sem ação: sem campo de justificativa, '
      'com texto honesto', () async {
    final a = addMaterial('Material A');
    final revisora = await tokenFor('revisora');
    expect(
      (await call(
        'POST',
        '/api/v1/reviews/iniciar',
        token: revisora,
        body: {'materialVersionId': a.versionId},
      )).statusCode,
      201,
    );
    // Outro material na fila: existe, mas o visualizador não o vê.
    addMaterial('Material B');

    // Professor (só visualizar): acompanha a revisão em andamento,
    // sem ações, sem campo, sem fingir que a fila está vazia.
    final professor = await tokenFor('professor');
    final professorScreen = await screenData(professor);
    expect(professorScreen['canEvaluateState'], 'none');
    expect(professorScreen['canConcludeState'], 'none');
    expect(professorScreen['queueItems'], isEmpty);
    final professorActive = professorScreen['activeItems'] as List;
    expect(professorActive, hasLength(1));
    expect((professorActive.first as Map)['concludeActions'], isEmpty);

    // Avaliador (avaliar sem aprovar, revisão de outra pessoa):
    // vê a fila, mas não conclui a revisão alheia nem vê o campo.
    final avaliador = await tokenFor('avaliador');
    final avaliadorScreen = await screenData(avaliador);
    expect(avaliadorScreen['canEvaluateState'], 'ready');
    expect(avaliadorScreen['queueItems'] as List, hasLength(1));
    expect(avaliadorScreen['canConcludeState'], 'none');
    expect(avaliadorScreen['concludeNoticeState'], 'ready');
    expect(
      avaliadorScreen['concludeNotice'],
      contains('revisões em andamento são de outro revisor'),
    );
    expect(
      ((avaliadorScreen['activeItems'] as List).first
          as Map)['concludeActions'],
      isEmpty,
    );

    // Quem conclui vê o campo (canConcludeState ready).
    final revisoraScreen = await screenData(revisora);
    expect(revisoraScreen['canConcludeState'], 'ready');
    expect(revisoraScreen['concludeNoticeState'], 'none');
  });

  test('visualizador sem revisões: vazio honesto, fila oculta', () async {
    addMaterial('Material A');
    final professor = await tokenFor('professor');
    final screen = await screenData(professor);
    expect(screen['state'], 'empty');
    expect(
      screen['emptyMessage'],
      contains('só aparece para quem tem permissão para avaliar'),
    );
    expect(screen['emptyMessage'], isNot(contains('Não há materiais')));
  });

  // Reprocessamento durante a revisão: nenhuma decisão sobre a
  // versão antiga pode decidir a versão nova.
  for (final decision in ['APROVADO', 'REPROVADO', 'CORRECAO_SOLICITADA']) {
    test(
      'reprocessar durante revisão + concluir $decision: encerra '
      'SUPERADA, material PROCESSADO, versão nova na fila e inicia',
      () async {
        final a = addMaterial('Material A');
        final revisora = await tokenFor('revisora');
        final started = await call(
          'POST',
          '/api/v1/reviews/iniciar',
          token: revisora,
          body: {'materialVersionId': a.versionId},
        );
        expect(started.statusCode, 201);
        final reviewId = ((await jsonBody(started))['review'] as Map)['id'];

        // Core reprocessa durante a revisão: versão nova + PROCESSADO.
        final newerBotId = addBotVersion(a.materialId, 'v3');
        materials.update(a.materialId, currentStatus: 'PROCESSADO');

        // Tela avisa a superação e não oferece conclusão normal:
        // só encerrar a revisão superada, sem campo de justificativa.
        final screen = await screenData(revisora);
        expect(screen['queueItems'], isEmpty, reason: 'revisão ativa barra');
        expect(screen['canConcludeState'], 'none');
        final active = (screen['activeItems'] as List).single as Map;
        expect(active['statusLabel'], 'Revisão superada');
        expect(active['subtitle'], contains('superada por reprocessamento'));
        expect(active['supersededNoticeState'], 'ready');
        expect(active['supersededNotice'], contains('não publica nem reprova'));
        final actions = active['concludeActions'] as List;
        expect(actions, hasLength(1));
        expect(
          (actions.single as Map)['label'],
          'Encerrar revisão superada de Material A',
        );
        expect(
          (actions.single as Map)['endpoint'],
          '/api/v1/reviews/concluir?reviewId=$reviewId&status=SUPERADA',
        );

        // Concluir com a decisão normal não a aplica à versão nova.
        final concluded = await call(
          'POST',
          '/api/v1/reviews/$reviewId/concluir',
          token: revisora,
          body: {
            'status': decision,
            'notes': 'Justificativa da versão antiga.',
          },
        );
        expect(concluded.statusCode, 200, reason: decision);
        final concludedBody = await jsonBody(concluded);
        expect(concludedBody['message'], contains('encerrada como superada'));
        expect(concludedBody['message'], contains('não foi publicado'));
        final review = concludedBody['review'] as Map;
        expect(review['status'], 'SUPERADA');
        expect(review['superseded'], isTrue);
        expect(
          review['generalNotes'],
          contains('Justificativa registrada: Justificativa da versão antiga.'),
        );
        // Nem PUBLICADO, nem REPROVADO, nem CORRECAO_SOLICITADA.
        expect(materials.findById(a.materialId)!.currentStatus, 'PROCESSADO');

        // Versão nova na fila, histórico marca Superada, e inicia.
        final queue =
            (await jsonBody(
                  await call('GET', '/api/v1/reviews/fila', token: revisora),
                ))['queue']
                as List;
        expect(queue, hasLength(1));
        expect((queue.single as Map)['materialVersionId'], newerBotId);
        final after = await screenData(revisora);
        expect(after['activeItems'], isEmpty);
        final history = (after['items'] as List).single as Map;
        expect(history['statusLabel'], 'Superada');
        expect(history['comment'], contains('encerrada como superada'));
        expect(
          (await call(
            'POST',
            '/api/v1/reviews/iniciar',
            token: revisora,
            body: {'materialVersionId': newerBotId},
          )).statusCode,
          201,
        );
        expect(materials.findById(a.materialId)!.currentStatus, 'EM_REVISAO');
      },
    );
  }

  test('encerrar SUPERADA sem justificativa libera a versão nova; '
      'SUPERADA sem reprocessamento é conflito', () async {
    final a = addMaterial('Material A');
    final b = addMaterial('Material B');
    final revisora = await tokenFor('revisora');

    Future<int> start(int versionId) async {
      final response = await call(
        'POST',
        '/api/v1/reviews/iniciar',
        token: revisora,
        body: {'materialVersionId': versionId},
      );
      expect(response.statusCode, 201);
      return ((await jsonBody(response))['review'] as Map)['id'] as int;
    }

    // Sem reprocessamento, SUPERADA não pula a decisão.
    final reviewB = await start(b.versionId);
    final premature = await call(
      'POST',
      '/api/v1/reviews/$reviewB/concluir',
      token: revisora,
      body: {'status': 'SUPERADA'},
    );
    expect(premature.statusCode, 409);
    expect(
      (await jsonBody(premature))['message'],
      contains('não está superada'),
    );
    expect(materials.findById(b.materialId)!.currentStatus, 'EM_REVISAO');
    // Conclui B normalmente para não barrar a fila de A.
    expect(
      (await call(
        'POST',
        '/api/v1/reviews/$reviewB/concluir',
        token: revisora,
        body: {'status': 'REPROVADO', 'notes': 'OCR ilegível.'},
      )).statusCode,
      200,
    );

    // Com reprocessamento, encerrar superada dispensa justificativa
    // e devolve o material PROCESSADO com a versão nova na fila.
    final reviewA = await start(a.versionId);
    final newerBotId = addBotVersion(a.materialId, 'v3');
    materials.update(a.materialId, currentStatus: 'PROCESSADO');
    final closed = await call(
      'POST',
      '/api/v1/reviews/$reviewA/concluir',
      token: revisora,
      body: {'status': 'SUPERADA'},
    );
    expect(closed.statusCode, 200);
    final closedBody = await jsonBody(closed);
    expect((closedBody['review'] as Map)['status'], 'SUPERADA');
    expect(materials.findById(a.materialId)!.currentStatus, 'PROCESSADO');
    final queue =
        (await jsonBody(
              await call('GET', '/api/v1/reviews/fila', token: revisora),
            ))['queue']
            as List;
    expect(queue, hasLength(1));
    expect((queue.single as Map)['materialVersionId'], newerBotId);
  });
}
