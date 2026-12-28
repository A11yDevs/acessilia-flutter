import 'dart:convert';
import 'dart:io';

import 'package:acessilia_sdui_server/src/auth/password.dart';
import 'package:acessilia_sdui_server/src/auth/password_policy.dart';
import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa 11 — contrato e senha:
/// * OpenAPI sincronizado com as rotas reais (sem rota fantasma,
///   sem rota real fora do documento, sem `passwordHash`);
/// * política de senha em toda definição, troca self-service com
///   revogação das outras sessões, reset do admin revogando tudo;
/// * bugs de cópia corrigidos (institutions criava curso,
///   /usuarios gravava hash literal e função inexistente);
/// * diff de versões de verdade.
///
/// Contas demo intocadas: o admin demo só faz login; toda troca/
/// reset acontece em usuários criados por este teste.
void main() {
  group('OpenAPI sincronizado com as rotas reais', () {
    late Map<String, dynamic> spec;
    late Set<String> routeOps;
    late Set<String> specOps;

    setUpAll(() {
      spec = jsonDecode(
        File('lib/src/data/openapi.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      // Etapa 12: as rotas vivem nos arquivos part da biblioteca
      // sdui_routes.dart (um registrador por domínio); a enumeração
      // lê a biblioteca inteira, na ordem dos `part`, não só o
      // arquivo principal.
      final mainSource = File(
        'lib/src/routes/sdui_routes.dart',
      ).readAsStringSync();
      final partNames = RegExp(
        r"^part '([^']+)';",
        multiLine: true,
      ).allMatches(mainSource).map((m) => m.group(1)!);
      final source = <String>[
        mainSource,
        for (final name in partNames)
          File('lib/src/routes/$name').readAsStringSync(),
      ].join('\n');
      routeOps = <String>{};
      for (final match in RegExp(
        r"router\.(get|post|put|patch|delete)\(\s*'([^']+)'",
      ).allMatches(source)) {
        final raw = match.group(2)!;
        final paths = raw == r'/$page/'
            ? const ['/login/', '/recuperar-senha/', '/docs/']
            : [raw];
        for (final path in paths) {
          final openApiPath = path.replaceAllMapped(
            RegExp(r'<([^>|]+)(?:\|[^>]+)?>'),
            (m) => '{${m.group(1)}}',
          );
          routeOps.add('${match.group(1)!.toUpperCase()} $openApiPath');
        }
      }
      specOps = <String>{
        for (final path in (spec['paths'] as Map).entries)
          for (final method in (path.value as Map).keys)
            '${method.toString().toUpperCase()} ${path.key}',
      };
    });

    test('conjuntos de operações são idênticos', () {
      expect(
        specOps.difference(routeOps),
        isEmpty,
        reason: 'documentadas mas inexistentes (regenere o OpenAPI)',
      );
      expect(
        routeOps.difference(specOps),
        isEmpty,
        reason: 'rotas reais fora do OpenAPI (regenere o OpenAPI)',
      );
      expect(specOps.length, greaterThan(160));
    });

    test('estrutura válida: ids únicos, params, refs, segurança', () {
      expect(spec['openapi'], '3.0.3');
      final ids = <String>{};
      final schemas =
          ((spec['components'] as Map)['schemas'] as Map).keys.toSet();
      final schemes =
          ((spec['components'] as Map)['securitySchemes'] as Map)
              .keys
              .toSet();
      expect(schemes, containsAll(['bearerAuth', 'cookieAuth']));

      void checkRefs(Object? value) {
        if (value is Map) {
          for (final entry in value.entries) {
            if (entry.key == r'$ref') {
              final ref = entry.value as String;
              expect(
                ref.startsWith('#/components/schemas/'),
                isTrue,
                reason: ref,
              );
              expect(
                schemas,
                contains(ref.split('/').last),
                reason: 'ref quebrado: $ref',
              );
            } else {
              checkRefs(entry.value);
            }
          }
        } else if (value is List) {
          value.forEach(checkRefs);
        }
      }

      checkRefs(spec);
      for (final pathEntry in (spec['paths'] as Map).entries) {
        final path = pathEntry.key as String;
        final pathParams = RegExp(r'\{([^}]+)\}')
            .allMatches(path)
            .map((m) => m.group(1)!)
            .toSet();
        for (final opEntry in (pathEntry.value as Map).entries) {
          final op = opEntry.value as Map;
          final label = '${opEntry.key} $path';
          expect(op['summary'], isNotEmpty, reason: label);
          expect(ids.add(op['operationId'] as String), isTrue,
              reason: 'operationId duplicado em $label');
          expect((op['responses'] as Map), isNotEmpty, reason: label);
          final declared = <String>{
            for (final p in (op['parameters'] as List? ?? const []))
              if ((p as Map)['in'] == 'path') p['name'] as String,
          };
          expect(declared, pathParams, reason: 'path params de $label');
          for (final security in (op['security'] as List? ?? const [])) {
            for (final scheme in (security as Map).keys) {
              expect(schemes, contains(scheme), reason: label);
            }
          }
        }
      }
    });

    test('contrato de senha/diff sem placeholder nem hash prévio', () {
      final text = jsonEncode(spec);
      expect(text, isNot(contains('passwordHash')));
      expect(text.toLowerCase(), isNot(contains('placeholder')));
      expect(text, isNot(contains('to be implemented')));
      final paths = spec['paths'] as Map;
      final change =
          ((paths['/api/v1/auth/change-password'] as Map)['post'] as Map);
      final schema = (((change['requestBody'] as Map)['content'] as Map)
          ['application/json'] as Map)['schema'] as Map;
      expect(
        schema['required'],
        containsAll(
            ['currentPassword', 'newPassword', 'confirmPassword']),
      );
      final institutions =
          ((paths['/api/v1/academic/institutions'] as Map)['post'] as Map);
      final instSchema =
          (((institutions['requestBody'] as Map)['content'] as Map)
              ['application/json'] as Map)['schema'] as Map;
      expect(instSchema['required'], containsAll(['code', 'name']));
      expect(
        (instSchema['properties'] as Map),
        isNot(contains('departmentId')),
      );
    });
  });

  group('política de senha', () {
    const policy = PasswordPolicy();

    test('aceita senha forte e frase-senha longa', () {
      expect(policy.isAcceptable('TrocaSenha@2026'), isTrue);
      expect(
        policy.isAcceptable('cavalo bateria grampo correto'),
        isTrue,
      );
    });

    test('recusa curta, comum, demo, repetida e com e-mail/nome', () {
      expect(policy.isAcceptable('Ab1@curta'), isFalse);
      expect(policy.isAcceptable('Temp@123456'), isFalse);
      expect(policy.isAcceptable('senha123456'), isFalse);
      expect(policy.isAcceptable('aaaaaaaaaaaa'), isFalse);
      expect(policy.isAcceptable('tudo minusculo1'), isFalse);
      expect(
        policy.isAcceptable('MariaSilva@2026',
            email: 'maria.silva@ufg.br', name: 'Maria Silva'),
        isFalse,
      );
      expect(policy.isAcceptable('x' * 129), isFalse);
      expect(policy.isAcceptable('Senha@2026\n'), isFalse);
    });

    test('hash com parâmetros absurdos não vira DoS no verify', () {
      const hasher = PasswordHasher();
      final evil = r'$argon2id$v=19$m=999999999,t=99,p=99$'
          r'YWNlc3NpbGlhLWR1bW15LTE2$8oVaLS7n1LX1YWKnZNEpHg9fXmCBqbBWQVhIYvP3YTo';
      expect(hasher.verify('qualquer', evil), isFalse);
    });
  });

  group('rotas de senha, usuários, instituições e diff', () {
    late AcessiliaDatabase database;
    late Handler handler;
    late String adminToken;
    late Directory uploadDir;

    Future<Response> call(
      String method,
      String path, {
      Map<String, Object?>? body,
      String? token,
    }) async {
      return handler(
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
    }

    Future<Map<String, dynamic>> json(Response response) async =>
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;

    Future<String> login(String email, String password) async {
      final response = await call('POST', '/api/v1/auth/login', body: {
        'email': email,
        'password': password,
      });
      expect(response.statusCode, 200, reason: 'login de $email');
      return (await json(response))['token'] as String;
    }

    setUp(() async {
      database = AcessiliaDatabase.inMemory();
      uploadDir = await Directory.systemTemp.createTemp('etapa11-');
      final users = UserRepository(database.db);
      final sessions = SessionManager(database.db);
      handler = buildAcessiliaPipeline(
        inner: createSduiRouter(
          database: database,
          sessionManager: sessions,
          // Hash barato só para as senhas novas do teste; o login
          // demo verifica pelos parâmetros gravados no PHC.
          passwordHasher:
              const PasswordHasher(memoryKb: 1024, iterations: 1),
          uploadDir: uploadDir.path,
        ).call,
        users: users,
        sessions: sessions,
      );
      adminToken = await login('admin@acessilia.ufg.br', 'Temp@123456');
    });

    tearDown(() async {
      database.close();
      if (uploadDir.existsSync()) {
        await uploadDir.delete(recursive: true);
      }
    });

    test('POST /usuarios cria conta que entra; recusas são 400/409',
        () async {
      Future<Response> create(Map<String, Object?> body) =>
          call('POST', '/api/v1/usuarios', body: body, token: adminToken);

      var response = await create({
        'name': 'Fraca',
        'email': 'fraca@example.com',
        'password': 'curta1',
        'roleCode': 'ALUNO',
      });
      expect(response.statusCode, 400);
      expect((await json(response))['error'], 'weak_password');

      response = await create({
        'name': 'Demo Reusada',
        'email': 'reusada@example.com',
        'password': 'Temp@123456',
        'roleCode': 'ALUNO',
      });
      expect(response.statusCode, 400, reason: 'senha demo conhecida');

      response = await create({
        'name': 'Hash Prévio',
        'email': 'hash@example.com',
        'passwordHash': r'$argon2id$v=19$m=65536,t=3,p=1$x$y',
        'roleCode': 'ALUNO',
      });
      expect(response.statusCode, 400);
      expect(
        (await json(response))['error'],
        'password_hash_not_accepted',
      );

      response = await create({
        'name': 'Função Fantasma',
        'email': 'fantasma@example.com',
        'password': 'TrocaSenha@2026',
        'roleCode': 'INEXISTENTE',
      });
      expect(response.statusCode, 400);
      expect((await json(response))['error'], 'unknown_role');

      // DISCENTE (o literal antigo) normaliza para ALUNO e entra.
      response = await create({
        'name': 'Usuária Etapa Onze',
        'email': 'etapa-onze@example.com',
        'password': 'TrocaSenha@2026',
        'roleCode': 'DISCENTE',
      });
      expect(response.statusCode, 201);
      final created = await json(response);
      expect(created['role'], 'ALUNO');
      await login('etapa-onze@example.com', 'TrocaSenha@2026');

      response = await create({
        'name': 'Repetida',
        'email': 'etapa-onze@example.com',
        'password': 'TrocaSenha@2026',
        'roleCode': 'ALUNO',
      });
      expect(response.statusCode, 409);
      await response.readAsString();
    });

    test('troca self-service revoga as outras sessões', () async {
      var response = await call('POST', '/api/v1/usuarios',
          body: {
            'name': 'Pessoa Teste',
            'email': 'pessoa.teste@example.com',
            'password': 'Inicial@2026Forte',
            'roleCode': 'ALUNO',
          },
          token: adminToken);
      expect(response.statusCode, 201);
      await response.readAsString();

      final tokenA = await login('pessoa.teste@example.com', 'Inicial@2026Forte');
      final tokenB = await login('pessoa.teste@example.com', 'Inicial@2026Forte');

      // Sem sessão: 401.
      response = await call('POST', '/api/v1/auth/change-password', body: {
        'currentPassword': 'Inicial@2026Forte',
        'newPassword': 'OutraSenha@2027',
        'confirmPassword': 'OutraSenha@2027',
      });
      expect(response.statusCode, 401);
      await response.readAsString();

      Future<Response> change(Map<String, Object?> body) => call(
            'POST',
            '/api/v1/auth/change-password',
            body: body,
            token: tokenA,
          );

      response = await change({
        'currentPassword': 'Errada@2026',
        'newPassword': 'OutraSenha@2027',
        'confirmPassword': 'OutraSenha@2027',
      });
      expect(response.statusCode, 401);
      await response.readAsString();

      response = await change({
        'currentPassword': 'Inicial@2026Forte',
        'newPassword': 'OutraSenha@2027',
        'confirmPassword': 'Diferente@2027',
      });
      expect(response.statusCode, 400);
      await response.readAsString();

      response = await change({
        'currentPassword': 'Inicial@2026Forte',
        'newPassword': 'fraca',
        'confirmPassword': 'fraca',
      });
      expect(response.statusCode, 400);
      expect((await json(response))['error'], 'weak_password');

      response = await change({
        'currentPassword': 'Inicial@2026Forte',
        'newPassword': 'Inicial@2026Forte',
        'confirmPassword': 'Inicial@2026Forte',
      });
      expect(response.statusCode, 400);
      await response.readAsString();

      response = await change({
        'currentPassword': 'Inicial@2026Forte',
        'newPassword': 'OutraSenha@2027',
        'confirmPassword': 'OutraSenha@2027',
      });
      expect(response.statusCode, 200);
      final changed = await json(response);
      expect(changed['revokedSessions'], greaterThanOrEqualTo(1));

      // Sessão B caiu, sessão A continua, senha velha não entra.
      response = await call('GET', '/api/v1/auth/me', token: tokenB);
      expect(response.statusCode, 401);
      await response.readAsString();
      response = await call('GET', '/api/v1/auth/me', token: tokenA);
      expect(response.statusCode, 200);
      await response.readAsString();
      response = await call('POST', '/api/v1/auth/login', body: {
        'email': 'pessoa.teste@example.com',
        'password': 'Inicial@2026Forte',
      });
      expect(response.statusCode, 401);
      await response.readAsString();
      await login('pessoa.teste@example.com', 'OutraSenha@2027');

      // Auditoria registra sem vazar senha.
      final audit = database.db.select(
        "SELECT details_json FROM audit_logs "
        "WHERE action IN ('PASSWORD_CHANGED', 'PASSWORD_CHANGE_FAILED')",
      );
      expect(audit, isNotEmpty);
      for (final row in audit) {
        expect(row['details_json'].toString(),
            isNot(contains('OutraSenha')));
        expect(row['details_json'].toString(),
            isNot(contains('TrocaSenha')));
      }
    });

    test('reset/edição do admin revogam sessões e validam antes',
        () async {
      var response = await call('POST', '/api/v1/admin/users',
          body: {
            'name': 'Alvo Reset',
            'email': 'alvo@example.com',
            'password': 'TrocaSenha@2026',
            'roleCodes': 'ALUNO',
          },
          token: adminToken);
      expect(response.statusCode, 201);
      final userId = (await json(response))['id'] as int;
      final targetToken = await login('alvo@example.com', 'TrocaSenha@2026');

      response = await call(
        'POST',
        '/api/v1/admin/users/$userId/reset-password',
        body: {'password': 'fraca'},
        token: adminToken,
      );
      expect(response.statusCode, 400);
      await response.readAsString();

      response = await call(
        'POST',
        '/api/v1/admin/users/$userId/reset-password',
        body: {'passwordHash': 'x'},
        token: adminToken,
      );
      expect(response.statusCode, 400);
      await response.readAsString();

      response = await call(
        'POST',
        '/api/v1/admin/users/999999/reset-password',
        body: {'password': 'Temporaria@2026'},
        token: adminToken,
      );
      expect(response.statusCode, 404);
      await response.readAsString();

      // Edição com senha fraca não grava nem o nome.
      response = await call('PUT', '/api/v1/admin/users/$userId',
          body: {'name': 'Nome Trocado', 'password': 'fraca'},
          token: adminToken);
      expect(response.statusCode, 400);
      await response.readAsString();
      expect(
        UserRepository(database.db).findById(userId)!.name,
        'Alvo Reset',
      );

      response = await call(
        'POST',
        '/api/v1/admin/users/$userId/reset-password',
        body: {'password': 'Temporaria@2026'},
        token: adminToken,
      );
      expect(response.statusCode, 200);
      expect((await json(response))['revokedSessions'],
          greaterThanOrEqualTo(1));
      response = await call('GET', '/api/v1/auth/me', token: targetToken);
      expect(response.statusCode, 401);
      await response.readAsString();
      await login('alvo@example.com', 'Temporaria@2026');
    });

    test('POST academic/institutions cria instituição, não curso',
        () async {
      int count(String table) => database.db
          .select('SELECT COUNT(*) AS c FROM $table')
          .first['c'] as int;
      final coursesBefore = count('courses');
      final institutionsBefore = count('institutions');

      var response = await call('POST', '/api/v1/academic/institutions',
          body: {'code': 'IFG-ETAPA11', 'name': 'Instituto Etapa Onze'},
          token: adminToken);
      expect(response.statusCode, 201);
      await response.readAsString();
      expect(count('institutions'), institutionsBefore + 1);
      expect(count('courses'), coursesBefore);

      response = await call('POST', '/api/v1/academic/institutions',
          body: {'departmentId': 1}, token: adminToken);
      expect(response.statusCode, 400, reason: 'corpo de curso não serve');
      await response.readAsString();

      response = await call('POST', '/api/v1/academic/institutions',
          body: {'code': 'IFG-ETAPA11', 'name': 'Repetida'},
          token: adminToken);
      expect(response.statusCode, 409);
      await response.readAsString();
    });

    test('diff compara linhas e metadados; erros são honestos',
        () async {
      final adminId = UserRepository(database.db)
          .findByEmail('admin@acessilia.ufg.br')!
          .id;
      database.db.execute(
        'INSERT INTO materials (subject_id, teacher_user_id, title, '
        "category, current_status) VALUES (1, ?, 'Material Diff', "
        "'APOSTILA', 'PUBLICADO')",
        [adminId],
      );
      final materialId = database.db.lastInsertRowId;
      final materials = MaterialRepository(database.db);

      Future<void> addVersion(
        String key,
        String html, {
        String type = 'PROCESSADO_BOT',
        String filename = 'material.html',
        String mime = 'text/html',
        String sha = 'sha-a',
      }) async {
        if (html.isNotEmpty) {
          await File('${uploadDir.path}/accessible_$key.html')
              .writeAsString(html);
        }
        materials.createVersion(
          materialId: materialId,
          storageKey: key,
          storagePath: '/uploads/accessible_$key.html',
          originalFilename: filename,
          mimeType: mime,
          fileSizeBytes: html.length,
          sha256Hash: sha,
          versionType: type,
          uploadedByUserId: adminId,
        );
      }

      await addVersion(
        'diffv1',
        '<html><body><p>Linha um</p><p>Linha dois</p>'
        '<p>Linha três</p></body></html>',
      );
      await addVersion(
        'diffv2',
        '<html><body><p>Linha um</p><p>Linha nova</p>'
        '<p>Linha três</p><p>Linha quatro</p></body></html>',
        sha: 'sha-b',
      );
      await addVersion(
        'diffv3',
        '',
        type: 'ORIGINAL',
        filename: 'material.pdf',
        mime: 'application/pdf',
        sha: 'sha-c',
      );

      var response = await call(
        'GET',
        '/api/v1/materials/$materialId/diff?v1=1&v2=2',
        token: adminToken,
      );
      expect(response.statusCode, 200);
      final diff = await json(response);
      expect(diff['identical'], isFalse);
      expect(diff['textAvailable'], isTrue);
      final summary = diff['summary'] as Map;
      expect(summary['addedLines'], 2);
      expect(summary['removedLines'], 1);
      expect(diff['diff'], contains('+Linha nova'));
      expect(diff['diff'], contains('-Linha dois'));
      expect(
        (diff['metadataChanges'] as List)
            .map((c) => (c as Map)['field']),
        contains('sha256Hash'),
      );

      response = await call(
        'GET',
        '/api/v1/materials/$materialId/diff?v1=2&v2=2',
        token: adminToken,
      );
      expect((await json(response))['identical'], isTrue);

      // Binário sem texto: metadados sim, texto inventado não.
      response = await call(
        'GET',
        '/api/v1/materials/$materialId/diff?v1=2&v2=3',
        token: adminToken,
      );
      final binary = await json(response);
      expect(binary['textAvailable'], isFalse);
      expect(binary['metadataChanges'], isNotEmpty);

      response = await call(
        'GET',
        '/api/v1/materials/$materialId/diff?v1=1&v2=99',
        token: adminToken,
      );
      expect(response.statusCode, 404);
      expect((await json(response))['availableVersions'], [3, 2, 1]);

      response = await call(
        'GET',
        '/api/v1/materials/$materialId/diff',
        token: adminToken,
      );
      expect(response.statusCode, 400);
      await response.readAsString();

      response =
          await call('GET', '/api/v1/materials/$materialId/diff?v1=1&v2=2');
      expect(response.statusCode, 401);
      await response.readAsString();
    });

    test('tela de preferências oferece a troca de senha', () async {
      final response = await call(
        'GET',
        '/api/v1/screens/preferences',
        token: adminToken,
      );
      expect(response.statusCode, 200);
      final screen = await json(response);
      final rfwtxt = screen['rfwtxt'] as String;
      expect(rfwtxt, contains('Senha atual'));
      expect(rfwtxt, contains('Nova senha'));
      expect(rfwtxt, contains('/api/v1/auth/change-password'));
      final form = (screen['initialData'] as Map)['form'] as Map;
      expect(form['currentPassword'], '');
      expect(form['newPassword'], '');
    });

    test('/openapi.json servido é o documento sincronizado', () async {
      final response = await call('GET', '/openapi.json');
      expect(response.statusCode, 200);
      final served = await json(response);
      final onDisk = jsonDecode(
        File('lib/src/data/openapi.json').readAsStringSync(),
      );
      expect(jsonEncode(served), jsonEncode(onDisk));
    });
  });
}
