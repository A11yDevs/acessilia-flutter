part of 'acessilia_local_widgets.dart';

// Parser de texto longo: blocos, divisão de parágrafos/frases.
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

/// Um bloco do `AccessibleLongText` (parágrafo, cabeçalho, item…).
/// `listIndex` é anulável: item ordenado sem índice conhecido NÃO
/// ganha um "0." inventado — renderiza sem número.
typedef _LongTextBlock = ({
  String kind,
  String text,
  int level,
  bool ordered,
  int? listIndex,
  int listDepth,
});

_LongTextBlock _longTextBlock(
  String kind,
  String text, {
  int level = 3,
  bool ordered = false,
  int? listIndex,
  int listDepth = 0,
}) => (
  kind: kind,
  text: text,
  level: level,
  ordered: ordered,
  listIndex: listIndex,
  listDepth: listDepth,
);

String _normalizedTitleCompare(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'^[\s"“”«»]+|[\s"“”«».:;!?…]+$'), '')
    .trim();

/// Lê `blocks` do RFW: lista de mapas {kind, text, level, ordered,
/// listIndex, listDepth} composta pelo servidor a partir do HTML
/// processado. Campo a campo pelo caminho de chaves, como `options`
/// dos seletores — nunca `v<List>`/`v<Map>`.
///
/// O nível do cabeçalho é preso em 3–6: o título do material já é
/// o H2 da tela, então bloco nenhum pode virar H1/H2 concorrente
/// (nem nível inválido > 6 vindo de cache/servidor antigo).
/// `listIndex` ausente ou ≤ 0 vira `null` (sem número), nunca 0.
List<_LongTextBlock> _longTextBlocksFromSource(DataSource source) {
  final blocks = <_LongTextBlock>[];
  if (!source.isList(<Object>['blocks'])) return blocks;
  for (var i = 0; i < source.length(<Object>['blocks']); i++) {
    if (!source.isMap(<Object>['blocks', i])) continue;
    final text = (source.v<String>(<Object>['blocks', i, 'text']) ?? '').trim();
    if (text.isEmpty) continue;
    final rawIndex = source.v<int>(<Object>['blocks', i, 'listIndex']);
    blocks.add(
      _longTextBlock(
        source.v<String>(<Object>['blocks', i, 'kind']) ?? 'paragraph',
        text,
        level: (source.v<int>(<Object>['blocks', i, 'level']) ?? 3).clamp(3, 6),
        ordered: source.v<bool>(<Object>['blocks', i, 'ordered']) ?? false,
        listIndex: rawIndex != null && rawIndex > 0 ? rawIndex : null,
        listDepth: (source.v<int>(<Object>['blocks', i, 'listDepth']) ?? 0)
            .clamp(0, 6),
      ),
    );
  }
  return blocks;
}

/// Maior texto que um nó de leitura deve carregar; espelha
/// `maxScreenBlockChars` do servidor.
const int _maxLongTextBlockChars = 600;

/// Quebra uma frase única maior que o limite em fronteira de
/// oração (`,`, `;`, `:`), depois de palavra, depois corte seco
/// (token gigante). Espelha `_splitOversizedSentence` do servidor.
List<String> _splitOversizedSentence(String sentence) {
  final pieces = <String>[];
  var rest = sentence.trim();
  while (rest.length > _maxLongTextBlockChars) {
    final window = rest.substring(0, _maxLongTextBlockChars);
    var cut = -1;
    for (var i = window.length - 1; i >= _maxLongTextBlockChars ~/ 2; i--) {
      if (',;:'.contains(window[i]) &&
          i + 1 < rest.length &&
          rest[i + 1] == ' ') {
        cut = i + 1;
        break;
      }
    }
    if (cut < 0) cut = window.lastIndexOf(' ');
    if (cut <= 0) {
      pieces.add(window);
      rest = rest.substring(_maxLongTextBlockChars).trimLeft();
    } else {
      pieces.add(rest.substring(0, cut).trim());
      rest = rest.substring(cut).trimLeft();
    }
  }
  if (rest.isNotEmpty) pieces.add(rest);
  return pieces;
}

/// Quebra um parágrafo longo em nós de até
/// [_maxLongTextBlockChars]: fronteiras de frase primeiro
/// (pontuação + espaço + maiúscula/dígito/aspas — "3.14" nunca
/// quebra) e, para uma frase única maior que o limite, fronteiras
/// de oração/palavra. Juntar os pedaços com espaço reproduz o texto.
List<String> _splitLongParagraph(String text) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= _maxLongTextBlockChars) return [clean];
  final sentences = <String>[];
  var start = 0;
  for (var i = 0; i < clean.length; i++) {
    if (!'.!?…'.contains(clean[i])) continue;
    var end = i + 1;
    while (end < clean.length && '"”»)]'.contains(clean[end])) {
      end++;
    }
    if (end >= clean.length || clean[end] != ' ') continue;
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
    } else if (current.length + 1 + unit.length <= _maxLongTextBlockChars) {
      current = '$current $unit';
    } else {
      chunks.add(current);
      current = unit;
    }
  }
  if (current.isNotEmpty) chunks.add(current);
  return chunks;
}

/// Quebra texto pré-formatado em nós de até
/// [_maxLongTextBlockChars] MANTENDO as quebras de linha: linhas
/// inteiras são agrupadas e uma linha maior que o limite quebra em
/// fronteira de palavra. Espelha `splitPreformatted` do servidor.
List<String> _splitPreformatted(String text) {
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
      if (line.length <= _maxLongTextBlockChars)
        line
      else
        ..._splitOversizedSentence(line.trim()),
  ];
  final chunks = <String>[];
  var current = '';
  for (final unit in units) {
    if (current.isEmpty) {
      current = unit;
    } else if (current.length + 1 + unit.length <= _maxLongTextBlockChars) {
      current = '$current\n$unit';
    } else {
      chunks.add(current);
      current = unit;
    }
  }
  if (current.isNotEmpty) chunks.add(current);
  return chunks;
}

/// Reparte qualquer bloco longo vindo do servidor (cache antigo
/// pode trazer item de lista, `<pre>`, heading ou frase gigantes):
/// nenhum nó passa de [_maxLongTextBlockChars]. Num item de lista
/// o marcador/índice fica só no primeiro pedaço — repetir "2." em
/// cada continuação anunciaria vários itens — e o resto vira
/// parágrafo de continuação. Idem para a citação ("Citação:" uma
/// vez só) e para o heading longo (anúncio uma vez só).
List<_LongTextBlock> _expandLongTextBlocks(List<_LongTextBlock> blocks) {
  final out = <_LongTextBlock>[];
  for (final block in blocks) {
    switch (block.kind) {
      case 'preformatted':
        for (final chunk in _splitPreformatted(block.text)) {
          out.add(_longTextBlock('preformatted', chunk));
        }
      case 'listItem':
        final chunks = _splitLongParagraph(block.text);
        for (var i = 0; i < chunks.length; i++) {
          out.add(
            i == 0
                ? _longTextBlock(
                    'listItem',
                    chunks[i],
                    ordered: block.ordered,
                    listIndex: block.listIndex,
                    listDepth: block.listDepth,
                  )
                : _longTextBlock('paragraph', chunks[i]),
          );
        }
      case 'blockquote':
        final chunks = _splitLongParagraph(block.text);
        for (var i = 0; i < chunks.length; i++) {
          out.add(
            _longTextBlock(i == 0 ? 'blockquote' : 'paragraph', chunks[i]),
          );
        }
      case 'heading':
        // Heading longo reparte como parágrafo: papel/nível só no
        // primeiro pedaço (repetir o anúncio de cabeçalho em cada
        // continuação poluiria a navegação por cabeçalhos), o
        // resto é parágrafo de continuação. Nenhum nó passa do
        // limite, cabeçalho ou não.
        final chunks = _splitLongParagraph(block.text);
        for (var i = 0; i < chunks.length; i++) {
          out.add(
            i == 0
                ? _longTextBlock('heading', chunks[i], level: block.level)
                : _longTextBlock('paragraph', chunks[i]),
          );
        }
      default:
        for (final chunk in _splitLongParagraph(block.text)) {
          out.add(_longTextBlock('paragraph', chunk));
        }
    }
  }
  return out;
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
