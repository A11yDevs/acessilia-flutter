import 'dart:convert';

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:acessilia_sdui_server/src/screens/screen_builders.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa C de acessibilidade, lado do servidor:
/// - botões submit/TTS/download com isLoading do cliente;
/// - admin de funções nomeando o usuário (dados da rota);
/// - valores fechados em seletores, datas validadas no servidor.
void main() {
  group('templates', () {
    test('todo submit/TTS/download anuncia carregando no botão', () {
      const screens = [
        'login',
        'form',
        'preferences',
        'materials',
        'material_detail',
        'tts_player',
        'reviews',
        'accessibility_requests',
        'admin_user_roles',
        'admin_backups',
        'admin_system_config',
        'admin_institutions_form',
        'admin_campuses_form',
        'admin_departments_form',
        'admin_academic_periods_form',
        'admin_roles_form',
        'admin_users_form',
      ];
      var events = 0;
      var loadings = 0;
      for (final screenId in screens) {
        final rfwtxt = ScreenBuilders.buildScreen(screenId)!.rfwtxt;
        events += RegExp(
          r'event "(submit|tts|download)"',
        ).allMatches(rfwtxt).length;
        loadings += RegExp(
          r'isLoading: data\.(isSubmitting|isGeneratingAudio|isDownloading)',
        ).allMatches(rfwtxt).length;
        expect(
          rfwtxt.contains('AccessibleButton'),
          isTrue,
          reason: '$screenId sem AccessibleButton',
        );
      }
      expect(events, greaterThan(0));
      expect(
        loadings,
        events,
        reason: 'cada botão de ação precisa do isLoading do cliente',
      );
      // busyKey igual no botão e no evento: loading só do botão
      // apertado, não de todos os do mesmo tipo na tela.
      var busyKeys = 0;
      for (final screenId in screens) {
        busyKeys += 'busyKey:'
            .allMatches(ScreenBuilders.buildScreen(screenId)!.rfwtxt)
            .length;
      }
      expect(
        busyKeys,
        events * 2,
        reason: 'cada ação precisa de busyKey no botão e no evento',
      );
    });

    test('valores fechados são seletores, não texto livre', () {
      final preferences = ScreenBuilders.buildScreen('preferences')!;
      expect(preferences.rfwtxt, contains('AccessibleSelectField'));
      expect(preferences.rfwtxt, isNot(contains('Digite um formato')));
      expect(preferences.initialData['downloadFormatOptions'], isNotEmpty);

      final usersForm = ScreenBuilders.buildScreen('admin_users_form')!;
      expect(usersForm.rfwtxt, contains('AccessibleSelectField'));
      expect(usersForm.rfwtxt, contains('AccessibleMultiSelectField'));
      expect(
        usersForm.rfwtxt,
        contains('label: "Funções do usuário",\n            required: true'),
        reason: 'funções do usuário são obrigatórias no grupo',
      );
      expect(usersForm.rfwtxt, isNot(contains('Digite um status')));
      expect(usersForm.rfwtxt, isNot(contains('separados por vírgula')));

      final campusForm = ScreenBuilders.buildScreen('admin_campuses_form')!;
      expect(
        'AccessibleSelectField'.allMatches(campusForm.rfwtxt).length,
        2,
        reason: 'instituição e UF são seletores',
      );

      final departmentForm = ScreenBuilders.buildScreen(
        'admin_departments_form',
      )!;
      expect(departmentForm.rfwtxt, contains('AccessibleSelectField'));

      final periodForm = ScreenBuilders.buildScreen(
        'admin_academic_periods_form',
      )!;
      expect(periodForm.rfwtxt, contains('AccessibleSelectField'));
      expect(
        'kind: "date"'.allMatches(periodForm.rfwtxt).length,
        2,
        reason: 'início e término são campos de data',
      );

      final userRoles = ScreenBuilders.buildScreen('admin_user_roles')!;
      expect(userRoles.rfwtxt, contains('AccessibleSelectField'));
      expect(userRoles.rfwtxt, contains('data.targetUserHeading'));
      expect(userRoles.rfwtxt, contains('userName: item.userName'));
      expect(userRoles.initialData['roleOptions'], isNotEmpty);
    });
  });

  group('rotas', () {
    late AcessiliaDatabase database;
    late Handler handler;
    late String token;

    Future<Response> call(
      String method,
      String path, {
      Map<String, Object?>? body,
    }) async {
      return handler(
        Request(
          method,
          Uri.parse('http://localhost$path'),
          body: body == null ? null : jsonEncode(body),
          headers: {
            'content-type': 'application/json',
            'authorization': 'Bearer $token',
          },
        ),
      );
    }

    Future<Map<String, dynamic>> json(Response response) async =>
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;

    setUp(() async {
      database = AcessiliaDatabase.inMemory();
      final users = UserRepository(database.db);
      final sessions = SessionManager(database.db);
      handler = buildAcessiliaPipeline(
        inner: createSduiRouter(
          database: database,
          sessionManager: sessions,
        ).call,
        users: users,
        sessions: sessions,
      );
      final login = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/auth/login'),
          body: jsonEncode({
            'email': 'admin@acessilia.ufg.br',
            'password': 'Temp@123456',
          }),
          headers: {'content-type': 'application/json'},
        ),
      );
      token = (await json(login))['token'] as String;
    });

    tearDown(() => database.close());

    test('funções do usuário nomeiam o usuário em tudo', () async {
      final user = database.db
          .select('SELECT id, name, email FROM users ORDER BY id LIMIT 1')
          .first;
      final response = await call(
        'GET',
        '/api/v1/screens/admin_user_roles?targetUserId=${user['id']}',
      );
      expect(response.statusCode, 200);
      final data =
          (await json(response))['initialData'] as Map<String, dynamic>;
      expect(data['targetUserName'], user['name']);
      expect(data['targetUserHeading'], 'Funções de ${user['name']}');
      expect(data['targetUserLabel'], contains('${user['email']}'));
      expect(data['addRoleLabel'], contains('${user['name']}'));
      expect(data['roleOptions'], isNotEmpty);
      for (final item in data['items'] as List) {
        final map = item as Map;
        expect(map['userName'], user['name']);
        expect(map['removeLabel'], contains('de ${user['name']}'));
      }
    });

    test('formulários admin recebem opções reais do banco', () async {
      for (final (path, key) in [
        ('/api/v1/screens/admin_campuses_form', 'institutionOptions'),
        ('/api/v1/screens/admin_departments_form', 'campusOptions'),
        ('/api/v1/screens/admin_academic_periods_form', 'institutionOptions'),
        ('/api/v1/screens/admin_users_form', 'roleOptions'),
      ]) {
        final response = await call('GET', path);
        expect(response.statusCode, 200, reason: path);
        final data =
            (await json(response))['initialData'] as Map<String, dynamic>;
        expect(data[key], isNotEmpty, reason: '$path sem $key');
      }
    });

    test('período com data inexistente ou término antes do início '
        'é recusado', () async {
      final institution = database.db
          .select('SELECT name FROM institutions ORDER BY id LIMIT 1')
          .first;
      Future<Response> create(String start, String end) => call(
        'POST',
        '/api/v1/admin/academic-periods',
        body: {
          'institutionName': institution['name'],
          'code': '2099.1',
          'startDate': start,
          'endDate': end,
          'isActive': false,
        },
      );

      final invalid = await create('31/02/2099', '30/06/2099');
      expect(invalid.statusCode, 400);
      expect((await json(invalid))['error'], contains('dia/mês/ano'));

      final reversed = await create('01/02/2099', '01/01/2099');
      expect(reversed.statusCode, 400);
      expect((await json(reversed))['error'], contains('anterior'));
    });

    test('PUT de período valida datas como o POST', () async {
      final institution = database.db
          .select('SELECT name FROM institutions ORDER BY id LIMIT 1')
          .first;
      final created = await call(
        'POST',
        '/api/v1/admin/academic-periods',
        body: {
          'institutionName': institution['name'],
          'code': '2098.1',
          'startDate': '01/02/2098',
          'endDate': '30/06/2098',
          'isActive': false,
        },
      );
      expect(created.statusCode, 201);
      final id = (await json(created))['id'];

      Future<Response> update(Map<String, Object?> body) =>
          call('PUT', '/api/v1/admin/academic-periods/$id', body: body);

      // Data inexistente na edição: recusa, não mantém a antiga.
      final invalid = await update({
        'startDate': '31/02/2098',
        'endDate': '30/06/2098',
      });
      expect(invalid.statusCode, 400);
      expect((await json(invalid))['error'], contains('dia/mês/ano'));

      // Término antes do início na edição: recusa.
      final reversed = await update({
        'startDate': '01/02/2098',
        'endDate': '01/01/2098',
      });
      expect(reversed.statusCode, 400);
      expect((await json(reversed))['error'], contains('anterior'));

      // Só o término, anterior ao início já salvo: recusa.
      final partial = await update({'endDate': '01/01/2098'});
      expect(partial.statusCode, 400);
      expect((await json(partial))['error'], contains('anterior'));

      // Edição válida continua salvando.
      final ok = await update({
        'startDate': '01/02/2098',
        'endDate': '15/07/2098',
      });
      expect(ok.statusCode, 200);
      final row = database.db.select(
        'SELECT end_date FROM academic_periods WHERE id = ?',
        [id],
      ).first;
      expect(row['end_date'], contains('2098-07-15'));
    });
  });
}
