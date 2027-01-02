import 'dart:async';

import 'package:just_audio/just_audio.dart';

import '../../data/audio_source_uri.dart';
import 'earcon_player.dart';
import 'earcon_spec.dart';
import 'earcon_synth.dart';

EarconPlayer createEarconPlayer() => _NativeEarconPlayer();

/// Toca os earcons pelo just_audio, do mesmo jeito que a leitura em voz alta
/// do app: WAV num arquivo temporário, que o libmpv (Windows e Linux) abre.
class _NativeEarconPlayer implements EarconPlayer {
  AudioPlayer? _player;
  final EarconSynth _synth = const EarconSynth();
  final Map<String, Future<Uri>> _files = <String, Future<Uri>>{};

  @override
  double masterGain = 1;

  @override
  bool enabled = true;

  @override
  Future<void> play(Earcon earcon, {int level = 0, int indentDelta = 0}) async {
    if (!enabled || masterGain <= 0) return;
    final key = '${earcon.name}:$level:$indentDelta';
    try {
      final uri = await _files.putIfAbsent(key, () {
        final spec = EarconSpec.forEvent(earcon, level: level, indentDelta: indentDelta);
        return audioSourceUriForWavBytes(_synth.toWav(_synth.render(spec)));
      });
      final player = _player ??= AudioPlayer();
      await player.stop();
      await player.setVolume(masterGain);
      await player.setAudioSource(AudioSource.uri(uri));
      await player.play();
    } catch (_) {
      // Áudio é auxiliar: uma falha nunca pode interromper a navegação.
    }
  }

  @override
  void dispose() {
    final files = _files.values.toList();
    _files.clear();
    unawaited(_release(_player, files));
  }

  /// Solta o player antes de apagar os temporários (o Windows trava o
  /// arquivo aberto).
  static Future<void> _release(AudioPlayer? player, List<Future<Uri>> files) async {
    try {
      await player?.dispose();
    } catch (_) {
      // Sem backend de áudio: nada a soltar.
    }
    for (final file in files) {
      try {
        await deleteAudioSourceUri(await file);
      } catch (_) {
        // Temporário que nem chegou a ser gravado.
      }
    }
  }
}
