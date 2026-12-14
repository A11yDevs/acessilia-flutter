import 'package:acessilia_sdui_server/src/services/meta_parser_service.dart';
import 'package:test/test.dart';

void main() {
  group('MetaParser.parseAsideMeta', () {
    test('retorna null quando o HTML está vazio', () {
      expect(MetaParser.parseAsideMeta(''), isNull);
    });

    test('retorna null quando não há bloco <aside class="meta">', () {
      expect(MetaParser.parseAsideMeta('<html><body>Conteúdo sem meta</body></html>'), isNull);
    });

    test('retorna null quando há aside mas não há tag <p> dentro', () {
      final html = '<aside class="meta"><h2>Metadados técnicos</h2></aside>';
      expect(MetaParser.parseAsideMeta(html), isNull);
    });

    test('extrai metadados de dicionário Python válido', () {
      final html = '''
<aside class="meta">
  <h2>Metadados técnicos</h2>
  <p>{'pipeline_engine': 'pddl', 'pddl_manifest_id': 'manifest-6f5e19b2', 'pddl_execution_status': 'completed', 'page_count': 3}</p>
</aside>
''';
      final meta = MetaParser.parseAsideMeta(html);
      expect(meta, isNotNull);
      expect(meta!['pipeline_engine'], 'pddl');
      expect(meta['pddl_manifest_id'], 'manifest-6f5e19b2');
      expect(meta['pddl_execution_status'], 'completed');
      expect(meta['page_count'], 3);
    });

    test('decodifica entidades HTML no conteúdo do meta', () {
      final html = '''
<aside class="meta">
  <p>{'pipeline_engine': 'pddl', 'page_count': 2}</p>
</aside>
''';
      final meta = MetaParser.parseAsideMeta(html);
      expect(meta, isNotNull);
      expect(meta!['pipeline_engine'], 'pddl');
      expect(meta['page_count'], 2);
    });

    test('aplica fallback por regex quando o JSON está inválido', () {
      final html = '''
<aside class="meta">
  <p>{'page_count': 5, 'pipeline_engine': 'pddl'}</p>
</aside>
''';
      final meta = MetaParser.parseAsideMeta(html);
      expect(meta, isNotNull);
      expect(meta!['page_count'], 5);
      expect(meta['pipeline_engine'], 'pddl');
    });
  });

  group('MetaParser.summarizeMeta', () {
    test('retorna hasDoclingMeta false quando meta é null', () {
      final summary = MetaParser.summarizeMeta(null);
      expect(summary['hasDoclingMeta'], isFalse);
    });

    test('resume metadados com pages e blocos de imagem', () {
      final meta = {
        'pipeline_engine': 'pddl',
        'pddl_manifest_id': 'manifest-abc',
        'pddl_execution_status': 'completed',
        'page_count': 2,
        'pages': [
          {
            'page_number': 1,
            'text': 'Texto da primeira página com várias palavras.',
            'blocks': [
              {'id': 'e1', 'type': 'image', 'alt_text': 'Logo da UFG', 'metadata': {'raw_label': 'picture'}},
              {'id': 'e2', 'type': 'text'},
            ],
          },
          {
            'page_number': 2,
            'text': 'Segunda página.',
            'blocks': [],
          },
        ],
      };

      final summary = MetaParser.summarizeMeta(meta);
      expect(summary['hasDoclingMeta'], isTrue);
      expect(summary['pipelineEngine'], 'pddl');
      expect(summary['manifestId'], 'manifest-abc');
      expect(summary['executionStatus'], 'completed');
      expect(summary['pageCount'], 2);
      expect(summary['totalBlocks'], 2);
      expect(summary['imagesCount'], 1);
      expect(summary['estimatedWordCount'], greaterThan(0));
      expect(summary['estimatedReadingTimeMinutes'], greaterThanOrEqualTo(0));

      final imageDetails = summary['imageDetails'] as List;
      expect(imageDetails, hasLength(1));
      expect(imageDetails.first['id'], 'e1');
      expect(imageDetails.first['altText'], 'Logo da UFG');
    });
  });

  group('MetaParser.enhanceAccessibleHtml', () {
    test('remove declaração DOCTYPE', () {
      final html = '<!DOCTYPE html><html><body>Conteúdo</body></html>';
      final enhanced = MetaParser.enhanceAccessibleHtml(html);
      expect(enhanced, isNot(contains('<!DOCTYPE')));
    });

    test('remove tag <title>', () {
      final html = '<html><title>Título do Doc</title><body>Conteúdo</body></html>';
      final enhanced = MetaParser.enhanceAccessibleHtml(html);
      expect(enhanced, isNot(contains('<title>')));
    });

    test('remove tags <style>', () {
      final html = '<html><style>body { color: red; }</style><body>Conteúdo</body></html>';
      final enhanced = MetaParser.enhanceAccessibleHtml(html);
      expect(enhanced, isNot(contains('<style>')));
    });

    test('converte <figure><img alt> em card de audiodescrição', () {
      final html = '<figure><img alt="Logo da instituição" src="logo.png"></figure>';
      final enhanced = MetaParser.enhanceAccessibleHtml(html);
      expect(enhanced, contains('a11y-audiodesc-card'));
      expect(enhanced, contains('Audiodescrição de elemento visual: Logo da instituição'));
      expect(enhanced, isNot(contains('<figure>')));
    });

    test('converte <pre><code> em card de código', () {
      final html = '<pre><code>print("Olá mundo")</code></pre>';
      final enhanced = MetaParser.enhanceAccessibleHtml(html);
      expect(enhanced, contains('a11y-code-card'));
      // O código é escapado para evitar injeção de HTML no card
      expect(enhanced, contains('print(&quot;Olá mundo&quot;)'));
      expect(enhanced, isNot(contains('<pre>')));
    });

    test('retorna HTML vazio inalterado', () {
      expect(MetaParser.enhanceAccessibleHtml(''), '');
    });
  });
}
