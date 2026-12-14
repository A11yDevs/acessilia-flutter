import 'dart:convert';

import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// Insere o mínimo de linhas FK-dependentes para criar um
/// `processing_jobs` com `external_job_id = 'job-demo-1'` e retorna o id do job.
int _seedProcessingJob(Database db) {
  db.execute(
    "INSERT INTO institutions (code, name, status) VALUES ('IFG', 'Instituto Federal de Goiias', 'ACTIVE')",
  );
  final institutionId = db.lastInsertRowId;
  db.execute(
    "INSERT INTO campuses (institution_id, code, name, city, state, status) VALUES ($institutionId, 'CAMPUS', 'Campus', 'Goiânia', 'GO', 'ACTIVE')",
  );
  final campusId = db.lastInsertRowId;
  db.execute(
    "INSERT INTO departments (campus_id, code, name, status) VALUES ($campusId, 'DEP', 'Departamento', 'ACTIVE')",
  );
  final departmentId = db.lastInsertRowId;
  db.execute(
    "INSERT INTO courses (department_id, code, name, modality, duration_semesters, status) VALUES ($departmentId, 'CURSO', 'Curso', 'PRESENCIAL', 8, 'ACTIVE')",
  );
  final courseId = db.lastInsertRowId;
  db.execute(
    "INSERT INTO subjects (department_id, code, name, workload_hours, status) VALUES ($departmentId, 'DISC_WEBHOOK', 'Disciplina Webhook', 60, 'ACTIVE')",
  );
  final subjectId = db.lastInsertRowId;
  db.execute(
    "INSERT INTO academic_periods (institution_id, code, start_date, end_date, is_active) VALUES ($institutionId, '2025.1', '2025-01-01', '2025-06-30', 1)",
  );
  final periodId = db.lastInsertRowId;
  db.execute(
    "INSERT INTO classes (course_id, subject_id, academic_period_id, code, status) VALUES ($courseId, $subjectId, $periodId, 'TURMA', 'ACTIVE')",
  );
  final classId = db.lastInsertRowId;
  // Use a distinct email from the seeded demo users to avoid UNIQUE conflicts.
  db.execute(
    "INSERT INTO users (name, email, password_hash, status) VALUES ('Professor Webhook', 'prof.webhook@ifg.edu.br', 'hash', 'ACTIVE')",
  );
  final teacherId = db.lastInsertRowId;
  db.execute(
    "INSERT INTO materials (subject_id, class_id, teacher_user_id, title, category, current_status) VALUES ($subjectId, $classId, $teacherId, 'Material de Teste', 'APOSTILA', 'ENVIADO')",
  );
  final materialId = db.lastInsertRowId;
  db.execute(
    "INSERT INTO material_versions (material_id, version_number, storage_provider, storage_key, storage_path, original_filename, mime_type, file_size_bytes, sha256_hash, version_type, uploaded_by_user_id) VALUES ($materialId, 1, 'LOCAL_DISK', 'key', 'path', 'original.pdf', 'application/pdf', 100, 'abc', 'ORIGINAL', $teacherId)",
  );
  final versionId = db.lastInsertRowId;
  db.execute(
    "INSERT INTO processing_jobs (idempotency_key, material_version_id, provider, external_job_id, status) VALUES ('job-demo-1-key', $versionId, 'bot-acess', 'job-demo-1', 'PENDING')",
  );
  return db.lastInsertRowId;
}

void main() {
  AcessiliaDatabase? database;
  late Handler handler;
  late MaterialRepository materials;

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    materials = MaterialRepository(database!.db);
    // Seed a subject for materials (departmentId=1 from seed)
    database!.db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, status) VALUES (1, 'DISC', 'Disciplina', 60, 'ACTIVE')",
    );
    final subjectId = database!.db.lastInsertRowId;
    // Seed a material for tests (teacherUserId=2 from seed)
    materials.create(
      subjectId: subjectId,
      teacherUserId: 2,
      title: 'Material de Teste',
      description: '<p>Conteúdo do material para teste.</p>',
      category: 'APOSTILA',
    );
    handler = createSduiRouter(
      database: database,
    ).call;
  });

  tearDown(() {
    database?.close();
  });

  test('GET /health returns 200 ok', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/health')),
    );
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['status'], 'ok');
    expect(body['service'], 'acessilia-rfw-server');
  });

  test('GET /api/v1/screens/home returns valid RFW payload', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/screens/home')),
    );
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['screenId'], 'home');
    expect(body['title'], 'Acessilia');
    expect(body['rfwtxt'], contains('Entrar na sua conta'));
  });

  test('GET /api/v1/screens/unknown returns 404', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/screens/unknown')),
    );
    expect(response.statusCode, 404);
  });

  test('POST /api/v1/actions/submit validates required fields', () async {
    final invalidResponse = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: jsonEncode(<String, dynamic>{'name': '', 'message': ''}),
      ),
    );
    expect(invalidResponse.statusCode, 422);

    final validResponse = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: jsonEncode(<String, dynamic>{
          'name': 'Ana',
          'message': 'Ótima experiência!',
        }),
      ),
    );
    expect(validResponse.statusCode, 200);
    final body =
        jsonDecode(await validResponse.readAsString()) as Map<String, dynamic>;
    expect(body['ok'], isTrue);
    expect(body['message'], contains('Obrigado, Ana!'));
  });

  test('GET and POST /api/v1/usuarios/preferencias', () async {
    final postResponse = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/usuarios/preferencias?userId=1'),
        body: jsonEncode(<String, dynamic>{
          'contrastMode': 'high',
          'fontSize': 20,
          'dyslexiaFont': true,
        }),
      ),
    );
    expect(postResponse.statusCode, 200);

    final getResponse = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/usuarios/preferencias?userId=1')),
    );
    expect(getResponse.statusCode, 200);
    final prefs =
        jsonDecode(await getResponse.readAsString()) as Map<String, dynamic>;
    expect(prefs['contrastMode'], 'high');
    expect(prefs['fontSize'], 20);
    expect(prefs['dyslexiaFont'], isTrue);
  });

  test('GET /api/v1/materials and /tts/chunks', () async {
    // Material is seeded in setUp (id=1)
    final listResponse = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/materials')),
    );
    expect(listResponse.statusCode, 200);

    final chunksResponse = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/materials/1/tts/chunks')),
    );
    expect(chunksResponse.statusCode, 200);
    final body =
        jsonDecode(await chunksResponse.readAsString()) as Map<String, dynamic>;
    expect(body['materialId'], 1);
    // No processed version exists, so chunks will be empty
    expect(body['totalChunks'], 0);
    expect(body['voices'], contains('pt_BR-faber-medium'));
  });

  test('POST /api/v1/webhooks/bot-acess completes job idempotently', () async {
    // Pré-condição: o job de processamento já existe no banco local.
    _seedProcessingJob(database!.db);

    final first = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/webhooks/bot-acess'),
        body: jsonEncode(<String, dynamic>{
          'externalJobId': 'job-demo-1',
          'status': 'COMPLETED',
        }),
      ),
    );
    expect(first.statusCode, 200);

    final second = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/webhooks/bot-acess'),
        body: jsonEncode(<String, dynamic>{
          'externalJobId': 'job-demo-1',
          'status': 'COMPLETED',
        }),
      ),
    );
    expect(second.statusCode, 200);
    final body =
        jsonDecode(await second.readAsString()) as Map<String, dynamic>;
    expect(body['message'], contains('já concluído anteriormente'));
  });

  test('POST /api/v1/actions/login returns 401 for invalid email', () async {
    final invalid = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/login'),
        body: jsonEncode(<String, dynamic>{
          'email': 'nonexistent@acessilia.ufg.br',
          'password': 'any',
        }),
      ),
    );
    expect(invalid.statusCode, 401);
    final body = jsonDecode(await invalid.readAsString());
    expect(body['ok'], isFalse);
    expect(body['message'], contains('E-mail ou senha inválidos.'));
  });

  test('POST /api/v1/actions/login returns 401 for wrong password', () async {
    final invalid = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/login'),
        body: jsonEncode(<String, dynamic>{
          'email': 'admin@acessilia.ufg.br',
          'password': 'wrong-password',
        }),
      ),
    );
    expect(invalid.statusCode, 401);
    final body = jsonDecode(await invalid.readAsString());
    expect(body['ok'], isFalse);
    expect(body['message'], contains('E-mail ou senha inválidos.'));
  });

  test('POST /api/v1/actions/login validates credentials without echoing password', () async {
    final valid = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/login'),
        body: jsonEncode(<String, dynamic>{
          'email': 'admin@acessilia.ufg.br',
          'password': 'Temp@123456',
        }),
      ),
    );
    expect(valid.statusCode, 200);
    final body = jsonDecode(await valid.readAsString()) as Map<String, dynamic>;
    expect(body['ok'], isTrue);
    expect(body['email'], 'admin@acessilia.ufg.br');
    expect(body.containsKey('password'), isFalse);
    expect(jsonEncode(body), isNot(contains('Temp@123456')));
  });

  test('POST /api/v1/actions/submit does not echo sensitive fields', () async {
    final response = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: jsonEncode(<String, dynamic>{
          'name': 'Ana',
          'message': 'Ótimo!',
          'password': 'segredo123',
        }),
      ),
    );
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    final received = body['received'] as Map<String, dynamic>;
    expect(received.containsKey('password'), isFalse);
    expect(received['name'], 'Ana');
  });

  test('invalid JSON and wrong field types return clean errors', () async {
    final invalidJson = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: '{invalid',
      ),
    );
    expect(invalidJson.statusCode, 400);

    final wrongType = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: jsonEncode(<String, dynamic>{'name': 42, 'message': <String>[]}),
      ),
    );
    expect(wrongType.statusCode, 422);

    final wrongWebhookType = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/webhooks/bot-acess'),
        body: jsonEncode(<String, dynamic>{'externalJobId': 1, 'status': true}),
      ),
    );
    expect(wrongWebhookType.statusCode, 400);
  });

  test('TTS chunks validate the material id', () async {
    final invalid = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/materials/abc/tts/chunks'),
      ),
    );
    expect(invalid.statusCode, 400);

    final missing = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/materials/999/tts/chunks'),
      ),
    );
    expect(missing.statusCode, 404);
  });

  test('SSE stream starts with a CONNECTED event', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/notifications/stream')),
    );
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], contains('text/event-stream'));
    final stream = response.read();
    final firstLine = await stream.first;
    expect(utf8.decode(firstLine), contains('CONNECTED'));
  });

  test('tokens protect preferences, SSE and webhook when configured', () async {
    final secured = createSduiRouter(
      apiToken: 'api-secret',
      webhookToken: 'webhook-secret',
    ).call;

    final prefs = await secured(
      Request('GET', Uri.parse('http://localhost/api/v1/usuarios/preferencias')),
    );
    expect(prefs.statusCode, 401);

    final authorizedPrefs = await secured(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/usuarios/preferencias?userId=1'),
        headers: <String, String>{'authorization': 'Bearer api-secret'},
      ),
    );
    expect(authorizedPrefs.statusCode, 200);

    final stream = await secured(
      Request('GET', Uri.parse('http://localhost/api/v1/notifications/stream')),
    );
    expect(stream.statusCode, 401);

    final webhook = await secured(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/webhooks/bot-acess'),
        body: jsonEncode(<String, dynamic>{
          'externalJobId': 'job-demo-1',
          'status': 'FAILED',
        }),
      ),
    );
    expect(webhook.statusCode, 401);
  });

  test('errorHandlerMiddleware converts exceptions into JSON 500', () async {
    final secured = const Pipeline()
        .addMiddleware(errorHandlerMiddleware())
        .addHandler((Request request) => throw StateError('boom'));
    final response = await secured(
      Request('GET', Uri.parse('http://localhost/health')),
    );
    expect(response.statusCode, 500);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['error'], 'Erro interno do servidor.');
  });
}
