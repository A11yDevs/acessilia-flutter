import 'dart:convert';

/// Serviço de meta-parser portado do `acessilia-ufg` (src/utils/meta-parser.js).
///
/// Extrai metadados técnicos do bloco `<aside class="meta">` que o Acessilia Core
/// anexa ao final dos documentos acessibilizados. O conteúdo da tag `<p>` dentro
/// do aside é um dicionário Python (não JSON estrito), que este parser converte
/// para um Map Dart, com fallbacks para sintaxe Python e extração por regex.
///
/// Suporta também [enhanceAccessibleHtml], que sanitiza o HTML processado
/// (remove doctype/title/style) e converte figures e blocos de código em cards
/// acessíveis (audiodescrição e código).
class MetaParser {
  /// Regex para localizar o bloco `<aside class="meta">...</aside>`.
  static final RegExp _asideRegex = RegExp(
    r"""<aside\s+class=["']meta["'][^>]*>([\s\S]*?)<\/aside>""",
    caseSensitive: false,
  );

  /// Regex para extrair o conteúdo da tag `<p>...</p>` dentro do aside.
  static final RegExp _pRegex = RegExp(
    r"""<p>([\s\S]*?)<\/p>""",
    caseSensitive: false,
  );

  /// Decodifica entidades HTML comuns encontradas no conteúdo do meta.
  static String _decodeHtmlEntities(String raw) {
    return raw
        .replaceAll('&#x27;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  /// Converte uma string no formato de dicionário Python para JSON válido.
  ///
  /// Trata: `None`/`True`/`False`, aspas simples, chaves sem aspas, aspas
  /// simples em valores e vírgulas pendentes antes de colchetes/chaves.
  static String _pythonDictToJson(String raw) {
    var json = raw
        .replaceAllMapped(RegExp(r""":\s*None\b"""), (_) => ': null')
        .replaceAllMapped(RegExp(r""":\s*True\b"""), (_) => ': true')
        .replaceAllMapped(RegExp(r""":\s*False\b"""), (_) => ': false')
        .replaceAllMapped(RegExp(r""",\s*([}\]])"""), (m) => '${m.group(1)}')
        .replaceAllMapped(
          RegExp(r"""(["']?)([a-zA-Z0-9_]+)(["']?)\s*:"""),
          (m) => '"${m.group(2)}":',
        )
        .replaceAllMapped(
          RegExp(r"""'([^'\\]*(?:\\.[^'\\]*)*)'"""),
          (m) {
            final escaped = m.group(1)!.replaceAll('"', '\\"');
            return '"$escaped"';
          },
        );
    return json;
  }

  /// Extrai metadados-chave por regex quando o JSON está totalmente inválido.
  static Map<String, dynamic> _extractFallbackMeta(String raw) {
    final result = <String, dynamic>{};

    final pageCount = RegExp(r"""["']page_count["']\s*:\s*(\d+)""").firstMatch(raw);
    if (pageCount != null) {
      result['page_count'] = int.tryParse(pageCount.group(1)!);
    }

    final pipelineEngine =
        RegExp(r"""["']pipeline_engine["']\s*:\s*["']([^"']+)["']""")
            .firstMatch(raw);
    if (pipelineEngine != null) {
      result['pipeline_engine'] = pipelineEngine.group(1);
    }

    final manifestId =
        RegExp(r"""["']pddl_manifest_id["']\s*:\s*["']([^"']+)["']""")
            .firstMatch(raw);
    if (manifestId != null) {
      result['pddl_manifest_id'] = manifestId.group(1);
    }

    final executionStatus =
        RegExp(r"""["']pddl_execution_status["']\s*:\s*["']([^"']+)["']""")
            .firstMatch(raw);
    if (executionStatus != null) {
      result['pddl_execution_status'] = executionStatus.group(1);
    }

    return result;
  }

  /// Extrai e parseia os metadados do bloco `<aside class="meta">` do HTML.
  ///
  /// Retorna `null` quando não há bloco meta ou não há tag `<p>` dentro dele.
  /// Retorna um `Map<String, dynamic>` com os campos parseados (ex:
  /// `pipeline_engine`, `pddl_manifest_id`, `pddl_execution_status`,
  /// `page_count`, `pages`, ...) quando o parsing tem sucesso, mesmo parcial.
  static Map<String, dynamic>? parseAsideMeta(String html) {
    if (html.isEmpty) return null;

    final asideMatch = _asideRegex.firstMatch(html);
    if (asideMatch == null) return null;

    final asideContent = asideMatch.group(1)!;
    final pMatch = _pRegex.firstMatch(asideContent);
    if (pMatch == null) return null;

    var rawData = _decodeHtmlEntities(pMatch.group(1)!).trim();
    if (rawData.isEmpty) return null;

    Map<String, dynamic> parsed;
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is! Map) return null;
      parsed = Map<String, dynamic>.from(decoded);
    } on FormatException {
      try {
        final jsonCandidate = _pythonDictToJson(rawData);
        final decoded = jsonDecode(jsonCandidate);
        if (decoded is! Map) return null;
        parsed = Map<String, dynamic>.from(decoded);
      } on FormatException {
        final fallback = _extractFallbackMeta(rawData);
        if (fallback.isEmpty) return null;
        parsed = fallback;
      }
    }

    return parsed;
  }

  /// Resume os metadados parseados em um mapa compacto com campos padronizados.
  ///
  /// Campos: `pipelineEngine`, `manifestId`, `executionStatus`, `pageCount`,
  /// `totalBlocks`, `imagesCount`, `imageDetails`, `estimatedWordCount`,
  /// `estimatedReadingTimeMinutes`, `hasDoclingMeta`.
  static Map<String, dynamic> summarizeMeta(Map<String, dynamic>? meta) {
    if (meta == null) {
      return <String, dynamic>{
        'hasDoclingMeta': false,
      };
    }

    final pages = meta['pages'];
    final List<Map<String, dynamic>> pageList =
        pages is List ? pages.cast<Map<String, dynamic>>() : <Map<String, dynamic>>[];

    int totalBlocks = 0;
    int imagesCount = 0;
    int estimatedWordCount = 0;
    final List<Map<String, dynamic>> imageDetails = <Map<String, dynamic>>[];

    for (final page in pageList) {
      final pageText = page['text'] as String? ?? '';
      estimatedWordCount += pageText.split(RegExp(r"""\s+""")).where((w) => w.isNotEmpty).length;

      final blocks = page['blocks'];
      if (blocks is List) {
        totalBlocks += blocks.length;
        for (final block in blocks) {
          if (block is! Map) continue;
          final type = block['type'] as String?;
          final metadata = block['metadata'];
          final isImage =
              type == 'image' ||
              (metadata is Map && metadata['raw_label'] == 'picture');

          if (isImage) {
            imagesCount++;
            imageDetails.add(<String, dynamic>{
              'id': block['id'],
              'altText': block['alt_text'],
              'visionLanguage': (metadata is Map) ? metadata['vision_language'] : null,
              'visionConfidence': (metadata is Map) ? metadata['vision_confidence'] : null,
              'elements': (metadata is Map) ? metadata['vision_elements'] : null,
              'bbox': (metadata is Map && metadata['source_location'] is Map)
                  ? (metadata['source_location'] as Map)['bbox']
                  : null,
            });
          }
        }
      }
    }

    final estimatedReadingTimeMinutes = (estimatedWordCount / 200).ceil();

    return <String, dynamic>{
      'pipelineEngine': meta['pipeline_engine'],
      'manifestId': meta['pddl_manifest_id'],
      'executionStatus': meta['pddl_execution_status'],
      'pageCount': meta['page_count'],
      'totalBlocks': totalBlocks,
      'imagesCount': imagesCount,
      'imageDetails': imageDetails,
      'estimatedWordCount': estimatedWordCount,
      'estimatedReadingTimeMinutes': estimatedReadingTimeMinutes,
      'hasDoclingMeta': true,
    };
  }

  /// Sanitiza e enriquece o HTML processado do Core para exibição acessível.
  ///
  /// Remove `<!doctype>`, `<title>` e regras `<style>` de `body`.
  /// Converte `<figure><img alt="..."></figure>` em cards de audiodescrição.
  /// Converte `<pre><code>...</code></pre>` em cards de código.
  static String enhanceAccessibleHtml(String html) {
    if (html.isEmpty) return html;

    var enhanced = html;

    // Remove declaração DOCTYPE
    enhanced = enhanced.replaceAll(RegExp(r"""<!doctype[^>]*>""", caseSensitive: false), '');

    // Remove tag <title>...</title>
    enhanced = enhanced.replaceAll(
      RegExp(r"""<title\b[^>]*>[\s\S]*?</title>""", caseSensitive: false),
      '',
    );

    // Remove regras <style> que visam o body (evita estilos conflitantes do Core)
    enhanced = enhanced.replaceAll(
      RegExp(r"""<style\b[^>]*>[\s\S]*?body[\s\S]*?</style>""", caseSensitive: false),
      '',
    );
    // Remove qualquer <style> remanescente
    enhanced = enhanced.replaceAll(RegExp(r"""<style\b[^>]*>[\s\S]*?</style>""", caseSensitive: false), '');

    // Converte <figure><img alt="..."></figure> em card de audiodescrição
    enhanced = enhanced.replaceAllMapped(
      RegExp(
        r"""<figure\b[^>]*>\s*<img[^>]+alt=["']([^"']+)["'][^>]*>\s*</figure>""",
        caseSensitive: false,
      ),
      (match) {
        final alt = match.group(1)!.trim().replaceAll(RegExp(r"""[.!?]+$"""), '');
        return '<div class="a11y-audiodesc-card">'
            '<blockquote class="a11y-audiodesc-content">'
            'Audiodescrição de elemento visual: $alt. Fim da audiodescrição de elemento visual.'
            '</blockquote>'
            '</div>';
      },
    );

    // Converte <pre><code>...</code></pre> em card de código
    enhanced = enhanced.replaceAllMapped(
      RegExp(r"""<pre\b[^>]*><code\b[^>]*>([\s\S]*?)</code></pre>""", caseSensitive: false),
      (match) {
        final code = _formatCodeForSpeechSafe(match.group(1)!);
        return '<div class="a11y-code-card">'
            '<pre class="a11y-code-content"><code>$code</code></pre>'
            '</div>';
      },
    );

    return enhanced;
  }

  /// Formata um trecho de código para exibição segura em card (escapa HTML).
  static String _formatCodeForSpeechSafe(String code) {
    return code
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#x27;');
  }
}
