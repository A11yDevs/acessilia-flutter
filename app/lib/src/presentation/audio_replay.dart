import 'package:just_audio/just_audio.dart';

/// Áudio que já terminou volta ao começo, pronto para tocar de novo.
///
/// Ao chegar ao fim, o just_audio continua com `playing` verdadeiro, e
/// `play()` não faz nada enquanto ele estiver assim: o botão mudava para
/// "Pausar áudio" sem som nenhum. O `pause()` desfaz esse estado.
Future<void> rewindFinishedAudio(AudioPlayer player) async {
  if (player.processingState != ProcessingState.completed) return;
  await player.pause();
  await player.seek(Duration.zero);
}
