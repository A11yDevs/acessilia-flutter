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

/// Testes do checklist de paridade UFG -> Flutter (25/12/2026).
void main() {
  AcessiliaDatabase? database;
  late Handler handler;

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    handler = createSduiRouter(database: database).call;
  });

  tearDown(() {
    database?.close();
  });

  test('GET /api/v1/health (documentado no OpenAPI) returns 200 ok',
      () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/health')),
    );
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['status'], 'ok');
  });

  test('GET /api/v1/healthz (documentado no OpenAPI) returns 200 ok',
      () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/healthz')),
    );
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['status'], 'ok');
  });

  test('nenhuma rota registrada em duplicidade', () {
    // shelf_router mantém a PRIMEIRA rota registrada; a segunda vira
    // código morto. As 24 duplicidades de 25/12/2026 foram removidas
    // (ver docs/PARIDADE_CHECKLIST.md); este teste impede regressão.
    // Etapa 12: rotas nos arquivos part da biblioteca sdui_routes
    // (um registrador por domínio); lê a biblioteca inteira, na
    // ordem dos `part`, senão o teste ficaria vácuo.
    final mainSource =
        File('lib/src/routes/sdui_routes.dart').readAsStringSync();
    final partNames = RegExp(
      r"^part '([^']+)';",
      multiLine: true,
    ).allMatches(mainSource).map((m) => m.group(1)!);
    final source = <String>[
      mainSource,
      for (final name in partNames)
        File('lib/src/routes/$name').readAsStringSync(),
    ].join('\n');
    final pattern = RegExp(r"router\.(get|post|put|delete|patch)\('([^']+)'");
    final counts = <String, int>{};
    for (final match in pattern.allMatches(source)) {
      final key = '${match.group(1)} ${match.group(2)}';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final duplicadas = counts.entries
        .where((e) => e.value > 1)
        .map((e) => e.key)
        .toSet();
    expect(duplicadas, isEmpty,
        reason: 'Rotas duplicadas (segunda vira código morto): $duplicadas');
  });

  Map<String, Object> authContext() => <String, Object>{
        AcessiliaContext.identity: AuthIdentity(
          user: AppUser(
            id: 1,
            name: 'Admin Teste',
            email: 'admin.teste@example.com',
            status: 'ACTIVE',
            passwordHash: 'x',
            roles: const <String>['ADMINISTRADOR'],
          ),
          session: SessionInfo(
            id: 'test-session',
            userId: 1,
            csrfToken: 'csrf',
            isBearer: true,
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
          ),
        ),
      };

  test('GET /api/v1/materials exige autenticação', () async {
    final anon = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/materials')),
    );
    expect(anon.statusCode, 401);

    final auth = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/materials'),
        context: authContext(),
      ),
    );
    expect(auth.statusCode, 200);
    final body =
        jsonDecode(await auth.readAsString()) as Map<String, dynamic>;
    expect(body['materials'], isA<List<dynamic>>());
  });

  test('POST /api/v1/materials é o upload multipart autenticado', () async {
    final anon = await handler(
      Request('POST', Uri.parse('http://localhost/api/v1/materials')),
    );
    expect(anon.statusCode, 401);

    // Autenticado mas sem multipart: o handler de upload rejeita com
    // upload_error (o handler JSON antigo criaria uma versão).
    final auth = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/materials'),
        body: jsonEncode(<String, dynamic>{'id': 1}),
        headers: const <String, String>{'content-type': 'application/json'},
        context: authContext(),
      ),
    );
    expect(auth.statusCode, 400);
    final body =
        jsonDecode(await auth.readAsString()) as Map<String, dynamic>;
    expect(body['error'], 'upload_error');
  });

  test('GET material detail exige auth e traz campos planos p/ RFW',
      () async {
    database!.db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, status) VALUES (1, 'DISC_PARITY', 'Disciplina', 60, 'ACTIVE')",
    );
    final subjectId = database!.db.lastInsertRowId;
    final material = MaterialRepository(database!.db).create(
      subjectId: subjectId,
      teacherUserId: 1,
      title: 'Material Paridade',
      category: 'APOSTILA',
    );

    final anon = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/materials/${material.id}'),
      ),
    );
    expect(anon.statusCode, 401);

    final auth = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/materials/${material.id}'),
        context: authContext(),
      ),
    );
    expect(auth.statusCode, 200);
    final body =
        jsonDecode(await auth.readAsString()) as Map<String, dynamic>;
    expect(body['title'], 'Material Paridade');
    expect((body['material'] as Map<String, dynamic>)['title'],
        'Material Paridade');
  });

  test('SSE /api/v1/notifications/stream exige autenticação', () async {
    final anon = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/notifications/stream'),
      ),
    );
    expect(anon.statusCode, 401);

    final auth = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/notifications/stream'),
        context: authContext(),
      ),
    );
    expect(auth.statusCode, 200);
    final first = await auth.read().first;
    expect(utf8.decode(first), contains('CONNECTED'));
  });
}
