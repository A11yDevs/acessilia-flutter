// StreamAudioSource é marcada como experimental pelo just_audio, mas é a forma
// documentada de tocar bytes em memória.
// ignore_for_file: experimental_member_use

import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';

import 'earcon_player.dart';
import 'earcon_spec.dart';
import 'earcon_synth.dart';

EarconPlayer createEarconPlayer() => _NativeEarconPlayer();

/// Fonte do just_audio a partir de bytes em memória (o WAV sintetizado).
class _BytesSource extends StreamAudioSource {
  _BytesSource(this.bytes);
  final Uint8List bytes;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final s = start ?? 0;
    final e = end ?? bytes.length;
    return StreamAudioResponse(
      sourceLength: bytes.length,
      contentLength: e - s,
      offset: s,
      stream: Stream<List<int>>.value(bytes.sublist(s, e)),
      contentType: 'audio/wav',
    );
  }
}

class _NativeEarconPlayer implements EarconPlayer {
  final AudioPlayer _player = AudioPlayer();
  final EarconSynth _synth = const EarconSynth();
  final Map<String, Uint8List> _cache = <String, Uint8List>{};

  @override
  double masterGain = 1;

  @override
  bool enabled = true;

  @override
  Future<void> play(Earcon earcon, {int level = 0, int indentDelta = 0}) async {
    if (!enabled || masterGain <= 0) return;
    final key = '${earcon.name}:$level:$indentDelta';
    final wav = _cache.putIfAbsent(key, () {
      final spec = EarconSpec.forEvent(earcon, level: level, indentDelta: indentDelta);
      return _synth.toWav(_synth.render(spec));
    });
    try {
      await _player.stop();
      await _player.setVolume(masterGain);
      await _player.setAudioSource(_BytesSource(wav));
      await _player.play();
    } catch (_) {
      // Áudio é auxiliar: uma falha nunca pode interromper a navegação.
    }
  }

  @override
  void dispose() => _player.dispose();
}
