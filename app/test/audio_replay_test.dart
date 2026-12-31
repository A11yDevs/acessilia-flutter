import 'package:acessilia_app/src/presentation/audio_replay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

/// Só o que importa aqui do just_audio: no fim do áudio `playing` continua
/// verdadeiro, e `play()` com `playing` verdadeiro não toca nada.
class _FakePlayer extends Fake implements AudioPlayer {
  _FakePlayer(this.processingState);

  @override
  ProcessingState processingState;

  @override
  bool playing = true;

  Duration? soughtTo;
  int timesPlayed = 0;

  @override
  Future<void> play() async {
    if (playing) return;
    playing = true;
    timesPlayed++;
  }

  @override
  Future<void> pause() async => playing = false;

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    soughtTo = position;
    processingState = ProcessingState.ready;
  }
}

void main() {
  test('áudio que terminou volta ao começo e toca de novo', () async {
    final player = _FakePlayer(ProcessingState.completed);
    await rewindFinishedAudio(player);
    await player.play();
    expect(player.soughtTo, Duration.zero);
    expect(player.timesPlayed, 1);
  });

  test('áudio que não terminou fica onde está', () async {
    final player = _FakePlayer(ProcessingState.ready);
    await rewindFinishedAudio(player);
    expect(player.soughtTo, isNull);
    expect(player.playing, isTrue);
  });
}
