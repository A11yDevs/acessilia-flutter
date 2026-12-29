import 'math_speech_service.dart';
import 'meta_parser_service.dart';
import 'structured_content.dart';

/// Detalhe rico do material (etapa 13): audiodescrição das imagens
/// e matemática verbalizada, extraídas do documento processado.
///
/// Antes o detalhe era raso — título, descrição de catálogo e
/// botões — e quem usa leitor de tela só descobria as figuras e as
/// fórmulas abrindo o player/download. Aqui as descrições vêm de
/// três fontes reais, sem inventar nenhuma:
///
/// * `material_alt_texts` da versão processada (revisão humana
///   manda sobre a sugestão automática; pendente é rotulada como
///   automática ainda não revisada, nunca como revisada);
/// * metadados do Core (`<aside class="meta">`, `imageDetails`);
/// * o próprio HTML processado (`alt` de `<img>`, `<figcaption>`
///   quando não há `alt`, cards de audiodescrição já gerados).
///
/// Fórmulas vêm de cercas LaTeX (`$$...$$`, `\[...\]`, `\(...\)`),
/// `<math alttext>` e linhas que [MathSpeech.isFormulaLine] aceita,
/// cada uma com a leitura falada de [MathSpeech.verbalize]. Prosa
/// com "=" e código ficam de fora. Listas têm teto com aviso de
/// truncamento — detalhe não vira despejo do documento inteiro.
class MaterialRichDetailService {
  const MaterialRichDetailService({this.mathSpeech = const MathSpeech()});

  final MathSpeech mathSpeech;

  static const int maxImages = 50;
  static const int maxFormulas = 50;

  /// Monta o detalhe rico a partir do HTML processado bruto (com o
  /// aside de metadados), das linhas de alt-text da versão e do
  /// resumo de metadados já parseado, quando houver.
  Map<String, Object> build({
    required String? processedHtml,
    List<Map<String, Object?>> altTextRows = const [],
    Map<String, dynamic>? metaSummary,
  }) {
    final html = processedHtml ?? '';
    final images = _images(
      html: html,
      altTextRows: altTextRows,
      metaSummary: metaSummary,
    );
    final formulas = _formulas(html);
    return <String, Object>{
      'hasProcessedContent': html.trim().isNotEmpty,
      'images': images.items,
      'imagesState': images.items.isEmpty ? 'empty' : 'ready',
      'imagesTotal': images.total,
      'imagesNotice': images.notice,
      'formulas': formulas.items,
      'formulasState': formulas.items.isEmpty ? 'empty' : 'ready',
      'formulasTotal': formulas.total,
      'formulasNotice': formulas.notice,
    };
  }

  // -----------------------------------------------------------------
  // Imagens / audiodescrição
  // -----------------------------------------------------------------

  _Capped _images({
    required String html,
    required List<Map<String, Object?>> altTextRows,
    required Map<String, dynamic>? metaSummary,
  }) {
    final found = <_ImageDescription>[];
    final byKey = <String, _ImageDescription>{};
    final byText = <String, _ImageDescription>{};

    void add(
      String description, {
      required String provenance,
      required int strength,
      String? key,
    }) {
      final clean = _cleanText(description);
      if (clean.isEmpty) return;
      final normalized = _normalize(clean);
      final existing = (key == null ? null : byKey[key]) ?? byText[normalized];
      if (existing != null) {
        // Mesma imagem por outra fonte: a descrição mais forte
        // (revisada > aprovada > documento/meta > automática
        // pendente) substitui, sem duplicar o item.
        if (strength > existing.strength) {
          byText.remove(_normalize(existing.description));
          existing
            ..description = clean
            ..provenance = provenance
            ..strength = strength;
          byText[normalized] = existing;
        }
        if (key != null) byKey[key] = existing;
        return;
      }
      final item = _ImageDescription(
        description: clean,
        provenance: provenance,
        strength: strength,
      );
      found.add(item);
      byText[normalized] = item;
      if (key != null) byKey[key] = item;
    }

    // 1. HTML processado, na ordem do documento.
    final bodyHtml = _stripMetaAside(html);
    for (final figure in RegExp(
      r'<figure\b[^>]*>([\s\S]*?)</figure>',
      caseSensitive: false,
    ).allMatches(bodyHtml)) {
      final inner = figure.group(1)!;
      final img = RegExp(
        r'<img\b([^>]*)>',
        caseSensitive: false,
      ).firstMatch(inner);
      final alt = img == null ? null : _attr(img.group(1)!, 'alt');
      final src = img == null ? null : _attr(img.group(1)!, 'src');
      final caption = RegExp(
        r'<figcaption\b[^>]*>([\s\S]*?)</figcaption>',
        caseSensitive: false,
      ).firstMatch(inner)?.group(1);
      if (alt != null && alt.trim().isNotEmpty) {
        add(
          alt,
          provenance: 'descrição do documento processado',
          strength: 2,
          key: src,
        );
      } else if (caption != null) {
        add(
          _stripTags(caption),
          provenance: 'legenda da figura no documento processado',
          strength: 2,
          key: src,
        );
      }
    }
    for (final img in RegExp(
      r'<img\b([^>]*)>',
      caseSensitive: false,
    ).allMatches(bodyHtml)) {
      final alt = _attr(img.group(1)!, 'alt');
      if (alt == null || alt.trim().isEmpty) continue;
      add(
        alt,
        provenance: 'descrição do documento processado',
        strength: 2,
        key: _attr(img.group(1)!, 'src'),
      );
    }
    // Cards de audiodescrição já embutidos no HTML enriquecido.
    for (final card in RegExp(
      r'Audiodescrição de elemento visual:\s*([\s\S]*?)\.\s*Fim da audiodescrição',
      caseSensitive: false,
    ).allMatches(_stripTags(bodyHtml))) {
      add(
        card.group(1)!,
        provenance: 'descrição do documento processado',
        strength: 2,
      );
    }

    // 2. Metadados do Core (imageDetails do aside).
    final summary =
        metaSummary ??
        MetaParser.summarizeMeta(MetaParser.parseAsideMeta(html));
    final details = summary['imageDetails'];
    if (details is List) {
      for (final detail in details) {
        if (detail is! Map) continue;
        final alt = detail['altText']?.toString() ?? '';
        add(
          alt,
          provenance: 'descrição automática do processamento',
          strength: 1,
          key: detail['id']?.toString(),
        );
      }
    }

    // 3. Alt-texts da versão: revisão humana é a fonte mais forte;
    // sugestão pendente entra rotulada como não revisada.
    for (final row in altTextRows) {
      final human = (row['human_reviewed_alt'] as String?)?.trim() ?? '';
      final status = (row['status'] as String? ?? '').toUpperCase();
      final key = row['image_url_or_path']?.toString();
      if (human.isNotEmpty) {
        add(
          human,
          provenance: 'descrição revisada por pessoa',
          strength: 4,
          key: key,
        );
      } else if (status == 'APROVADO' || status == 'MODIFICADO') {
        add(
          row['ai_suggested_alt']?.toString() ?? '',
          provenance: 'descrição aprovada na revisão',
          strength: 3,
          key: key,
        );
      } else {
        add(
          row['ai_suggested_alt']?.toString() ?? '',
          provenance: 'descrição automática ainda não revisada',
          strength: 1,
          key: key,
        );
      }
    }

    final total = found.length;
    final capped = found.take(maxImages).toList();
    return _Capped(
      items: <Map<String, Object>>[
        for (var i = 0; i < capped.length; i++)
          <String, Object>{
            'heading': 'Imagem ${i + 1}',
            'description': capped[i].description,
            // Origem nomeando a imagem: texto único por item, sem
            // repetir a mesma frase em todos os cards.
            'provenanceLabel':
                'Origem da descrição da imagem ${i + 1}: '
                '${capped[i].provenance}.',
          },
      ],
      total: total,
      notice: total > maxImages
          ? 'Mostrando as primeiras $maxImages de $total descrições '
                'de imagem. As demais estão no conteúdo completo do '
                'material.'
          : '',
    );
  }

  // -----------------------------------------------------------------
  // Fórmulas verbalizadas
  // -----------------------------------------------------------------

  _Capped _formulas(String html) {
    final bodyHtml = _stripMetaAside(html);
    final found = <String>[];
    final seen = <String>{};

    void add(String formula) {
      final clean = _cleanFormula(formula);
      if (clean.isEmpty || clean.length > 300) return;
      if (!seen.add(_normalize(clean))) return;
      found.add(clean);
    }

    // <math alttext="..."> é a fonte LaTeX mais confiável.
    for (final math in RegExp(
      r'<math\b([^>]*)>([\s\S]*?)</math>',
      caseSensitive: false,
    ).allMatches(bodyHtml)) {
      final altText = _attr(math.group(1)!, 'alttext');
      if (altText != null && altText.trim().isNotEmpty) {
        add(altText);
      } else {
        final inner = _cleanText(_stripTags(math.group(2)!));
        if (mathSpeech.isFormulaLine(inner)) add(inner);
      }
    }

    final text = _htmlToLines(bodyHtml);
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      // Cercas LaTeX dentro da linha (display ou inline).
      var rest = line;
      var extracted = false;
      for (final fence in <RegExp>[
        RegExp(r'\$\$([\s\S]+?)\$\$'),
        RegExp(r'\\\[([\s\S]+?)\\\]'),
        RegExp(r'\\\(([\s\S]+?)\\\)'),
      ]) {
        for (final match in fence.allMatches(line)) {
          add(match.group(1)!);
          extracted = true;
        }
        rest = rest.replaceAll(fence, ' ');
      }
      // $...$ inline só quando o conteúdo é matemático — preço em
      // prosa ("custa $5 e $10") não vira fórmula.
      for (final match in RegExp(r'\$([^$\n]+)\$').allMatches(rest)) {
        final inner = match.group(1)!.trim();
        if (mathSpeech.isFormulaLine(inner) ||
            RegExp(r'[=^_\\]|\\[a-zA-Z]+').hasMatch(inner)) {
          add(inner);
          extracted = true;
        }
      }
      if (extracted) continue;
      if (mathSpeech.isFormulaLine(line)) add(line);
    }

    final total = found.length;
    final capped = found.take(maxFormulas).toList();
    return _Capped(
      items: <Map<String, Object>>[
        for (var i = 0; i < capped.length; i++)
          <String, Object>{
            'heading': 'Fórmula ${i + 1}',
            'original': capped[i],
            'spokenLabel':
                'Lê-se a fórmula ${i + 1}: '
                '${mathSpeech.verbalize(capped[i])}.',
          },
      ],
      total: total,
      notice: total > maxFormulas
          ? 'Mostrando as primeiras $maxFormulas de $total fórmulas. '
                'As demais estão no conteúdo completo do material.'
          : '',
    );
  }

  // -----------------------------------------------------------------
  // Limpeza
  // -----------------------------------------------------------------

  /// O aside de metadados é dicionário técnico do Core: nunca é
  /// conteúdo do aluno (nem fórmula, nem descrição).
  String _stripMetaAside(String html) => html
      .replaceAll(
        RegExp(
          r'<aside\s+class=["'
          "'"
          r']meta["'
          "'"
          r'][^>]*>[\s\S]*?</aside>',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(
        RegExp(r'<(script|style)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false),
        ' ',
      );

  String _htmlToLines(String html) {
    var text = html
        .replaceAll(
          RegExp(
            r'</(p|div|li|tr|h[1-6]|section|article|blockquote|figure|figcaption|pre)>',
            caseSensitive: false,
          ),
          '\n',
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    text = _stripTags(text);
    return text;
  }

  String _stripTags(String html) {
    final withoutTags = html.replaceAll(RegExp(r'<[^>]+>'), ' ');
    return decodeHtmlEntities(withoutTags);
  }

  String? _attr(String attrs, String name) {
    final match = RegExp(
      '$name\\s*=\\s*(?:"([^"]*)"|'
      "'([^']*)'"
      r')',
      caseSensitive: false,
    ).firstMatch(attrs);
    final value = match?.group(1) ?? match?.group(2);
    return value == null ? null : decodeHtmlEntities(value);
  }

  String _cleanText(String value) =>
      decodeHtmlEntities(value).replaceAll(RegExp(r'\s+'), ' ').trim();

  String _cleanFormula(String value) {
    var clean = _cleanText(value);
    clean = clean
        .replaceAll(r'$$', '')
        .replaceAll(r'\[', '')
        .replaceAll(r'\]', '')
        .replaceAll(r'\(', '')
        .replaceAll(r'\)', '')
        .trim();
    if (clean.startsWith(r'$') && clean.endsWith(r'$') && clean.length > 2) {
      clean = clean.substring(1, clean.length - 1).trim();
    }
    // Ponto final de frase não é parte da fórmula.
    if (clean.endsWith('.') &&
        !RegExp(r'\d\.$').hasMatch(clean) &&
        !clean.endsWith('..')) {
      clean = clean.substring(0, clean.length - 1).trim();
    }
    return clean;
  }

  String _normalize(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}

class _ImageDescription {
  _ImageDescription({
    required this.description,
    required this.provenance,
    required this.strength,
  });

  String description;
  String provenance;
  int strength;
}

class _Capped {
  const _Capped({
    required this.items,
    required this.total,
    required this.notice,
  });

  final List<Map<String, Object>> items;
  final int total;
  final String notice;
}
