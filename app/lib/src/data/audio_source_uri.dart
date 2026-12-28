import 'dart:typed_data';

import 'audio_source_uri_stub.dart'
    if (dart.library.io) 'audio_source_uri_io.dart'
    as impl;

/// URI tocável para os bytes WAV do TTS.
///
/// No Linux/Windows o backend do just_audio é o media_kit (libmpv),
/// que trata uma data URI como caminho de arquivo
/// (`/tmp/data:audio/wav;base64,...`) e falha ao abrir, deixando o
/// player em 0:00 de 0:00. Por isso, onde há sistema de arquivos,
/// os bytes são gravados num arquivo temporário e a URI é de
/// arquivo; na web, onde não há arquivo, a data URI continua.
Future<Uri> audioSourceUriForWavBytes(Uint8List bytes) =>
    impl.audioSourceUriForWavBytes(bytes);

/// Descarta o temporário de uma URI criada acima (best-effort).
/// Chamar ao trocar de áudio, sair da tela/conta ou quando o
/// carregamento da fonte falhar, para não acumular WAV órfão.
Future<void> deleteAudioSourceUri(Uri? uri) =>
    impl.deleteAudioSourceUri(uri);
