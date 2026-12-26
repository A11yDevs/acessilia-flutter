import 'package:acessilia_sdui_server/src/auth/middleware.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Regressão 25/12/2026: upload do Professor dava HTTP 500
/// (subjects.teacher_user_id inexistente).
void main() {
  late AcessiliaDatabase database;
  late Handler handler;

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    handler = createSduiRouter(database: database).call;
  });
  tearDown(() => database.close());

  Map<String, Object> ctx(String email, String role) {
    final row = database.db
        .select('SELECT id, name FROM users WHERE email = ?', [email]).first;
    return <String, Object>{
      AcessiliaContext.identity: AuthIdentity(
        user: AppUser(
          id: row['id'] as int,
          name: row['name'] as String,
          email: email,
          status: 'ACTIVE',
          passwordHash: 'x',
          roles: <String>[role],
          permissions: const <String>['materiais.enviar'],
        ),
        session: SessionInfo(
          id: 's',
          userId: row['id'] as int,
          csrfToken: 'c',
          isBearer: true,
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        ),
      ),
    };
  }

  Request upload(Map<String, Object> context, int subjectId) {
    const boundary = '----testboundary';
    final body = StringBuffer()
      ..write('--$boundary\r\nContent-Disposition: form-data; name="title"\r\n\r\nTeste OCR\r\n')
      ..write('--$boundary\r\nContent-Disposition: form-data; name="subjectId"\r\n\r\n$subjectId\r\n')
      ..write('--$boundary\r\nContent-Disposition: form-data; name="category"\r\n\r\nOUTRO\r\n')
      ..write('--$boundary\r\nContent-Disposition: form-data; name="file"; filename="a.pdf"\r\nContent-Type: application/pdf\r\n\r\n%PDF-1.4 fake\r\n')
      ..write('--$boundary--\r\n');
    return Request(
      'POST',
      Uri.parse('http://localhost/api/v1/materials'),
      body: body.toString(),
      headers: const <String, String>{
        'content-type': 'multipart/form-data; boundary=$boundary',
      },
      context: context,
    );
  }

  test('professor demo tem disciplina vinculada e upload retorna 201',
      () async {
    final prof = ctx('carlos.professor@acessilia.ufg.br', 'PROFESSOR');
    final res = await handler(upload(prof, database.db.select("SELECT id FROM subjects WHERE code = 'ACESS101'").first['id'] as int));
    expect(res.statusCode, 201,
        reason: await res.readAsString());
  });

  test('disciplina inexistente retorna 400, nunca 500', () async {
    final prof = ctx('carlos.professor@acessilia.ufg.br', 'PROFESSOR');
    final res = await handler(upload(prof, 9999));
    expect(res.statusCode, 400);
  });

  test('professor sem vínculo com a disciplina retorna 403', () async {
    database.db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, status) VALUES (1, 'OUTRA', 'Outra', 60, 'ACTIVE')",
    );
    final id = database.db.lastInsertRowId;
    final prof = ctx('carlos.professor@acessilia.ufg.br', 'PROFESSOR');
    final res = await handler(upload(prof, id));
    expect(res.statusCode, 403);
  });

  test('upload-subjects lista a disciplina do professor', () async {
    final prof = ctx('carlos.professor@acessilia.ufg.br', 'PROFESSOR');
    final res = await handler(Request(
      'GET',
      Uri.parse('http://localhost/api/v1/materials/upload-subjects'),
      context: prof,
    ));
    expect(res.statusCode, 200);
    final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
    final subjects = body['subjects'] as List<dynamic>;
    expect(subjects, hasLength(1));
    expect((subjects.first as Map)['code'], 'ACESS101');
  });
}
