/// Regenera `lib/src/data/openapi.json` a partir das rotas REAIS da
/// biblioteca `lib/src/routes/sdui_routes.dart` e seus arquivos part
/// por domínio (etapa 11 — contrato; etapa 12 — quebra do monolito).
///
/// Uso (a partir de `server/`):
///   dart tool/generate_openapi.dart          # grava o arquivo
///   dart tool/generate_openapi.dart --check  # falha se dessincronizado
///
/// Como funciona:
/// * enumera cada `router.get/post/put/patch/delete('...')`
///   (incluindo registro multilinha e o laço `/$page/`); o catch-all
///   `router.all` fica fora — OpenAPI só documenta caminho concreto;
/// * preserva a documentação escrita à mão das operações que já
///   existiam, removendo operações de rotas que não existem mais;
/// * operação nova ganha resumo/tag/parâmetros/respostas derivados
///   do próprio handler (códigos de `_jsonResponse`, query params e
///   campos do corpo lidos no trecho da rota);
/// * operações críticas de contrato (senha, diff, instituições,
///   usuários) têm descrição explícita em [_overrides];
/// * `passwordHash` nunca aparece: hash pré-calculado não é aceito.
///
/// O teste `test/etapa11_contrato_senha_test.dart` trava a
/// sincronia: rota nova sem regenerar quebra a suíte.
library;

import 'dart:convert';
import 'dart:io';

const _routesDir = 'lib/src/routes';
const _specPath = 'lib/src/data/openapi.json';

/// Rotas sem sessão (públicas de verdade no handler).
const _publicOps = <String>{
  'GET /',
  'GET /health',
  'GET /api/v1/health',
  'GET /healthz',
  'GET /api/v1/healthz',
  'GET /login',
  'POST /login',
  'POST /logout',
  'GET /recuperar-senha',
  'GET /docs',
  'GET /openapi.json',
  'GET /login/',
  'GET /recuperar-senha/',
  'GET /docs/',
  'POST /api/v1/auth/login',
  'POST /api/v1/actions/login',
  'POST /api/v1/actions/submit',
  'GET /api/v1/screens/{screenId}',
  'GET /api/v1/certificates/validate/{hash}',
  'GET /certificados/{hash}',
};

const _methodOrder = ['get', 'post', 'put', 'patch', 'delete'];

class _Route {
  _Route(this.method, this.path, this.segment);

  final String method;
  final String path;
  final String segment;

  String get key => '${method.toUpperCase()} $path';
  List<String> get pathParams =>
      RegExp(r'\{([^}]+)\}').allMatches(path).map((m) => m.group(1)!).toList();
}

List<_Route> _enumerateRoutes(String source) {
  final pattern = RegExp(
    r"router\.(get|post|put|patch|delete)\(\s*'([^']+)'",
  );
  final matches = pattern.allMatches(source).toList();
  final routes = <_Route>[];
  final seen = <String>{};
  for (var i = 0; i < matches.length; i++) {
    final match = matches[i];
    final end = i + 1 < matches.length ? matches[i + 1].start : source.length;
    final segment = source.substring(match.start, end);
    var rawPath = match.group(2)!;
    final paths = rawPath == r'/$page/'
        ? const ['/login/', '/recuperar-senha/', '/docs/']
        : [rawPath];
    for (final path in paths) {
      final openApiPath =
          path.replaceAllMapped(RegExp(r'<([^>|]+)(?:\|[^>]+)?>'),
              (m) => '{${m.group(1)}}');
      final route = _Route(match.group(1)!, openApiPath, segment);
      if (seen.add(route.key)) routes.add(route);
    }
  }
  return routes;
}

String _tagFor(String path) {
  if (path.contains('/admin/')) return 'Admin';
  if (path.contains('/academic/')) return 'Academic';
  if (path.contains('/auth/') || path.contains('/actions/login')) {
    return 'Auth';
  }
  if (path.contains('/materials')) return 'Materials';
  if (path.contains('/reviews')) return 'Reviews';
  if (path.contains('/certificates') || path.startsWith('/certificados')) {
    return 'Certificates';
  }
  if (path.contains('/monitoring') || path.contains('/backups')) {
    return 'Monitoring';
  }
  if (path.contains('/reports') ||
      path.endsWith('.csv') ||
      path.endsWith('.html')) {
    return 'Reports';
  }
  if (path.contains('/notific') || path.contains('/notifications')) {
    return 'Notifications';
  }
  if (path.contains('/webhooks')) return 'Webhook';
  if (path.contains('/solicitacoes') ||
      path.contains('/accessibility-requests')) {
    return 'Accessibility Requests';
  }
  if (path.contains('/usuarios')) return 'Users';
  if (path.contains('/screens')) return 'SDUI / RFW';
  if (path.contains('health')) return 'Health';
  return 'SDUI / RFW';
}

String _summaryFor(_Route route) {
  final verb = switch (route.method) {
    'get' => 'Consulta',
    'post' => 'Envia para',
    'put' => 'Atualiza',
    'delete' => 'Remove',
    _ => 'Opera em',
  };
  return '$verb ${route.path}';
}

String _operationId(_Route route) {
  final parts = route.path
      .split('/')
      .where((p) => p.isNotEmpty)
      .map((p) => p.replaceAll(RegExp(r'[{}]'), ''))
      .map((p) => p
          .split(RegExp(r'[-_.]'))
          .where((w) => w.isNotEmpty)
          .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
          .join())
      .join();
  final suffix = route.path.length > 1 && route.path.endsWith('/')
      ? 'TrailingSlash'
      : '';
  return '${route.method}${parts.isEmpty ? 'Root' : parts}$suffix';
}

Set<int> _statusCodes(String segment) {
  final codes = <int>{};
  for (final m in RegExp(r'_jsonResponse\((\d{3})').allMatches(segment)) {
    codes.add(int.parse(m.group(1)!));
  }
  if (segment.contains('Response.ok(')) codes.add(200);
  if (segment.contains('Response.found(')) codes.add(302);
  if (segment.contains('unauthorizedResponse()')) codes.add(401);
  if (codes.isEmpty) codes.add(200);
  return codes;
}

List<String> _queryParams(String segment) {
  final names = <String>{};
  for (final m
      in RegExp(r"queryParameters\['([^']+)'\]").allMatches(segment)) {
    names.add(m.group(1)!);
  }
  return names.toList()..sort();
}

List<String> _bodyFields(String segment) {
  final names = <String>{};
  for (final m
      in RegExp(r"_stringValue\(data, '([^']+)'\)").allMatches(segment)) {
    names.add(m.group(1)!);
  }
  for (final m in RegExp(r"_intValue\(data, '([^']+)'\)").allMatches(segment)) {
    names.add(m.group(1)!);
  }
  for (final m in RegExp(r"data\['([^']+)'\]").allMatches(segment)) {
    names.add(m.group(1)!);
  }
  names.remove('passwordHash');
  return names.toList()..sort();
}

Map<String, dynamic> _errorResponse(String description) => {
      'description': description,
      'content': {
        'application/json': {
          'schema': {r'$ref': '#/components/schemas/ErrorResponse'},
        },
      },
    };

Map<String, dynamic> _generatedOperation(_Route route) {
  final parameters = <Map<String, dynamic>>[
    for (final param in route.pathParams)
      {
        'name': param,
        'in': 'path',
        'required': true,
        'schema': {'type': 'string'},
      },
    for (final param in _queryParams(route.segment))
      {
        'name': param,
        'in': 'query',
        'required': false,
        'schema': {'type': 'string'},
      },
  ];
  final codes = _statusCodes(route.segment).toList()..sort();
  final operation = <String, dynamic>{
    'summary': _summaryFor(route),
    'operationId': _operationId(route),
    'tags': [_tagFor(route.path)],
    if (parameters.isNotEmpty) 'parameters': parameters,
    'responses': {
      for (final code in codes)
        '$code': code < 400
            ? {'description': 'Sucesso'}
            : _errorResponse('Erro $code'),
    },
  };
  if (route.method == 'post' || route.method == 'put') {
    final fields = _bodyFields(route.segment);
    operation['requestBody'] = {
      'required': true,
      'content': {
        'application/json': {
          'schema': {
            'type': 'object',
            'additionalProperties': true,
            if (fields.isNotEmpty)
              'properties': {
                for (final field in fields) field: <String, dynamic>{},
              },
          },
        },
      },
    };
  }
  return operation;
}

/// Remove `passwordHash` de qualquer schema preservado: o contrato
/// não aceita hash pré-calculado em nenhuma rota.
Object? _stripPasswordHash(Object? value) {
  if (value is Map) {
    return {
      for (final entry in value.entries)
        if (entry.key != 'passwordHash')
          entry.key: _stripPasswordHash(entry.value),
    };
  }
  if (value is List) return value.map(_stripPasswordHash).toList();
  return value;
}

Map<String, dynamic> _normalizeOperation(
  _Route route,
  Map<String, dynamic> raw,
) {
  final operation = Map<String, dynamic>.from(
    _stripPasswordHash(raw) as Map,
  );
  operation['summary'] ??= _summaryFor(route);
  operation['operationId'] = _operationId(route);
  operation['tags'] ??= [_tagFor(route.path)];

  // Parâmetros de caminho sempre declarados; parâmetro de caminho
  // fantasma (de rota antiga) sai.
  final existingParams = <Map<String, dynamic>>[
    for (final p in (operation['parameters'] as List? ?? const []))
      Map<String, dynamic>.from(p as Map),
  ];
  final kept = existingParams
      .where((p) =>
          p['in'] != 'path' || route.pathParams.contains(p['name']))
      .toList();
  for (final param in route.pathParams) {
    if (!kept.any((p) => p['in'] == 'path' && p['name'] == param)) {
      kept.add({
        'name': param,
        'in': 'path',
        'required': true,
        'schema': {'type': 'string'},
      });
    }
  }
  // Query params lidos pelo handler e ainda não documentados.
  for (final param in _queryParams(route.segment)) {
    if (!kept.any((p) => p['name'] == param)) {
      kept.add({
        'name': param,
        'in': 'query',
        'required': false,
        'schema': {'type': 'string'},
      });
    }
  }
  kept.sort((a, b) {
    final aPath = a['in'] == 'path' ? 0 : 1;
    final bPath = b['in'] == 'path' ? 0 : 1;
    if (aPath != bPath) return aPath - bPath;
    return '${a['name']}'.compareTo('${b['name']}');
  });
  if (kept.isEmpty) {
    operation.remove('parameters');
  } else {
    operation['parameters'] = kept;
  }

  // Respostas: preserva as documentadas e completa com os códigos
  // que o handler realmente devolve.
  final responses = <String, dynamic>{
    for (final entry
        in (operation['responses'] as Map? ?? const {}).entries)
      '${entry.key}': entry.value,
  };
  for (final code in _statusCodes(route.segment)) {
    responses.putIfAbsent(
      '$code',
      () => code < 400
          ? {'description': 'Sucesso'}
          : _errorResponse('Erro $code'),
    );
  }
  final sortedCodes = responses.keys.toList()
    ..sort((a, b) => (int.tryParse(a) ?? 999) - (int.tryParse(b) ?? 999));
  operation['responses'] = {for (final c in sortedCodes) c: responses[c]};

  // Segurança real: bearer opaco OU cookie de sessão (CSRF nas
  // mutações via cookie); webhook tem token de serviço próprio;
  // rota pública declara security vazio.
  if (_publicOps.contains(route.key)) {
    operation['security'] = <dynamic>[];
  } else if (route.path.contains('/webhooks/')) {
    operation['security'] = [
      {'webhookAuth': <dynamic>[]},
    ];
  } else {
    operation['security'] = [
      {'bearerAuth': <dynamic>[]},
      {'cookieAuth': <dynamic>[]},
    ];
  }
  return operation;
}

Map<String, dynamic> _jsonBody(
  Map<String, dynamic> schema, {
  bool required = true,
}) =>
    {
      'required': required,
      'content': {
        'application/json': {'schema': schema},
      },
    };

Map<String, dynamic> _passwordSchema() => {
      'type': 'string',
      'format': 'password',
      'minLength': 10,
      'maxLength': 128,
      'description':
          'Política de senha: pelo menos 10 caracteres com letras, '
          'números e maiúscula ou símbolo, ou frase-senha de pelo '
          'menos 16 caracteres. Senhas comuns/conhecidas são '
          'recusadas. Hash pré-calculado não é aceito.',
    };

/// Descrições explícitas das operações cujo contrato a etapa 11
/// corrigiu — a documentação antiga descrevia o bug.
Map<String, Map<String, dynamic>> _overrides() => {
      'POST /api/v1/auth/change-password': {
        'summary': 'Troca a própria senha (revoga as outras sessões)',
        'description':
            'Exige a senha atual, aplica a política de senha, '
            'recusa repetir a atual e revoga todas as OUTRAS '
            'sessões do usuário. Senha atual errada conta para o '
            'bloqueio de tentativas do login.',
        'tags': ['Auth'],
        'requestBody': _jsonBody({
          'type': 'object',
          'required': ['currentPassword', 'newPassword', 'confirmPassword'],
          'properties': {
            'currentPassword': {
              'type': 'string',
              'format': 'password',
            },
            'newPassword': _passwordSchema(),
            'confirmPassword': {
              'type': 'string',
              'format': 'password',
            },
          },
        }),
        'responses': {
          '200': {
            'description':
                'Senha alterada; revokedSessions diz quantas '
                'outras sessões caíram',
          },
          '400': _errorResponse(
              'Confirmação diferente, senha igual à atual ou fora da política'),
          '401': _errorResponse('Sem sessão ou senha atual incorreta'),
          '423': _errorResponse('Conta bloqueada por tentativas'),
        },
      },
      'POST /api/v1/usuarios': {
        'summary': 'Cria usuário com senha e função existentes',
        'description':
            'A senha vai em texto (TLS) e é hasheada no servidor '
            'com Argon2id. roleCode DISCENTE/ESTUDANTE normaliza '
            'para ALUNO; função inexistente é 400, e-mail repetido '
            'é 409. O usuário criado consegue entrar.',
        'tags': ['Users'],
        'requestBody': _jsonBody({
          'type': 'object',
          'required': ['name', 'email', 'password'],
          'properties': {
            'name': {'type': 'string'},
            'email': {'type': 'string', 'format': 'email'},
            'password': _passwordSchema(),
            'roleCode': {
              'type': 'string',
              'example': 'ALUNO',
              'description':
                  'Código de função existente (ALUNO, PROFESSOR, '
                  'REVISOR, MONITOR, COORDENADOR, '
                  'GESTOR_ACESSIBILIDADE, ADMINISTRADOR)',
            },
            'roleCodes': {
              'type': 'array',
              'items': {'type': 'string'},
            },
          },
        }),
        'responses': {
          '201': {'description': 'Usuário criado'},
          '400': _errorResponse('Dados, função ou senha inválidos'),
          '403': _errorResponse('Sem permissão usuarios.criar'),
          '409': _errorResponse('E-mail já cadastrado'),
        },
      },
      'POST /api/v1/academic/institutions': {
        'summary': 'Cria instituição (endpoint acadêmico)',
        'description':
            'Cria uma INSTITUIÇÃO (code/name), como o endpoint '
            'admin — não um curso.',
        'tags': ['Academic'],
        'requestBody': _jsonBody({
          'type': 'object',
          'required': ['code', 'name'],
          'properties': {
            'code': {'type': 'string'},
            'name': {'type': 'string'},
            'tradeName': {'type': 'string'},
            'cnpj': {'type': 'string'},
            'status': {
              'type': 'string',
              'enum': ['ACTIVE', 'INACTIVE'],
            },
            'isActive': {'type': 'boolean'},
          },
        }),
        'responses': {
          '201': {'description': 'Instituição criada'},
          '400': _errorResponse('Código/nome ausentes ou status inválido'),
          '401': _errorResponse('Não autorizado'),
          '403': _errorResponse('Sem permissão instituicoes.gerenciar'),
          '409': _errorResponse('Código já cadastrado'),
        },
      },
      'POST /api/v1/admin/users': {
        'summary': 'Cria usuário (Admin)',
        'description':
            'Senha em texto com política aplicada e hash Argon2id '
            'no servidor; função inexistente é 400 e e-mail '
            'repetido é 409.',
        'tags': ['Admin'],
        'requestBody': _jsonBody({
          'type': 'object',
          'required': ['name', 'email', 'password'],
          'properties': {
            'name': {'type': 'string'},
            'email': {'type': 'string', 'format': 'email'},
            'password': _passwordSchema(),
            'status': {'type': 'string', 'example': 'ACTIVE'},
            'roleCodes': {
              'description': 'Lista de códigos ou texto separado por vírgula',
            },
          },
        }),
        'responses': {
          '201': {'description': 'Usuário criado'},
          '400': _errorResponse('Dados, função ou senha inválidos'),
          '403': _errorResponse('Sem permissão usuarios.criar'),
          '409': _errorResponse('E-mail já cadastrado'),
        },
      },
      'PUT /api/v1/admin/users/{id}': {
        'summary': 'Edita usuário (Admin); senha nova revoga sessões',
        'description':
            'password em branco mantém a atual. Senha nova passa '
            'pela política e revoga todas as sessões do usuário. '
            'Validação acontece antes de qualquer gravação.',
        'tags': ['Admin'],
        'requestBody': _jsonBody({
          'type': 'object',
          'properties': {
            'name': {'type': 'string'},
            'email': {'type': 'string', 'format': 'email'},
            'password': _passwordSchema(),
            'status': {'type': 'string'},
            'roleCodes': {
              'description': 'Lista de códigos ou texto separado por vírgula',
            },
          },
        }),
        'responses': {
          '200': {'description': 'Usuário editado'},
          '400': _errorResponse('Dados, função ou senha inválidos'),
          '401': _errorResponse('Não autorizado'),
          '403': _errorResponse('Sem permissão usuarios.editar'),
          '404': _errorResponse('Usuário não encontrado'),
        },
      },
      'POST /api/v1/admin/users/{id}/reset-password': {
        'summary': 'Redefine a senha do usuário e revoga as sessões dele',
        'tags': ['Admin'],
        'requestBody': _jsonBody({
          'type': 'object',
          'required': ['password'],
          'properties': {'password': _passwordSchema()},
        }),
        'responses': {
          '200': {
            'description':
                'Senha redefinida; revokedSessions diz quantas '
                'sessões caíram',
          },
          '400': _errorResponse('Senha fora da política'),
          '401': _errorResponse('Não autorizado'),
          '403': _errorResponse('Sem permissão usuarios.editar'),
          '404': _errorResponse('Usuário não encontrado'),
        },
      },
      'GET /api/v1/materials/{id}/diff': {
        'summary': 'Diff entre duas versões do material',
        'description':
            'v1 e v2 são o version_number de duas versões do '
            'mesmo material. Metadados sempre comparados; quando '
            'há texto acessível dos dois lados, diff de linhas '
            '(changes, summary e unified diff em diff). Sem texto '
            '(binário), textAvailable é false.',
        'tags': ['Materials'],
        'parameters': [
          {
            'name': 'id',
            'in': 'path',
            'required': true,
            'schema': {'type': 'integer'},
          },
          {
            'name': 'v1',
            'in': 'query',
            'required': true,
            'schema': {'type': 'integer', 'minimum': 1},
            'description': 'version_number da versão de origem',
          },
          {
            'name': 'v2',
            'in': 'query',
            'required': true,
            'schema': {'type': 'integer', 'minimum': 1},
            'description': 'version_number da versão de destino',
          },
        ],
        'responses': {
          '200': {
            'description': 'Diff calculado',
            'content': {
              'application/json': {
                'schema': {
                  'type': 'object',
                  'properties': {
                    'success': {'type': 'boolean'},
                    'materialId': {'type': 'integer'},
                    'v1': {'type': 'integer'},
                    'v2': {'type': 'integer'},
                    'identical': {'type': 'boolean'},
                    'textAvailable': {'type': 'boolean'},
                    'truncated': {'type': 'boolean'},
                    'summary': {'type': 'object'},
                    'metadataChanges': {'type': 'array'},
                    'changes': {'type': 'array'},
                    'diff': {'type': 'string'},
                  },
                },
              },
            },
          },
          '400': _errorResponse('v1/v2 ausentes ou inválidos'),
          '401': _errorResponse('Não autorizado'),
          '403': _errorResponse('Sem acesso a este material'),
          '404': _errorResponse('Material ou versão não encontrados'),
        },
      },
    };

void main(List<String> args) {
  final checkOnly = args.contains('--check');
  // Etapa 12: concatena a biblioteca inteira na ordem dos `part`
  // declarados em sdui_routes.dart (a ordem original do monolito),
  // para enumerar todas as rotas com os mesmos trechos de handler.
  final mainSource = File('$_routesDir/sdui_routes.dart').readAsStringSync();
  final partNames = RegExp(
    r"^part '([^']+)';",
    multiLine: true,
  ).allMatches(mainSource).map((m) => m.group(1)!);
  final source = <String>[
    mainSource,
    for (final name in partNames) File('$_routesDir/$name').readAsStringSync(),
  ].join('\n');
  final routes = _enumerateRoutes(source);
  final existing = jsonDecode(File(_specPath).readAsStringSync())
      as Map<String, dynamic>;
  final existingPaths =
      (existing['paths'] as Map? ?? const {}).cast<String, dynamic>();
  final overrides = _overrides();

  final paths = <String, Map<String, dynamic>>{};
  for (final route in routes) {
    final preserved = (existingPaths[route.path] as Map?)?[route.method];
    final base = overrides[route.key] ??
        (preserved is Map
            ? Map<String, dynamic>.from(preserved)
            : _generatedOperation(route));
    paths.putIfAbsent(route.path, () => {})[route.method] =
        _normalizeOperation(route, base);
  }
  final sortedPaths = <String, dynamic>{
    for (final path in paths.keys.toList()..sort())
      path: {
        for (final method in _methodOrder)
          if (paths[path]!.containsKey(method)) method: paths[path]![method],
      },
  };

  final components =
      Map<String, dynamic>.from(existing['components'] as Map? ?? const {});
  components['securitySchemes'] = {
    'bearerAuth': {
      'type': 'http',
      'scheme': 'bearer',
      'description':
          'Token opaco de sessão devolvido no login (não é JWT). '
          'Mutações com cookie exigem o cabeçalho x-csrf-token.',
    },
    'cookieAuth': {
      'type': 'apiKey',
      'in': 'cookie',
      'name': 'acessilia_session',
      'description':
          'Sessão do navegador. Mutações exigem x-csrf-token.',
    },
    'webhookAuth': {
      'type': 'http',
      'scheme': 'bearer',
      'description':
          'Token de serviço do webhook do Core (SDUI_WEBHOOK_TOKEN); '
          'sem token configurado o webhook recusa tudo.',
    },
  };
  final schemas =
      Map<String, dynamic>.from(components['schemas'] as Map? ?? const {});
  schemas['ErrorResponse'] = {
    'type': 'object',
    'properties': {
      'success': {'type': 'boolean', 'default': false},
      'error': {'type': 'string'},
      'message': {'type': 'string'},
      'field': {'type': 'string'},
      'errors': {
        'type': 'array',
        'items': {'type': 'string'},
      },
    },
  };
  // Schema referenciado mas nunca definido (documentação antiga
  // tinha $ref quebrado): entra como objeto aberto nomeado, para o
  // documento ser válido sem inventar campos que a rota não promete.
  final referenced = <String>{};
  void collectRefs(Object? value) {
    if (value is Map) {
      for (final entry in value.entries) {
        if (entry.key == r'$ref' && entry.value is String) {
          referenced.add((entry.value as String).split('/').last);
        } else {
          collectRefs(entry.value);
        }
      }
    } else if (value is List) {
      value.forEach(collectRefs);
    }
  }

  collectRefs(sortedPaths);
  for (final name in referenced.toList()..sort()) {
    schemas.putIfAbsent(
      name,
      () => {
        'type': 'object',
        'additionalProperties': true,
        'description':
            'Objeto devolvido pela rota; campos conforme o '
            'handler nas rotas SDUI.',
      },
    );
  }
  components['schemas'] = schemas;

  final usedTags = <String>{
    for (final methods in paths.values)
      for (final operation in methods.values)
        ...(operation['tags'] as List? ?? const []).cast<String>(),
  };
  final tags = <Map<String, dynamic>>[
    for (final tag in (existing['tags'] as List? ?? const []))
      if (usedTags.contains((tag as Map)['name']))
        Map<String, dynamic>.from(tag),
  ];
  for (final tag in usedTags.toList()..sort()) {
    if (!tags.any((t) => t['name'] == tag)) {
      tags.add({'name': tag});
    }
  }

  final spec = <String, dynamic>{
    'openapi': '3.0.3',
    'info': {
      'title': 'Acessília SDUI API',
      'description':
          'API Server-Driven UI (SDUI) com Remote Flutter Widgets '
          '(RFW) para o sistema Acessília, com atenção à LBI (Lei '
          'nº 13.146/2015) e às WCAG 2.2. Este documento é GERADO '
          'das rotas reais por tool/generate_openapi.dart (etapa '
          '11); o catch-all de 404 não é uma operação documentável. '
          'Senha só é aceita em texto sobre TLS, com política '
          'mínima e hash Argon2id no servidor.',
      'version': '1.1.0',
      'contact': {
        'name': 'Entre em contato com o projeto através do site acessilia.org',
      },
    },
    'servers': existing['servers'],
    'paths': sortedPaths,
    'components': components,
    'tags': tags,
  };

  final rendered = '${const JsonEncoder.withIndent('  ').convert(spec)}\n';
  final current = File(_specPath).readAsStringSync();
  if (checkOnly) {
    if (rendered != current) {
      stderr.writeln(
        'openapi.json dessincronizado das rotas. Regenere com: '
        'dart tool/generate_openapi.dart',
      );
      exitCode = 1;
      return;
    }
    stdout.writeln('openapi.json sincronizado (${routes.length} operações).');
    return;
  }
  File(_specPath).writeAsStringSync(rendered);
  stdout.writeln(
    'openapi.json regenerado: ${routes.length} operações em '
    '${sortedPaths.length} caminhos.',
  );
}
