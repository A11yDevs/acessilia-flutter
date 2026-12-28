import 'dart:convert';
import 'dart:io';

import 'package:acessilia_sdui_server/src/auth/middleware.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:acessilia_sdui_server/src/screens/screen_builders.dart';
import 'package:acessilia_sdui_server/src/services/structured_content.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa D, item 9: o texto do material era UM nó gigante
/// (`Text(data.materialText)` com o material inteiro). O servidor
/// agora manda `materialBlocks` estruturados do HTML processado —
/// um bloco por parágrafo, cabeçalhos com nível sob o H2 do título,
/// sem repetir o título — e o `materialText` que o TTS fala fica
/// intacto.
void main() {
  group('materialScreenBlocks', () {
    test('HTML processado: 12 parágrafos, cabeçalhos, sem título repetido', () {
      final paragraphs = [
        for (var i = 1; i <= 12; i++) '<p>Parágrafo $i do material.</p>',
      ].join();
      final html =
          '<html><head><title>Cálculo I</title></head><body>'
          '<h1>Cálculo I</h1>'
          '<h2>Capítulo um</h2>'
          '$paragraphs'
          '<h3>Exercícios</h3>'
          '<ul><li>Primeiro item</li><li>Segundo item</li></ul>'
          '<ol><li>Passo um</li></ol>'
          '<blockquote>Uma citação.</blockquote>'
          '<p>Veja <a href="https://example.org/guia">o guia</a>.</p>'
          '</body></html>';

      final blocks = materialScreenBlocks(
        html: html,
        text: 'texto corrido do TTS',
        title: 'Cálculo I',
      );

      // Título (h1 igual ao título da tela) fora; o resto na ordem.
      expect(blocks.first, {
        'kind': 'heading',
        'text': 'Capítulo um',
        'level': 3,
      });
      final paragraphBlocks = blocks
          .where((b) => b['kind'] == 'paragraph')
          .toList();
      expect(paragraphBlocks, hasLength(13));
      for (var i = 1; i <= 12; i++) {
        expect(paragraphBlocks[i - 1]['text'], 'Parágrafo $i do material.');
      }
      // Nenhum bloco carrega dois parágrafos (nó gigante).
      for (final block in blocks) {
        expect(
          'Parágrafo'.allMatches(block['text'] as String).length,
          lessThanOrEqualTo(1),
          reason: 'bloco gigante: ${block['text']}',
        );
      }
      // h3 vira nível 4 (sob o h2→3), sem pular nível.
      expect(blocks.where((b) => b['text'] == 'Exercícios').single['level'], 4);
      expect(blocks.where((b) => b['text'] == 'Cálculo I'), isEmpty);
      final items = blocks.where((b) => b['kind'] == 'listItem').toList();
      expect(items.map((b) => b['text']), [
        'Primeiro item',
        'Segundo item',
        'Passo um',
      ]);
      expect(items.last['ordered'], isTrue);
      expect(items.last['listIndex'], 1);
      expect(blocks.where((b) => b['kind'] == 'blockquote').single, {
        'kind': 'blockquote',
        'text': 'Uma citação.',
      });
      // Alvo do link preservado no texto do bloco.
      expect(blocks.last['text'], 'Veja o guia (https://example.org/guia).');
    });

    test('texto puro: 12 parágrafos e cabeçalhos detectados', () {
      final text = [
        'Cálculo I',
        'Capítulo 1: Limites',
        for (var i = 1; i <= 6; i++) 'Parágrafo $i do material.',
        '1.2 Continuidade',
        for (var i = 7; i <= 12; i++) 'Parágrafo $i do material.',
      ].join('\n\n');

      final blocks = materialScreenBlocks(text: text, title: 'Cálculo I');

      expect(blocks.where((b) => b['kind'] == 'paragraph'), hasLength(12));
      final headings = blocks.where((b) => b['kind'] == 'heading').toList();
      expect(headings.map((b) => b['text']), [
        'Capítulo 1: Limites',
        '1.2 Continuidade',
      ]);
      // Sob o H2 do título, sem pular nível.
      expect(headings.map((b) => b['level']), [3, 4]);
      expect(blocks.where((b) => b['text'] == 'Cálculo I'), isEmpty);
    });

    test('HTML sem tags de bloco não funde os parágrafos', () {
      final raw = [
        for (var i = 1; i <= 12; i++) 'Parágrafo $i do material.',
      ].join('\n\n');
      final blocks = materialScreenBlocks(
        html: raw,
        text: raw,
        title: 'Outro título',
      );
      expect(blocks, hasLength(12));
      expect(blocks.every((b) => b['kind'] == 'paragraph'), isTrue);
    });

    test('parágrafo gigante quebra em frases sem perder texto', () {
      final sentences = [
        for (var i = 1; i <= 30; i++)
          'Frase número $i sobre o valor 3.14 do limite.',
      ];
      final paragraph = sentences.join(' ');
      final blocks = materialScreenBlocks(
        html: '<p>$paragraph</p>',
        text: paragraph,
        title: 'Outro título',
      );

      expect(blocks.length, greaterThan(1));
      for (final block in blocks) {
        expect(
          (block['text'] as String).length,
          lessThanOrEqualTo(maxScreenBlockChars),
        );
        // Decimal nunca vira "3. 14".
        expect(block['text'], isNot(contains('3. 14')));
      }
      expect(blocks.map((b) => b['text']).join(' '), paragraph);
    });

    test('falsos headings de texto puro não viram cabeçalho', () {
      // Verdadeiros: separador depois do número, título decimal,
      // caixa alta curta.
      expect(plainTextHeadingLevel('Capítulo 1: Limites'), 2);
      expect(plainTextHeadingLevel('Capítulo 1 - Limites'), 2);
      expect(plainTextHeadingLevel('Capítulo 1'), 2);
      expect(plainTextHeadingLevel('1.2 Continuidade'), 3);
      expect(plainTextHeadingLevel('INTRODUÇÃO AOS LIMITES'), 2);
      // Falsos: Capítulo sem separador, frase com verbo, decimal
      // que é valor/quantidade/frase, caixa alta longa.
      for (final line in [
        'Capítulo 1 Limites e continuidade',
        'Capítulo 1 aborda os limites das funções',
        'Aula 3 começa às nove horas da manhã',
        'Parte 2 do exercício pede o cálculo do limite',
        'Capítulo 1: Neste capítulo apresentamos os limites',
        '3.14 é uma aproximação de pi',
        '2.5 milhões de pessoas foram afetadas',
        '1.2 Apresenta os resultados obtidos no experimento',
        '1.2 O limite existe quando a função se aproxima',
        'ESTE É UM AVISO IMPORTANTE PARA TODOS OS ALUNOS DA TURMA',
        'RESULTADOS OBTIDOS DURANTE O EXPERIMENTO REALIZADO EM LABORATÓRIO',
      ]) {
        expect(plainTextHeadingLevel(line), 0, reason: line);
      }
      // Isoladas por linha em branco, continuam parágrafos.
      final blocks = materialScreenBlocks(
        text: [
          'Capítulo 1 Limites e continuidade',
          '3.14 é uma aproximação de pi',
          'ESTE É UM AVISO IMPORTANTE PARA TODOS OS ALUNOS DA TURMA',
        ].join('\n\n'),
        title: 'Outro título',
      );
      expect(blocks.map((b) => b['kind']), [
        'paragraph',
        'paragraph',
        'paragraph',
      ]);
    });

    test('linha com cara de heading no meio do parágrafo não é heading', () {
      // Dentro de parágrafo embrulhado (linha anterior sem ponto
      // final, seguinte continuando em minúscula): é texto citado,
      // não heading, e não quebra o parágrafo.
      final blocks = parseTextBlocks(
        'Texto antes da linha de abertura\n'
        'Capítulo 1: Limites\n'
        'continua depois da linha de abertura.\n\n'
        'Outro parágrafo.',
      );
      expect(blocks.map((b) => b.kind), [
        BlockKind.paragraph,
        BlockKind.paragraph,
      ]);
      expect(
        blocks.first.text,
        'Texto antes da linha de abertura Capítulo 1: Limites '
        'continua depois da linha de abertura.',
      );
      // Grupo de só 3 linhas, heading entre parágrafos completos
      // de \n simples: é heading de verdade, nos três formatos.
      for (final heading in [
        'Capítulo 2: Derivadas',
        '1.2 Continuidade',
        'INTRODUÇÃO AOS LIMITES',
      ]) {
        final group3 = parseTextBlocks(
          'Parágrafo um do material.\n'
          '$heading\n'
          'Parágrafo dois do material.',
        );
        expect(group3.map((b) => b.kind), [
          BlockKind.paragraph,
          BlockKind.heading,
          BlockKind.paragraph,
        ], reason: heading);
        expect(group3[1].text, heading);
      }
      // Na borda do grupo (primeira linha) é heading de verdade, e
      // o resto do grupo é o parágrafo dele.
      final edge = parseTextBlocks(
        'Capítulo 1: Limites\n'
        'Um limite descreve o comportamento da função.\n\n'
        'Outro parágrafo.',
      );
      expect(edge.map((b) => b.kind), [
        BlockKind.heading,
        BlockKind.paragraph,
        BlockKind.paragraph,
      ]);
    });

    test(r'servidor: \n simples, 12 parágrafos viram 12 blocos', () {
      final text = [
        for (var i = 1; i <= 12; i++) 'Parágrafo $i do material.',
      ].join('\n');
      for (final blocks in [
        materialScreenBlocks(text: text, title: 'Outro título'),
        // "HTML" sem tags de bloco, também só com \n simples.
        materialScreenBlocks(html: text, text: text, title: 'Outro título'),
      ]) {
        expect(blocks, hasLength(12));
        expect(blocks.every((b) => b['kind'] == 'paragraph'), isTrue);
        for (var i = 1; i <= 12; i++) {
          expect(blocks[i - 1]['text'], 'Parágrafo $i do material.');
        }
      }
    });

    test('frase única longa reparte em orações sem perder texto', () {
      final sentence =
          '${List.filled(40, 'uma cláusula bem longa sobre limites e continuidade das funções reais').join(', ')}.';
      expect(sentence.length, greaterThan(2 * maxScreenBlockChars));
      final blocks = materialScreenBlocks(
        html: '<p>$sentence</p>',
        text: sentence,
        title: 'Outro título',
      );
      expect(blocks.length, greaterThan(2));
      for (final block in blocks) {
        expect(
          (block['text'] as String).length,
          lessThanOrEqualTo(maxScreenBlockChars),
        );
      }
      expect(blocks.map((b) => b['text']).join(' '), sentence);
    });

    test('item de lista longo reparte; índice só no primeiro pedaço', () {
      final item = [
        for (var i = 1; i <= 30; i++)
          'Frase número $i sobre o valor 3.14 do limite.',
      ].join(' ');
      final blocks = materialScreenBlocks(
        html:
            '<ol><li>$item</li><li>Segundo passo</li></ol>'
            '<ul><li>Item sem número</li></ul>',
        text: item,
        title: 'Outro título',
      );
      for (final block in blocks) {
        expect(
          (block['text'] as String).length,
          lessThanOrEqualTo(maxScreenBlockChars),
        );
      }
      final items = blocks.where((b) => b['kind'] == 'listItem').toList();
      expect(items, hasLength(3));
      expect(items.first['listIndex'], 1);
      expect(items[1]['text'], 'Segundo passo');
      expect(items[1]['listIndex'], 2);
      // Bullet: listIndex ausente, nunca 0.
      expect(items.last['text'], 'Item sem número');
      expect(items.last.containsKey('listIndex'), isFalse);
      // Continuação do item longo: parágrafos, sem repetir o índice,
      // e o texto inteiro se reconstrói.
      final continuations = blocks
          .where((b) => b['kind'] == 'paragraph')
          .toList();
      expect(continuations, isNotEmpty);
      expect(
        [items.first, ...continuations].map((b) => b['text']).join(' '),
        item,
      );
    });

    test('pre longo reparte mantendo as quebras de linha', () {
      final lines = [
        for (var i = 1; i <= 40; i++)
          'linha $i: x_$i = $i + ${i + 1} + ${i + 2}',
      ];
      final pre = lines.join('\n');
      final blocks = materialScreenBlocks(
        html: '<pre>$pre</pre>',
        text: pre,
        title: 'Outro título',
      );
      expect(blocks.length, greaterThan(1));
      expect(blocks.every((b) => b['kind'] == 'preformatted'), isTrue);
      for (final block in blocks) {
        expect(
          (block['text'] as String).length,
          lessThanOrEqualTo(maxScreenBlockChars),
        );
      }
      expect(blocks.map((b) => b['text']).join('\n'), pre);
    });

    test('fórmula multilinha de texto puro mantém as linhas', () {
      final blocks = parseTextBlocks(
        'Veja a fórmula:\n\n'
        'f(x) = x² + 2x + 1\n'
        'g(x) = 3.14 * x\n\n'
        'Texto final.',
      );
      expect(blocks.map((b) => b.kind), [
        BlockKind.paragraph,
        BlockKind.preformatted,
        BlockKind.paragraph,
      ]);
      expect(blocks[1].text, 'f(x) = x² + 2x + 1\ng(x) = 3.14 * x');
    });

    test('imperativo, exercício, caixa alta e quantidade não são heading', () {
      for (final line in [
        // Imperativo de exercício/instrução, em qualquer forma.
        '1.2 Calcule o limite da função',
        '1.2 Resolva os exercícios a seguir',
        'Capítulo 1: Calcule os limites laterais',
        'Capítulo 1: Resolva os exercícios propostos',
        'CALCULE O LIMITE DA FUNÇÃO',
        'RESOLVA OS EXERCÍCIOS A SEGUIR',
        'LEIA O TEXTO COM ATENÇÃO',
        'Exercício 1: Calcule o limite',
        'QUESTÃO 2: DETERMINE O VALOR',
        'ATENÇÃO: LEIA COM CUIDADO',
        'NÃO ESQUEÇA DE ENTREGAR O TRABALHO',
        // Caixa alta com verbo ou quantidade/unidade é frase.
        'A FUNÇÃO CRESCE SEM PARAR',
        'OS ALUNOS ENTREGARAM O TRABALHO',
        'DOIS MILHÕES DE PESSOAS AFETADAS',
        'CINCO QUILÔMETROS DE ESTRADA',
        // Decimal que é quantidade/unidade ou frase com verbo.
        '2.5 Litros de água foram usados',
        '3.5 Toneladas de carga no caminhão',
        '1.5 Hectares de terra cultivada',
        '4.2 Graus de temperatura média',
        '3.14 Radianos equivalem a meia volta',
        '1.2 Resolve equações do segundo grau',
        '1.2 Estuda os limites laterais',
        '3.14 De acordo com o texto base',
      ]) {
        expect(plainTextHeadingLevel(line), 0, reason: line);
      }
    });

    test('títulos verdadeiros com vírgula, dois-pontos e interrogação', () {
      expect(
        plainTextHeadingLevel('Capítulo 1: Limites, derivadas e integrais'),
        2,
      );
      expect(plainTextHeadingLevel('1.2 Limites: definição e exemplos'), 3);
      expect(plainTextHeadingLevel('Capítulo 2: O que é uma função?'), 2);
      expect(plainTextHeadingLevel('1.2 O que é um limite?'), 3);
      expect(plainTextHeadingLevel('1.2 Como calcular limites?'), 3);
      expect(
        plainTextHeadingLevel(
          'Capítulo 3: Funções: definição, exemplos e aplicações',
        ),
        2,
      );
      expect(plainTextHeadingLevel('LIMITES, DERIVADAS E INTEGRAIS'), 2);
      expect(plainTextHeadingLevel('EXERCÍCIOS: LIMITES E DERIVADAS'), 2);
      expect(plainTextHeadingLevel('O QUE É UM LIMITE?'), 2);
      // Pergunta ao aluno não é título, nem com "?".
      expect(plainTextHeadingLevel('VOCÊ ENTENDEU O CONTEÚDO?'), 0);
    });

    test('falso heading fora das listas: imperativo, futuro, quantidade', () {
      // Verbos que nenhuma lista cita: a forma (imperativo/
      // infinitivo + objeto, futuro/condicional/presente plural
      // por terminação) é que reprova, não o vocabulário.
      for (final line in [
        '1.2 Clique no botão de enviar',
        '1.2 Grife as palavras desconhecidas',
        '1.2 Reescreva a frase no plural',
        '1.2 Fotografe o experimento realizado',
        '1.2 Entreviste um morador do bairro',
        '1.2 Anexe o comprovante de matrícula',
        '1.2 Destaque o trecho principal',
        'GRIFEM AS PALAVRAS DESCONHECIDAS',
        'REESCREVAM A FRASE NO PLURAL',
        '1.2 Não apague o arquivo original',
        '1.2 Primeiro, grife o título do texto',
        'Capítulo 1: Sublinhar os termos principais',
        '1.2 Calcular o limite lateral',
        '1.2 Apresentará os resultados do experimento',
        '1.2 Haverá uma prova de revisão',
        'OS ALUNOS ENTREGARÃO O TRABALHO',
        '1.2 A função crescerá sem parar',
        'Capítulo 2: Mostraremos as derivadas parciais',
        '1.2 Poderia haver uma prova surpresa',
        '1.2 Os alunos fotografam o experimento',
        // Quantidade sem unidade conhecida: quantidade +
        // substantivo + "de", recipiente no plural após decimal.
        '2.5 Garrafas de água mineral',
        '3.5 Caixas de papelão reciclado',
        '1.5 Colheres de açúcar mascavo',
        'DEZ GARRAFAS DE ÁGUA MINERAL',
        'TRÊS GRANDES CAIXAS DE PAPELÃO',
        'Capítulo 1: Dez garrafas de água',
        'Capítulo 1: Uma dúzia de ovos caipiras',
      ]) {
        expect(plainTextHeadingLevel(line), 0, reason: line);
      }
      // Títulos verdadeiros com a mesma cara continuam headings.
      for (final line in [
        '1.2 Limite de uma função',
        '1.2 Análise de dados',
        '1.2 Teoria dos conjuntos',
        '1.2 Derivada de uma função',
        '1.2 Lista de exercícios',
        '1.2 Caixa de diálogo',
        '1.2 Séries de potências',
        '1.2 Engenharia de software',
        'Capítulo 3: As 3 leis de Newton',
        '1.2 Aprender a programar',
      ]) {
        expect(plainTextHeadingLevel(line), greaterThan(0), reason: line);
      }
    });

    test('parágrafo começando com variável minúscula separa', () {
      final blocks = parseTextBlocks(
        'O limite descreve o comportamento da função.\n'
        'x representa a variável independente do problema.\n'
        'f(x) descreve a função estudada no capítulo.\n'
        'aₙ denota o termo geral da sequência.\n'
        'α é o ângulo do triângulo retângulo.',
      );
      expect(blocks.map((b) => b.text), [
        'O limite descreve o comportamento da função.',
        'x representa a variável independente do problema.',
        'f(x) descreve a função estudada no capítulo.',
        'aₙ denota o termo geral da sequência.',
        'α é o ângulo do triângulo retângulo.',
      ]);
      // "e" minúsculo é continuação, não variável: não separa.
      final continuation = parseTextBlocks(
        'Primeiro parágrafo do material.\n'
        'e continua o mesmo assunto aqui.',
      );
      expect(continuation, hasLength(1));
    });

    test('atributo inline com > não vaza para o texto', () {
      for (final html in [
        '<p>Veja <span title="a > b">o resultado</span> final.</p>',
        "Veja <span title='a > b'>o resultado</span> final.",
        '<p>Se a < b, então x < 3.</p>',
      ]) {
        final blocks = blocksFrom(html: html, text: 'texto corrido');
        expect(blocks.single.text, isNot(contains('b">')), reason: html);
        expect(blocks.single.text, isNot(contains("b'>")), reason: html);
      }
      expect(
        blocksFrom(
          html: '<p>Se a < b, então x < 3.</p>',
          text: 'texto corrido',
        ).single.text,
        'Se a < b, então x < 3.',
      );
      // O href depois do atributo com > continua sendo lido.
      final linked = materialScreenBlocks(
        html:
            '<p>Veja <a title="2 > 1" href="https://example.org/guia">'
            'o guia</a>.</p>',
        text: 'texto corrido',
        title: 'Outro título',
      );
      expect(linked.single['text'], 'Veja o guia (https://example.org/guia).');
    });

    test('a não fechado não propaga o href para o próximo bloco', () {
      for (final html in [
        // HTML com blocos: </p> fecha o link esquecido aberto.
        '<p>Veja <a href="https://example.org/guia">o guia</p>'
            '<p>Outro parágrafo inteiro aqui.</p>',
        // Inline: linha em branco fecha o link.
        'Veja <a href="https://example.org/guia">o guia\n\n'
            'Outro parágrafo inteiro aqui.',
        // Inline: fim de frase + quebra de linha fecha o link.
        'Veja <a href="https://example.org/guia">o guia completo.\n'
            'Outro parágrafo inteiro aqui.',
      ]) {
        final blocks = materialScreenBlocks(
          html: html,
          text: 'texto corrido',
          title: 'Outro título',
        );
        expect(blocks, hasLength(2), reason: html);
        expect(blocks.first['text'], contains('(https://example.org/guia)'));
        expect(
          blocks.last['text'],
          'Outro parágrafo inteiro aqui.',
          reason: html,
        );
      }
      // Link em bloco legítimo continua link.
      final blockLink = blocksFrom(
        html:
            '<a href="https://example.org/guia">'
            '<p>Texto do link em bloco.</p></a><p>Depois.</p>',
        text: 'texto corrido',
      );
      expect(blockLink.first.runs.single.href, 'https://example.org/guia');
      expect(blockLink.last.runs.single.href, isNull);
    });

    test('br dentro do link não duplica a URL', () {
      for (final html in [
        'Veja <a href="https://example.org/guia">o guia<br>completo</a> '
            'agora mesmo.',
        'Veja <a href="https://example.org/guia">o guia<br>completo'
            '<br>atualizado</a> agora mesmo.',
        '<p>Veja <a href="https://example.org/guia">o guia<br>completo</a> '
            'agora mesmo.</p>',
      ]) {
        final blocks = materialScreenBlocks(
          html: html,
          text: 'texto corrido',
          title: 'Outro título',
        );
        final text = blocks.single['text'] as String;
        expect(
          'https://example.org/guia'.allMatches(text),
          hasLength(1),
          reason: html,
        );
        expect(text, contains('o guia completo'));
      }
    });

    test('sup/sub preserva a matemática, sem achatar', () {
      final blocks = blocksFrom(
        html:
            '<p>x<sup>2</sup> + y<sub>1</sub>, H<sub>2</sub>O, '
            'a<sub>n</sub>, x<sup>n+1</sup>, v<sub>max</sub>, '
            '10<sup>-3</sup>, 1<sup>a</sup> edição, '
            '2<sup>o</sup> lugar.</p>',
        text: 'texto corrido',
      );
      expect(
        blocks.single.text,
        'x² + y₁, H₂O, aₙ, xⁿ⁺¹, vₘₐₓ, 10⁻³, 1ª edição, 2º lugar.',
      );
      // Inline idem, e a frase continua parágrafo (não fórmula).
      final inline = blocksFrom(
        html: 'A função x<sup>2</sup> + y<sub>1</sub> vale três.',
        text: 'texto corrido',
      );
      expect(inline.single.kind, BlockKind.paragraph);
      expect(inline.single.text, 'A função x² + y₁ vale três.');
      // Nota com link dentro do sup mantém o alvo.
      final note = blocksFrom(
        html:
            '<p>Texto<sup><a href="https://example.org/nota">1</a></sup> '
            'seguinte.</p>',
        text: 'texto corrido',
      );
      expect(note.single.text, 'Texto¹ seguinte.');
      expect(
        note.single.runs.where((r) => r.isLink).single.href,
        'https://example.org/nota',
      );
    });

    test(r'\n misto: separação local, sem interruptor global', () {
      // Parágrafos de \n simples antes E depois de uma linha em
      // branco: nenhum funde com o vizinho.
      final mixed = parseTextBlocks(
        'Primeiro parágrafo do material.\n'
        'Segundo parágrafo do material.\n\n'
        'Terceiro parágrafo do material.\n'
        'Quarto parágrafo do material.',
      );
      expect(mixed.map((b) => b.text), [
        'Primeiro parágrafo do material.',
        'Segundo parágrafo do material.',
        'Terceiro parágrafo do material.',
        'Quarto parágrafo do material.',
      ]);
      // Linhas quebradas (wrap) juntam; o parágrafo seguinte, de
      // \n simples, separa mesmo havendo linha em branco depois.
      final wrapped = parseTextBlocks(
        'Um limite descreve o comportamento\n'
        'da função quando x se aproxima\n'
        'de um valor determinado.\n'
        'Outro parágrafo começa aqui e\n'
        'continua na linha seguinte.\n\n'
        'Terceiro parágrafo.',
      );
      expect(wrapped.map((b) => b.text), [
        'Um limite descreve o comportamento da função quando x se '
            'aproxima de um valor determinado.',
        'Outro parágrafo começa aqui e continua na linha seguinte.',
        'Terceiro parágrafo.',
      ]);
      // Heading entre parágrafos autônomos de \n simples, num texto
      // que também tem linha em branco, continua heading.
      final withHeading = parseTextBlocks(
        'Introdução do material aqui.\n\n'
        'Parágrafo um do capítulo.\n'
        'Parágrafo dois do capítulo.\n'
        'Capítulo 2: Derivadas\n'
        'Parágrafo três do capítulo.\n'
        'Parágrafo quatro do capítulo.',
      );
      expect(withHeading.map((b) => b.kind), [
        BlockKind.paragraph,
        BlockKind.paragraph,
        BlockKind.paragraph,
        BlockKind.heading,
        BlockKind.paragraph,
        BlockKind.paragraph,
      ]);
    });

    test('HTML inline sem bloco: não fragmenta e preserva o href', () {
      final blocks = materialScreenBlocks(
        html:
            'Veja <a href="https://example.org/guia">o guia</a> '
            'completo <strong>agora</strong> mesmo.\n'
            'Outro <em>parágrafo</em> inteiro aqui.\n\n'
            'Terceiro parágrafo com '
            '<a href="https://example.org/outro">outro link</a>.',
        text: 'texto corrido',
        title: 'Outro título',
      );
      expect(blocks.map((b) => b['text']), [
        'Veja o guia (https://example.org/guia) completo agora mesmo.',
        'Outro parágrafo inteiro aqui.',
        'Terceiro parágrafo com outro link (https://example.org/outro).',
      ]);
      // <br> separa sem fragmentar nas tags inline vizinhas.
      final br = materialScreenBlocks(
        html:
            'Primeiro <span>trecho</span> inteiro.<br>'
            'Segundo trecho <b>inteiro</b> também.',
        text: 'texto corrido',
        title: 'Outro título',
      );
      expect(br.map((b) => b['text']), [
        'Primeiro trecho inteiro.',
        'Segundo trecho inteiro também.',
      ]);
      // O href sobrevive nos runs (exportadores), não só na tela.
      final runs = blocksFrom(
        html: 'Veja <a href="https://example.org/guia">o guia</a> agora.',
        text: 'texto corrido',
      ).single.runs;
      expect(
        runs.where((r) => r.isLink).single.href,
        'https://example.org/guia',
      );
      expect(runs.where((r) => r.isLink).single.text, 'o guia');
    });

    test('heading longo reparte: papel uma vez, nenhum nó gigante', () {
      final longHeading = List.filled(
        30,
        'um título muito longo sobre limites e continuidade',
      ).join(', ');
      final blocks = materialScreenBlocks(
        html: '<h2>$longHeading</h2><p>Texto do material.</p>',
        text: 'texto corrido',
        title: 'Outro título',
      );
      expect(blocks.first['kind'], 'heading');
      expect(blocks.where((b) => b['kind'] == 'heading'), hasLength(1));
      for (final block in blocks) {
        expect(
          (block['text'] as String).length,
          lessThanOrEqualTo(maxScreenBlockChars),
        );
      }
      expect(
        blocks.take(blocks.length - 1).map((b) => b['text']).join(' '),
        longHeading,
      );
      expect(blocks.last['text'], 'Texto do material.');
    });

    test('fórmula falsa é parágrafo; fórmula de verdade mantém linhas', () {
      for (final line in [
        'Amor = respeito e cuidado',
        'Sucesso = trabalho duro',
        'Nota final = dez pontos',
        r'O comando \n separa as linhas do texto',
        r'C:\Users\aluno\documentos da turma',
        '2024 2025 2026',
      ]) {
        expect(
          parseTextBlocks(line).single.kind,
          BlockKind.paragraph,
          reason: line,
        );
      }
      final formula = parseTextBlocks(
        'f(x) = x² + 2x + 1\n'
        'g(x) = 3.14 * x\n'
        r'\alpha + \beta = \gamma',
      );
      expect(formula.single.kind, BlockKind.preformatted);
      expect(
        formula.single.text,
        'f(x) = x² + 2x + 1\ng(x) = 3.14 * x\n'
        r'\alpha + \beta = \gamma',
      );
      expect(
        parseTextBlocks('área do círculo = π r²').single.kind,
        BlockKind.preformatted,
      );
    });

    test('template usa AccessibleLongText e o TTS segue no materialText', () {
      final payload = ScreenBuilders.buildScreen('tts_player')!;
      expect(payload.rfwtxt, contains('AccessibleLongText('));
      expect(payload.rfwtxt, contains('blocks: data.materialBlocks'));
      expect(payload.rfwtxt, isNot(contains('Text(text: data.materialText)')));
      // TTS intacto: o botão continua falando o texto corrido.
      expect(payload.rfwtxt, contains('event "tts" { text: data.materialText'));
      expect(payload.initialData['materialBlocks'], isEmpty);
    });
  });

  group('rota tts_player', () {
    late AcessiliaDatabase database;
    late Handler handler;
    late MaterialRepository materials;
    final processedFiles = <File>[];

    setUp(() {
      database = AcessiliaDatabase.inMemory();
      handler = createSduiRouter(database: database).call;
      materials = MaterialRepository(database.db);
    });
    tearDown(() {
      database.close();
      for (final file in processedFiles) {
        if (file.existsSync()) file.deleteSync();
      }
      processedFiles.clear();
    });

    int idOf(String sql, [List<Object?> params = const []]) =>
        database.db.select(sql, params).first['id'] as int;

    Map<String, Object> alunoCtx() {
      final row = database.db.select(
        'SELECT id, name FROM users WHERE email = ?',
        ['lucas.aluno@acessilia.ufg.br'],
      ).first;
      return <String, Object>{
        AcessiliaContext.identity: AuthIdentity(
          user: AppUser(
            id: row['id'] as int,
            name: row['name'] as String,
            email: 'lucas.aluno@acessilia.ufg.br',
            status: 'ACTIVE',
            passwordHash: 'x',
            roles: const <String>['ALUNO'],
            permissions: const ['materiais.visualizar', 'materiais.baixar'],
          ),
          session: SessionInfo(
            id: 's',
            userId: row['id'] as int,
            csrfToken: 'c',
            isBearer: true,
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
          ),
        ),
      };
    }

    test('materialBlocks do processado; materialText do TTS intacto', () async {
      final subjectId = idOf("SELECT id FROM subjects WHERE code = 'ACESS101'");
      final classId = idOf(
        'SELECT c.id FROM classes c WHERE c.subject_id = ?',
        [subjectId],
      );
      final profId = idOf(
        "SELECT id FROM users WHERE email = 'carlos.professor@acessilia.ufg.br'",
      );
      final material = materials.create(
        subjectId: subjectId,
        classId: classId,
        teacherUserId: profId,
        title: 'Aula de Limites',
        description: 'DESCRICAO-DE-CATALOGO-NAO-LER',
        category: 'OUTRO',
      );
      final paragraphs = [
        for (var i = 1; i <= 12; i++) '<p>Parágrafo $i do material.</p>',
      ].join();
      final name =
          'accessible_etapa-d-test-${material.id}-'
          '${DateTime.now().microsecondsSinceEpoch}.html';
      final file = File('uploads/$name');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        '<html lang="pt-BR"><head><title>Aula de Limites</title></head>'
        '<body><h1>Aula de Limites</h1><h2>Capítulo um</h2>'
        '$paragraphs</body></html>',
      );
      processedFiles.add(file);
      materials.createVersion(
        materialId: material.id,
        storageKey: 'processed/${material.id}.html',
        storagePath: '/uploads/$name',
        originalFilename: 'processado.html',
        mimeType: 'text/html',
        fileSizeBytes: file.lengthSync(),
        sha256Hash: 'y',
        versionType: 'PROCESSADO_BOT',
        uploadedByUserId: profId,
      );
      materials.update(material.id, currentStatus: 'PUBLICADO');

      final response = await handler(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/api/v1/screens/tts_player?id=${material.id}',
          ),
          context: alunoCtx(),
        ),
      );
      final bodyText = await response.readAsString();
      expect(response.statusCode, 200, reason: bodyText);
      final data =
          (jsonDecode(bodyText) as Map<String, dynamic>)['initialData']
              as Map<String, dynamic>;

      expect(data['state'], 'ready');
      // TTS intacto: mesmo texto corrido de antes (chunks do HTML).
      expect(data['materialText'], contains('Parágrafo 12 do material.'));
      expect(
        data['materialText'],
        isNot(contains('DESCRICAO-DE-CATALOGO-NAO-LER')),
      );

      final blocks = (data['materialBlocks'] as List)
          .cast<Map<String, dynamic>>();
      expect(blocks.first, {
        'kind': 'heading',
        'text': 'Capítulo um',
        'level': 3,
      });
      expect(blocks.where((b) => b['kind'] == 'paragraph'), hasLength(12));
      // Título não se repete nos blocos (já é o H2 da tela).
      expect(blocks.where((b) => b['text'] == 'Aula de Limites'), isEmpty);
    });
  });
}
