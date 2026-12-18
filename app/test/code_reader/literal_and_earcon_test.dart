import 'dart:typed_data';

import 'package:acessilia_app/src/code_reader/code_reader_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  group('Modo literal', () {
    final lit = LiteralVerbalizer(loadPack());

    test('operadores são lidos caractere por caractere', () {
      expect(lit.verbalize('a === b'), 'a igual igual igual b');
      expect(lit.verbalize('x && !y;'), 'x e comercial e comercial exclamação y ponto e vírgula');
    });

    test('indentação é anunciada no início da linha', () {
      expect(lit.verbalize('    return 0;'), '4 espaços return 0 ponto e vírgula');
      expect(lit.verbalize('\t  x'), '1 tab e 2 espaços x');
    });

    test('resumo de nó com várias linhas: primeira linha e contagem', () {
      expect(lit.summary('if (a) {\n  b();\n}'), 'if abre parêntese a fecha parêntese abre chave, 3 linhas');
    });

    test('espaços internos só com a preferência ligada', () {
      final verbose = LiteralVerbalizer(loadPack(), announceSpaces: true);
      expect(verbose.verbalize('a  b'), 'a 2 espaços b');
    });
  });

  group('Earcons', () {
    const synth = EarconSynth();

    test('todos os earcons ficam abaixo de 150 ms e de 0 dBFS', () {
      for (final e in Earcon.values) {
        final spec = EarconSpec.forEvent(e, level: 3, indentDelta: 1);
        expect(spec.durationMs, lessThanOrEqualTo(150), reason: e.name);
        final samples = synth.render(spec);
        final peak = samples.fold<double>(0, (m, s) => s.abs() > m ? s.abs() : m);
        expect(peak, greaterThan(0), reason: '${e.name} não pode ser silencioso');
        expect(peak, lessThan(0.5), reason: '${e.name} deve ficar bem abaixo da fala');
      }
    });

    test('entrar sobe e sair desce', () {
      final enter = EarconSpec.forEvent(Earcon.scopeEnter).tones;
      final exit = EarconSpec.forEvent(Earcon.scopeExit).tones;
      expect(enter.last.frequency, greaterThan(enter.first.frequency));
      expect(exit.last.frequency, lessThan(exit.first.frequency));
    });

    test('expandir sobe, recolher desce, e os dois não soam como entrar e sair', () {
      final expand = EarconSpec.forEvent(Earcon.expand).tones.single;
      final collapse = EarconSpec.forEvent(Earcon.collapse).tones.single;
      expect(expand.frequencyEnd!, greaterThan(expand.frequency));
      expect(collapse.frequencyEnd!, lessThan(collapse.frequency));
      // Entrar e sair são dois tons em degrau; expandir e recolher, um deslizando.
      expect(EarconSpec.forEvent(Earcon.scopeEnter).tones, hasLength(2));
      expect(expand.waveform, isNot(Waveform.sine));
    });

    test('selecionar é agudo e curto', () {
      final spec = EarconSpec.forEvent(Earcon.select);
      expect(spec.tones.first.frequency, greaterThan(1000));
      expect(spec.durationMs, lessThanOrEqualTo(80));
    });

    test('cada evento tem um som diferente dos outros', () {
      final seen = <String>{};
      for (final e in Earcon.values) {
        final samples = synth.render(EarconSpec.forEvent(e));
        final sig = '${samples.length}:${samples.take(400).map((s) => (s * 1000).round()).join(',')}';
        expect(seen.add(sig), isTrue, reason: '${e.name} soa igual a outro evento');
      }
    });

    test('profundidade: dois semitons por nível (nível 6 = uma oitava)', () {
      expect(EarconSpec.depthFrequency(6), closeTo(2 * EarconSpec.depthFrequency(0), 0.001));
    });

    test('WAV PCM 16 bits mono válido', () {
      final wav = synth.toWav(synth.render(EarconSpec.forEvent(Earcon.boundary)));
      final b = ByteData.sublistView(wav);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(b.getUint16(22, Endian.little), 1);
      expect(b.getUint32(24, Endian.little), 44100);
      expect(b.getUint16(34, Endian.little), 16);
      expect(b.getUint32(40, Endian.little), wav.length - 44);
    });
  });

  group('LocalScopeEnricher', () {
    test('parâmetro: declaração na linha 1 e referências no arquivo', () async {
      final cst = loadCst('exemplo');
      final doc = SemanticSerializer(pack: loadPack()).serialize(cst.source, cst.root);
      await applyEnrichers(doc, cst.source, cst.root, <SemanticEnricher>[LocalScopeEnricher()]);
      final peso = doc.byId('program/function_declaration:0/parameters:0/identifier:0')!;
      expect(peso.semantics?.declaration?.start.line, 0);
      expect(peso.semantics?.referenceCount, 3);
    });
  });
}
