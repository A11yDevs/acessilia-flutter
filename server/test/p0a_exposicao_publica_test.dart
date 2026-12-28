import 'dart:convert';
import 'dart:io';

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa 1 (P0a) — fechar a exposição pública:
///
/// * `GET /materials/<id>/processed` com o mesmo gate do TTS (sessão
///   + escopo do material), 401 antes de validar id/existência;
/// * preferências só do próprio usuário autenticado (anônimo 401,
///   `userId` alheio 403 — sem IDOR);
/// * webhook do Core fail-closed: sem `SDUI_WEBHOOK_TOKEN` recusa
///   tudo; com token, exige o Bearer exato;
/// * sem o bloco do token de serviço: a sessão do usuário basta nas
///   rotas que antes exigiam os dois.
void main() {
  late AcessiliaDatabase database;
  late Handler handler; // sem token de webhook configurado
  late Handler handlerComWebhook; // com token de webhook
  late MaterialRepository materials;
  late int materialId;
  late int adminId;
  late int alunoId;
  late String adminToken;
  late String alunoToken;

  const webhookSecret = 'segredo-webhook-p0a';

  Map<String, String> auth(String token) => {'authorization': 'Bearer $token'};

  Future<String> login(Handler h, String email) async {
    final response = await h(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/auth/login'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'email': email, 'password': 'Temp@123456'}),
      ),
    );
    expect(response.statusCode, 200, reason: 'login de $email');
    final body = jsonDecode(await response.readAsString()) as Map;
    return body['token'] as String;
  }

  Handler build({required String webhookToken}) {
    final sessions = SessionManager(database.db);
    return buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
        webhookToken: webhookToken,
      ).call,
      users: UserRepository(database.db),
      sessions: sessions,
    );
  }

  setUp(() async {
    database = AcessiliaDatabase.inMemory();
    materials = MaterialRepository(database.db);
    database.db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, status) VALUES (1, 'DISC_P0A', 'Disciplina P0a', 60, 'ACTIVE')",
    );
    final subjectId = database.db.lastInsertRowId;
    adminId =
        database.db
                .select(
                  "SELECT id FROM users WHERE email = 'admin@acessilia.ufg.br'",
                )
                .first['id']
            as int;
    alunoId =
        database.db
                .select(
                  "SELECT id FROM users WHERE email = 'lucas.aluno@acessilia.ufg.br'",
                )
                .first['id']
            as int;
    // Material sem turma e sem publicação: fora do escopo do aluno.
    materialId = materials
        .create(
          subjectId: subjectId,
          teacherUserId: adminId,
          title: 'Material P0a',
          description: '<p>Conteúdo sigiloso do material.</p>',
          category: 'APOSTILA',
        )
        .id;
    // Versão processada apontando para arquivo local legível.
    final name =
        'accessible_p0a-processed-$materialId-'
        '${DateTime.now().microsecondsSinceEpoch}.html';
    final file = File('uploads/$name');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '<html lang="pt-BR"><body><h1>Capítulo sigiloso</h1>'
      '<p>Texto processado que não é público.</p></body></html>',
    );
    addTearDown(() {
      if (file.existsSync()) file.deleteSync();
    });
    materials.createVersion(
      materialId: materialId,
      storageKey: 'processed/$materialId.html',
      storagePath: '/uploads/$name',
      originalFilename: 'processado.html',
      mimeType: 'text/html',
      fileSizeBytes: file.lengthSync(),
      sha256Hash: 'p0a',
      versionType: 'PROCESSADO_BOT',
      uploadedByUserId: adminId,
    );
    // '' desliga o token mesmo se o ambiente tiver SDUI_WEBHOOK_TOKEN.
    handler = build(webhookToken: '');
    handlerComWebhook = build(webhookToken: webhookSecret);
    adminToken = await login(handler, 'admin@acessilia.ufg.br');
    alunoToken = await login(handler, 'lucas.aluno@acessilia.ufg.br');
  });

  tearDown(() => database.close());

  group('GET /materials/<id>/processed', () {
    test('anônimo recebe 401 sem vazar conteúdo nem existência', () async {
      for (final id in ['$materialId', '999999', 'abc']) {
        final response = await handler(
          Request(
            'GET',
            Uri.parse('http://localhost/api/v1/materials/$id/processed'),
          ),
        );
        expect(response.statusCode, 401, reason: id);
        final body = await response.readAsString();
        expect(body, isNot(contains('sigiloso')), reason: id);
      }
    });

    test('aluno fora do escopo recebe 403', () async {
      final response = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/materials/$materialId/processed'),
          headers: auth(alunoToken),
        ),
      );
      expect(response.statusCode, 403);
      expect(await response.readAsString(), isNot(contains('sigiloso')));
    });

    test('usuário com acesso recebe o HTML processado', () async {
      final response = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/materials/$materialId/processed'),
          headers: auth(adminToken),
        ),
      );
      expect(response.statusCode, 200);
      final body = jsonDecode(await response.readAsString()) as Map;
      expect(body['html'], contains('Texto processado que não é público.'));
    });
  });

  group('/usuarios/preferencias', () {
    test('anônimo não lê nem escreve, mesmo informando userId', () async {
      final get = await handler(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/api/v1/usuarios/preferencias?userId=$adminId',
          ),
        ),
      );
      expect(get.statusCode, 401);

      final post = await handler(
        Request(
          'POST',
          Uri.parse(
            'http://localhost/api/v1/usuarios/preferencias?userId=$adminId',
          ),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'contrastMode': 'high', 'fontSize': 28}),
        ),
      );
      expect(post.statusCode, 401);
      // Nada foi gravado para o admin.
      expect(
        UserRepository(database.db).getPreferences(adminId)['contrastMode'],
        'normal',
      );
    });

    test('userId alheio é 403 no GET e no POST (query e corpo)', () async {
      final get = await handler(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/api/v1/usuarios/preferencias?userId=$adminId',
          ),
          headers: auth(alunoToken),
        ),
      );
      expect(get.statusCode, 403);

      for (final uri in [
        'http://localhost/api/v1/usuarios/preferencias?userId=$adminId',
        'http://localhost/api/v1/usuarios/preferencias',
      ]) {
        final post = await handler(
          Request(
            'POST',
            Uri.parse(uri),
            headers: {'content-type': 'application/json', ...auth(alunoToken)},
            body: jsonEncode({
              'userId': adminId,
              'contrastMode': 'high',
              'fontSize': 28,
            }),
          ),
        );
        expect(post.statusCode, 403, reason: uri);
      }
      expect(
        UserRepository(database.db).getPreferences(adminId)['contrastMode'],
        'normal',
      );
    });

    test('próprio usuário lê e grava, com ou sem o próprio userId', () async {
      final post = await handler(
        Request(
          'POST',
          Uri.parse(
            'http://localhost/api/v1/usuarios/preferencias?userId=$alunoId',
          ),
          headers: {'content-type': 'application/json', ...auth(alunoToken)},
          body: jsonEncode({'contrastMode': 'high', 'fontSize': 20}),
        ),
      );
      expect(post.statusCode, 200);

      final get = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/usuarios/preferencias'),
          headers: auth(alunoToken),
        ),
      );
      expect(get.statusCode, 200);
      final prefs = jsonDecode(await get.readAsString()) as Map;
      expect(prefs['contrastMode'], 'high');
      expect(prefs['fontSize'], 20);
    });
  });

  group('POST /webhooks/bot-acess', () {
    void seedJob() {
      final versionId = database.db.select(
        'SELECT id FROM material_versions WHERE material_id = ? '
        "AND version_type = 'PROCESSADO_BOT'",
        [materialId],
      ).first['id'];
      database.db.execute(
        'INSERT INTO processing_jobs '
        '(idempotency_key, material_version_id, provider, external_job_id, status) '
        "VALUES ('p0a-job-key', ?, 'bot-acess', 'p0a-job-1', 'PENDING')",
        [versionId],
      );
    }

    String jobStatus() =>
        database.db
                .select(
                  "SELECT status FROM processing_jobs WHERE external_job_id = 'p0a-job-1'",
                )
                .first['status']
            as String;

    Future<Response> webhook(
      Handler h, {
      String? bearer,
      Map<String, Object?>? body,
    }) async => h(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/webhooks/bot-acess'),
        headers: {
          'content-type': 'application/json',
          if (bearer != null) 'authorization': 'Bearer $bearer',
        },
        body: jsonEncode(
          body ??
              {
                'externalJobId': 'p0a-job-1',
                'status': 'COMPLETED',
                'processedContent': '<p>conteúdo injetado</p>',
              },
        ),
      ),
    );

    test('sem token configurado recusa tudo (fail-closed)', () async {
      seedJob();
      expect((await webhook(handler)).statusCode, 401);
      expect((await webhook(handler, bearer: 'qualquer')).statusCode, 401);
      expect((await webhook(handler, bearer: webhookSecret)).statusCode, 401);
      // O job não foi concluído nem ganhou conteúdo injetado.
      expect(jobStatus(), 'PENDING');
    });

    test('com token configurado exige o Bearer exato', () async {
      seedJob();
      expect((await webhook(handlerComWebhook)).statusCode, 401);
      expect(
        (await webhook(handlerComWebhook, bearer: 'errado')).statusCode,
        401,
      );
      expect(jobStatus(), 'PENDING');

      final ok = await webhook(handlerComWebhook, bearer: webhookSecret);
      expect(ok.statusCode, 200);
    });
  });

  group('sessão basta, sem token de serviço', () {
    test('rota admin responde com a sessão do admin', () async {
      final response = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/admin/institutions'),
          headers: auth(adminToken),
        ),
      );
      expect(response.statusCode, 200);
    });

    test('SSE exige sessão e abre para usuário logado', () async {
      final anon = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/notifications/stream'),
        ),
      );
      expect(anon.statusCode, 401);

      final logged = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/notifications/stream'),
          headers: auth(alunoToken),
        ),
      );
      expect(logged.statusCode, 200);
      final first = await logged.read().first;
      expect(utf8.decode(first), contains('CONNECTED'));
    });
  });
}
