import 'dart:convert';

import '../navigation/tree_navigator.dart';
import '../model/semantic_node.dart';

/// Preferências do leitor que valem entre sessões.
///
/// É um valor imutável e serializável. Campos ausentes ou inválidos no JSON
/// guardado voltam ao padrão, para que uma versão nova do app nunca quebre
/// ao ler preferências de uma versão antiga.
class CodeReaderSettings {
  const CodeReaderSettings({
    this.languageId,
    this.mode = SpeechMode.structural,
    this.soundsEnabled = true,
    this.volume = 1,
    this.verticalMode = VerticalMode.visible,
    this.fontSize = defaultFontSize,
  });

  factory CodeReaderSettings.fromJson(Map<String, dynamic> json) {
    T? pick<T>(String key) {
      final v = json[key];
      return v is T ? v : null;
    }

    E? byName<E extends Enum>(List<E> values, String key) {
      final name = pick<String>(key);
      for (final v in values) {
        if (v.name == name) return v;
      }
      return null;
    }

    final volume = pick<num>('volume')?.toDouble();
    final fontSize = pick<num>('fontSize')?.toDouble();
    return CodeReaderSettings(
      languageId: pick<String>('languageId'),
      mode: byName(SpeechMode.values, 'mode') ?? SpeechMode.structural,
      soundsEnabled: pick<bool>('soundsEnabled') ?? true,
      volume: volume == null ? 1 : volume.clamp(0.0, 1.0),
      verticalMode: byName(VerticalMode.values, 'verticalMode') ?? VerticalMode.visible,
      fontSize: fontSize == null ? defaultFontSize : fontSize.clamp(minFontSize, maxFontSize),
    );
  }

  /// Lê o texto guardado; qualquer problema devolve o padrão.
  factory CodeReaderSettings.decode(String? text) {
    if (text == null || text.isEmpty) return const CodeReaderSettings();
    try {
      final json = jsonDecode(text);
      return json is Map<String, dynamic> ? CodeReaderSettings.fromJson(json) : const CodeReaderSettings();
    } on FormatException {
      return const CodeReaderSettings();
    }
  }

  static const double defaultFontSize = 15;
  static const double minFontSize = 12;
  static const double maxFontSize = 32;

  /// Tamanhos oferecidos na barra de opções.
  static const List<double> fontSizes = <double>[12, 15, 18, 21, 24, 28, 32];

  /// Última linguagem usada (`javascript`, `python`, `java`); `null` = nenhuma.
  final String? languageId;
  final SpeechMode mode;
  final bool soundsEnabled;

  /// Volume dos sons, de 0 a 1.
  final double volume;
  final VerticalMode verticalMode;

  /// Tamanho da fonte do editor e da árvore, em pixels lógicos.
  final double fontSize;

  CodeReaderSettings copyWith({
    String? languageId,
    SpeechMode? mode,
    bool? soundsEnabled,
    double? volume,
    VerticalMode? verticalMode,
    double? fontSize,
  }) =>
      CodeReaderSettings(
        languageId: languageId ?? this.languageId,
        mode: mode ?? this.mode,
        soundsEnabled: soundsEnabled ?? this.soundsEnabled,
        volume: volume ?? this.volume,
        verticalMode: verticalMode ?? this.verticalMode,
        fontSize: fontSize ?? this.fontSize,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (languageId != null) 'languageId': languageId,
        'mode': mode.name,
        'soundsEnabled': soundsEnabled,
        'volume': volume,
        'verticalMode': verticalMode.name,
        'fontSize': fontSize,
      };

  String encode() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is CodeReaderSettings &&
      other.languageId == languageId &&
      other.mode == mode &&
      other.soundsEnabled == soundsEnabled &&
      other.volume == volume &&
      other.verticalMode == verticalMode &&
      other.fontSize == fontSize;

  @override
  int get hashCode => Object.hash(languageId, mode, soundsEnabled, volume, verticalMode, fontSize);

  @override
  String toString() => 'CodeReaderSettings(${encode()})';
}

/// Onde as preferências ficam guardadas.
abstract class CodeReaderSettingsStore {
  Future<CodeReaderSettings> load();
  Future<void> save(CodeReaderSettings settings);
}

/// Guarda em memória (testes e plataformas sem armazenamento).
class MemorySettingsStore implements CodeReaderSettingsStore {
  MemorySettingsStore([this.settings = const CodeReaderSettings()]);

  CodeReaderSettings settings;
  int saves = 0;

  @override
  Future<CodeReaderSettings> load() async => settings;

  @override
  Future<void> save(CodeReaderSettings value) async {
    settings = value;
    saves++;
  }
}
