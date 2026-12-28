/// Structured document blocks parsed from the processed accessible
/// HTML (or, when there is no HTML, from plain text).
///
/// Downloads used to flatten everything into paragraphs: headings,
/// lists and links from the processed HTML were lost in DOCX, TXT,
/// MP3 and PDF. Every exporter now consumes these blocks instead,
/// so a heading stays a heading (DOCX `Heading2`, PDF `/H2`, TXT
/// underlined title, MP3 announced as a title), a list stays a list
/// and a link keeps its target.
library;

/// One inline run of text, optionally a hyperlink.
class TextRun {
  const TextRun(this.text, {this.href});

  final String text;

  /// Absolute http(s)/mailto target, or `null` for plain text.
  /// Relative/fragment targets are dropped at parse time (they do
  /// not resolve outside the processed document).
  final String? href;

  bool get isLink => href != null && href!.isNotEmpty;
}

enum BlockKind { heading, paragraph, listItem, blockquote, preformatted }

/// One block of the document.
class ContentBlock {
  const ContentBlock({
    required this.kind,
    required this.runs,
    this.headingLevel = 0,
    this.ordered = false,
    this.listIndex = 0,
    this.listDepth = 0,
  });

  final BlockKind kind;
  final List<TextRun> runs;

  /// 1–6 for [BlockKind.heading], 0 otherwise.
  final int headingLevel;

  /// For [BlockKind.listItem]: numbered (`<ol>`) vs bulleted.
  final bool ordered;

  /// For ordered items: 1-based position inside its list.
  final int listIndex;

  /// Nesting depth of the list (0 = outermost).
  final int listDepth;

  String get text => runs.map((run) => run.text).join().trim();

  bool get isEmpty => text.isEmpty;

  ContentBlock withHeadingLevel(int level) => ContentBlock(
    kind: kind,
    runs: runs,
    headingLevel: level,
    ordered: ordered,
    listIndex: listIndex,
    listDepth: listDepth,
  );
}

String decodeHtmlEntities(String value) => value
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'")
    .replaceAllMapped(
      RegExp(r'&#x([0-9a-fA-F]+);'),
      (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
    )
    .replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (m) => String.fromCharCode(int.parse(m.group(1)!)),
    )
    .replaceAll('&amp;', '&');

String? _usableHref(String? raw) {
  if (raw == null) return null;
  final href = decodeHtmlEntities(raw.trim());
  if (href.isEmpty || href.startsWith('#')) return null;
  final uri = Uri.tryParse(href);
  if (uri == null) return null;
  if (uri.scheme == 'http' || uri.scheme == 'https' || uri.scheme == 'mailto') {
    return href;
  }
  return null;
}

/// HTML tokenizer shared by both parsers. The attribute part is
/// quote-aware: a `>` inside a quoted attribute value
/// (`<span title="a > b">`) does not end the tag, so the rest of
/// the attribute never leaks into the text. A lone `<` that does
/// not open a tag ("a < b") is text, not markup to drop.
/// Groups: 1 = closing slash, 2 = tag, 3 = attributes,
/// 4 = text, 5 = lone `<`.
final RegExp _htmlTokenPattern = RegExp(
  r'<(/?)([a-zA-Z][a-zA-Z0-9]*)'
  r'((?:[^>"\x27]|"[^"]*"|\x27[^\x27]*\x27)*)>|([^<]+)|(<)',
);

/// Attribute [name] from a tag's attribute string. The name must
/// start at a word boundary, so `title="href=x"` is not an href.
String? _htmlAttr(String attrs, String name) {
  final m = RegExp(
    '(?:^|\\s)$name\\s*=\\s*(?:"([^"]*)"|\x27([^\x27]*)\x27|([^\\s>]+))',
    caseSensitive: false,
  ).firstMatch(attrs);
  return m?.group(1) ?? m?.group(2) ?? m?.group(3);
}

const Map<String, String> _superscriptChars = {
  '0': '⁰',
  '1': '¹',
  '2': '²',
  '3': '³',
  '4': '⁴',
  '5': '⁵',
  '6': '⁶',
  '7': '⁷',
  '8': '⁸',
  '9': '⁹',
  '+': '⁺',
  '-': '⁻',
  '=': '⁼',
  '(': '⁽',
  ')': '⁾',
  'a': 'ᵃ',
  'b': 'ᵇ',
  'c': 'ᶜ',
  'd': 'ᵈ',
  'e': 'ᵉ',
  'f': 'ᶠ',
  'g': 'ᵍ',
  'h': 'ʰ',
  'i': 'ⁱ',
  'j': 'ʲ',
  'k': 'ᵏ',
  'l': 'ˡ',
  'm': 'ᵐ',
  'n': 'ⁿ',
  'o': 'ᵒ',
  'p': 'ᵖ',
  'r': 'ʳ',
  's': 'ˢ',
  't': 'ᵗ',
  'u': 'ᵘ',
  'v': 'ᵛ',
  'w': 'ʷ',
  'x': 'ˣ',
  'y': 'ʸ',
  'z': 'ᶻ',
};

const Map<String, String> _subscriptChars = {
  '0': '₀',
  '1': '₁',
  '2': '₂',
  '3': '₃',
  '4': '₄',
  '5': '₅',
  '6': '₆',
  '7': '₇',
  '8': '₈',
  '9': '₉',
  '+': '₊',
  '-': '₋',
  '=': '₌',
  '(': '₍',
  ')': '₎',
  'a': 'ₐ',
  'e': 'ₑ',
  'h': 'ₕ',
  'i': 'ᵢ',
  'j': 'ⱼ',
  'k': 'ₖ',
  'l': 'ₗ',
  'm': 'ₘ',
  'n': 'ₙ',
  'o': 'ₒ',
  'p': 'ₚ',
  'r': 'ᵣ',
  's': 'ₛ',
  't': 'ₜ',
  'u': 'ᵤ',
  'v': 'ᵥ',
  'x': 'ₓ',
};

/// Text for a `<sup>`/`<sub>` body that keeps the mathematics:
/// flattening "x<sup>2</sup>" to "x2" and "H<sub>2</sub>O" to
/// "H2O" loses the exponent/index a blind reader cannot see.
/// Short bodies become Unicode super/subscripts ("x²", "aₙ",
/// "10⁻³"); an expression that has no Unicode form keeps the
/// plain-text notation ("x^(n+1)", "v_max", "a_(n+1)").
/// [previousChar] is the character before the tag, for the
/// Portuguese ordinals "1<sup>a</sup>" → "1ª", "2<sup>o</sup>" → "2º".
String _scriptText(
  String content, {
  required bool sup,
  required String previousChar,
}) {
  final clean = content.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.isEmpty) return '';
  if (sup &&
      RegExp(r'\d').hasMatch(previousChar) &&
      (clean == 'a' || clean == 'o')) {
    return clean == 'a' ? 'ª' : 'º';
  }
  final compact = clean.replaceAll(' ', '');
  final map = sup ? _superscriptChars : _subscriptChars;
  if (compact.length <= 4 && compact.split('').every(map.containsKey)) {
    return compact.split('').map((c) => map[c]!).join();
  }
  final marker = sup ? '^' : '_';
  if (RegExp(r'^[A-Za-z0-9]+$').hasMatch(compact)) {
    return '$marker$compact';
  }
  return '$marker($clean)';
}

/// Block text with link targets visible ("texto (https://…)").
/// Consecutive runs of the SAME link separated only by whitespace
/// — a link whose text was split by a `<br>` or a line break —
/// are one link: the URL is appended once, at its end, never
/// after every fragment.
String _runsTextWithLinks(List<TextRun> runs) {
  final out = StringBuffer();
  var i = 0;
  while (i < runs.length) {
    final run = runs[i];
    if (!run.isLink) {
      out.write(run.text);
      i++;
      continue;
    }
    // Gather this link plus any same-href fragments that follow
    // across whitespace-only plain runs.
    final text = StringBuffer(run.text);
    var j = i + 1;
    while (j < runs.length) {
      if (runs[j].href == run.href) {
        text.write(runs[j].text);
        j++;
      } else if (runs[j].href == null &&
          runs[j].text.trim().isEmpty &&
          j + 1 < runs.length &&
          runs[j + 1].href == run.href) {
        text.write(runs[j].text);
        j++;
      } else {
        break;
      }
    }
    final linkText = text.toString();
    out.write(linkText);
    if (linkText.trim() != run.href) out.write(' (${run.href})');
    i = j;
  }
  return out.toString().trim();
}

/// Parses processed/source HTML into structured blocks.
///
/// Deliberately a small tolerant tokenizer, not a full HTML parser:
/// it understands headings, paragraphs, lists (nested, ordered or
/// not), blockquotes, preformatted text, table rows (kept as
/// `cell | cell` paragraphs), figure captions, images (alt text as
/// a paragraph) and links. Script/style/head and the technical
/// `<aside class="meta">` block are dropped.
List<ContentBlock> parseHtmlBlocks(String html) {
  var source = html
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
      .replaceAll(
        RegExp(
          r'<(script|style|head|noscript)\b[\s\S]*?</\1>',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(
        RegExp(
          r'<aside\s+class=["\x27]meta["\x27][\s\S]*?</aside>',
          caseSensitive: false,
        ),
        ' ',
      );

  final blocks = <ContentBlock>[];
  var runs = <TextRun>[];
  BlockKind? openKind;
  var openHeadingLevel = 0;
  var quoteDepth = 0;
  // Stack of open lists: (ordered, nextIndex).
  final listStack = <({bool ordered, int next})>[];
  String? currentHref;
  var inPre = false;
  var tableRowCells = <String>[];
  var inTableCell = false;
  var cellRuns = <TextRun>[];
  // Open <sup>/<sub> bodies being captured (see _scriptText).
  final scriptStack = <({bool sup, StringBuffer buf, String? href})>[];

  void addRunText(String text, String? href) {
    if (text.isEmpty) return;
    final target = inTableCell ? cellRuns : runs;
    if (target.isNotEmpty && target.last.href == href) {
      final last = target.removeLast();
      target.add(TextRun(last.text + text, href: last.href));
    } else {
      target.add(TextRun(text, href: href));
    }
  }

  String previousChar() {
    if (scriptStack.isNotEmpty && scriptStack.last.buf.isNotEmpty) {
      final buf = scriptStack.last.buf.toString();
      return buf[buf.length - 1];
    }
    final target = inTableCell ? cellRuns : runs;
    if (target.isEmpty || target.last.text.isEmpty) return '';
    final text = target.last.text;
    return text[text.length - 1];
  }

  void addText(String raw) {
    var text = decodeHtmlEntities(raw);
    if (!inPre) text = text.replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) return;
    if (scriptStack.isNotEmpty) {
      final top = scriptStack.last;
      top.buf.write(text);
      // A link opened inside the script ("<sup><a …>1</a></sup>")
      // still owns the captured text.
      if (top.href == null && currentHref != null) {
        scriptStack[scriptStack.length - 1] = (
          sup: top.sup,
          buf: top.buf,
          href: currentHref,
        );
      }
      return;
    }
    addRunText(text, currentHref);
  }

  void closeScript() {
    if (scriptStack.isEmpty) return;
    final script = scriptStack.removeLast();
    final text = _scriptText(
      script.buf.toString(),
      sup: script.sup,
      previousChar: previousChar(),
    );
    if (text.isEmpty) return;
    if (scriptStack.isNotEmpty) {
      scriptStack.last.buf.write(text);
    } else {
      addRunText(text, script.href ?? currentHref);
    }
  }

  void drainScripts() {
    while (scriptStack.isNotEmpty) {
      closeScript();
    }
  }

  List<TextRun> trimmedRuns(List<TextRun> input) {
    final out = <TextRun>[];
    for (final run in input) {
      var text = run.text;
      if (out.isEmpty) text = text.trimLeft();
      if (text.isEmpty) continue;
      out.add(TextRun(text, href: run.href));
    }
    while (out.isNotEmpty && out.last.text.trim().isEmpty) {
      out.removeLast();
    }
    if (out.isNotEmpty) {
      final last = out.removeLast();
      out.add(TextRun(last.text.trimRight(), href: last.href));
    }
    return out.where((run) => run.text.isNotEmpty).toList();
  }

  void flush({BlockKind? as}) {
    drainScripts();
    final clean = trimmedRuns(runs);
    runs = <TextRun>[];
    // An <a> left unclosed at a block boundary ends with the
    // block: its href must not propagate into the next paragraph
    // and turn it into a link. A link that has produced no text
    // yet ("<a href=…><p>…</p></a>", a block link) survives the
    // empty flush at the block opening.
    if (currentHref != null && clean.any((run) => run.href == currentHref)) {
      currentHref = null;
    }
    if (clean.isEmpty) {
      openKind = null;
      return;
    }
    final kind =
        as ??
        openKind ??
        (quoteDepth > 0 ? BlockKind.blockquote : BlockKind.paragraph);
    blocks.add(
      ContentBlock(
        kind: kind,
        runs: clean,
        headingLevel: kind == BlockKind.heading ? openHeadingLevel : 0,
        ordered: kind == BlockKind.listItem && listStack.isNotEmpty
            ? listStack.last.ordered
            : false,
        listIndex: kind == BlockKind.listItem && listStack.isNotEmpty
            ? listStack.last.next
            : 0,
        listDepth: kind == BlockKind.listItem && listStack.isNotEmpty
            ? listStack.length - 1
            : 0,
      ),
    );
    if (kind == BlockKind.listItem && listStack.isNotEmpty) {
      final top = listStack.removeLast();
      listStack.add((ordered: top.ordered, next: top.next + 1));
    }
    openKind = null;
    openHeadingLevel = 0;
  }

  for (final match in _htmlTokenPattern.allMatches(source)) {
    final text = match.group(4) ?? match.group(5);
    if (text != null) {
      addText(text);
      continue;
    }
    final closing = match.group(1) == '/';
    final tag = match.group(2)!.toLowerCase();
    final attrs = match.group(3) ?? '';
    String? attr(String name) => _htmlAttr(attrs, name);

    switch (tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        if (closing) {
          flush(as: BlockKind.heading);
        } else {
          flush();
          openKind = BlockKind.heading;
          openHeadingLevel = int.parse(tag.substring(1));
        }
      case 'p' ||
          'div' ||
          'section' ||
          'article' ||
          'main' ||
          'header' ||
          'footer' ||
          'figure' ||
          'figcaption' ||
          'caption' ||
          'address':
        flush();
      case 'blockquote':
        flush();
        quoteDepth = closing
            ? (quoteDepth > 0 ? quoteDepth - 1 : 0)
            : quoteDepth + 1;
      case 'pre':
        flush();
        inPre = !closing;
        if (!closing) openKind = BlockKind.preformatted;
        if (closing) flush(as: BlockKind.preformatted);
      case 'ul' || 'ol':
        flush();
        if (closing) {
          if (listStack.isNotEmpty) listStack.removeLast();
        } else {
          final start = int.tryParse(attr('start') ?? '') ?? 1;
          listStack.add((ordered: tag == 'ol', next: start));
        }
      case 'li':
        flush();
        if (!closing) {
          if (listStack.isEmpty) listStack.add((ordered: false, next: 1));
          openKind = BlockKind.listItem;
        }
      case 'a':
        currentHref = closing ? null : _usableHref(attr('href'));
      case 'sup' || 'sub':
        if (closing) {
          closeScript();
        } else {
          scriptStack.add((
            sup: tag == 'sup',
            buf: StringBuffer(),
            href: currentHref,
          ));
        }
      case 'br':
        addText(inPre && scriptStack.isEmpty ? '\n' : ' ');
      case 'img':
        if (!closing && scriptStack.isEmpty) {
          final alt = decodeHtmlEntities(attr('alt') ?? '').trim();
          if (alt.isNotEmpty) {
            flush();
            blocks.add(
              ContentBlock(
                kind: BlockKind.paragraph,
                runs: [TextRun('Imagem: $alt')],
              ),
            );
          }
        }
      case 'tr':
        if (closing) {
          final cells = tableRowCells.where((c) => c.isNotEmpty).toList();
          tableRowCells = <String>[];
          if (cells.isNotEmpty) {
            blocks.add(
              ContentBlock(
                kind: BlockKind.paragraph,
                runs: [TextRun(cells.join(' | '))],
              ),
            );
          }
        }
      case 'td' || 'th':
        if (closing) {
          drainScripts();
          // Same unclosed-<a> rule as flush(): no href leak into
          // the next cell.
          if (currentHref != null &&
              cellRuns.any((run) => run.href == currentHref)) {
            currentHref = null;
          }
          tableRowCells.add(
            trimmedRuns(cellRuns).map((r) => r.text).join().trim(),
          );
          cellRuns = <TextRun>[];
          inTableCell = false;
        } else {
          inTableCell = true;
          cellRuns = <TextRun>[];
        }
      default:
        break;
    }
  }
  flush();
  return blocks.where((block) => !block.isEmpty).toList();
}

/// Finite verbs / sentence markers that turn a heading-shaped line
/// into a sentence ("1.2 Apresenta os resultados…", "Capítulo 1:
/// neste capítulo apresentamos…", "A FUNÇÃO CRESCE SEM PARAR").
/// A real title is a noun phrase; when one of these shows up the
/// line stays a paragraph — a missed heading is far cheaper than
/// a false one polluting navigation.
final Set<String> _sentenceMarkers =
    ('é são foi foram está estão estava estavam era eram será serão '
            'há havia tem têm teve tiveram fica ficam ficou '
            'apresenta apresentam apresentamos apresentou apresentaram '
            'mostra mostram mostrou descreve descrevem descreveu aborda '
            'abordam tratam discute discutem define definem definiu calcula '
            'calculam calculou representa representam representou corresponde '
            'correspondem indica indicam indicou possui possuem deve devem '
            'deveria pode podem podia fica ficam começa começam começou '
            'termina terminam terminou contém contêm inclui incluem permite '
            'permitem resulta resultam ocorre ocorrem ocorreu acontece '
            'acontecem significa significam existe existem existiu segue '
            'seguem seguiu traz trazem trouxe faz fazem fez diz dizem disse '
            'vai vão foi vem vêm veio quer querem quis neste nesta nesse '
            'nessa você vocês nós eles elas eu saiu viu leu '
            'deu pôs soube pôde esteve cresce crescem cresceu diminui '
            'diminuem aumentou aumenta aumentam funciona funcionam funcionou '
            'depende dependem varia variam tende tendem converge convergem '
            'diverge divergem aproxima aproximam afasta afastam passa passam '
            'passou cruza cruzam toca tocam corta cortam atinge atingem '
            'alcança alcançam supera superam permanece permanecem continua '
            'continuam continuou mudam mudou trocam vira viram '
            'torna tornam surge surgem aparece aparecem desaparece '
            'desaparecem faltam sobra sobram basta bastam importa '
            'importam ajudam impede impedem garante garantem exige '
            'exigem requer requerem precisam deseja desejam pretende '
            'pretendem buscam tenta tentam consegue conseguem sabe '
            'sabem conhece conhecem entende entendem aprende aprendem '
            'ensina ensinam estuda estudam estudou trabalha trabalham mora '
            'moram vive vivem falam escreve escrevem escreveu lê leem '
            'ouve ouvem vê veem olham pensa pensam acredita acreditam '
            'esperam aguarda aguardam recebe recebem entregou '
            'entregam envia enviam compra compram vende vendem paga pagam '
            'ganha ganham perde perdem vence vencem participa participam '
            'frequenta frequentam assiste assistem realiza realizam produz '
            'produzem gera geram cria criam formam compõe compõem '
            'constitui constituem explica explicam explicou demonstra '
            'demonstram verifica verificam analisa analisam analisou resolve '
            'resolvem resolveu determina determinam encontra encontram '
            'encontrou obtém obtêm avalia avaliam estima estimam compara '
            'comparam relaciona relacionam classifica classificam identifica '
            'identificam enumera enumeram cita citam resume resumem conclui '
            'concluem introduzem introduz propõe propõem oferece oferecem '
            'examina examinam investiga investigam explora exploram considera '
            'consideram observa observam utiliza utilizam usa usam aplica '
            'aplicam desenvolve desenvolvem constrói constroem revisa revisam '
            'pratica praticam exercita exercitam responde respondem respondeu '
            'pergunta perguntam pede pedem solicita solicitam informa '
            'informam avisa avisam lembra lembram esquece esquecem assinala '
            'assinalam completa completam preenche preenchem copia copiam '
            'sublinha sublinham desenha desenham equivalem equivale valem '
            'vale custa custam mede medem pesa pesam dura duram leva levam '
            'chega chegam chega sai saem entra entram voltam ontem hoje '
            'amanhã agora porque pois porém contudo entretanto embora')
        .split(' ')
        .toSet();

/// Imperative verbs: an instruction/exercise line is never a
/// heading, whatever its shape ("1.2 Calcule o limite", "CALCULE O
/// LIMITE DA FUNÇÃO", "Capítulo 1: Resolva os exercícios").
final Set<String> _imperativeVerbs =
    ('calcule calculem resolva resolvam determine determinem encontre '
            'encontrem considere considerem observe observem leia leiam '
            'responda respondam complete completem assinale assinalem marque '
            'marquem escreva escrevam desenhe desenhem construa construam '
            'prove provem demonstre demonstrem verifique verifiquem compare '
            'comparem explique expliquem justifique justifiquem identifique '
            'identifiquem classifique classifiquem relacione relacionem copie '
            'copiem sublinhe sublinhem circule circulem ordene ordenem some '
            'somem subtraia subtraiam multiplique multipliquem divida dividam '
            'simplifique simplifiquem fatore fatorem derive derivem integre '
            'integrem estime estimem avalie avaliem analise analisem '
            'interprete interpretem descreva descrevam defina definam '
            'apresente apresentem mostre mostrem indique indiquem cite citem '
            'enumere enumerem transcreva transcrevam traduza traduzam '
            'preencha preencham selecione selecionem associe associem ligue '
            'liguem pinte pintem recorte recortem cole colem montem '
            'crie criem elabore elaborem produza produzam desenvolva '
            'desenvolvam pesquise pesquisem investigue investiguem discuta '
            'discutam debata debatam reflita reflitam pense pensem imagine '
            'imaginem suponha suponham admita admitam assuma assumam tome '
            'tomem faça façam use usem utilize utilizem aplique apliquem '
            'empregue empreguem siga sigam continue continuem pare parem '
            'comece comecem termine terminem abra abram feche fechem cliquem toquem pressione pressionem arraste arrastem digite '
            'digitem insira insiram informe informem confira confiram revise '
            'revisem corrija corrijam refaça refaçam repita repitam memorize '
            'memorizem decore decorem estude estudem pratique pratiquem treine '
            'treinem resuma resumam sintetize sintetizem organize organizem '
            'planeje planejem prepare preparem entregue entreguem envie '
            'enviem traga tragam leve levem pegue peguem coloque coloquem '
            'retire retirem adicione adicionem remova removam acrescente '
            'acrescentem diminua diminuam aumente aumentem reduza reduzam '
            'transforme transformem converta convertam represente representem '
            'modele modelem simule simulem testem meça meçam pese pesem '
            'conte contem numere numerem rotule rotulem nomeie nomeiem '
            'caracterize caracterizem diferencie diferenciem distinga '
            'distingam reconheça reconheçam perceba percebam note notem '
            'atente atentem evite evitem lembre lembrem esqueça esqueçam '
            'preste prestem ouça ouçam escute escutem assista assistam veja '
            'vejam olhe olhem fale falem diga digam pergunte perguntem '
            'converse conversem aprenda aprendam ensine ensinem trabalhe '
            'trabalhem participe participem realize realizem efetue efetuem '
            'execute executem')
        .split(' ')
        .toSet();

/// Units/quantities: a decimal number followed by one of these is
/// a value, not section numbering ("2.5 Litros de água…", "3.5
/// Toneladas de carga…"), and a quantity+unit phrase in all caps
/// is an announcement, not a title ("DOIS MILHÕES DE PESSOAS").
final Set<String> _quantityUnits =
    ('milhões milhão bilhões bilhão mil reais dólares euros libras pesos '
            'metros quilômetros centímetros milímetros nanômetros '
            'micrômetros hectares acres litros mililitros gramas '
            'quilogramas quilos toneladas graus radianos segundos minutos '
            'horas dias semanas meses anos décadas séculos pessoas alunos '
            'estudantes habitantes moradores funcionários trabalhadores '
            'crianças homens mulheres pontos questões páginas capítulos '
            'itens unidades vezes por cento porcento versões exemplares '
            'cópias vagas leitos assentos quartos casas apartamentos carros '
            'veículos produtos empresas escolas turmas aulas disciplinas '
            'cursos livros textos palavras linhas caracteres bytes kilobytes '
            'megabytes gigabytes terabytes watts quilowatts volts ampères '
            'ohms hertz joules calorias decibéis lumens newtons pascals '
            'kelvin celsius fahrenheit')
        .split(' ')
        .toSet();

final Set<String> _quantityWords =
    ('dois duas três quatro cinco seis sete oito nove dez onze doze treze '
            'catorze quatorze quinze dezesseis dezessete dezoito dezenove '
            'vinte trinta quarenta cinquenta sessenta setenta oitenta '
            'noventa cem cento duzentos trezentos quatrocentos quinhentos '
            'seiscentos setecentos oitocentos novecentos mil metade dobro '
            'triplo dúzia dezenas centenas milhares')
        .split(' ')
        .toSet();

/// Container/measure nouns: "2.5 Garrafas de água", "DEZ CAIXAS
/// DE PAPELÃO", "uma dúzia de ovos" are quantities, whatever the
/// noun after "de" is. Kept in the singular; matching stems the
/// plural away (see [_unitStem]).
const Set<String> _containerUnits = {
  'garrafa',
  'caixa',
  'colher',
  'copo',
  'dúzia',
  'pacote',
  'saco',
  'lata',
  'frasco',
  'pote',
  'balde',
  'cesta',
  'xícara',
  'prato',
  'tigela',
  'jarra',
  'garrafão',
  'feixe',
  'maço',
  'ramo',
  'cacho',
  'fileira',
  'pilha',
  'monte',
  'fatia',
  'pedaço',
  'punhado',
  'pitada',
  'gota',
  'dose',
  'porção',
};

/// Singular stem of a unit/container word, so singular and
/// plural match the same entry ("litros"→"litro",
/// "milhões"→"milhão", "colheres"→"colher").
String _unitStem(String word) {
  if (word.endsWith('ões')) return '${word.substring(0, word.length - 3)}ão';
  if (word.endsWith('es') && word.length > 4) {
    return word.substring(0, word.length - 2);
  }
  if (word.endsWith('s') && word.length > 3) {
    return word.substring(0, word.length - 1);
  }
  return word;
}

final Set<String> _unitStems = {
  for (final unit in _quantityUnits) _unitStem(unit),
  ..._containerUnits,
};

bool _isUnitWord(String word) => _unitStems.contains(_unitStem(word));

/// Announcement labels that open a note/instruction, not a heading
/// ("ATENÇÃO: LEIA COM CUIDADO", "Aviso: entrega amanhã").
const Set<String> _instructionLabels = {
  'atenção',
  'aviso',
  'alerta',
  'cuidado',
  'lembrete',
  'importante',
};

List<String> _normalizedWords(String value) => value
    .toLowerCase()
    .split(RegExp(r'[\s\-–—/]+'))
    .map(
      (word) => word.replaceAll(RegExp(r'^[^a-zà-öø-ÿ]+|[^a-zà-öø-ÿ]+$'), ''),
    )
    .where((word) => word.isNotEmpty)
    .toList();

/// Irregular future/conditional auxiliaries whose shape the
/// regular endings below do not cover ("haverá", "faria").
const Set<String> _irregularFuture = {
  'haverá',
  'haverão',
  'haveria',
  'terá',
  'terão',
  'teria',
  'fará',
  'farão',
  'faria',
  'irá',
  'irão',
  'iria',
  'virá',
  'virão',
  'viria',
  'porá',
  'porão',
  'poria',
  'dirá',
  'dirão',
  'diria',
  'trará',
  'trarão',
  'traria',
  'dará',
  'darão',
  'daria',
  'verá',
  'verão',
  'veria',
  'seria',
  'estaria',
  'poderia',
  'deveria',
  'saberia',
  'quereria',
  'caberia',
  'ficaria',
  'pareceria',
  'dão',
  'mantém',
  'detém',
  'retém',
  'convém',
  'intervém',
};

/// Finite-verb shapes a lexicon cannot list whole: past
/// ("entregaram", "apresentava", "respondeu", "calculamos"),
/// future ("apresentará", "entregarão", "mostraremos",
/// "haverá"), conditional ("apresentaria", "poderia") and
/// present plural ("fotografam", "entrevistam" — nouns in
/// "-gem" like "personagem"/"aprendizagem" are exempt).
bool _looksLikeFiniteVerb(String word) {
  const exceptions = {
    'secretaria',
    'padaria',
    'livraria',
    'papelaria',
    'marcenaria',
    'pizzaria',
    'drogaria',
    'perfumaria',
    'joalheria',
    'engenharia',
    'galeria',
    'bateria',
    'oitava',
    'escrava',
    'museu',
    'programa',
    'programas',
  };
  if (exceptions.contains(word)) return false;
  if (_irregularFuture.contains(word)) return true;
  if (word.length >= 6 &&
      (word.endsWith('aram') ||
          word.endsWith('eram') ||
          word.endsWith('iram'))) {
    return true;
  }
  if (word.length >= 7 && (word.endsWith('ava') || word.endsWith('avam'))) {
    return true;
  }
  if (word.length >= 6 && word.endsWith('ou')) return true;
  if (word.length >= 7 && word.endsWith('eu')) return true;
  if (word.length >= 6 && word.endsWith('iu')) return true;
  if (word.length >= 6 && (word.endsWith('amos') || word.endsWith('emos'))) {
    return true;
  }
  // Future: -ará/-erá/-irá, -arão/-erão/-irão, -arei/-erei/-irei,
  // -aremos/-eremos/-iremos, -areis/-ereis/-ireis.
  if (RegExp(r'(ar|er|ir)(á|ão|ei|emos|eis)$').hasMatch(word) &&
      word.length >= 6) {
    return true;
  }
  // Conditional: -aria/-eria/-iria and plurals.
  if (word.length >= 8 &&
      (word.endsWith('aria') ||
          word.endsWith('eria') ||
          word.endsWith('iria') ||
          word.endsWith('ariam') ||
          word.endsWith('eriam') ||
          word.endsWith('iriam'))) {
    return true;
  }
  // Present plural -am/-em ("fotografam", "entrevistam",
  // "apresentam"); "-gem" nouns and accented "-ém" ("também")
  // do not match.
  if (word.length >= 7 &&
      (word.endsWith('am') || word.endsWith('em')) &&
      !word.endsWith('gem')) {
    return true;
  }
  return false;
}

/// Head nouns that look like imperative verb forms but open real
/// titles ("Limite de uma função", "Análise de dados", "Lista de
/// exercícios"). The structural imperative rule below exempts
/// them; everything else verb-shaped + object is an instruction.
const Set<String> _titleHeadNouns = {
  'análise',
  'síntese',
  'hipótese',
  'tese',
  'base',
  'fase',
  'frase',
  'classe',
  'parte',
  'arte',
  'fonte',
  'ponte',
  'frente',
  'mente',
  'gente',
  'noite',
  'tarde',
  'área',
  'série',
  'espécie',
  'matéria',
  'regra',
  'lista',
  'tabela',
  'figura',
  'nota',
  'aula',
  'escola',
  'língua',
  'nome',
  'volume',
  'exame',
  'regime',
  'filme',
  'limite',
  'constante',
  'instante',
  'ambiente',
  'componente',
  'coeficiente',
  'expoente',
  'determinante',
  'resultante',
  'seguinte',
  'presente',
  'casa',
  'mesa',
  'porta',
  'sala',
  'bola',
  'rede',
  'sede',
  'face',
  'dose',
  'lote',
  'fome',
  'sorte',
  'morte',
  'saúde',
  'praça',
  'loja',
  'janela',
  'carta',
  'volta',
  'ordem',
  'origem',
  'margem',
};

/// Whether [words] (normalized) open with an instruction, judged
/// by SHAPE so a verb nobody listed still counts: an imperative
/// form ("grife", "reescreva", "fotografem", "clique") or an
/// infinitive ("sublinhar", "calcular") directly governing an
/// object ("Grife as palavras", "Clique no botão", "Reescreva a
/// frase", "Sublinhar os termos", "Não apague o arquivo",
/// "Primeiro, grife as palavras"). A title is a noun phrase: its
/// head is a plural, a "-ção/-dade/-ia/-ura/-eza/-ada" noun, a
/// known head noun above, or is followed by "de" ("Derivada de
/// uma função", "Teoria dos conjuntos") — none of which match.
bool _startsWithImperative(List<String> words) {
  var start = 0;
  // Leading discourse markers before the verb.
  if (words.length > 2 && words[0] == 'por' && words[1] == 'favor') {
    start = 2;
  } else if (words.length > 1 &&
      (words[0] == 'primeiro' || words[0] == 'primeiramente')) {
    start = 1;
  }
  if (start >= words.length) return false;
  final verb = words[start];
  final next = start + 1 < words.length ? words[start + 1] : null;
  if (next == null) return false;

  const objectStarters = {
    'o',
    'a',
    'os',
    'as',
    'um',
    'uma',
    'uns',
    'umas',
    'no',
    'na',
    'nos',
    'nas',
    'ao',
    'à',
    'aos',
    'às',
    'este',
    'esta',
    'esse',
    'essa',
    'isso',
    'isto',
    'seu',
    'sua',
    'seus',
    'suas',
    'meu',
    'minha',
    'cada',
    'todo',
    'toda',
    'todos',
    'todas',
    'aqui',
    'agora',
    'em',
    'sobre',
    'com',
    'para',
  };
  bool governsObject(String following) =>
      objectStarters.contains(following) || following.endsWith('mente');

  // Negative imperative: "Não apague o arquivo".
  if (verb == 'não') {
    final after = start + 2 < words.length ? words[start + 2] : null;
    return next.length >= 4 &&
        RegExp(r'(e|a|em|am)$').hasMatch(next) &&
        after != null &&
        governsObject(after);
  }

  // Infinitive instruction: "Sublinhar os termos", "Calcular o
  // limite". "Aprender a programar" (infinitive + a + infinitive)
  // is a title shape, not an instruction.
  if (verb.length >= 5 && RegExp(r'(ar|er|ir)$').hasMatch(verb)) {
    const articles = {'o', 'a', 'os', 'as', 'um', 'uma', 'uns', 'umas'};
    if (!articles.contains(next)) return false;
    final after = start + 2 < words.length ? words[start + 2] : null;
    if (next == 'a' &&
        after != null &&
        RegExp(r'(ar|er|ir)$').hasMatch(after)) {
      return false;
    }
    return true;
  }

  // Imperative form: -e/-a (você) or -em/-am (vocês) + object.
  final plural = verb.endsWith('em') || verb.endsWith('am');
  if (plural ? verb.length < 6 : verb.length < 4) return false;
  if (!RegExp(r'(e|a|em|am)$').hasMatch(verb)) return false;
  if (_titleHeadNouns.contains(verb)) return false;
  // Noun suffixes that end in -a/-e: teoria, prática, leitura,
  // natureza, derivada, disciplina, linha, forma, verdade,
  // virtude, imagem.
  if (RegExp(
    r'(ia|ica|ura|eza|ada|eda|ida|oda|uda|ina|nha|ma|ade|ude|gem)$',
  ).hasMatch(verb)) {
    return false;
  }
  return governsObject(next);
}

/// Whether [words] open with a quantity phrase, judged by shape:
/// quantity word + noun + "de" ("Dez garrafas de água", "Três
/// grandes caixas de papelão", "uma dúzia de ovos") is a value,
/// whatever the nouns are — no unit list needed. A quantity word
/// before a known unit/container also counts ("Cinco colheres").
bool _startsWithQuantity(List<String> words) {
  if (words.length < 2) return false;
  final first = words.first;
  final isQuantity = _quantityWords.contains(first);
  final isArticleQuantity =
      (first == 'um' || first == 'uma') && _isUnitWord(words[1]);
  if (!isQuantity && !isArticleQuantity) return false;
  if (_isUnitWord(words[1])) return true;
  const deWords = {'de', 'da', 'do', 'das', 'dos'};
  if (words.length >= 3 && deWords.contains(words[2])) return true;
  // One adjective between quantity and noun: "três grandes
  // caixas de papelão".
  if (words.length >= 4 && deWords.contains(words[3])) return true;
  return false;
}

/// Whether [remainder] (the part after "Capítulo 1:" / "1.2", or a
/// whole all-caps line) reads as a title rather than a sentence or
/// instruction: few words, no sentence punctuation, no finite-verb
/// or imperative marker. Commas, an internal colon and a trailing
/// question mark are title punctuation, not sentence punctuation:
/// "Limites, derivadas e integrais", "Funções: definição e
/// exemplos" and "O que é um limite?" are titles. A comma opening
/// a clause (", que…", ", pois…"), an instruction label
/// ("Atenção: …"), an exercise item ("Exercício 1: …") and a
/// quantity phrase ("Dois milhões de pessoas") are not.
bool _isTitleLike(String remainder, {required int maxWords}) {
  final clean = remainder.trim();
  if (clean.isEmpty) return true;
  if (RegExp(r'[.!…;]').hasMatch(clean)) return false;
  final question = clean.endsWith('?');
  if ('?'.allMatches(clean).length > (question ? 1 : 0)) return false;
  if (clean.endsWith(',') || clean.endsWith(':')) return false;
  final words = clean.split(RegExp(r'\s+'));
  if (words.length > maxWords) return false;
  final normalized = _normalizedWords(clean);
  if (normalized.isEmpty) return false;
  // Copula/existential markers are allowed inside a question title
  // ("O que é um limite?", "Como funciona uma função?").
  const questionAllowed = {
    'é',
    'são',
    'foi',
    'foram',
    'era',
    'existe',
    'existem',
    'significa',
    'representa',
    'corresponde',
    'fica',
    'começa',
    'termina',
    'funciona',
    'vale',
  };
  for (final word in normalized) {
    if (_imperativeVerbs.contains(word)) return false;
    if (_looksLikeFiniteVerb(word)) return false;
    if (_sentenceMarkers.contains(word) &&
        !(question && questionAllowed.contains(word))) {
      return false;
    }
  }
  // Instruction label, with or without its colon.
  if (_instructionLabels.contains(normalized.first)) return false;
  if ((normalized.first == 'nota' ||
          normalized.first == 'observação' ||
          normalized.first == 'dica') &&
      RegExp(r'^\S+\s*:').hasMatch(clean)) {
    return false;
  }
  // Exercise item, not a section: "Exercício 1: …", "Questão 2: …",
  // "Exercícios: calcule…" (imperative already caught above).
  const exerciseWords = {
    'exercício',
    'exercícios',
    'questão',
    'questões',
    'atividade',
    'problema',
    'tarefa',
  };
  if (exerciseWords.contains(normalized.first) &&
      RegExp(r'\d').hasMatch(clean)) {
    return false;
  }
  // Instruction opening, by shape (unlisted verbs included):
  // "Grife as palavras", "Clique no botão", "Sublinhar os termos".
  if (_startsWithImperative(normalized)) return false;
  // Quantity phrase, by shape: "Dez garrafas de água", "três
  // grandes caixas de papelão", "uma dúzia de ovos".
  if (_startsWithQuantity(normalized)) return false;
  // Quantity word before a unit/container anywhere in the line
  // ("… de dois milhões de pessoas"), singular or plural.
  for (var i = 0; i + 1 < normalized.length; i++) {
    if (_quantityWords.contains(normalized[i]) &&
        _isUnitWord(normalized[i + 1])) {
      return false;
    }
  }
  // Digit quantity opening: "10 garrafas de água", "2,5 litros
  // de leite" — a decimal or a container/unit noun after the
  // number. "3 leis de Newton" (integer + plain noun) stays a
  // title.
  final digitQuantity = RegExp(
    r'^(\d+(?:[.,]\d+)?)\s+(\S+)\s+(?:de|da|do|das|dos)\b',
    caseSensitive: false,
  ).firstMatch(clean);
  if (digitQuantity != null) {
    final number = digitQuantity.group(1)!;
    final noun = _normalizedWords(digitQuantity.group(2)!);
    if (number.contains('.') ||
        number.contains(',') ||
        (noun.isNotEmpty && _isUnitWord(noun.first))) {
      return false;
    }
  }
  // Comma opening a clause, not a list: "Limites, que são…".
  const clauseStarters = {
    'que',
    'onde',
    'quando',
    'pois',
    'porque',
    'mas',
    'porém',
    'contudo',
    'entretanto',
    'logo',
    'portanto',
    'embora',
    'se',
  };
  final rawWords = clean.split(RegExp(r'\s+'));
  for (var i = 0; i + 1 < rawWords.length; i++) {
    if (rawWords[i].endsWith(',')) {
      final next = _normalizedWords(rawWords[i + 1]);
      if (next.isNotEmpty && clauseStarters.contains(next.first)) {
        return false;
      }
    }
  }
  return true;
}

/// Whether a plain-text line is a formula (or a line of one), so a
/// multi-line formula keeps its line breaks as preformatted text
/// instead of being collapsed into a paragraph:
/// "f(x) = x² + 2x + 1", "x = 3.14", LaTeX math, "$$" fences.
///
/// A prose line that merely contains "=" or a backslash is NOT a
/// formula: "Amor = respeito e cuidado", "Nota final = dez pontos"
/// and "O comando \n separa as linhas" stay paragraphs. An
/// equation needs a mathy side (digit, variable, function, Greek
/// or operator structure); a verbal label is fine only against a
/// mathy other side ("área do círculo = π r²").
bool _isFormulaLine(String line) {
  final clean = line.trim();
  if (clean.isEmpty) return false;
  if (clean == r'$$' || clean == r'\[' || clean == r'\]') return true;
  // Windows path / prose backslash escape, never math.
  if (RegExp(r'^[A-Za-z]:\\').hasMatch(clean)) return false;

  final words = clean.split(RegExp(r'\s+'));
  const mathFunctions = {
    'sin',
    'cos',
    'tan',
    'tg',
    'log',
    'ln',
    'lim',
    'max',
    'min',
    'exp',
    'det',
    'sen',
  };
  bool isProseWord(String word) {
    final normalized = word.toLowerCase().replaceAll(
      RegExp(r'^[^a-zà-öø-ÿ]+|[^a-zà-öø-ÿ]+$'),
      '',
    );
    return normalized.length >= 3 && !mathFunctions.contains(normalized);
  }

  final proseWords = words.where(isProseWord).length;

  // LaTeX: only known math commands, and not embedded in a prose
  // sentence ("A fórmula \frac{a}{b} representa a razão…").
  final latexCommands = RegExp(
    r'\\([a-zA-Z]+)',
  ).allMatches(clean).map((m) => m.group(1)!.toLowerCase()).toList();
  if (latexCommands.isNotEmpty) {
    const mathCommands = {
      'alpha',
      'beta',
      'gamma',
      'delta',
      'epsilon',
      'theta',
      'lambda',
      'mu',
      'pi',
      'sigma',
      'phi',
      'omega',
      'frac',
      'sqrt',
      'sum',
      'prod',
      'int',
      'lim',
      'infty',
      'leq',
      'geq',
      'neq',
      'approx',
      'times',
      'cdot',
      'div',
      'pm',
      'rightarrow',
      'leftarrow',
      'leftrightarrow',
      'partial',
      'nabla',
      'in',
      'notin',
      'subset',
      'cup',
      'cap',
      'forall',
      'exists',
      'log',
      'ln',
      'sin',
      'cos',
      'tan',
      'exp',
      'max',
      'min',
      'det',
      'text',
      'mathrm',
      'mathbf',
      'left',
      'right',
      'begin',
      'end',
    };
    final allMath = latexCommands.every(mathCommands.contains);
    if (allMath && proseWords <= 2 && words.length <= 14) return true;
    if (!allMath) return false;
    // Math commands inside prose: fall through to the symbol rules
    // below, which will reject on prose density.
  }

  bool sideIsMathy(String side) {
    final s = side.trim();
    if (s.isEmpty) return false;
    if (RegExp(r'\d').hasMatch(s)) return true;
    if (RegExp(r'[π∞√∫∑∏≤≥≠≈±×÷→←↔^_²³α-ωΑ-Ω]').hasMatch(s)) return true;
    if (RegExp(r'\\[a-zA-Z]+').hasMatch(s)) return true;
    // Variable or function call: "x", "f(x)", "a+b", "mc".
    if (RegExp(r'^[A-Za-z](\s*\(.*\))?$').hasMatch(s)) return true;
    if (RegExp(r'^[A-Za-z]{1,3}\s*\(').hasMatch(s)) return true;
    if (RegExp(r'^[A-Za-z0-9\s+\-*/().,]+$').hasMatch(s) &&
        RegExp(r'[+\-*/()]').hasMatch(s) &&
        !s.split(RegExp(r'\s+')).any(isProseWord)) {
      return true;
    }
    return false;
  }

  final hasRelation = RegExp(r'[=<>≤≥≠≈]').hasMatch(clean);
  if (hasRelation) {
    if (words.length > 14 || proseWords > 3) return false;
    final sides = clean.split(RegExp(r'[=<>≤≥≠≈]+'));
    if (sides.length < 2) return false;
    final mathySides = sides.where(sideIsMathy).length;
    // Both sides verbal ("Amor = respeito") is prose; one mathy
    // side against a short verbal label is a formula.
    return mathySides >= 1 && sides.every((s) => s.trim().isNotEmpty);
  }

  final hasMathSymbol = RegExp(r'[√∫∑∏π∞±×÷→←↔^²³₀-₉]').hasMatch(clean);
  if (hasMathSymbol &&
      words.length <= 12 &&
      proseWords <= 3 &&
      // A prose sentence that merely mentions x²/y₁ ("A função
      // x² + y₁ vale três.") is a paragraph, not a formula line.
      !(proseWords >= 2 && RegExp(r'[.!?…]$').hasMatch(clean)) &&
      (RegExp(r'\d').hasMatch(clean) ||
          RegExp(r'(^|\s)[A-Za-z](\s|$|\(|²|³)').hasMatch(clean) ||
          RegExp(r'[π∞√∫∑∏]').hasMatch(clean))) {
    return true;
  }
  // Numeric table/matrix row: mostly digits and separators. A row
  // of years ("2024 2025 2026") is a list of years, not a matrix.
  if (RegExp(r'^[\d\s.,+\-*/()|]+$').hasMatch(clean) &&
      RegExp(r'\d').allMatches(clean).length >= 3) {
    final tokens = clean.split(RegExp(r'\s+'));
    final allYears = tokens.every((t) => RegExp(r'^(19|20)\d\d$').hasMatch(t));
    return !allYears;
  }
  return false;
}

bool _endsSentence(String line) =>
    RegExp(r'[.!?…]["”»)\]]*$').hasMatch(line.trim());

bool _startsUpperOrDigit(String line) =>
    RegExp(r'^\s*["“«(\[]?[A-ZÀ-ÖØ-Þ0-9]').hasMatch(line);

/// A paragraph opening with a lowercase variable or function:
/// "x representa a variável…", "f(x) descreve…", "aₙ denota…",
/// "α é o ângulo…". After a sentence-final line this opens a new
/// paragraph just like a capital does; without it the paragraph
/// merges into the previous one. The Portuguese articles/
/// conjunction "a"/"e"/"o" + space are continuations, not
/// variables ("…determinado.\ne continua depois").
bool _startsWithVariable(String line) {
  final clean = line.trimLeft();
  // Function call: f(x), g(t), a(x)…
  if (RegExp(r'^[a-zà-öø-ÿ]\s*\(').hasMatch(clean)) return true;
  // Variable with script/operator: x², x₁, aₙ, x_1, x^2…
  if (RegExp(r'^[a-zà-öø-ÿ][²³¹₀-₉ₐₑₕᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓ_^]').hasMatch(clean)) {
    return true;
  }
  // Single-letter variable + word: "x representa…", "n é…".
  final single = RegExp(r'^([a-zà-öø-ÿα-ω])\s+\S').firstMatch(clean);
  if (single != null && !'aeo'.contains(single.group(1)!)) return true;
  return false;
}

/// Whether a line can open a new paragraph after a sentence:
/// capital/digit/quote, or a lowercase variable (see above).
bool _startsNewParagraph(String line) =>
    _startsUpperOrDigit(line) || _startsWithVariable(line);

/// Heading level for a plain-text line that reads as a heading even
/// without `#` markup (OCR/plain processed text), or 0 when it does
/// not. Conservative on purpose — a paragraph promoted to heading
/// pollutes heading navigation, so only short lines with a strong
/// signal qualify:
///
/// * "Capítulo 1: Limites" / "Capítulo 1 - Limites" / "Capítulo 1"
///   alone — the separator after the number is required, so
///   "Capítulo 1 Limites…" and the sentence "Capítulo 1 aborda os
///   limites…" stay paragraphs;
/// * decimal numbering with a title ("1.2 Continuidade") — a
///   decimal value or sentence ("3.14 é uma aproximação de pi",
///   "2.5 milhões de pessoas", "2.5 Litros de água foram usados",
///   "1.2 Apresenta os resultados…", "1.2 Calcule o limite…")
///   stays a paragraph;
/// * a SHORT all-caps line ("INTRODUÇÃO AOS LIMITES") — a long
///   all-caps sentence, an all-caps instruction ("CALCULE O LIMITE
///   DA FUNÇÃO") and an all-caps quantity phrase ("DOIS MILHÕES DE
///   PESSOAS") stay paragraphs.
///
/// True titles keep their punctuation: commas, an internal colon
/// and a trailing question mark do not disqualify ("Limites,
/// derivadas e integrais", "Funções: definição e exemplos", "O que
/// é um limite?"). "1. item" stays a numbered list item. Context
/// (a heading-shaped line inside a paragraph) is judged by the
/// caller.
int plainTextHeadingLevel(String line) {
  final clean = line.trim();
  if (clean.length > 160) return 0;
  // Sentence-final punctuation: a heading does not end a sentence.
  // A trailing "?" is a question title, allowed below.
  if (RegExp(r'[.!…]$').hasMatch(clean)) return 0;

  final chapter = RegExp(
    r'^(cap[ií]tulo|unidade|parte|se[çc][ãa]o|aula|m[óo]dulo)\s+'
    r'(\d{1,3}|[ivxlcdm]+)\s*(?:[:.\-–—)]\s*(.+))?$',
    caseSensitive: false,
  ).firstMatch(clean);
  if (chapter != null) {
    final rest = chapter.group(3);
    if (rest == null || _isTitleLike(rest, maxWords: 10)) return 2;
    return 0;
  }

  final decimal = RegExp(
    r'^(\d{1,2}(?:\.\d{1,2}){1,3})[.)]?\s+(.+)$',
  ).firstMatch(clean);
  if (decimal != null) {
    final rest = decimal.group(2)!.trim();
    // Title starts capitalised; a value/quantity continues in lower
    // case ("3.14 é…", "2.5 milhões…") or with a unit word.
    final firstLetter = RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').firstMatch(rest);
    final startsCapitalised =
        firstLetter != null &&
        firstLetter.group(0) == firstLetter.group(0)!.toUpperCase() &&
        firstLetter.start <= 1;
    final normalized = _normalizedWords(rest);
    final firstWord = normalized.isEmpty ? '' : normalized.first;
    // A value continues with a preposition/pronoun/adverb phrase
    // ("3.14 De acordo com o texto", "2.5 Para cada aluno"), a
    // section title does not — except a question title, which may
    // open with an interrogative ("1.2 Como calcular limites?").
    const valueStarters = {
      'de',
      'para',
      'em',
      'no',
      'na',
      'nos',
      'nas',
      'com',
      'por',
      'pelo',
      'pela',
      'pelos',
      'pelas',
      'ao',
      'à',
      'aos',
      'às',
      'do',
      'da',
      'dos',
      'das',
      'num',
      'numa',
      'sobre',
      'sob',
      'entre',
      'após',
      'antes',
      'durante',
      'desde',
      'até',
      'contra',
      'segundo',
      'conforme',
      'sem',
      'que',
      'se',
      'já',
      'ainda',
      'também',
      'apenas',
      'somente',
      'cerca',
      'aproximadamente',
      'quase',
      'mais',
      'menos',
      'muito',
      'pouco',
      'assim',
      'então',
      'depois',
      'agora',
      'hoje',
      'ontem',
      'amanhã',
      'isso',
      'isto',
      'esse',
      'essa',
      'este',
      'esta',
      'aquele',
      'aquela',
      'ele',
      'ela',
      'eles',
      'elas',
      'você',
      'vocês',
      'nós',
      'eu',
    };
    const interrogatives = {
      'como',
      'quando',
      'onde',
      'qual',
      'quais',
      'quem',
      'quanto',
      'quanta',
      'quantos',
      'quantas',
    };
    final question = rest.endsWith('?');
    if (startsCapitalised &&
        // A decimal value continues with a unit/container in the
        // plural ("2.5 Litros…", "2.5 Garrafas de água…",
        // "1.5 Colheres de açúcar…"); a singular container can
        // head a real title ("1.2 Caixa de diálogo").
        !_quantityUnits.contains(firstWord) &&
        !(firstWord.endsWith('s') && _isUnitWord(firstWord)) &&
        !valueStarters.contains(firstWord) &&
        !(interrogatives.contains(firstWord) && !question) &&
        _isTitleLike(rest, maxWords: 9)) {
      return decimal.group(1)!.split('.').length + 1;
    }
    return 0;
  }

  final letters = clean.replaceAll(RegExp(r'[^A-Za-zÀ-ÖØ-öø-ÿ]'), '');
  final words = clean.split(RegExp(r'\s+'));
  if (clean.length <= 56 &&
      words.length <= 6 &&
      letters.length >= 8 &&
      letters == letters.toUpperCase() &&
      !RegExp(r'[.!…;=]').hasMatch(clean) &&
      !RegExp(r'\d').hasMatch(clean) &&
      _isTitleLike(clean.toLowerCase(), maxWords: 6)) {
    // An all-caps question is a title only when it opens with an
    // interrogative ("O QUE É UM LIMITE?"), not when it addresses
    // the student ("VOCÊ ENTENDEU O CONTEÚDO?").
    if (clean.endsWith('?')) {
      final normalized = _normalizedWords(clean);
      const interrogativeOpeners = {
        'como',
        'quando',
        'onde',
        'qual',
        'quais',
        'quem',
        'quanto',
        'quanta',
        'quantos',
        'quantas',
      };
      final opensInterrogative =
          normalized.isNotEmpty &&
          (interrogativeOpeners.contains(normalized.first) ||
              (normalized.length >= 2 &&
                  normalized.first == 'o' &&
                  normalized[1] == 'que') ||
              (normalized.length >= 2 &&
                  normalized.first == 'por' &&
                  normalized[1] == 'que'));
      if (!opensInterrogative) return 0;
    }
    return 2;
  }
  return 0;
}

/// One physical line of plain/inline text, with its inline runs
/// (links preserved) and whether a blank line precedes it.
class _TextLine {
  const _TextLine(this.text, this.runs, {this.blankBefore = false});

  final String text;
  final List<TextRun> runs;
  final bool blankBefore;
}

List<TextRun> _trimmedTextRuns(List<TextRun> input) {
  final out = <TextRun>[];
  for (final run in input) {
    var text = run.text;
    if (out.isEmpty) text = text.trimLeft();
    if (text.isEmpty) continue;
    out.add(TextRun(text, href: run.href));
  }
  while (out.isNotEmpty && out.last.text.trim().isEmpty) {
    out.removeLast();
  }
  if (out.isNotEmpty) {
    final last = out.removeLast();
    out.add(TextRun(last.text.trimRight(), href: last.href));
  }
  return out.where((run) => run.text.isNotEmpty).toList();
}

/// Drops the first [count] characters (a `#`/`-`/`1.` prefix) from
/// a line's runs, keeping link targets on what remains.
List<TextRun> _stripRunPrefix(List<TextRun> runs, int count) {
  final out = <TextRun>[];
  var remaining = count;
  for (final run in runs) {
    if (remaining >= run.text.length) {
      remaining -= run.text.length;
      continue;
    }
    if (remaining > 0) {
      out.add(TextRun(run.text.substring(remaining), href: run.href));
      remaining = 0;
    } else {
      out.add(run);
    }
  }
  return _trimmedTextRuns(out);
}

List<_TextLine> _plainTextLines(String text) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = <_TextLine>[];
  var blankBefore = true;
  for (final raw in normalized.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) {
      blankBefore = true;
      continue;
    }
    lines.add(_TextLine(line, [TextRun(line)], blankBefore: blankBefore));
    blankBefore = false;
  }
  return lines;
}

/// Parses lines into blocks: `#`/`##` headings (plus the detected
/// headings of [plainTextHeadingLevel]), `-`/`*` bullet items,
/// `1.` numbered items, multi-line formulas as preformatted blocks
/// and paragraphs.
///
/// Paragraph separation is decided LOCALLY, line by line — never by
/// a document-wide "has blank lines" switch, which merged every
/// single-`\n` paragraph of a mixed text into one giant block:
///
/// * a blank line always separates;
/// * a line ending a sentence, followed by a line opening a new
///   one (capital/digit/quote), separates — that is how chunk text
///   arrives ("Parágrafo um.\nParágrafo dois."), blank lines or
///   not, anywhere in the document;
/// * a run of short standalone lines (each opening capitalised,
///   none ending in a continuation) is one block per line;
/// * wrapped lines (continuation opening lower-case, or previous
///   line not ending a sentence) join into one paragraph.
///
/// A heading-shaped line only counts when it is not in the middle
/// of a paragraph: at a blank-line edge, in a heading stack, or
/// between complete standalone paragraphs. In the middle of a
/// wrapped paragraph it stays paragraph text.
List<ContentBlock> _parseLines(List<_TextLine> lines) {
  final blocks = <ContentBlock>[];
  if (lines.isEmpty) return blocks;
  final detected = [for (final line in lines) plainTextHeadingLevel(line.text)];
  final markdown = [
    for (final line in lines)
      RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(line.text),
  ];
  final bullet = [
    for (final line in lines) RegExp(r'^[-*•]\s+(.+)$').firstMatch(line.text),
  ];
  final numbered = [
    for (final line in lines)
      RegExp(r'^(\d{1,3})[.)]\s+(.+)$').firstMatch(line.text),
  ];
  final formula = [for (final line in lines) _isFormulaLine(line.text)];

  // Blank-line groups, for standalone-run and heading-edge context.
  final groupOf = <int>[];
  var group = -1;
  for (var i = 0; i < lines.length; i++) {
    if (i == 0 || lines[i].blankBefore) group++;
    groupOf.add(group);
  }
  final groupLines = <int, List<int>>{};
  for (var i = 0; i < lines.length; i++) {
    groupLines.putIfAbsent(groupOf[i], () => []).add(i);
  }
  bool isStandaloneGroup(int g) {
    final members = groupLines[g]!;
    if (members.length < 2) return false;
    const continuationEnders = {
      'de',
      'da',
      'do',
      'das',
      'dos',
      'e',
      'ou',
      'que',
      'com',
      'para',
      'por',
      'a',
      'o',
      'as',
      'os',
      'um',
      'uma',
      'em',
      'no',
      'na',
      'ao',
      'à',
      'se',
      'como',
      'quando',
      'onde',
    };
    for (final i in members) {
      final text = lines[i].text;
      if (text.length > 90) return false;
      if (!_startsNewParagraph(text) &&
          markdown[i] == null &&
          bullet[i] == null &&
          !formula[i]) {
        return false;
      }
      if (RegExp(r'[,;:(\-–—]$').hasMatch(text)) return false;
      final words = _normalizedWords(text);
      if (words.isNotEmpty && continuationEnders.contains(words.last)) {
        return false;
      }
    }
    return true;
  }

  final standaloneGroup = {
    for (final g in groupLines.keys) g: isStandaloneGroup(g),
  };

  bool headingEligible(int i) {
    if (detected[i] == 0) return false;
    final members = groupLines[groupOf[i]]!;
    // Edge of its blank-line group, or next to another heading.
    if (i == members.first || i == members.last) return true;
    if (detected[i - 1] > 0 || markdown[i - 1] != null) return true;
    if (i + 1 < lines.length &&
        (detected[i + 1] > 0 || markdown[i + 1] != null)) {
      return true;
    }
    // Between complete paragraphs of a `\n`-only run — including
    // a group of just three lines ("Parágrafo um.\nCapítulo 2:
    // Derivadas\nParágrafo dois."): the previous line ended a
    // sentence and the next opens a new paragraph (or a list /
    // formula), so the heading-shaped line is a heading, not a
    // quotation inside a wrapped paragraph. Inside a wrapped
    // paragraph (previous line did not end a sentence, or the
    // next line continues in lower case) it stays paragraph text.
    if (_endsSentence(lines[i - 1].text) &&
        i + 1 < lines.length &&
        (_startsNewParagraph(lines[i + 1].text) ||
            bullet[i + 1] != null ||
            numbered[i + 1] != null ||
            formula[i + 1])) {
      return true;
    }
    if (standaloneGroup[groupOf[i]]! && members.length >= 3) return true;
    return false;
  }

  var paragraph = <_TextLine>[];
  var formulaLines = <_TextLine>[];

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    final runs = <TextRun>[];
    for (var i = 0; i < paragraph.length; i++) {
      if (i > 0) {
        // A link split across lines (a `<br>` inside the <a>) is
        // still one link: the joining space carries its href, so
        // the target is announced once, not per fragment.
        final previousHref = paragraph[i - 1].runs.isEmpty
            ? null
            : paragraph[i - 1].runs.last.href;
        final nextHref = paragraph[i].runs.isEmpty
            ? null
            : paragraph[i].runs.first.href;
        runs.add(
          TextRun(
            ' ',
            href: previousHref != null && previousHref == nextHref
                ? previousHref
                : null,
          ),
        );
      }
      runs.addAll(paragraph[i].runs);
    }
    paragraph = <_TextLine>[];
    final clean = _trimmedTextRuns(runs);
    if (clean.isNotEmpty) {
      blocks.add(ContentBlock(kind: BlockKind.paragraph, runs: clean));
    }
  }

  void flushFormula() {
    if (formulaLines.isEmpty) return;
    final runs = <TextRun>[];
    for (var i = 0; i < formulaLines.length; i++) {
      if (i > 0) runs.add(const TextRun('\n'));
      runs.addAll(formulaLines[i].runs);
    }
    formulaLines = <_TextLine>[];
    blocks.add(
      ContentBlock(kind: BlockKind.preformatted, runs: _trimmedTextRuns(runs)),
    );
  }

  void flushAll() {
    flushParagraph();
    flushFormula();
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.blankBefore && i > 0) flushAll();
    if (markdown[i] != null) {
      flushAll();
      blocks.add(
        ContentBlock(
          kind: BlockKind.heading,
          runs: _stripRunPrefix(
            line.runs,
            line.text.length - markdown[i]!.group(2)!.trim().length,
          ),
          headingLevel: markdown[i]!.group(1)!.length,
        ),
      );
    } else if (bullet[i] != null) {
      flushAll();
      blocks.add(
        ContentBlock(
          kind: BlockKind.listItem,
          runs: _stripRunPrefix(
            line.runs,
            line.text.length - bullet[i]!.group(1)!.trim().length,
          ),
        ),
      );
    } else if (numbered[i] != null) {
      flushAll();
      blocks.add(
        ContentBlock(
          kind: BlockKind.listItem,
          runs: _stripRunPrefix(
            line.runs,
            line.text.length - numbered[i]!.group(2)!.trim().length,
          ),
          ordered: true,
          listIndex: int.parse(numbered[i]!.group(1)!),
        ),
      );
    } else if (formula[i]) {
      flushParagraph();
      formulaLines.add(line);
    } else if (headingEligible(i)) {
      flushAll();
      blocks.add(
        ContentBlock(
          kind: BlockKind.heading,
          runs: line.runs,
          headingLevel: detected[i],
        ),
      );
    } else {
      flushFormula();
      // Local paragraph break: previous line ended a sentence and
      // this one opens a new one, or this is a standalone-line run.
      // Never break around a heading-shaped line that was judged
      // paragraph text: it belongs to the paragraph quoting it.
      final previous = paragraph.isEmpty ? null : paragraph.last;
      final previousIndex = i - 1;
      final aroundQuotedHeading =
          detected[i] > 0 ||
          (previousIndex >= 0 && detected[previousIndex] > 0);
      if (previous != null &&
          !aroundQuotedHeading &&
          (standaloneGroup[groupOf[i]]! ||
              (_endsSentence(previous.text) &&
                  _startsNewParagraph(line.text)))) {
        flushParagraph();
      }
      paragraph.add(line);
    }
  }
  flushAll();
  return blocks;
}

/// Parses plain text into blocks (see [_parseLines]).
List<ContentBlock> parseTextBlocks(String text) =>
    _parseLines(_plainTextLines(text));

/// Lines of inline-only HTML (no block-level tag): inline tags are
/// transparent, so a sentence is never fragmented at a `<strong>`
/// or `<a>` boundary, and link targets survive as [TextRun.href].
/// `<br>` is a line break (two in a row, a blank line); `<hr>` is
/// a blank-line separator.
List<_TextLine> _inlineHtmlLines(String html) {
  final source = html
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
      .replaceAll(
        RegExp(
          r'<(script|style|head|noscript)\b[\s\S]*?</\1>',
          caseSensitive: false,
        ),
        ' ',
      );
  final lines = <_TextLine>[];
  var runs = <TextRun>[];
  String? currentHref;
  // Whether the open <a> has already produced text. An unclosed
  // <a> ends at a blank line / <hr> / sentence-final line break:
  // its href must not propagate into the next paragraph. A link
  // split by a single <br> mid-sentence keeps its href (and is
  // still announced once — see _runsTextWithLinks).
  var hrefHasText = false;
  var blankBefore = true;
  var pendingBlank = false;
  // Open <sup>/<sub> bodies being captured (see _scriptText).
  final scriptStack = <({bool sup, StringBuffer buf, String? href})>[];

  void addSegment(String segment, String? href) {
    if (segment.isEmpty) return;
    if (href != null && segment.trim().isNotEmpty) hrefHasText = true;
    if (runs.isNotEmpty && runs.last.href == href) {
      final last = runs.removeLast();
      runs.add(TextRun(last.text + segment, href: last.href));
    } else {
      runs.add(TextRun(segment, href: href));
    }
  }

  String previousChar() {
    if (scriptStack.isNotEmpty && scriptStack.last.buf.isNotEmpty) {
      final buf = scriptStack.last.buf.toString();
      return buf[buf.length - 1];
    }
    if (runs.isEmpty || runs.last.text.isEmpty) return '';
    final text = runs.last.text;
    return text[text.length - 1];
  }

  void closeScript() {
    if (scriptStack.isEmpty) return;
    final script = scriptStack.removeLast();
    final text = _scriptText(
      script.buf.toString(),
      sup: script.sup,
      previousChar: previousChar(),
    );
    if (text.isEmpty) return;
    if (scriptStack.isNotEmpty) {
      scriptStack.last.buf.write(text);
    } else {
      addSegment(text, script.href ?? currentHref);
    }
  }

  void drainScripts() {
    while (scriptStack.isNotEmpty) {
      closeScript();
    }
  }

  void endUnclosedLink() {
    if (currentHref != null && hrefHasText) {
      currentHref = null;
      hrefHasText = false;
    }
  }

  void endLine() {
    drainScripts();
    final clean = _trimmedTextRuns(runs);
    runs = <TextRun>[];
    if (clean.isEmpty) {
      // A second consecutive break is a blank line: an unclosed
      // <a> does not cross it.
      pendingBlank = true;
      endUnclosedLink();
      return;
    }
    final text = clean.map((run) => run.text).join().trim();
    lines.add(_TextLine(text, clean, blankBefore: blankBefore || pendingBlank));
    blankBefore = false;
    pendingBlank = false;
    // A link still open after a sentence-final line was left
    // unclosed; the next line is a new paragraph, not link text.
    if (_endsSentence(text)) endUnclosedLink();
  }

  void addText(String raw) {
    final text = decodeHtmlEntities(raw);
    if (scriptStack.isNotEmpty) {
      final top = scriptStack.last;
      top.buf.write(text.replaceAll(RegExp(r'\s+'), ' '));
      if (top.href == null && currentHref != null) {
        scriptStack[scriptStack.length - 1] = (
          sup: top.sup,
          buf: top.buf,
          href: currentHref,
        );
      }
      return;
    }
    // Split on physical line breaks, keeping blank-line info.
    final parts = text.split(RegExp(r'(\n[ \t]*\n+|\n)'));
    final separators = RegExp(r'\n[ \t]*\n+|\n').allMatches(text).toList();
    for (var i = 0; i < parts.length; i++) {
      final segment = parts[i].replaceAll(RegExp(r'[ \t]+'), ' ');
      addSegment(segment, currentHref);
      if (i < separators.length) {
        final separator = separators[i].group(0)!;
        endLine();
        if (separator.contains(RegExp(r'\n[ \t]*\n'))) {
          pendingBlank = true;
          endUnclosedLink();
        }
      }
    }
  }

  for (final match in _htmlTokenPattern.allMatches(source)) {
    final text = match.group(4) ?? match.group(5);
    if (text != null) {
      addText(text);
      continue;
    }
    final closing = match.group(1) == '/';
    final tag = match.group(2)!.toLowerCase();
    final attrs = match.group(3) ?? '';
    String? attr(String name) => _htmlAttr(attrs, name);

    switch (tag) {
      case 'a':
        currentHref = closing ? null : _usableHref(attr('href'));
        hrefHasText = false;
      case 'sup' || 'sub':
        if (closing) {
          closeScript();
        } else {
          scriptStack.add((
            sup: tag == 'sup',
            buf: StringBuffer(),
            href: currentHref,
          ));
        }
      case 'br':
        if (scriptStack.isNotEmpty) {
          scriptStack.last.buf.write(' ');
        } else {
          endLine();
        }
      case 'hr':
        endLine();
        pendingBlank = true;
        endUnclosedLink();
      case 'img':
        if (!closing && scriptStack.isEmpty) {
          final alt = decodeHtmlEntities(attr('alt') ?? '').trim();
          if (alt.isNotEmpty) addText('Imagem: $alt');
        }
      default:
        break; // inline tag: transparent, never a break
    }
  }
  endLine();
  return lines;
}

/// Blocks for a material: processed HTML when available, else text.
///
/// "HTML" without any block-level tag is plain OCR text with inline
/// markup in disguise: parsing it as HTML would collapse every
/// blank line and merge all paragraphs into one giant block, and
/// stripping tags to newlines would fragment every sentence at an
/// inline tag and drop link targets. It goes through the line
/// parser instead (blank-line/local paragraph separation, detected
/// headings, hrefs preserved).
List<ContentBlock> blocksFrom({String? html, required String text}) {
  if (html != null && html.trim().isNotEmpty) {
    final hasBlockTags = RegExp(
      r'<(p|h[1-6]|li|ul|ol|div|section|article|main|blockquote|pre|'
      r'table|figure|figcaption)\b',
      caseSensitive: false,
    ).hasMatch(html);
    if (hasBlockTags) {
      final blocks = parseHtmlBlocks(html);
      if (blocks.isNotEmpty) return blocks;
    } else {
      final blocks = _parseLines(_inlineHtmlLines(html));
      if (blocks.isNotEmpty) return blocks;
    }
  }
  return parseTextBlocks(text);
}

/// Plain-text rendering that keeps the structure visible: headings
/// underlined, list markers, link targets in parentheses.
String blocksToPlainText(List<ContentBlock> input) {
  final blocks = input.where((block) => !block.isEmpty).toList();
  final out = <String>[];
  for (final block in blocks) {
    final text = _runsTextWithLinks(block.runs);
    if (text.isEmpty) continue;
    switch (block.kind) {
      case BlockKind.heading:
        final marker = block.headingLevel <= 1 ? '=' : '-';
        out.add('$text\n${marker * (text.length > 72 ? 72 : text.length)}');
      case BlockKind.listItem:
        final indent = '  ' * block.listDepth;
        final marker = block.ordered ? '${block.listIndex}.' : '-';
        out.add('$indent$marker $text');
      case BlockKind.blockquote:
        out.add('> $text');
      case BlockKind.paragraph || BlockKind.preformatted:
        out.add(text);
    }
  }
  // List items stay on consecutive lines; everything else is
  // separated by a blank line.
  final buffer = StringBuffer();
  for (var i = 0; i < out.length; i++) {
    if (i > 0) {
      final previousWasItem = blocks[i - 1].kind == BlockKind.listItem;
      final currentIsItem = blocks[i].kind == BlockKind.listItem;
      buffer.write(previousWasItem && currentIsItem ? '\n' : '\n\n');
    }
    buffer.write(out[i]);
  }
  return buffer.toString();
}

/// Narration text for MP3: headings and list structure are spoken
/// ("Título: …", "Item 2: …") instead of being flattened away.
String blocksToNarration(List<ContentBlock> blocks) {
  final parts = <String>[];
  for (final block in blocks) {
    final text = block.text;
    if (text.isEmpty) continue;
    final sentence = RegExp(r'[.!?…:]$').hasMatch(text) ? text : '$text.';
    switch (block.kind) {
      case BlockKind.heading:
        parts.add('Título: $sentence');
      case BlockKind.listItem:
        parts.add(
          block.ordered ? 'Item ${block.listIndex}: $sentence' : sentence,
        );
      case BlockKind.blockquote:
        parts.add('Citação: $sentence');
      case BlockKind.paragraph || BlockKind.preformatted:
        parts.add(sentence);
    }
  }
  return parts.join('\n');
}

/// Re-levels content headings under a document title: the
/// shallowest content heading becomes one level below [titleLevel]
/// (H2 under the H1 document title of the exporters, H3 under the
/// H2 material title of the reading screen) and no level is ever
/// skipped, which PDF/UA and DOCX navigation require.
List<ContentBlock> normalizeHeadingLevels(
  List<ContentBlock> blocks, {
  int titleLevel = 1,
}) {
  final levels = blocks
      .where((b) => b.kind == BlockKind.heading)
      .map((b) => b.headingLevel)
      .toList();
  if (levels.isEmpty) return blocks;
  final shallowest = levels.reduce((a, b) => a < b ? a : b);
  var previous = titleLevel; // the document/material title
  return [
    for (final block in blocks)
      if (block.kind == BlockKind.heading)
        block.withHeadingLevel(() {
          var level = block.headingLevel - shallowest + titleLevel + 1;
          if (level > 6) level = 6;
          if (level > previous + 1) level = previous + 1;
          previous = level;
          return level;
        }())
      else
        block,
  ];
}

/// Longest text one screen-reader node should carry on the reading
/// screen. A paragraph longer than this is split at sentence
/// boundaries into consecutive nodes of at most this size, so swipe
/// navigation never lands on a wall of text that can only be heard
/// whole or skipped whole.
const int maxScreenBlockChars = 600;

String _normalizedForTitleCompare(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'^[\s"“”«»]+|[\s"“”«».:;!?…]+$'), '')
    .trim();

/// Splits one oversized sentence (no sentence boundary to cut at)
/// into pieces of at most [maxScreenBlockChars]: clause boundary
/// (`,`, `;`, `:` or dash) preferred, then a word boundary, then —
/// for a single token longer than the limit, e.g. a huge URL — a
/// hard cut. Joining the pieces with a space reproduces the text
/// (except after a hard cut inside a token).
List<String> _splitOversizedSentence(String sentence) {
  final pieces = <String>[];
  var rest = sentence.trim();
  while (rest.length > maxScreenBlockChars) {
    final window = rest.substring(0, maxScreenBlockChars);
    var cut = -1;
    // Last clause boundary in the second half of the window.
    for (var i = window.length - 1; i >= maxScreenBlockChars ~/ 2; i--) {
      if (',;:'.contains(window[i]) &&
          i + 1 < rest.length &&
          rest[i + 1] == ' ') {
        cut = i + 1; // keep the punctuation with its clause
        break;
      }
    }
    if (cut < 0) cut = window.lastIndexOf(' ');
    if (cut <= 0) {
      pieces.add(window);
      rest = rest.substring(maxScreenBlockChars).trimLeft();
    } else {
      pieces.add(rest.substring(0, cut).trim());
      rest = rest.substring(cut).trimLeft();
    }
  }
  if (rest.isNotEmpty) pieces.add(rest);
  return pieces;
}

/// Splits [text] into chunks of at most [maxScreenBlockChars].
/// Sentence boundaries first (punctuation + whitespace + uppercase
/// letter, digit or quote — decimals ("3.14") and abbreviations
/// followed by a lowercase word never split); a single sentence
/// longer than the limit is then split at clause/word boundaries
/// (see [_splitOversizedSentence]) instead of staying one giant
/// node. Joining the chunks with a space reproduces the text.
List<String> splitLongParagraph(String text) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= maxScreenBlockChars) return [clean];
  final sentences = <String>[];
  var start = 0;
  for (var i = 0; i < clean.length; i++) {
    final char = clean[i];
    if (!'.!?…'.contains(char)) continue;
    var end = i + 1;
    while (end < clean.length && '"”»)]'.contains(clean[end])) {
      end++;
    }
    if (end >= clean.length) break;
    if (clean[end] != ' ') continue;
    final next = end + 1 < clean.length ? clean[end + 1] : '';
    if (!RegExp(r'[A-ZÀ-ÖØ-Þ0-9"“«(]').hasMatch(next)) continue;
    sentences.add(clean.substring(start, end).trim());
    start = end + 1;
    i = end;
  }
  final rest = clean.substring(start).trim();
  if (rest.isNotEmpty) sentences.add(rest);

  final units = <String>[
    for (final sentence in sentences) ..._splitOversizedSentence(sentence),
  ];
  final chunks = <String>[];
  var current = '';
  for (final unit in units) {
    if (current.isEmpty) {
      current = unit;
    } else if (current.length + 1 + unit.length <= maxScreenBlockChars) {
      current = '$current $unit';
    } else {
      chunks.add(current);
      current = unit;
    }
  }
  if (current.isNotEmpty) chunks.add(current);
  return chunks;
}

/// Splits preformatted text into chunks of at most
/// [maxScreenBlockChars] KEEPING its line breaks: whole lines are
/// packed together, and a single line longer than the limit is
/// split at word boundaries. A long `<pre>`/formula therefore
/// becomes several nodes instead of one giant one, without
/// collapsing the lines that carry its meaning.
List<String> splitPreformatted(String text) {
  final lines = text
      .replaceAll('\r\n', '\n')
      .split('\n')
      .map((line) => line.trimRight())
      .toList();
  while (lines.isNotEmpty && lines.first.trim().isEmpty) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  if (lines.isEmpty) return const [];
  final units = <String>[
    for (final line in lines)
      if (line.length <= maxScreenBlockChars)
        line
      else
        ..._splitOversizedSentence(line.trim()),
  ];
  final chunks = <String>[];
  var current = '';
  for (final unit in units) {
    if (current.isEmpty) {
      current = unit;
    } else if (current.length + 1 + unit.length <= maxScreenBlockChars) {
      current = '$current\n$unit';
    } else {
      chunks.add(current);
      current = unit;
    }
  }
  if (current.isNotEmpty) chunks.add(current);
  return chunks;
}

/// Structured blocks for the material reading screen (`tts_player`),
/// as SDUI-ready maps: `{kind, text}` plus `level` for headings and
/// `ordered`/`listIndex`/`listDepth` for list items.
///
/// The screen used to ship the whole processed text as one string in
/// one `Text` — a single giant semantics node. These blocks give the
/// client one node per paragraph and real headings (from the
/// processed HTML, or detected in plain text), re-levelled under the
/// screen's H2 material title. A leading block that merely repeats
/// [title] is dropped: the title is already the screen heading and
/// must not be read twice. The flat `materialText` the TTS button
/// speaks is composed elsewhere and is NOT changed by this.
List<Map<String, Object>> materialScreenBlocks({
  String? html,
  required String text,
  required String title,
}) {
  var blocks = blocksFrom(html: html, text: text);
  if (blocks.isNotEmpty &&
      _normalizedForTitleCompare(blocks.first.text) ==
          _normalizedForTitleCompare(title) &&
      title.trim().isNotEmpty) {
    blocks = blocks.sublist(1);
  }
  blocks = normalizeHeadingLevels(blocks, titleLevel: 2);

  final out = <Map<String, Object>>[];
  for (final block in blocks) {
    // Link runs keep their target visible/selectable ("texto
    // (https://…)"), as in blocksToPlainText: the reading screen
    // has no inline link widget, and dropping the URL would lose
    // information the processed document carries.
    final blockText = _runsTextWithLinks(block.runs);
    if (blockText.isEmpty) continue;
    switch (block.kind) {
      case BlockKind.heading:
        // A long heading is split like a paragraph: the heading
        // role/level ride only on the first chunk (repeating the
        // heading announcement on every continuation would pollute
        // heading navigation), the rest are continuation paragraphs.
        // No node exceeds maxScreenBlockChars, heading or not.
        final chunks = splitLongParagraph(blockText);
        for (var i = 0; i < chunks.length; i++) {
          if (i == 0) {
            out.add({
              'kind': 'heading',
              'text': chunks[i],
              'level': block.headingLevel.clamp(3, 6),
            });
          } else {
            out.add({'kind': 'paragraph', 'text': chunks[i]});
          }
        }
      case BlockKind.listItem:
        // A long item is split like a paragraph: the marker/index
        // ride only on the first chunk (repeating "2." on every
        // continuation would announce several items), the rest are
        // plain continuation paragraphs. `listIndex` is OMITTED
        // when there is none (bullet / unknown) — never sent as 0,
        // which the client would announce as "0. …".
        final chunks = splitLongParagraph(blockText);
        for (var i = 0; i < chunks.length; i++) {
          if (i == 0) {
            out.add({
              'kind': 'listItem',
              'text': chunks[i],
              'ordered': block.ordered,
              if (block.ordered && block.listIndex > 0)
                'listIndex': block.listIndex,
              'listDepth': block.listDepth,
            });
          } else {
            out.add({'kind': 'paragraph', 'text': chunks[i]});
          }
        }
      case BlockKind.paragraph:
        for (final chunk in splitLongParagraph(blockText)) {
          out.add({'kind': 'paragraph', 'text': chunk});
        }
      case BlockKind.blockquote:
        // "Citação:" uma vez só: continuação vira parágrafo.
        final chunks = splitLongParagraph(blockText);
        for (var i = 0; i < chunks.length; i++) {
          out.add({
            'kind': i == 0 ? 'blockquote' : 'paragraph',
            'text': chunks[i],
          });
        }
      case BlockKind.preformatted:
        for (final chunk in splitPreformatted(blockText)) {
          out.add({'kind': 'preformatted', 'text': chunk});
        }
    }
  }
  return out;
}
