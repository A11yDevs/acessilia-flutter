import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Serviço de síntese de fala (TTS) portado do `acessilia-ufg` (PiperTtsService).
///
/// Suporta:
/// - Síntese local via binário Rhasspy Piper (modelos ONNX em Português Brasileiro)
/// - Fallback com WAV sintético em ambientes de teste / Windows (onde o binário ELF
///   do Piper não roda diretamente)
/// - Léxico de pronúncia institucional (UFG, LBI, WCAG, INF, etc.)
/// - Parsing semântico de HTML para chunks acessíveis (títulos, parágrafos, tabelas,
///   áudiodescrições, blocos de código)
/// - Normalização de PCM WAV (anti-clipping, fade-in/fade-out)
/// - Cache de áudio em disco por hash dos parâmetros
class PiperTtsService {
  /// Diretório onde o binário do Piper está instalado.
  final Directory piperDir;

  /// Caminho para o executável do Piper.
  final File piperBin;

  /// Diretório com os modelos de voz ONNX do Piper.
  final Directory voicesDir;

  /// Diretório de cache de áudio gerado.
  final Directory cacheDir;

  /// Léxico de pronúncia institucional (portado do acessilia-ufg).
  static final List<LexiconEntry> pronunciationLexicon = [
    LexiconEntry(RegExp(r'\bUFG\b'), 'U, F, G'),
    LexiconEntry(RegExp(r'\bNAI\b'), 'Nai'),
    LexiconEntry(RegExp(r'\bAcessilia\b', caseSensitive: false), 'Acessília'),
    LexiconEntry(RegExp(r'\bLBI\b'), 'Lei Brasileira de Inclusão'),
    LexiconEntry(RegExp(r'\bWCAG\b', caseSensitive: false), 'W, C, A, G'),
    LexiconEntry(RegExp(r'\bNVDA\b', caseSensitive: false), 'N, V, D, A'),
    LexiconEntry(RegExp(r'\bPDF/UA\b', caseSensitive: false),
        'P, D, F, Universalmente Acessível'),
    LexiconEntry(RegExp(r'\bPDF\b', caseSensitive: false), 'P, D, F'),
    LexiconEntry(RegExp(r'\bDOCX\b', caseSensitive: false), 'Doc X'),
    LexiconEntry(RegExp(r'\bHTML\b', caseSensitive: false), 'H, T, M, L'),
    LexiconEntry(RegExp(r'\bOCR\b', caseSensitive: false), 'O, C, R'),
    LexiconEntry(RegExp(r'\bIA\b'), 'Inteligência Artificial'),
    LexiconEntry(RegExp(r'\bINF\b'), 'Instituto de Informática'),
    LexiconEntry(RegExp(r'\bCapítulo\s+I\b', caseSensitive: false), 'Capítulo Primeiro'),
    LexiconEntry(RegExp(r'\bCapítulo\s+II\b', caseSensitive: false), 'Capítulo Segundo'),
    LexiconEntry(RegExp(r'\bCapítulo\s+III\b', caseSensitive: false), 'Capítulo Terceiro'),
    LexiconEntry(RegExp(r'\bCapítulo\s+IV\b', caseSensitive: false), 'Capítulo Quarto'),
    LexiconEntry(RegExp(r'\bCapítulo\s+V\b', caseSensitive: false), 'Capítulo Quinto'),
    LexiconEntry(RegExp(r'\bCapítulo\s+VI\b', caseSensitive: false), 'Capítulo Sexto'),
    LexiconEntry(RegExp(r'\bCapítulo\s+VII\b', caseSensitive: false), 'Capítulo Sétimo'),
    LexiconEntry(RegExp(r'\bCapítulo\s+VIII\b', caseSensitive: false), 'Capítulo Oitavo'),
    LexiconEntry(RegExp(r'\bCapítulo\s+IX\b', caseSensitive: false), 'Capítulo Nono'),
    LexiconEntry(RegExp(r'\bCapítulo\s+X\b', caseSensitive: false), 'Capítulo Décimo'),
  ];

  static const Map<String, String> voiceMap = {
    'pt-BR-FranciscaNeural': 'pt_BR-cadu-medium',
    'pt-BR-AntonioNeural': 'pt_BR-jeff-medium',
    'pt-BR-ThalitaMultilingualNeural': 'pt_BR-faber-medium',
    'pt_BR-cadu-medium': 'pt_BR-cadu-medium',
    'pt_BR-faber-medium': 'pt_BR-faber-medium',
    'pt_BR-jeff-medium': 'pt_BR-jeff-medium',
    'pt_BR-edresson-low': 'pt_BR-edresson-low',
  };

  /// Número máximo de linhas/colunas para projeção de tabelas (rowspan/colspan).
  static const int _maxSpan = 100;

  PiperTtsService({
    Directory? piperDir,
    File? piperBin,
    Directory? voicesDir,
    Directory? cacheDir,
  }) : piperDir = piperDir ?? Directory('bin/piper'),
       piperBin = piperBin ?? File('bin/piper/piper'),
       voicesDir = voicesDir ?? Directory('data/piper-voices'),
       cacheDir = cacheDir ?? Directory('scratch/audio_cache') {
    final cache = this.cacheDir;
    if (!cache.existsSync()) {
      try {
        cache.createSync(recursive: true);
      } catch (_) {}
    }
  }
  List<Map<String, String>> getAvailableVoices() {
    return const [
      {'id': 'pt_BR-cadu-medium', 'name': 'Cadu (pt-BR - Voz Estúdio Clara)', 'gender': 'Male'},
      {'id': 'pt_BR-faber-medium', 'name': 'Faber (pt-BR - Voz Feminina)', 'gender': 'Female'},
      {'id': 'pt_BR-jeff-medium', 'name': 'Jeff (pt-BR - Voz Natural)', 'gender': 'Male'},
      {'id': 'pt_BR-edresson-low', 'name': 'Edresson (pt-BR - Rápido)', 'gender': 'Male'},
    ];
  }

  /// Aplica o léxico de pronúncia e sanitiza o texto para síntese.
  String applyCssSpeechAndLexicon(String rawText) {
    if (rawText.isEmpty) return '';

    var text = rawText;

    // 1. Substitui termos do léxico institucional
    for (final entry in pronunciationLexicon) {
      text = text.replaceAllMapped(entry.pattern, (match) => entry.alias);
    }

    // 2. Remove tags HTML residuais
    text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');

    // 3. Remove URLs
    text = text.replaceAll(RegExp(r'https?://\S+', caseSensitive: false), 'link externo');

    // 4. Converte símbolos e pontuações em palavras
    text = text
        .replaceAll('&amp;', ' e ')
        .replaceAll('&lt;', ' menor que ')
        .replaceAll('&gt;', ' maior que ')
        .replaceAll('&quot;', ' ')
        .replaceAll('&#x27;', ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('§', ' parágrafo ')
        .replaceAll('%', ' por cento ')
        .replaceAll('+', ' mais ')
        .replaceAll('=', ' igual a ');

    // 5. Remove marcadores markdown e caracteres especiais
    text = text.replaceAll(RegExp(r'[*_~`#|>]'), ' ');
    text = text.replaceAll(RegExp(r'\[\s*\]'), ' ');
    text = text.replaceAll(RegExp(r'[-_=]{2,}'), ', ');
    text = text.replaceAll(RegExp(r'[^\w\s.,;:!?áàâãéèêíïóôõöúçñÁÀÂÃÉÈÊÍÏÓÔÕÖÚÇÑ()\-]'), ' ');

    // 6. Normaliza pontuação repetitiva
    text = text
        .replaceAll(RegExp(r'\.{2,}'), '.')
        .replaceAll(RegExp(r',{2,}'), ',')
        .replaceAll(RegExp(r'!{2,}'), '!')
        .replaceAll(RegExp(r'\?{2,}'), '?')
        .replaceAll(RegExp(r';\s*;'), ';');

    // 7. Normaliza quebras de linha e espaços
    text = text.replaceAll(RegExp(r'[\r\n\t]+'), ' ');
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();

    // 8. Garante pontuação final obrigatória para EOS do VITS
    if (text.isNotEmpty && !RegExp(r'[.!?:]$').hasMatch(text)) {
      text += '.';
    }

    return text;
  }

  /// Alias de compatibilidade para [applyCssSpeechAndLexicon].
  String applyPronunciationLexicon(String rawText) => applyCssSpeechAndLexicon(rawText);

  /// Normaliza os samples PCM de 16 bits de um buffer WAV.
  ///
  /// - Atenua picos > 24000 para evitar clipping (~ -2.7 dBFS)
  /// - Aplica fade-in (10ms) e fade-out (20ms) para eliminar cliques
  Uint8List normalizePcmWav(Uint8List wavBuffer) {
    if (wavBuffer.length <= 44) return wavBuffer;

    final sampleCount = (wavBuffer.length - 44) ~/ 2;
    if (sampleCount <= 0) return wavBuffer;

    var maxAbs = 0;
    for (var i = 44; i < wavBuffer.length - 1; i += 2) {
      final val = wavBuffer.buffer.asInt16List()[i ~/ 2].abs();
      if (val > maxAbs) maxAbs = val;
    }

    const targetPeak = 24000;
    final scale = maxAbs > targetPeak ? targetPeak / maxAbs : 1.0;

    final fadeInSamples = min(220, (sampleCount / 10).floor());
    final fadeOutSamples = min(440, (sampleCount / 10).floor());
    final fadeOutStart = sampleCount - fadeOutSamples;

    final int16 = wavBuffer.buffer.asInt16List();
    for (var s = 0; s < sampleCount; s++) {
      var sample = (int16[s] * scale).round();

      if (s < fadeInSamples) {
        sample = (sample * (s / fadeInSamples)).round();
      } else if (s >= fadeOutStart) {
        sample = (sample * ((sampleCount - 1 - s) / fadeOutSamples)).round();
      }

      sample = sample.clamp(-32768, 32767);
      wavBuffer.buffer.asInt16List()[s] = sample;
    }

    return wavBuffer;
  }

  /// Gera um buffer WAV sintético (tom de 440 Hz) para testes e ambientes
  /// sem o binário nativo do Piper.
  Uint8List generateSyntheticWav({double durationSeconds = 0.5, int sampleRate = 22050}) {
    final numChannels = 1;
    final bitsPerSample = 16;
    final bytesPerSample = bitsPerSample ~/ 8;
    final numSamples = (sampleRate * durationSeconds).floor();
    final dataSize = numSamples * numChannels * bytesPerSample;
    final buffer = Uint8List(44 + dataSize);

    // RIFF header
    buffer.setRange(0, 4, ascii.encode('RIFF'));
    _writeUint32LE(buffer, 4, 36 + dataSize);
    buffer.setRange(8, 12, ascii.encode('WAVE'));

    // fmt chunk
    buffer.setRange(12, 16, ascii.encode('fmt '));
    _writeUint32LE(buffer, 16, 16);
    _writeUint16LE(buffer, 20, 1); // PCM
    _writeUint16LE(buffer, 22, numChannels);
    _writeUint32LE(buffer, 24, sampleRate);
    _writeUint32LE(buffer, 28, sampleRate * numChannels * bytesPerSample);
    _writeUint16LE(buffer, 32, numChannels * bytesPerSample);
    _writeUint16LE(buffer, 34, bitsPerSample);

    // data chunk
    buffer.setRange(36, 40, ascii.encode('data'));
    _writeUint32LE(buffer, 40, dataSize);

    final samples = Int16List.view(buffer.buffer, 44, numSamples);
    for (var i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      samples[i] = (sin(2 * pi * 440 * t) * 8000).round();
    }

    return buffer;
  }

  /// Divide HTML semântico em chunks acessíveis para síntese por voz.
  List<TtsChunk> createChunksFromHtml(String htmlContent) {
    if (htmlContent.isEmpty) return [];

    final chunks = <TtsChunk>[];
    var chunkIndex = 0;
    var blockIndex = 0;

    var cleanHtml = htmlContent
        // Remove aside.meta (metadados do Core)
        .replaceAll(
            RegExp(r"""<aside\s+class=["']meta["'][\s\S]*?</aside>""",
                caseSensitive: false),
            '')
        // Remove navegação de sumário (nav.toc)
        .replaceAll(
            RegExp(
                r"""<nav\b[^>]*class=["'][^"']*\btoc\b[^"']*["'][^>]*>[\s\S]*?</nav>""",
                caseSensitive: false),
            '')
        .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '')
        // Remove elementos com aria-hidden="true"
        .replaceAll(
            RegExp(
                r"""<[^>]+aria-hidden=["']true["'][^>]*>[\s\S]*?</[^>]+>""",
                caseSensitive: false),
            '')
        // Remove badges/btns/a11y-ignore-speech
        .replaceAll(
            RegExp(
                r"""<[^>]+class=["'][^"']*\b(a11y-ignore-speech|badge|btn)\b[^"']*["'][^>]*>[\s\S]*?</[^>]+>""",
                caseSensitive: false),
            '');

    // Converte <abbr title="..."> em texto falado expandido
    cleanHtml = cleanHtml.replaceAllMapped(
        RegExp(r"""<abbr[^>]+title=["']([^"']+)["'][^>]*>([^<]+)</abbr>""",
            caseSensitive: false),
        (match) => '${match.group(1)} (${match.group(2)})');

    // Audiodescrições de cards acessíveis
    cleanHtml = cleanHtml.replaceAllMapped(
        RegExp(
            r"""<div[^>]*class=["'][^"']*\ba11y-audiodesc-card\b[^"']*["'][\s\S]*?<blockquote[^>]*class=["'][^"']*\ba11y-audiodesc-content\b[^"']*["']>([\s\S]*?)</blockquote>[\s\S]*?</div>""",
            caseSensitive: false),
        (match) {
          final clean = match.group(1)!.trim().replaceAll(RegExp(r'[.!?]+$'), '');
          return '<p class="a11y-audiodesc-item">Audiodescrição de elemento visual: $clean. Fim da audiodescrição de elemento visual.</p>';
        });

    // Figuras com alt
    cleanHtml = cleanHtml.replaceAllMapped(
        RegExp(r"""<figure[^>]*>[\s\S]*?<img[^>]+alt=["']([^"']+)["'][^>]*>[\s\S]*?</figure>""",
            caseSensitive: false),
        (match) {
          final clean = match.group(1)!.trim().replaceAll(RegExp(r'[.!?]+$'), '');
          return '<p class="a11y-audiodesc-item">Audiodescrição de elemento visual: $clean. Fim da audiodescrição de elemento visual.</p>';
        });

    // Blocos de código em cards acessíveis
    cleanHtml = cleanHtml.replaceAllMapped(
        RegExp(
            r"""<div[^>]*class=["'][^"']*\ba11y-code-card\b[^"']*["'][\s\S]*?<pre[^>]*><code[^>]*>([\s\S]*?)</code></pre>[\s\S]*?</div>""",
            caseSensitive: false),
        (match) {
          final clean = formatCodeForSpeech(match.group(1)!);
          return '<p class="a11y-code-item">Início de código: $clean. Fim de código.</p>';
        });

    // Blocos pre>code simples
    cleanHtml = cleanHtml.replaceAllMapped(
        RegExp(r'<pre\b[^>]*><code\b[^>]*>([\s\S]*?)</code></pre>', caseSensitive: false),
        (match) {
          final clean = formatCodeForSpeech(match.group(1)!);
          return '<p class="a11y-code-item">Início de código: $clean. Fim de código.</p>';
        });

    // Tabelas -> blocos falados
    cleanHtml = cleanHtml.replaceAllMapped(
        RegExp(r'<table\b[^>]*>([\s\S]*?)</table>', caseSensitive: false),
        (match) {
          final table = parseHtmlTable(match.group(1)!);
          if (table.bodyRows.isEmpty && table.headers.isEmpty) return '';

          final cleanCaption = table.caption.replaceAll(RegExp(r'[.!?]+$'), '');
          final label = cleanCaption.isEmpty
              ? 'Tabela'
              : (RegExp(r'^tabela\b', caseSensitive: false).hasMatch(cleanCaption)
                  ? cleanCaption
                  : 'Tabela: $cleanCaption');
          final total = table.bodyRows.length == 1 ? '1 linha' : '${table.bodyRows.length} linhas';
          final colunas = table.headers.isNotEmpty
              ? ', colunas: ${table.headers.where((h) => h.isNotEmpty).join(', ')}'
              : '';
          var out =
              '<p class="a11y-table-item">${_escapeHtmlText(label)}, $total${_escapeHtmlText(colunas)}.</p>';

          for (var i = 0; i < table.bodyRows.length; i++) {
            final cells = table.bodyRows[i];
            final useHeaders = table.headers.isNotEmpty && cells.length <= table.headers.length;
            final text = cells
                .asMap()
                .map((j, cell) {
                  final header = useHeaders && j < table.headers.length && table.headers[j].isNotEmpty
                      ? '${table.headers[j]}: $cell'
                      : cell;
                  return MapEntry(j, header);
                })
                .values
                .where((c) => c.isNotEmpty)
                .join('; ');
            final end = i == table.bodyRows.length - 1 ? ' Fim da tabela.' : '';
            out +=
                '<p class="a11y-table-item">Linha ${i + 1}: ${_escapeHtmlText(text.isEmpty ? 'vazio' : text)}.$end</p>';
          }

          if (table.bodyRows.isEmpty) {
            out = out.replaceAll(RegExp(r'\.</p>$'), '. Fim da tabela.</p>');
          }
          return out;
        });

    void pushBlock(String tag, String fullText) {
      if (fullText.length > 350) {
        final sentences = fullText.split(RegExp(r'(?<=[.!?;\n])\s+'));
        var currentPart = '';
        for (final sentence in sentences) {
          if (sentence.trim().isEmpty) continue;
          if (('$currentPart $sentence').length > 300 && currentPart.trim().isNotEmpty) {
            chunks.add(TtsChunk(
              id: 'chunk-$chunkIndex',
              blockIndex: blockIndex,
              tag: tag,
              text: currentPart.trim(),
              wordCount: currentPart.split(RegExp(r'\s+')).length,
            ));
            chunkIndex++;
            currentPart = sentence;
          } else {
            currentPart = currentPart.isEmpty ? sentence : '$currentPart $sentence';
          }
        }
        if (currentPart.trim().isNotEmpty) {
          chunks.add(TtsChunk(
            id: 'chunk-$chunkIndex',
            blockIndex: blockIndex,
            tag: tag,
            text: currentPart.trim(),
            wordCount: currentPart.split(RegExp(r'\s+')).length,
          ));
          chunkIndex++;
        }
      } else {
        chunks.add(TtsChunk(
          id: 'chunk-$chunkIndex',
          blockIndex: blockIndex,
          tag: tag,
          text: fullText,
          wordCount: fullText.split(RegExp(r'\s+')).length,
        ));
        chunkIndex++;
      }
      blockIndex++;
    }

    // Extrai blocos semânticos: h1-h6, p, blockquote, li
    final blockRegex = RegExp(r'<(h[1-6]|p|blockquote|li)\b[^>]*>([\s\S]*?)</\1>', caseSensitive: false);
    Match? match = blockRegex.firstMatch(cleanHtml);
    while (match != null) {
      final tag = match.group(1)!.toLowerCase();
      final innerText = htmlFragmentToText(match.group(2)!);

      if (innerText.isNotEmpty && innerText.length >= 2) {
        var prefix = '';
        if (tag.startsWith('h')) {
          prefix = 'Título: ';
        } else if (tag == 'blockquote') {
          prefix = 'Citação: ';
        }
        pushBlock(tag, prefix + innerText);
      }

      match = blockRegex.matchAsPrefix(cleanHtml, match.end);
    }

    // Se nenhum bloco HTML foi extraído, processa como texto puro
    if (chunks.isEmpty) {
      var plainText = cleanHtml
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</(div|pre|section|article|td|th|tr|dd|dt)>', caseSensitive: false), '\n\n');

      for (final p in plainText.split(RegExp(r'\n\s*\n'))) {
        final paragraph = htmlFragmentToText(p);
        if (paragraph.isNotEmpty && paragraph.length >= 2) {
          pushBlock('p', paragraph);
        }
      }
    }

    return chunks;
  }

  /// Sintetiza um chunk de texto usando o Piper local, com fallback para WAV sintético.
  Future<Uint8List> synthesizeChunk(String rawText, {String? voice, double? rate}) async {
    final text = applyCssSpeechAndLexicon(rawText);
    if (text.isEmpty) {
      throw ArgumentError('Texto vazio para síntese');
    }

    final requestedVoice = voice ?? 'pt_BR-cadu-medium';
    final voiceId = voiceMap[requestedVoice] ?? 'pt_BR-cadu-medium';
    final finalRate = rate ?? 1.0;
    final lengthScale = (1.0 / finalRate).clamp(0.5, 2.0).toStringAsFixed(2);

    // Cache local por hash dos parâmetros
    final cacheKey = md5.convert(utf8.encode('$voiceId:$finalRate:$text:v2')).toString();
    final cacheFile = File('${cacheDir.path}/$cacheKey.wav');

    if (await cacheFile.exists()) {
      try {
        final cachedBuf = await cacheFile.readAsBytes();
        if (cachedBuf.length > 44) {
          // Cache antigo pode guardar o header placeholder do
          // espeak --stdout; corrige na leitura em vez de servir
          // um WAV com tamanhos RIFF/data errados.
          return fixWavHeaderSizes(cachedBuf);
        }
        try {
          await cacheFile.delete();
        } catch (_) {}
      } catch (_) {}
    }

    // Em ambiente de teste ou Windows, retorna WAV sintético determinístico
    final isTestEnv = Platform.environment['NODE_ENV'] == 'test' ||
        Platform.environment['CI'] == 'true' ||
        Platform.environment['GITHUB_ACTIONS'] == 'true' ||
        (Platform.environment['NODE_ENV'] != 'development' &&
            Platform.executableArguments.any((a) => a.contains('--test')));
    if (isTestEnv || Platform.isWindows) {
      final synthWav = generateSyntheticWav();
      try {
        await cacheFile.writeAsBytes(synthWav);
      } catch (_) {}
      return synthWav;
    }

    final modelPath = '${voicesDir.path}/$voiceId.onnx';
    if (!piperBin.existsSync() || !File(modelPath).existsSync()) {
      // Piper não instalado (imagem de produção não traz binário/
      // modelo): espeak-ng fala pt-BR de verdade. Sem nenhum dos
      // dois, erro honesto e sem caminho interno.
      final wav = await _synthesizeEspeak(text, rate: finalRate);
      try {
        await cacheFile.writeAsBytes(wav);
      } catch (_) {}
      return wav;
    }

    final tempOutputFile = File(
        '${cacheDir.path}/temp_${DateTime.now().millisecondsSinceEpoch}_${_randomString(8)}.wav');

    try {
      final args = [
        '--model', modelPath,
        '--output_file', tempOutputFile.path,
        '--noise_scale', '0.333',
        '--noise_w', '0.4',
        '--sentence_silence', '0.25',
      ];
      if (lengthScale != '1.0') {
        args.addAll(['--length_scale', lengthScale]);
      }

      final env = Map<String, String>.from(Platform.environment);
      final ldPath = piperDir.path;
      env['LD_LIBRARY_PATH'] = env.containsKey('LD_LIBRARY_PATH')
          ? '$ldPath:${env['LD_LIBRARY_PATH']}'
          : ldPath;

      final process = await Process.start(piperBin.path, args, environment: env);

      var stderrText = '';
      process.stderr.transform(utf8.decoder).listen((data) => stderrText += data);

      process.stdin.add(utf8.encode(text));
      await process.stdin.close();

      final exitCode = await process.exitCode.timeout(const Duration(seconds: 20));

      if (exitCode != 0 || !(await tempOutputFile.exists())) {
        throw StateError('Piper TTS encerrou com código $exitCode: $stderrText');
      }

      final rawBuffer = await tempOutputFile.readAsBytes();
      final wavBuffer = normalizePcmWav(rawBuffer);

      try {
        await cacheFile.writeAsBytes(wavBuffer);
        await tempOutputFile.delete();
      } catch (_) {}

      if (wavBuffer.length <= 44) {
        throw StateError('Piper TTS gerou áudio vazio.');
      }

      return wavBuffer;
    } on TimeoutException {
      try {
        await tempOutputFile.delete();
      } catch (_) {}
      throw StateError('Timeout ao executar Piper TTS para o texto: ${text.substring(0, min(50, text.length))}...');
    } finally {
      try {
        await tempOutputFile.delete();
      } catch (_) {}
    }
  }

  /// Corrige os tamanhos RIFF e `data` de um WAV completo em memória.
  ///
  /// Quem sintetiza para stdout (espeak-ng `--stdout`) não conhece o
  /// tamanho final ao escrever o header e grava um placeholder
  /// (ex.: `0x7FFFFFFF`) nos campos de tamanho do chunk RIFF e do
  /// subchunk `data`. Com os bytes já coletados, os valores reais
  /// são `length - 8` e os bytes após o header do `data`,
  /// respectivamente. Subchunks extras antes do `data` (LIST, fact…)
  /// são respeitados na busca. Entrada que não é RIFF/WAVE volta
  /// intacta — validar o áudio é responsabilidade de quem chama.
  static Uint8List fixWavHeaderSizes(Uint8List wav) {
    if (wav.length < 44 ||
        String.fromCharCodes(wav.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(wav.sublist(8, 12)) != 'WAVE') {
      return wav;
    }
    final out = Uint8List.fromList(wav);
    final view = ByteData.view(out.buffer);
    view.setUint32(4, out.length - 8, Endian.little);
    var offset = 12;
    while (offset + 8 <= out.length) {
      final chunkId = String.fromCharCodes(out.sublist(offset, offset + 4));
      final chunkSize = view.getUint32(offset + 4, Endian.little);
      if (chunkId == 'data') {
        view.setUint32(offset + 4, out.length - (offset + 8), Endian.little);
        break;
      }
      // Subchunk ímpar tem um byte de padding; tamanho que estoura o
      // buffer é placeholder/corrupção — para de andar em vez de
      // escrever fora do lugar.
      final next = offset + 8 + chunkSize + (chunkSize.isOdd ? 1 : 0);
      if (next <= offset || next > out.length) break;
      offset = next;
    }
    return out;
  }

  /// Fallback de síntese com espeak-ng (pt-BR) quando o Piper não
  /// está instalado. Retorna WAV PCM.
  Future<Uint8List> _synthesizeEspeak(String text, {required double rate}) async {
    final wordsPerMinute = (150 * rate).round().clamp(80, 300);
    try {
      final process = await Process.start('espeak-ng', [
        '-v',
        'pt-br',
        '-s',
        '$wordsPerMinute',
        '--stdout',
      ]);
      final stdoutFuture = process.stdout.fold<BytesBuilder>(
        BytesBuilder(),
        (builder, data) => builder..add(data),
      );
      final stderrFuture = process.stderr.drain<void>();
      process.stdin.add(utf8.encode(text));
      await process.stdin.close();
      final exitCode = await process.exitCode.timeout(
        const Duration(seconds: 60),
      );
      final wav = (await stdoutFuture).takeBytes();
      await stderrFuture;
      if (exitCode != 0 || wav.length <= 44) {
        throw StateError('Não foi possível sintetizar o áudio agora.');
      }
      // espeak-ng --stdout escreve tamanhos placeholder no header
      // (não sabe o total ao começar o stream); sem corrigir,
      // players estritos recusam ou calculam duração errada.
      return fixWavHeaderSizes(wav);
    } on ProcessException {
      throw StateError(
        'A síntese de voz não está disponível neste servidor.',
      );
    }
  }

  String _randomString(int length) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random();
    return List.generate(length, (_) => chars[random.nextInt(chars.length)]).join();
  }

  void _writeUint32LE(Uint8List buffer, int offset, int value) {
    buffer[offset] = value & 0xFF;
    buffer[offset + 1] = (value >> 8) & 0xFF;
    buffer[offset + 2] = (value >> 16) & 0xFF;
    buffer[offset + 3] = (value >> 24) & 0xFF;
  }

  void _writeUint16LE(Uint8List buffer, int offset, int value) {
    buffer[offset] = value & 0xFF;
    buffer[offset + 1] = (value >> 8) & 0xFF;
  }
}

/// Entrada do léxico de pronúncia.
class LexiconEntry {
  LexiconEntry(this.pattern, this.alias);

  final RegExp pattern;
  final String alias;
}

/// Um chunk de áudio para síntese por voz.
class TtsChunk {
  TtsChunk({
    required this.id,
    required this.blockIndex,
    required this.tag,
    required this.text,
    required this.wordCount,
  });

  final String id;
  final int blockIndex;
  final String tag;
  final String text;
  final int wordCount;

  Map<String, Object?> toJson() => {
        'id': id,
        'blockIndex': blockIndex,
        'tag': tag,
        'text': text,
        'wordCount': wordCount,
      };
}

/// Extrai texto puro de um fragmento HTML (remove tags e decodifica entidades comuns).
String htmlFragmentToText(String fragment) {
  return fragment
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll(RegExp(r'&#x27;|&#39;'), "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Escapa texto para inserção segura em HTML.
String _escapeHtmlText(String text) {
  return text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

/// Converte blocos de código-fonte em termos inteligíveis para síntese por voz.
String formatCodeForSpeech(String codeHtml) {
  var text = codeHtml
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll(RegExp(r'&#x27;|&#39;'), "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAllMapped(RegExp(r'//\s*(.*)'), (m) => ' comentário: ${m.group(1) ?? ''} ')
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' comentário ')
      .replaceAll('{', ' abre chaves, ')
      .replaceAll('}', ' fecha chaves. ')
      .replaceAll('==', ' igual a ')
      .replaceAll('!=', ' diferente de ')
      .replaceAll('<=', ' menor ou igual a ')
      .replaceAll('>=', ' maior ou igual a ')
      .replaceAll('&&', ' e ')
      .replaceAll('||', ' ou ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  final punctuation = RegExp(r'[.!?]+$');
  if (punctuation.hasMatch(text)) {
    text = text.replaceFirst(punctuation, '');
  }

  return text;
}

/// Extrai dados de uma tabela HTML (caption, headers, body rows) respeitando
/// rowspan/colspan na grade lógica.
TableInfo parseHtmlTable(String inner) {
  final captionMatch = RegExp(r'<caption[^>]*>([\s\S]*?)</caption>', caseSensitive: false)
      .firstMatch(inner);
  final caption = captionMatch != null ? htmlFragmentToText(captionMatch.group(1)!) : '';

  final RegExp rowRegex = RegExp(r'<tr\b[^>]*>[\s\S]*?</tr>', caseSensitive: false);
  List<String> rowsIn(String html) {
    final rows = <String>[];
    Match? m = rowRegex.firstMatch(html);
    while (m != null) {
      rows.add(m.group(0)!);
      m = rowRegex.matchAsPrefix(html, m.end);
    }
    return rows;
  }

  final theadMatch = RegExp(r'<thead\b[^>]*>([\s\S]*?)</thead>', caseSensitive: false)
      .firstMatch(inner);
  List<String> headerRows = [];
  List<String> bodyRows = [];

  if (theadMatch != null) {
    headerRows = rowsIn(theadMatch.group(1)!);
    bodyRows = rowsIn(inner.replaceAll(theadMatch.group(0)!, ''));
  } else {
    final rows = rowsIn(inner);
    var count = 0;
    while (count < rows.length - 1 &&
        RegExp(r'<th\b', caseSensitive: false).hasMatch(rows[count]) &&
        !RegExp(r'<td\b', caseSensitive: false).hasMatch(rows[count])) {
      count++;
    }
    headerRows = rows.sublist(0, count);
    bodyRows = rows.sublist(count);
  }

  final headerGrid = _projectRows(headerRows, repeatColspan: true);
  final width = headerGrid.fold<int>(0, (max, row) => max > row.length ? max : row.length);
  final headers = <String>[];
  for (var col = 0; col < width; col++) {
    final levels = <String>[];
    for (final row in headerGrid) {
      final text = col < row.length ? row[col] : '';
      if (text.isNotEmpty && levels.lastOrNull != text) {
        levels.add(text);
      }
    }
    headers.add(levels.join(' '));
  }

  return TableInfo(
    caption: caption,
    headers: headers.where((h) => h.isNotEmpty).toList(),
    bodyRows: _projectRows(bodyRows, repeatColspan: false)
        .where((cells) => cells.any((c) => c.isNotEmpty))
        .toList(),
  );
}

/// Estado de uma célula carregada por rowspan na projeção da grade de tabelas.
class _CarriedSpan {
  final String text;
  int left;
  _CarriedSpan({required this.text, required this.left});
  _CarriedSpan copyWith({int? left}) => _CarriedSpan(text: text, left: left ?? this.left);
}

/// Projeta linhas de <tr> na grade lógica, respeitando rowspan e colspan.
List<List<String>> _projectRows(List<String> rowsHtml, {required bool repeatColspan}) {
  final grid = <List<String>>[];
  final carried = <int, _CarriedSpan>{}; // col -> {text, left}

  for (final rowHtml in rowsHtml) {
    final out = <String>[];
    var col = 0;

    void skipCarried() {
      while (carried.containsKey(col) && carried[col]!.left > 0) {
        out.add(carried[col]!.text);
        carried[col] = carried[col]!.copyWith(left: carried[col]!.left - 1);
        col++;
      }
    }

    final cells = _cellsOf(rowHtml);
    for (final cell in cells) {
      skipCarried();
      for (var k = 0; k < cell.colspan; k++) {
        final text = (k == 0 || repeatColspan) ? cell.text : '';
        while (out.length <= col + k) {
          out.add('');
        }
        out[col + k] = text;
        if (cell.rowspan > 1) {
          carried[col + k] = _CarriedSpan(text: cell.text, left: cell.rowspan - 1);
        }
      }
      col += cell.colspan;
    }

    skipCarried();
    grid.add(out);
  }

  return grid;
}

/// Extrai células de uma linha <tr>.
List<_TableCell> _cellsOf(String rowHtml) {
  final cells = <_TableCell>[];
  final re = RegExp(r'<(t[hd])\b([^>]*)>([\s\S]*?)</t[hd]>', caseSensitive: false);
  Match? match = re.firstMatch(rowHtml);
  while (match != null) {
    final isHeader = match.group(1)!.toLowerCase() == 'th';
    final attrs = match.group(2)!;
    final text = htmlFragmentToText(match.group(3)!);
    final rowspan = _spanOf(attrs, 'rowspan');
    final colspan = _spanOf(attrs, 'colspan');
    cells.add(_TableCell(header: isHeader, text: text, rowspan: rowspan, colspan: colspan));
    match = re.matchAsPrefix(rowHtml, match.end);
  }
  return cells;
}

int _spanOf(String attrs, String name) {
  final match =
      RegExp(r'''\b$name\s*=\s*['"]?(\d+)''', caseSensitive: false)
          .firstMatch(attrs);
  if (match == null) return 1;
  final value = int.tryParse(match.group(1)!);
  if (value == null || value < 1) return 1;
  return value.clamp(1, PiperTtsService._maxSpan);
}

extension _NullableLast<T> on List<T> {
  T? get lastOrNull => isEmpty ? null : last;
}

class _TableCell {
  _TableCell({
    required this.header,
    required this.text,
    required this.rowspan,
    required this.colspan,
  });

  final bool header;
  final String text;
  final int rowspan;
  final int colspan;
}

class TableInfo {
  TableInfo({
    required this.caption,
    required this.headers,
    required this.bodyRows,
  });

  final String caption;
  final List<String> headers;
  final List<List<String>> bodyRows;
}
