import 'dart:convert';

import 'package:acessilia_app/src/code_reader/code_reader_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Object? _roundTrip(Object? o) => jsonDecode(jsonEncode(o));

const Map<String, String> _fileSummary = <String, String>{
  'javascript': 'programa',
  'python': 'módulo',
  'java': 'arquivo Java',
};

void main() {
  for (final language in CodeLanguage.builtInIds) {
    group('Casos especiais em $language', () {
      for (final name in <String>['vazio', 'comentarios']) {
        test('$name gera o mesmo JSON que a referência', () {
          final doc = serializeFixture(name, language: language);
          expect(_roundTrip(doc.toJson()), equals(loadGolden('$name.semantic.json', language: language)));
        });
      }

      test('arquivo vazio é anunciado como vazio e a navegação não quebra', () {
        final doc = serializeFixture('vazio', language: language);
        expect(doc.root.speechSummary, '${_fileSummary[language]}, vazio');
        expect(doc.root.children, isEmpty);
        final nav = TreeNavigator(doc);
        nav.next();
        nav.previous();
        nav.first();
        nav.last();
        expect(nav.focused.id, doc.root.id);
      });

      test('arquivo só com comentários diz quantos comentários tem', () {
        final doc = serializeFixture('comentarios', language: language);
        expect(doc.root.speechSummary, '${_fileSummary[language]}, vazio, 3 comentários');
        final texts = doc.root.children.map((n) => n.speechSummary).toList();
        expect(texts.first, 'comentário: Arquivo só com comentários.');
        // O `*` que abre as linhas de um comentário em bloco não é lido.
        expect(texts.where((t) => t.contains('*')), isEmpty);
      });
    });
  }

  group('Arquivo grande (cerca de 10 mil linhas)', () {
    for (final language in CodeLanguage.builtInIds) {
      test('$language: serializa e navega dentro do orçamento', () {
        final one = loadCst('exemplo', language: language);
        final lines = '\n'.allMatches(one.source).length + (one.source.endsWith('\n') ? 0 : 1);
        final times = (10000 / lines).ceil();
        final big = repeatCst(one, times);
        final lang = loadLanguage(language);
        final serializer = SemanticSerializer(pack: loadPack(language: language), policy: lang.policy, language: lang.id);

        final sw = Stopwatch()..start();
        final doc = serializer.serialize(big.source, big.root);
        final serializeMs = sw.elapsedMilliseconds;

        // Cada cópia do exemplo vira o mesmo número de itens na raiz.
        final single = serializeFixture('exemplo', language: language);
        expect(doc.root.children.length, single.root.children.length * times);
        expect(doc.root.children.last.speechSummary, single.root.children.last.speechSummary);

        sw
          ..reset()
          ..start();
        final nav = TreeNavigator(doc);
        for (var i = 0; i < 2000; i++) {
          nav.next();
        }
        final navMs = sw.elapsedMilliseconds;
        // ignore: avoid_print
        print('$language: ${big.source.split('\n').length} linhas, ${doc.allNodes.length} nós, '
            'serialização $serializeMs ms, 2000 passos de navegação $navMs ms');

        // Orçamentos folgados: o objetivo é pegar regressões grandes, não medir.
        expect(serializeMs, lessThan(15000));
        expect(navMs / 2000, lessThan(50)); // meta de #11: menos de 50 ms por nó
      });
    }
  });

  shebangTests();

  group('Detecção de linguagem por extensão', () {
    final langs = CodeLanguage.builtInIds.map(loadLanguage).toList();
    String? detect(String name) => CodeLanguage.detect(langs, name)?.id;

    test('extensões conhecidas, sem diferenciar maiúsculas', () {
      expect(detect('a.js'), 'javascript');
      expect(detect('a.MJS'), 'javascript');
      expect(detect('a.jsx'), 'javascript');
      expect(detect('script.py'), 'python');
      expect(detect('Frete.JAVA'), 'java');
    });

    test('caminho com pastas e pontos no meio', () {
      expect(detect('src/meu.modulo/util.py'), 'python');
      expect(detect(r'C:\projetos\app.v2\Main.java'), 'java');
    });

    test('sem extensão ou extensão desconhecida não adivinha', () {
      expect(detect('Makefile'), isNull);
      expect(detect('a.rb'), isNull);
      expect(detect('.gitignore'), isNull);
      expect(detect(''), isNull);
    });
  });
}

void shebangTests() {
  final langs = CodeLanguage.builtInIds.map(loadLanguage).toList();
  String? detect(String name, String source) => CodeLanguage.detect(langs, name, source: source)?.id;

  group('Detecção de linguagem por shebang (#3)', () {
    test('env e caminho direto', () {
      expect(detect('script', '#!/usr/bin/env python3\nprint(1)\n'), 'python');
      expect(detect('script', '#!/usr/bin/python\n'), 'python');
      expect(detect('cli', '#!/usr/bin/env node\n'), 'javascript');
      expect(detect('Main', '#!/usr/bin/java --source 21\n'), 'java');
    });

    test('opções do env, versão no nome e BOM', () {
      expect(detect('a', '#!/usr/bin/env -S node --no-warnings\n'), 'javascript');
      expect(detect('a', '#!/usr/bin/env NODE_ENV=prod node\n'), 'javascript');
      expect(detect('a', '#!/usr/local/bin/python3.12\n'), 'python');
      expect(detect('a', '\uFEFF#!/usr/bin/env pypy3\n'), 'python');
    });

    test('a extensão vence o shebang', () {
      expect(detect('a.js', '#!/usr/bin/env python3\n'), 'javascript');
    });

    test('sem shebang, shebang vazio ou programa desconhecido', () {
      expect(detect('a', 'print(1)\n'), isNull);
      expect(detect('a', '#!\n'), isNull);
      expect(detect('a', '#!/bin/bash\necho oi\n'), isNull);
      expect(detect('a', ' #!/usr/bin/env node\n'), isNull); // precisa estar no início
    });

    test('a linha #! é falada como linha de execução', () {
      final js = serializeFixture('shebang');
      expect(js.root.children.first.speechSummary, 'linha de execução, programa node');
      final py = serializeFixture('shebang', language: 'python');
      expect(py.root.children.first.speechSummary, 'linha de execução, programa python3');
      expect(py.root.children[1].speechSummary, 'comentário: Script de linha de comando.');
    });

    for (final language in <String>['javascript', 'python']) {
      test('shebang em $language gera o mesmo JSON que a referência', () {
        final doc = serializeFixture('shebang', language: language);
        expect(jsonDecode(jsonEncode(doc.toJson())), equals(loadGolden('shebang.semantic.json', language: language)));
      });
    }
  });
}
