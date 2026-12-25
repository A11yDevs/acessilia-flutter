import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'sdui_fixture_data.dart';

/// Mantém `app/test/fixtures/sdui_screens.json` sincronizado com as
/// telas reais do servidor.
///
/// Os testes de semântica do cliente renderizam essas fixtures via
/// RemoteWidget (36 telas). Se o servidor mudar uma tela e a fixture
/// não for regenerada, o cliente passaria a testar uma tela que não
/// existe mais — este teste falha e aponta o comando de regeneração:
///
///   cd server && dart test/sdui_fixture_data.dart

File? _fixtureFile() {
  const candidates = <String>[
    '../app/test/fixtures/sdui_screens.json',
    'app/test/fixtures/sdui_screens.json',
  ];
  for (final path in candidates) {
    final file = File(path);
    if (file.existsSync()) return file;
  }
  return null;
}

/// Telas do switch de `ScreenBuilders.buildScreen`, lidas do fonte
/// para tela nova entrar na cobertura sem editar este teste.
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
  group('fixtures SDUI do cliente', () {
    test('cobrem todas as telas do switch de buildScreen', () {
      final fromSource = _screenIdsFromSource();
      expect(
        fromSource,
        isNotEmpty,
        reason:
            'não consegui enumerar as telas do switch; a cobertura de '
            'semântica não pode encolher em silêncio',
      );
      expect(
        sduiFixtureScreenIds.toSet(),
        fromSource.toSet(),
        reason:
            'lista de fixtures difere das telas do servidor; atualize '
            'sduiFixtureScreenIds em sdui_fixture_data.dart e regenere',
      );
      expect(sduiFixtureScreenIds, hasLength(36));
    });

    test('arquivo de fixtures está sincronizado com o servidor', () {
      final file = _fixtureFile();
      expect(
        file,
        isNotNull,
        reason:
            'app/test/fixtures/sdui_screens.json não encontrado; gere '
            'com: cd server && dart test/sdui_fixture_data.dart',
      );
      final onDisk = jsonDecode(file!.readAsStringSync());
      final expected = buildSduiFixtures();
      expect(
        jsonEncode(onDisk),
        jsonEncode(expected),
        reason:
            'fixture desatualizada em relação a screen_builders.dart; '
            'regenere com: cd server && dart test/sdui_fixture_data.dart '
            'e rode os testes de semântica do cliente de novo',
      );
    });

    test('toda tela tem variante ready renderizável e dados JSON', () {
      final fixtures = buildSduiFixtures();
      final screens = fixtures['screens']! as List<Object?>;
      expect(screens, hasLength(sduiFixtureScreenIds.length));
      for (final raw in screens) {
        final screen = raw! as Map<String, Object?>;
        final variants = screen['variants']! as Map<String, Object?>;
        expect(
          variants.keys,
          contains('ready'),
          reason: '${screen['screenId']}',
        );
        for (final entry in variants.entries) {
          final payload = entry.value! as Map<String, Object?>;
          expect(payload['screenId'], screen['screenId']);
          expect(
            (payload['title']! as String).trim(),
            isNotEmpty,
            reason: '${screen['screenId']}/${entry.key}: título vazio',
          );
          expect(
            payload['rfwtxt']! as String,
            contains('widget root'),
            reason: '${screen['screenId']}/${entry.key}: sem widget root',
          );
          // initialData precisa sobreviver ao JSON que o cliente recebe.
          expect(
            () => jsonEncode(payload['initialData']),
            returnsNormally,
            reason: '${screen['screenId']}/${entry.key}: initialData',
          );
        }
      }
    });
  });
}
