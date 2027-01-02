import 'dart:io';

import 'package:acessilia_sdui_server/src/screens/screen_builders.dart';
import 'package:test/test.dart';

import 'vendor/rfw_formats/model.dart';
import 'vendor/rfw_formats/text.dart';

/// Trava de regressão: toda tela SDUI servida tem de ser RFW válido de
/// verdade, parseado pelo mesmo `parseLibraryFile` que o cliente usa.
///
/// Por que vendorizado: `package:rfw` exige o Flutter SDK
/// (`dart pub get` num pacote Dart puro falha com "rfw requires the
/// Flutter SDK"), e o servidor é Dart puro. O subconjunto
/// `formats` do rfw (parser de texto + modelo) não depende de
/// Flutter, então ele vive em `test/vendor/rfw_formats/` (BSD-3,
/// rfw 2.0.0, a versão do app) só para este teste. Quando o app
/// trocar a versão do rfw, re-vendorizar de lá.

/// Bibliotecas que o cliente registra no Runtime (ver rfw_screen_page.dart).
/// Importar qualquer outra quebra a tela em runtime.
const Set<String> _allowedImports = <String>{
  'core.widgets',
  'core.material',
  'acessilia.accessibility',
  'acessilia.forms',
  'acessilia.code',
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
  'code_reader',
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

/// Parse real + checagens que o parser sozinho não faz: existe widget
/// `root` (é o que o cliente renderiza) e todo import é uma biblioteca
/// registrada no cliente.
List<String> _parseProblems(String rfwtxt) {
  // O parser aceita `${...}` como texto literal (RFW não interpola):
  // a tela mostraria o código cru ao usuário. Guarda mínima só para
  // isso; todo o resto é o parse real abaixo.
  if (RegExp(r'\$\{|\$[A-Za-z_]').hasMatch(rfwtxt)) {
    return <String>[r'interpolação Dart ${...} no rfwtxt (RFW não interpola)'];
  }
  final RemoteWidgetLibrary library;
  try {
    library = parseLibraryFile(rfwtxt);
  } catch (e) {
    return <String>['parseLibraryFile rejeitou: $e'];
  }
  final problems = <String>[];
  final widgetNames = library.widgets.map((w) => w.name).toSet();
  if (!widgetNames.contains('root')) {
    problems.add('sem widget "root" (widgets: $widgetNames)');
  }
  for (final import in library.imports) {
    final name = import.name.parts.join('.');
    if (!_allowedImports.contains(name)) {
      problems.add('import não registrado no cliente: $name');
    }
  }
  if (!library.imports.any((i) => i.name.parts.join('.') == 'core.widgets')) {
    problems.add('sem "import core.widgets;"');
  }
  return problems;
}

void main() {
  group('trava SDUI: toda tela parseia com o parser RFW real', () {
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

    test('TODAS as telas geradas são RFW válido (parse real)', () {
      final ids = _screenIdsFromSource();
      final screens = ids.isEmpty ? _knownScreens : ids;
      final problems = <String>[];
      var parsed = 0;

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
                'errorAction': 'login',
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
          for (final problem in _parseProblems(payload.rfwtxt)) {
            problems.add('$screenId ($variantName): $problem');
          }
          parsed++;
        }
      }

      expect(parsed, greaterThan(200));
      expect(
        problems,
        isEmpty,
        reason:
            'rfwtxt inválido em ${problems.length} ocorrência(s):\n'
            '${problems.join('\n')}',
      );
    });

    test('tela desconhecida continua retornando null', () {
      expect(ScreenBuilders.buildScreen('tela_que_nao_existe'), isNull);
    });
  });

  group('o parser real rejeita o Dart que o juiz apontou', () {
    const header = 'import core.widgets;\nimport core.material;\n';

    test('rejeita FutureBuilder + httpGet + closure Dart', () {
      const bad =
          '${header}widget root = FutureBuilder('
          "future: httpGet('https://exemplo.br/api'), "
          'builder: (context, snapshot) { return Text(text: "x"); });';
      expect(_parseProblems(bad), isNotEmpty);
    });

    test(r'rejeita interpolação ${} e indexação de mapa', () {
      const bad =
          '${header}widget root = Text('
          r'text: "Olá ${data.nome}");';
      expect(_parseProblems(bad), isNotEmpty);
      const bad2 =
          "${header}widget root = Text(text: material['title'] as String);";
      expect(_parseProblems(bad2), isNotEmpty);
    });

    test('aceita RFW legítimo: loop, switch, event, concatenação', () {
      const good = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Materiais", level: 2),
    switch data.estado {
      "loading": AccessibleLoading(label: "Carregando materiais…"),
      "empty": Text(text: "Nenhum material."),
      default: Column(children: [
        ...for item in data.items:
          AccessibleListTile(
            title: item.title,
            subtitle: ["Código: ", item.code],
            onTap: event "navigate" { screenId: "material_detail", id: item.id },
          ),
      ]),
    },
    ElevatedButton(
      onPressed: event "refresh" {},
      child: Text(text: 'Atualizar'),
    ),
  ],
);
''';
      expect(_parseProblems(good), isEmpty);
    });

    test('rejeita import não registrado e falta de root', () {
      const bad =
          'import core.widgets;\nimport net.exemplo;\n'
          'widget root = Column(children: [Text(text: "x")]);';
      expect(_parseProblems(bad).join('\n'), contains('net.exemplo'));
      const noRoot = '${header}widget outra = Text(text: "x");';
      expect(_parseProblems(noRoot).join('\n'), contains('root'));
    });
  });
}
