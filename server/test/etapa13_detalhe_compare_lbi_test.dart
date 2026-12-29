import 'dart:convert';
import 'dart:io';

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:acessilia_sdui_server/src/services/material_rich_detail_service.dart';
import 'package:acessilia_sdui_server/src/services/math_speech_service.dart';
import 'package:acessilia_sdui_server/src/services/report_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa 13 — detalhe rico + compare:
/// * audiodescrição das imagens no detalhe (revisão humana manda,
///   automática pendente é rotulada como não revisada);
/// * matemática verbalizada em pt-BR no detalhe;
/// * tela de diff/compare de revisão sobre o diff real;
/// * relatório LBI em tela, mesmos números/checklist do HTML.
///
/// Contas demo intocadas: só login; materiais/versões são do teste.
void main() {
  group('MathSpeech verbaliza em pt-BR', () {
    const math = MathSpeech();

    test('notação comum, LaTeX e estruturas', () {
      expect(
        math.verbalize(r'f(x) = x² + 2x + 1'),
        'f de x igual a x ao quadrado mais 2 vezes x mais 1',
      );
      expect(math.verbalize(r'\frac{a+b}{2}'), 'a mais b sobre 2');
      expect(
        math.verbalize(r'x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}'),
        'x igual a menos b mais ou menos raiz quadrada de '
        'b ao quadrado menos 4 vezes a vezes c sobre 2 vezes a',
      );
      expect(
        math.verbalize(r'\lim_{x \to 0} \frac{\sin x}{x} = 1'),
        'limite, quando x tende a 0, de seno de x sobre x igual a 1',
      );
      expect(
        math.verbalize(r'\sum_{i=1}^{n} i'),
        'somatório de i igual a 1 até n de i',
      );
      expect(
        math.verbalize(r'\int_{0}^{1} x^2 dx'),
        'integral de 0 até 1 de x ao quadrado d x',
      );
      expect(math.verbalize(r'E = mc^2'), 'E igual a m vezes c ao quadrado');
      expect(
        math.verbalize('área do círculo = π r²'),
        'área do círculo igual a pi vezes r ao quadrado',
      );
      expect(
        math.verbalize(r'\log_2 8 = 3'),
        'logaritmo na base 2 de 8 igual a 3',
      );
      expect(math.verbalize(r'|x - 3| < 5'), 'módulo de x menos 3 menor que 5');
      expect(
        math.verbalize(r'a_n = a_1 + (n-1)r'),
        'a subscrito n igual a a subscrito 1 mais abre parênteses '
        'n menos 1 fecha parênteses vezes r',
      );
      expect(
        math.verbalize(r'\sqrt[3]{27} = 3'),
        'raiz de índice 3 de 27 igual a 3',
      );
      expect(math.verbalize('3,14 × 10%'), '3 vírgula 14 vezes 10 por cento');
      expect(
        math.verbalize(r'\alpha + \beta \leq \pi'),
        'alfa mais beta menor ou igual a pi',
      );
      expect(math.verbalize(''), '');
    });

    test('prosa e código não são fórmula', () {
      expect(math.isFormulaLine('Amor = respeito e cuidado'), isFalse);
      expect(math.isFormulaLine('Nota final = dez pontos'), isFalse);
      expect(math.isFormulaLine(r'O comando \n separa as linhas'), isFalse);
      expect(math.isFormulaLine('x = calcular(y);'), isFalse);
      expect(math.isFormulaLine('A função x² vale três.'), isFalse);
      expect(math.isFormulaLine(r'f(x) = x² + 2x + 1'), isTrue);
      expect(math.isFormulaLine(r'\frac{a}{b} = 2'), isTrue);
    });
  });

  group('MaterialRichDetailService extrai sem inventar', () {
    const rich = MaterialRichDetailService();

    test('fontes de imagem: revisão humana manda, pendente rotulada', () {
      final detail = rich.build(
        processedHtml:
            '<html><body>'
            '<figure><img src="fig1.png" alt="Gráfico genérico">'
            '<figcaption>Legenda da figura um</figcaption></figure>'
            '<figure><img src="fig2.png"><figcaption>'
            'Mapa do campus com os blocos A e B</figcaption></figure>'
            '<p>\$\$x^2 + 1 = 0\$\$</p><p>f(x) = 2x + 3</p>'
            '<p>O preço é \$5 e \$10 no total.</p>'
            '<aside class="meta"><p>{"page_count": 2, '
            '"pages": [{"text": "y = 9", "blocks": []}]}</p></aside>'
            '</body></html>',
        altTextRows: [
          {
            'image_url_or_path': 'fig1.png',
            'ai_suggested_alt': 'gráfico automático',
            'human_reviewed_alt':
                'Gráfico de barras revisado: vendas sobem no semestre',
            'status': 'MODIFICADO',
          },
          {
            'image_url_or_path': 'fig3.png',
            'ai_suggested_alt': 'Foto da fachada do prédio principal',
            'human_reviewed_alt': null,
            'status': 'PENDENTE',
          },
        ],
      );
      final images = detail['images']! as List<Map<String, Object>>;
      expect(images, hasLength(3));
      expect(images[0]['description'], contains('revisado'));
      expect(images[0]['provenanceLabel'], contains('revisada por pessoa'));
      expect(images[1]['description'], contains('Mapa do campus'));
      expect(images[1]['provenanceLabel'], contains('legenda'));
      expect(
        images[2]['provenanceLabel'],
        contains('automática ainda não revisada'),
      );

      final formulas = detail['formulas']! as List<Map<String, Object>>;
      expect(formulas, hasLength(2), reason: 'preço e meta fora');
      expect(formulas[0]['spokenLabel'], contains('x ao quadrado'));
      expect(formulas[1]['spokenLabel'], contains('f de x'));
    });

    test('tetos com aviso de truncamento', () {
      final html = StringBuffer('<html><body>');
      for (var i = 1; i <= 60; i++) {
        html.write('<img src="i$i.png" alt="Descrição da imagem $i">');
        html.write('<p>x_$i = $i</p>');
      }
      html.write('</body></html>');
      final detail = rich.build(processedHtml: html.toString());
      expect(detail['imagesTotal'], 60);
      expect(detail['images']! as List, hasLength(50));
      expect(detail['imagesNotice'], contains('primeiras 50 de 60'));
      expect(detail['formulasTotal'], 60);
      expect(detail['formulas']! as List, hasLength(50));
      expect(detail['formulasNotice'], contains('primeiras 50 de 60'));
    });

    test('sem conteúdo processado: vazio honesto, alt-text ainda entra', () {
      final detail = rich.build(
        processedHtml: null,
        altTextRows: [
          {
            'image_url_or_path': 'fig.png',
            'ai_suggested_alt': 'Descrição aprovada da figura',
            'human_reviewed_alt': null,
            'status': 'APROVADO',
          },
        ],
      );
      expect(detail['hasProcessedContent'], isFalse);
      expect(detail['imagesState'], 'ready');
      expect(detail['formulasState'], 'empty');
    });
  });

  group('telas e REST da etapa 13', () {
    late AcessiliaDatabase database;
    late Handler handler;
    late Directory uploadDir;
    late String adminToken;
    late String alunoToken;
    late int materialId;
    late int processedVersionId;

    Future<Response> call(
      String method,
      String path, {
      Map<String, Object?>? body,
      String? token,
    }) async {
      return handler(
        Request(
          method,
          Uri.parse('http://localhost$path'),
          body: body == null ? null : jsonEncode(body),
          headers: {
            'content-type': 'application/json',
            if (token != null) 'authorization': 'Bearer $token',
          },
        ),
      );
    }

    Future<Map<String, dynamic>> json(Response response) async =>
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;

    Future<Map<String, dynamic>> screen(String path, String token) async {
      final response = await call('GET', path, token: token);
      expect(response.statusCode, 200, reason: path);
      return json(response);
    }

    Future<String> login(String email) async {
      final response = await call(
        'POST',
        '/api/v1/auth/login',
        body: {'email': email, 'password': 'Temp@123456'},
      );
      expect(response.statusCode, 200, reason: 'login de $email');
      return (await json(response))['token'] as String;
    }

    setUp(() async {
      database = AcessiliaDatabase.inMemory();
      uploadDir = await Directory.systemTemp.createTemp('etapa13-');
      final users = UserRepository(database.db);
      final sessions = SessionManager(database.db);
      handler = buildAcessiliaPipeline(
        inner: createSduiRouter(
          database: database,
          sessionManager: sessions,
          uploadDir: uploadDir.path,
        ).call,
        users: users,
        sessions: sessions,
      );
      adminToken = await login('admin@acessilia.ufg.br');
      alunoToken = await login('lucas.aluno@acessilia.ufg.br');

      final adminId = users.findByEmail('admin@acessilia.ufg.br')!.id;
      database.db.execute(
        'INSERT INTO materials (subject_id, teacher_user_id, title, '
        "category, current_status) VALUES (1, ?, 'Cálculo Etapa 13', "
        "'APOSTILA', 'PUBLICADO')",
        [adminId],
      );
      materialId = database.db.lastInsertRowId;
      final materials = MaterialRepository(database.db);

      Future<int> addVersion(
        String key,
        String html, {
        String type = 'PROCESSADO_BOT',
        String filename = 'calculo.html',
        String mime = 'text/html',
        String sha = 'sha-etapa13-a',
      }) async {
        if (html.isNotEmpty) {
          await File(
            '${uploadDir.path}/accessible_$key.html',
          ).writeAsString(html);
        }
        return materials
            .createVersion(
              materialId: materialId,
              storageKey: key,
              storagePath: '/uploads/accessible_$key.html',
              originalFilename: filename,
              mimeType: mime,
              fileSizeBytes: html.isEmpty ? 2048 : html.length,
              sha256Hash: sha,
              versionType: type,
              uploadedByUserId: adminId,
            )
            .id;
      }

      await addVersion(
        'etapa13v1',
        '<html><body><p>Linha um</p><p>Linha dois antiga</p>'
            '<p>Linha três</p></body></html>',
      );
      processedVersionId = await addVersion(
        'etapa13v2',
        '<html><body><p>Linha um</p><p>Linha nova da revisão</p>'
            '<p>Linha três</p>'
            '<figure><img src="grafico.png" alt="Gráfico genérico">'
            '</figure>'
            '<p>\$\$f(x) = x^2 + 2x + 1\$\$</p>'
            '<aside class="meta"><p>{"page_count": 1}</p></aside>'
            '</body></html>',
        sha: 'sha-etapa13-b',
      );
      materials.addAltText(
        materialVersionId: processedVersionId,
        imageUrlOrPath: 'grafico.png',
        aiSuggestedAlt: 'gráfico automático',
      );
      final altRow = materials.listAltTexts(processedVersionId).single;
      materials.updateAltText(
        altTextId: altRow['id']! as int,
        humanReviewedAlt:
            'Gráfico de barras revisado: vendas sobem de janeiro a junho',
        status: 'MODIFICADO',
        reviewedByUserId: adminId,
      );
      materials.addAltText(
        materialVersionId: processedVersionId,
        imageUrlOrPath: 'fachada.png',
        aiSuggestedAlt: 'Foto da fachada do prédio principal',
      );
    });

    tearDown(() async {
      database.close();
      if (uploadDir.existsSync()) {
        await uploadDir.delete(recursive: true);
      }
    });

    test('detalhe rico na tela e no REST, com compare oferecido', () async {
      final payload = await screen(
        '/api/v1/screens/material_detail?id=$materialId',
        adminToken,
      );
      final data = payload['initialData'] as Map<String, dynamic>;
      expect(data['imagesState'], 'ready');
      final images = (data['images'] as List).cast<Map<String, dynamic>>();
      expect(images, hasLength(2));
      expect(images.first['description'], contains('revisado'));
      expect(images.first['provenanceLabel'], contains('revisada'));
      expect(images.last['provenanceLabel'], contains('ainda não revisada'));
      expect(data['formulasState'], 'ready');
      final formulas = (data['formulas'] as List).cast<Map<String, dynamic>>();
      expect(formulas.single['spokenLabel'], contains('ao quadrado'));
      expect(data['compareState'], 'ready');
      expect(data['compareLabel'], 'Comparar versões deste material');
      expect(payload['rfwtxt'], contains('Audiodescrição das imagens'));
      expect(payload['rfwtxt'], contains('Matemática verbalizada'));
      expect(payload['rfwtxt'], contains('review_compare'));

      final rest = await json(
        await call('GET', '/api/v1/materials/$materialId', token: adminToken),
      );
      final richDetail = rest['richDetail'] as Map<String, dynamic>;
      expect(richDetail['imagesState'], 'ready');
      expect(
        (richDetail['formulas'] as List).single['spokenLabel'],
        contains('ao quadrado'),
      );
    });

    test('detalhe rico não vaza fora do escopo nem anônimo', () async {
      // Recusa de escopo volta como 403 com a tela dedicada.
      final alunoResponse = await call(
        'GET',
        '/api/v1/screens/material_detail?id=$materialId',
        token: alunoToken,
      );
      expect(alunoResponse.statusCode, 403);
      final aluno = await json(alunoResponse);
      final alunoData = aluno['initialData'] as Map<String, dynamic>;
      expect(alunoData['state'], 'error');
      expect(jsonEncode(alunoData), isNot(contains('Gráfico de barras')));

      final anon = await call(
        'GET',
        '/api/v1/screens/material_detail?id=$materialId',
      );
      final anonData =
          (await json(anon))['initialData'] as Map<String, dynamic>;
      expect(anonData['state'], 'error');
      expect(jsonEncode(anonData), isNot(contains('Gráfico de barras')));
    });

    test('material processando: vazio diz que aparece depois', () async {
      final adminId = UserRepository(
        database.db,
      ).findByEmail('admin@acessilia.ufg.br')!.id;
      database.db.execute(
        'INSERT INTO materials (subject_id, teacher_user_id, title, '
        "category, current_status) VALUES (1, ?, 'Processando Etapa 13', "
        "'APOSTILA', 'PROCESSANDO')",
        [adminId],
      );
      final processingId = database.db.lastInsertRowId;
      final payload = await screen(
        '/api/v1/screens/material_detail?id=$processingId',
        adminToken,
      );
      final data = payload['initialData'] as Map<String, dynamic>;
      expect(data['imagesState'], 'empty');
      expect(data['imagesEmptyLabel'], contains('processamento terminar'));
      expect(data['formulasEmptyLabel'], contains('processamento terminar'));
      expect(data['compareState'], 'none');
    });

    test('compare: padrão, explícito, idêntico, binário e erros', () async {
      // Padrão: penúltima × mais recente.
      var payload = await screen(
        '/api/v1/screens/review_compare?id=$materialId',
        adminToken,
      );
      var data = payload['initialData'] as Map<String, dynamic>;
      expect(data['state'], 'ready');
      expect(data['heading'], contains('Cálculo Etapa 13'));
      expect(data['summaryLabel'], contains('Da versão 1 para a versão 2'));
      expect(data['summaryLabel'], contains('linhas adicionadas'));
      final changes = (data['changeItems'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        changes.map((c) => c['heading']),
        contains('Linha adicionada na versão 2, linha 2'),
      );
      expect(changes.map((c) => c['text']), contains('Linha dois antiga'));
      final metadata = (data['metadataItems'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        metadata.map((m) => m['label']).join(' '),
        contains('Impressão digital SHA-256'),
      );
      final options = (data['compareOptions'] as List)
          .cast<Map<String, dynamic>>();
      expect(options.single['label'], contains('comparação atual'));

      // Idêntico.
      payload = await screen(
        '/api/v1/screens/review_compare?id=$materialId&v1=2&v2=2',
        adminToken,
      );
      data = payload['initialData'] as Map<String, dynamic>;
      expect(data['summaryLabel'], contains('são idênticas'));
      expect(data['changesState'], 'empty');

      // Versão inexistente: 404 com a tela not_found honesta.
      final notFoundResponse = await call(
        'GET',
        '/api/v1/screens/review_compare?id=$materialId&v1=1&v2=99',
        token: adminToken,
      );
      expect(notFoundResponse.statusCode, 404);
      payload = await json(notFoundResponse);
      data = payload['initialData'] as Map<String, dynamic>;
      expect(data['state'], 'error');
      expect(data['errorKind'], 'not_found');
      expect(data['errorMessage'], contains('Versões existentes: 1, 2'));

      // Binário sem texto: metadados sim, linhas inventadas não.
      final adminId = UserRepository(
        database.db,
      ).findByEmail('admin@acessilia.ufg.br')!.id;
      MaterialRepository(database.db).createVersion(
        materialId: materialId,
        storageKey: 'etapa13v3',
        storagePath: '/uploads/etapa13v3.pdf',
        originalFilename: 'calculo.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 4096,
        sha256Hash: 'sha-etapa13-c',
        versionType: 'ORIGINAL',
        uploadedByUserId: adminId,
      );
      payload = await screen(
        '/api/v1/screens/review_compare?id=$materialId&v1=2&v2=3',
        adminToken,
      );
      data = payload['initialData'] as Map<String, dynamic>;
      expect(data['summaryLabel'], contains('não está disponível'));
      expect(data['changesState'], 'empty');
      expect(data['changesEmptyLabel'], contains('arquivo binário'));
      expect(data['metadataState'], 'ready');
    });

    test('compare com uma versão só e fora do escopo', () async {
      final adminId = UserRepository(
        database.db,
      ).findByEmail('admin@acessilia.ufg.br')!.id;
      database.db.execute(
        'INSERT INTO materials (subject_id, teacher_user_id, title, '
        "category, current_status) VALUES (1, ?, 'Uma Versão Etapa 13', "
        "'APOSTILA', 'PUBLICADO')",
        [adminId],
      );
      final singleId = database.db.lastInsertRowId;
      MaterialRepository(database.db).createVersion(
        materialId: singleId,
        storageKey: 'etapa13single',
        storagePath: '/uploads/etapa13single.html',
        originalFilename: 'unica.html',
        mimeType: 'text/html',
        fileSizeBytes: 100,
        sha256Hash: 'sha-single',
        versionType: 'PROCESSADO_BOT',
        uploadedByUserId: adminId,
      );
      final payload = await screen(
        '/api/v1/screens/review_compare?id=$singleId',
        adminToken,
      );
      final data = payload['initialData'] as Map<String, dynamic>;
      expect(data['state'], 'ready');
      expect(data['summaryLabel'], contains('só uma versão'));

      final alunoResponse = await call(
        'GET',
        '/api/v1/screens/review_compare?id=$materialId',
        token: alunoToken,
      );
      expect(alunoResponse.statusCode, 403);
      final aluno = await json(alunoResponse);
      final alunoData = aluno['initialData'] as Map<String, dynamic>;
      expect(alunoData['state'], 'error');
      expect(jsonEncode(alunoData), isNot(contains('Linha nova')));
    });

    test('LBI em tela: números, checklist e permissão', () async {
      final payload = await screen(
        '/api/v1/screens/admin_lbi_report',
        adminToken,
      );
      final data = payload['initialData'] as Map<String, dynamic>;
      expect(data['state'], 'ready');
      final metrics = (data['metricItems'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        metrics.map((m) => m['label']).join(' '),
        contains('Total de materiais:'),
      );
      expect(
        metrics.map((m) => m['label']).join(' '),
        contains('Taxa de conformidade:'),
      );
      final checklist = (data['checklistItems'] as List)
          .cast<Map<String, dynamic>>();
      expect(checklist, hasLength(6));
      expect(checklist.map((c) => c['label']).join(' '), contains('Situação:'));
      expect(payload['rfwtxt'], contains('Checklist de requisitos da LBI'));
      expect(data['downloadUrl'], '/api/v1/reports/conformidade-lbi.html');

      // Mesma fonte do HTML: checklist idêntico nos dois.
      final report = ReportService(database.db).lbiReportData();
      final html = ReportService(database.db).generateLbiComplianceHtml();
      for (final item in (report['checklist']! as List<Map<String, Object?>>)) {
        expect(html, contains('${item['requirement']}'));
        expect(html, contains('${item['evidence']}'));
      }

      // Aluno não abre o relatório nem vê a entrada no menu.
      final alunoResponse = await call(
        'GET',
        '/api/v1/screens/admin_lbi_report',
        token: alunoToken,
      );
      expect(alunoResponse.statusCode, 403);
      final aluno = await json(alunoResponse);
      expect((aluno['initialData'] as Map<String, dynamic>)['state'], 'error');
      final dashboard = await screen('/api/v1/screens/dashboard', adminToken);
      final adminMenu =
          ((dashboard['initialData'] as Map)['adminMenuItems'] as List)
              .cast<Map<String, dynamic>>();
      expect(adminMenu.map((m) => m['screenId']), contains('admin_lbi_report'));
    });
  });
}
