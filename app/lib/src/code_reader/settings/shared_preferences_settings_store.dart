import 'package:shared_preferences/shared_preferences.dart';

import 'code_reader_settings.dart';

/// Guarda as preferências do leitor no `SharedPreferences` (localStorage na
/// web), num único texto JSON.
class SharedPreferencesSettingsStore implements CodeReaderSettingsStore {
  SharedPreferencesSettingsStore({Future<SharedPreferences> Function()? prefs})
      : _prefs = prefs ?? SharedPreferences.getInstance;

  /// Chave única; a versão no nome permite trocar o formato no futuro.
  static const String key = 'code_reader.settings.v1';

  final Future<SharedPreferences> Function() _prefs;

  @override
  Future<CodeReaderSettings> load() async {
    try {
      return CodeReaderSettings.decode((await _prefs()).getString(key));
    } catch (_) {
      // Sem armazenamento (testes, modo privado): segue com o padrão.
      return const CodeReaderSettings();
    }
  }

  @override
  Future<void> save(CodeReaderSettings settings) async {
    try {
      await (await _prefs()).setString(key, settings.encode());
    } catch (_) {
      // Preferência é conveniência: falhar ao gravar não pode atrapalhar a leitura.
    }
  }
}
