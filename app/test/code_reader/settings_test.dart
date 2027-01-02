import 'package:acessilia_app/src/code_reader/code_reader_core.dart';
import 'package:acessilia_app/src/code_reader/settings/shared_preferences_settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('CodeReaderSettings (#14)', () {
    const custom = CodeReaderSettings(
      languageId: 'python',
      mode: SpeechMode.literal,
      soundsEnabled: false,
      volume: 0.4,
      verticalMode: VerticalMode.siblings,
      fontSize: 24,
    );

    test('ida e volta pelo texto guardado', () {
      expect(CodeReaderSettings.decode(custom.encode()), custom);
      expect(CodeReaderSettings.decode(const CodeReaderSettings().encode()), const CodeReaderSettings());
    });

    test('nada guardado, texto quebrado ou JSON que não é objeto viram o padrão', () {
      expect(CodeReaderSettings.decode(null), const CodeReaderSettings());
      expect(CodeReaderSettings.decode(''), const CodeReaderSettings());
      expect(CodeReaderSettings.decode('{quebrado'), const CodeReaderSettings());
      expect(CodeReaderSettings.decode('[1, 2]'), const CodeReaderSettings());
    });

    test('campos inválidos voltam ao padrão sem perder os válidos', () {
      final s = CodeReaderSettings.decode(
          '{"mode":"falado","soundsEnabled":"sim","volume":3,"verticalMode":7,"fontSize":2,"languageId":"java"}');
      expect(s.mode, SpeechMode.structural);
      expect(s.soundsEnabled, isTrue);
      expect(s.volume, 1.0); // limitado a 1
      expect(s.verticalMode, VerticalMode.visible);
      expect(s.fontSize, CodeReaderSettings.minFontSize); // limitado a 12
      expect(s.languageId, 'java');
    });

    test('preferências de uma versão antiga (sem campos novos) continuam valendo', () {
      final s = CodeReaderSettings.decode('{"mode":"literal"}');
      expect(s.mode, SpeechMode.literal);
      expect(s.fontSize, CodeReaderSettings.defaultFontSize);
    });

    test('copyWith troca só o que foi pedido', () {
      final s = custom.copyWith(fontSize: 18);
      expect(s.fontSize, 18);
      expect(s.mode, SpeechMode.literal);
      expect(s.languageId, 'python');
    });

    test('os tamanhos oferecidos incluem o padrão e respeitam os limites', () {
      expect(CodeReaderSettings.fontSizes, contains(CodeReaderSettings.defaultFontSize));
      expect(CodeReaderSettings.fontSizes.first, CodeReaderSettings.minFontSize);
      expect(CodeReaderSettings.fontSizes.last, CodeReaderSettings.maxFontSize);
    });
  });

  group('SharedPreferencesSettingsStore', () {
    test('grava e lê de volta numa única chave', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = SharedPreferencesSettingsStore();
      expect(await store.load(), const CodeReaderSettings());
      await store.save(const CodeReaderSettings(fontSize: 21, mode: SpeechMode.literal));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(SharedPreferencesSettingsStore.key), isNotNull);
      final back = await SharedPreferencesSettingsStore().load();
      expect(back.fontSize, 21);
      expect(back.mode, SpeechMode.literal);
    });

    test('valor corrompido no armazenamento vira o padrão', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{SharedPreferencesSettingsStore.key: 'xyz'});
      expect(await SharedPreferencesSettingsStore().load(), const CodeReaderSettings());
    });

    test('falha do armazenamento não derruba a leitura nem a gravação', () async {
      final store = SharedPreferencesSettingsStore(prefs: () async => throw StateError('sem armazenamento'));
      expect(await store.load(), const CodeReaderSettings());
      await store.save(const CodeReaderSettings(fontSize: 18)); // não lança
    });
  });
}
