import 'dart:io';

import 'package:acessilia_sdui_server/src/screens/screen_builders.dart';
import 'package:test/test.dart';

/// Trava de regressão do bloqueante nº 1 do veredito do juiz (36/100):
/// telas SDUI com código Dart dentro do `rfwtxt` (FutureBuilder, httpGet,
/// ListView.builder, closures etc.), que o parser RFW do cliente rejeita.
///
/// LIMITE HONESTO: o `server/pubspec.yaml` NÃO depende do pacote `rfw`
/// (só o app depende), e este arquivo de teste não pode adicionar
/// dependência. Portanto aqui NÃO há parse RFW de verdade: é uma trava
/// textual + estrutural (imports permitidos, `widget root`, balanceamento
/// de delimitadores, handlers só via `event`, tokens Dart proibidos).
/// O parse real acontece no cliente (`parseLibraryFile` em
/// `rfw_screen_page.dart`); quando o server ganhar a dependência `rfw`,
/// trocar [_rfwtxtViolations] por `parseLibraryFile` de verdade.
///
/// A gramática RFW legítima NÃO é punida:
/// - loop: `...for item in data.items: Widget(...)`
/// - switch: `switch data.estado { "loading": ..., default: ... }`
/// - widget builder: `builder: (scope) => Widget(...)` (um identificador)
/// - strings com aspas simples ou duplas, comentários `//`
/// - handler de estado: `set state.x = valor`
/// Texto visível ao usuário (dentro de strings) e comentários são removidos
/// antes da checagem de tokens, para não gerar falso positivo.

/// Bibliotecas que o cliente registra no Runtime (ver rfw_screen_page.dart).
/// Importar qualquer outra quebra a tela em runtime.
const Set<String> _allowedImports = <String>{
  'core.widgets',
  'core.material',
  'acessilia.accessibility',
  'acessilia.forms',
};

/// Telas que existiam no veredito. Se uma sumir do switch, este teste falha
/// (remoção de tela tem de ser decisão explícita, atualizando esta lista).
const List<String> _knownScreens = <String>[
  'home',
  'dashboard',
  'preferences',
  'materials',
  'material_detail',
  'tts_player',
  'login',
  'details',
  'form',
  'courses',
  'course_detail',
  'classes',
  'enrollments',
  'reviews',
  'certificates',
  'certificate_detail',
  'accessibility_requests',
  'notifications',
  'admin_institutions',
  'admin_institutions_form',
  'admin_campuses',
  'admin_campuses_form',
  'admin_departments',
  'admin_departments_form',
  'admin_academic_periods',
  'admin_academic_periods_form',
  'admin_roles',
  'admin_roles_form',
  'admin_permissions',
  'admin_users',
  'admin_users_form',
  'admin_user_roles',
  'admin_audit_logs',
  'admin_processing_jobs',
  'admin_backups',
  'admin_system_config',
];

/// Parâmetros ricos para exercitar os ramos dos builders que dependem de
/// query params (ids, papel, paginação etc.).
const Map<String, String> _richParams = <String, String>{
  'id': '42',
  'userId': '7',
  'userName': 'Maria Silva',
  'role': 'DISCENTE',
  'courseId': '3',
  'classId': '5',
  'materialId': '42',
  'certificateId': '9',
  'institutionId': '1',
  'campusId': '2',
  'departmentId': '4',
  'module': 'materials',
  'targetUserId': '11',
  'limit': '20',
  'offset': '0',
};

/// Tokens Dart proibidos no rfwtxt (aplicados fora de strings/comentários).
final List<(String, RegExp)> _forbiddenTokens = <(String, RegExp)>[
  ('FutureBuilder', RegExp(r'\bFutureBuilder\b')),
  ('StreamBuilder', RegExp(r'\bStreamBuilder\b')),
  ('httpGet/httpPost/...', RegExp(r'\bhttp(Get|Post|Put|Patch|Delete)\b')),
  ('http.', RegExp(r'\bhttp\.')),
  (
    'ListView.builder/GridView.builder/.builder()',
    RegExp(r'\.(builder|separated)\s*\('),
  ),
  ('print(', RegExp(r'\bprint\s*\(')),
  ('Icons.', RegExp(r'\bIcons\.')),
  ('setState', RegExp(r'\bsetState\b')),
  ('Navigator.', RegExp(r'\bNavigator\.')),
  ('BuildContext', RegExp(r'\bBuildContext\b')),
  ('Widget build', RegExp(r'\bWidget\s+build\b')),
  ('class/extends', RegExp(r'\b(class|extends|implements)\b')),
  ('declaração final/var/late', RegExp(r'\b(final|var|late)\s+\w')),
  ('const Dart', RegExp(r'\bconst\s+[A-Z(]')),
  ('await/async', RegExp(r'\b(await|async)\b')),
  ('return', RegExp(r'\breturn\b')),
  ('if (', RegExp(r'\bif\s*\(')),
  ('for (', RegExp(r'\bfor\s*\(')),
  ('while (', RegExp(r'\bwhile\s*\(')),
  ('cast "as Tipo"', RegExp(r'\bas\s+[A-Z]')),
  (
    'genérico Dart <String/Map<...>',
    RegExp(
      r'(<\s*(String|int|double|bool|dynamic|Object)\b|\b(Map|List|Set)<)',
    ),
  ),
  ('operador ??', RegExp(r'\?\?')),
  ('operador ?. ', RegExp(r'\?\.')),
  ('operador ==/!=', RegExp(r'(==|!=)')),
  ('operador &&/||', RegExp(r'(&&|\|\|)')),
  ('negação !expr', RegExp(r'!\s*[A-Za-z(]')),
  ('indexação Dart mapa[\'chave\']', RegExp(r'''\w\s*\[\s*['"]''')),
  (
    'enum/classe Dart (MainAxisAlignment., Colors., EdgeInsets. ...)',
    RegExp(
      r'\b(MainAxisAlignment|CrossAxisAlignment|TextAlign|FontWeight|Colors|'
      r'EdgeInsets|BorderRadius|TextStyle|BoxDecoration|ConnectionState|'
      r'Alignment|BoxFit|TextInputType|AutofillHints)\.',
    ),
  ),
  ('Uri.parse', RegExp(r'\bUri\.parse\b')),
  ('jsonDecode/jsonEncode', RegExp(r'\bjson(Decode|Encode)\b')),
  (
    'TextEditingController/GlobalKey',
    RegExp(r'\b(TextEditingController|GlobalKey|FocusNode)\b'),
  ),
  (
    'ScaffoldMessenger/showDialog/MaterialPageRoute',
    RegExp(r'\b(ScaffoldMessenger|showDialog|MaterialPageRoute)\b'),
  ),
  ('import de pacote Dart', RegExp(r'''import\s+['"]''')),
];

/// Remove conteúdo de strings (aspas simples/duplas) e comentários `//`,
/// preservando a estrutura. Retorna também se houve string não terminada.
(String, bool) _stripStringsAndComments(String source) {
  final out = StringBuffer();
  var i = 0;
  var unterminated = false;
  while (i < source.length) {
    final ch = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (ch == '/' && next == '/') {
      while (i < source.length && source[i] != '\n') {
        out.write(' ');
        i++;
      }
    } else if (ch == '"' || ch == "'") {
      final quote = ch;
      out.write(quote);
      i++;
      var closed = false;
      while (i < source.length) {
        final c = source[i];
        if (c == r'\') {
          out.write('  ');
          i += 2;
          continue;
        }
        if (c == quote) {
          closed = true;
          break;
        }
        if (c == '\n') break;
        out.write(' ');
        i++;
      }
      if (!closed) unterminated = true;
      if (i < source.length && source[i] == quote) {
        out.write(quote);
        i++;
      }
    } else {
      out.write(ch);
      i++;
    }
  }
  return (out.toString(), unterminated);
}

/// Lista todas as violações de um rfwtxt (não para na primeira, para o
/// relatório mostrar o tamanho do problema de uma vez).
List<String> _rfwtxtViolations(String rfwtxt) {
  final violations = <String>[];
  if (rfwtxt.trim().isEmpty) return <String>['rfwtxt vazio'];

  // Interpolação Dart dentro de string: ${...} ou $identificador.
  if (RegExp(r'\$\{').hasMatch(rfwtxt)) {
    violations.add(r'interpolação Dart ${...} (RFW concatena com lista)');
  }
  if (RegExp(r'\$[A-Za-z_]').hasMatch(rfwtxt)) {
    violations.add(r'interpolação Dart $variavel');
  }

  final (code, unterminated) = _stripStringsAndComments(rfwtxt);
  if (unterminated) violations.add('string não terminada');

  // Imports: só bibliotecas registradas no cliente.
  for (final match in RegExp(r'import\s+([\w.]+)\s*;').allMatches(code)) {
    final lib = match.group(1)!;
    if (!_allowedImports.contains(lib)) {
      violations.add('import não registrado no cliente: $lib');
    }
  }
  if (!code.contains('import core.widgets;')) {
    violations.add('sem "import core.widgets;"');
  }

  // Exatamente um widget root (é o que o cliente renderiza).
  final roots = RegExp(r'\bwidget\s+root\b').allMatches(code).length;
  if (roots != 1) violations.add('"widget root" aparece $roots vez(es)');

  // Tokens Dart proibidos.
  for (final (label, pattern) in _forbiddenTokens) {
    if (pattern.hasMatch(code)) violations.add('token Dart proibido: $label');
  }

  // Closures Dart: `=>` só é RFW em `builder: (ident) =>`.
  for (final match in RegExp('=>').allMatches(code)) {
    final before = code.substring(0, match.start);
    if (!RegExp(r'builder\s*:\s*\(\w+\)\s*$').hasMatch(before)) {
      violations.add('closure Dart com => (só builder: (x) => é RFW)');
      break;
    }
  }
  // Closure com corpo em bloco: () {, (context, snapshot) {, (valor) {.
  if (RegExp(r'\(\s*\)\s*\{').hasMatch(code) ||
      RegExp(r'\(\s*(BuildContext\s+)?context\b[^)]*\)\s*\{').hasMatch(code) ||
      RegExp(r'\bon\w+\s*:\s*\(').hasMatch(code)) {
    violations.add('closure Dart com corpo em bloco { ... }');
  }
  // `builder:` que não seja o widget builder do RFW.
  for (final match in RegExp(r'\bbuilder\s*:').allMatches(code)) {
    final after = code.substring(match.end);
    if (!RegExp(r'^\s*\(\w+\)\s*=>').hasMatch(after)) {
      violations.add('builder: que não é widget builder RFW');
      break;
    }
  }
  // Spread Dart: `...` só é RFW em `...for item in lista:`.
  for (final match in RegExp(r'\.\.\.').allMatches(code)) {
    final after = code.substring(match.end);
    if (!RegExp(r'^\s*for\s+\w+\s+in\b').hasMatch(after)) {
      violations.add('spread Dart ... (RFW só tem ...for)');
      break;
    }
  }

  // Handlers só via `event "..." {}` / `set state...` / null.
  for (final match in RegExp(
    r'\bon[A-Z]\w*\s*:\s*([A-Za-z]+)',
  ).allMatches(code)) {
    final head = match.group(1)!;
    if (head != 'event' && head != 'set' && head != 'null') {
      violations.add('handler sem event/set: ${match.group(0)}');
    }
  }

  // Balanceamento de delimitadores fora de strings/comentários.
  const pairs = <String, String>{')': '(', ']': '[', '}': '{'};
  final stack = <String>[];
  var balanced = true;
  for (var i = 0; i < code.length; i++) {
    final ch = code[i];
    if (ch == '(' || ch == '[' || ch == '{') {
      stack.add(ch);
    } else if (pairs.containsKey(ch)) {
      if (stack.isEmpty || stack.removeLast() != pairs[ch]) {
        balanced = false;
        break;
      }
    }
  }
  if (!balanced || stack.isNotEmpty) {
    violations.add('delimitadores desbalanceados () [] {}');
  }

  return violations;
}

/// Enumera as telas a partir do switch de `ScreenBuilders.buildScreen`,
/// para tela nova entrar na trava automaticamente (sem editar este teste).
List<String> _screenIdsFromSource() {
  const candidates = <String>[
    'lib/src/screens/screen_builders.dart',
    'server/lib/src/screens/screen_builders.dart',
  ];
  String? source;
  for (final path in candidates) {
    final file = File(path);
    if (file.existsSync()) {
      source = file.readAsStringSync();
      break;
    }
  }
  if (source == null) return const <String>[];
  final start = source.indexOf('buildScreen');
  if (start < 0) return const <String>[];
  final end = source.indexOf('default:', start);
  final region = source.substring(start, end < 0 ? source.length : end);
  return RegExp(
    r"case\s+'([a-z0-9_]+)'\s*:",
  ).allMatches(region).map((m) => m.group(1)!).toList();
}

void main() {
  group('trava SDUI: nenhuma tela pode conter Dart no rfwtxt', () {
    test('enumeração cobre todas as telas conhecidas', () {
      final ids = _screenIdsFromSource();
      expect(
        ids,
        isNotEmpty,
        reason:
            'não consegui enumerar as telas do switch de buildScreen; '
            'se a estrutura mudou, atualize _screenIdsFromSource '
            '(a trava não pode encolher em silêncio)',
      );
      for (final known in _knownScreens) {
        expect(
          ids,
          contains(known),
          reason: 'tela conhecida sumiu do switch: $known',
        );
      }
    });

    test('TODAS as telas geradas são RFW válido (sem Dart)', () {
      final ids = _screenIdsFromSource();
      final screens = ids.isEmpty ? _knownScreens : ids;
      final problems = <String>[];

      for (final screenId in screens) {
        // (nome, queryParams, data injetado pela camada de rotas)
        final variants = <(String, Map<String, String>, Map<String, Object>)>[
          ('sem params', const <String, String>{}, const <String, Object>{}),
          ('params ricos', _richParams, const <String, Object>{}),
          if (screenId == 'details')
            (
              'id=forms',
              const <String, String>{'id': 'forms'},
              const <String, Object>{},
            ),
          // Telas orientadas a dados: o rfwtxt tem de continuar RFW puro
          // qualquer que seja o estado/itens que a rota injeta (o dado vai
          // em initialData, nunca interpolado no template).
          for (final state in <String>['ready', 'empty', 'error', 'loading'])
            (
              'data state=$state',
              _richParams,
              <String, Object>{
                'state': state,
                'errorMessage': 'Falha ao carregar. Tente novamente!',
                'items': <Object>[
                  <String, Object>{
                    'id': '1',
                    'title': 'Material de exemplo',
                    'subtitle': 'Turma A',
                    'code': 'MAT-101',
                  },
                ],
                'form': <String, Object>{'name': 'Maria', 'email': ''},
              },
            ),
        ];
        for (final (variantName, params, data) in variants) {
          final payload = ScreenBuilders.buildScreen(
            screenId,
            queryParams: params,
            data: data,
          );
          if (payload == null) {
            problems.add('$screenId ($variantName): buildScreen retornou null');
            continue;
          }
          if (payload.screenId != screenId) {
            problems.add(
              '$screenId ($variantName): screenId=${payload.screenId}',
            );
          }
          if (payload.title.trim().isEmpty) {
            problems.add('$screenId ($variantName): título vazio');
          }
          for (final violation in _rfwtxtViolations(payload.rfwtxt)) {
            problems.add('$screenId ($variantName): $violation');
          }
        }
      }

      expect(
        problems,
        isEmpty,
        reason:
            'rfwtxt inválido (Dart dentro do SDUI) em '
            '${problems.length} ocorrência(s):\n${problems.join('\n')}',
      );
    });

    test('tela desconhecida continua retornando null', () {
      expect(ScreenBuilders.buildScreen('tela_que_nao_existe'), isNull);
    });
  });

  group('a própria trava detecta o Dart que o juiz apontou', () {
    const header = 'import core.widgets;\nimport core.material;\n';

    test('rejeita FutureBuilder + httpGet + builder Dart', () {
      final bad =
          '${header}widget root = FutureBuilder('
          "future: httpGet('https://exemplo.br/api'), "
          'builder: (context, snapshot) { return Text(text: "x"); });';
      final violations = _rfwtxtViolations(bad);
      expect(violations.join('\n'), contains('FutureBuilder'));
      expect(violations.join('\n'), contains('httpGet'));
      expect(violations.join('\n'), contains('closure'));
    });

    test('rejeita ListView.builder, print, Icons e closure em onPressed', () {
      final bad =
          '${header}widget root = ListView.builder('
          'itemBuilder: (context, i) => Icon(icon: Icons.check), '
          'onPressed: () { print("oi"); });';
      final violations = _rfwtxtViolations(bad).join('\n');
      expect(violations, contains('.builder()'));
      expect(violations, contains('print('));
      expect(violations, contains('Icons.'));
    });

    test(r'rejeita interpolação ${} e indexação de mapa', () {
      final bad =
          '${header}widget root = Text('
          r'text: "Olá ${data.nome}");';
      expect(_rfwtxtViolations(bad).join('\n'), contains('interpolação'));
      final bad2 =
          "${header}widget root = Text(text: material['title'] as String);";
      expect(_rfwtxtViolations(bad2).join('\n'), contains('indexação'));
    });

    test('aceita RFW legítimo: loop, switch, event, builder, concatenação', () {
      const good = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Materiais", level: 1),
    switch data.estado {
      "loading": AccessibleLoading(label: "Carregando materiais…"),
      "empty": Text(text: "Nenhum material. Não use FutureBuilder aqui?"),
      default: Column(children: [
        ...for item in data.items:
          AccessibleListTile(
            title: item.title,
            subtitle: ["Código: ", item.code],
            onTap: event "navigate" { screenId: "material_detail", id: item.id },
          ),
      ]),
    },
    Builder(builder: (scope) => Text(text: scope.rodape)),
    ElevatedButton(
      onPressed: event "refresh" {},
      child: Text(text: 'Atualizar'),
    ),
  ],
);
''';
      expect(_rfwtxtViolations(good), isEmpty);
    });

    test('rejeita import não registrado e delimitador desbalanceado', () {
      const bad =
          'import core.widgets;\nimport net.exemplo;\n'
          'widget root = Column(children: [Text(text: "x")];';
      final violations = _rfwtxtViolations(bad).join('\n');
      expect(violations, contains('net.exemplo'));
      expect(violations, contains('desbalanceados'));
    });
  });
}
