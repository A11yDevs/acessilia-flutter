import 'earcon_spec.dart';

import 'earcon_player_stub.dart'
    if (dart.library.io) 'earcon_player_io.dart'
    if (dart.library.js_interop) 'earcon_player_web.dart' as impl;

/// Toca earcons. Web: Web Audio API. Nativo: PCM sintetizado + just_audio.
abstract class EarconPlayer {
  factory EarconPlayer() => impl.createEarconPlayer();

  /// Ganho geral, de 0 (mudo) a 1.
  double get masterGain;
  set masterGain(double value);

  bool get enabled;
  set enabled(bool value);

  /// Toca o earcon; um novo earcon corta o anterior.
  Future<void> play(Earcon earcon, {int level = 0, int indentDelta = 0});

  void dispose();
}

/// Implementação silenciosa (testes, plataformas sem áudio).
class SilentEarconPlayer implements EarconPlayer {
  final List<Earcon> played = <Earcon>[];

  @override
  double masterGain = 1;

  @override
  bool enabled = true;

  @override
  Future<void> play(Earcon earcon, {int level = 0, int indentDelta = 0}) async {
    if (enabled) played.add(earcon);
  }

  @override
  void dispose() {}
}
