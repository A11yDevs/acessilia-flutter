import 'dart:convert';
import 'dart:io';

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/rate_limiter.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:archive/archive.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Downloads em todos os formatos ofertados (assinatura/magic bytes
/// e conteúdo real, sem caminho interno), 404/429 HTML acessíveis e
/// login web (mostrar senha, recuperação, foco único no erro).
void main() {
  late AcessiliaDatabase database;
  late Handler handler;
  late Directory tempDir;
  late String token;
  late int materialId;
  late int imageMaterialId;
  late int structuredMaterialId;
  late String sourcePath;

  late int subjectId;

  int insertMaterial(String title, File file, String mime, String name) {
    final db = database.db;
    db.execute(
      'INSERT INTO materials (subject_id, teacher_user_id, title, '
      "description, category, current_status) VALUES "
      "(?, 1, ?, 'Descrição do material', 'APOSTILA', 'PUBLICADO')",
      [subjectId, title],
    );
    final id = db.lastInsertRowId;
    db.execute(
      'INSERT INTO material_versions (material_id, version_number, '
      'storage_provider, storage_key, storage_path, original_filename, '
      'mime_type, file_size_bytes, sha256_hash, version_type, '
      "uploaded_by_user_id) VALUES (?, 1, 'LOCAL_DISK', ?, ?, ?, ?, ?, "
      "'abc', 'ORIGINAL', 1)",
      [id, 'key-$id', file.path, name, mime, file.lengthSync()],
    );
    return id;
  }

  setUp(() async {
    database = AcessiliaDatabase.inMemory();
    tempDir = Directory.systemTemp.createTempSync('acessilia-download-');
    final source = File('${tempDir.path}/fonte.txt')
      ..writeAsStringSync(
        'Acessibilidade digital é um direito.\n\n'
        'Este material fala de leitores de tela e navegação por teclado.',
      );
    sourcePath = source.path;
    database.db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, "
      "status) VALUES (1, 'DISC_DL', 'Disciplina', 60, 'ACTIVE')",
    );
    subjectId = database.db.lastInsertRowId;
    materialId = insertMaterial(
      'Aula de Acessibilidade',
      source,
      'text/plain',
      'aula.txt',
    );
    final image = File('${tempDir.path}/imagem.png')
      ..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    imageMaterialId = insertMaterial(
      'Figura sem texto',
      image,
      'image/png',
      'figura.png',
    );
    final structured = File('${tempDir.path}/estruturado.html')
      ..writeAsStringSync(
        '<html lang="pt-BR"><body>'
        '<h1>Introdução à Acessibilidade</h1>'
        '<p>Texto inicial com '
        '<a href="https://acessilia.org">site do projeto</a>.</p>'
        '<h2>Princípios</h2>'
        '<ul><li>Perceptível</li><li>Operável</li></ul>'
        '<ol><li>Primeiro passo</li><li>Segundo passo</li></ol>'
        '<blockquote>Citação importante.</blockquote>'
        '</body></html>',
      );
    structuredMaterialId = insertMaterial(
      'Material Estruturado',
      structured,
      'text/html',
      'estruturado.html',
    );

    final users = UserRepository(database.db);
    final sessions = SessionManager(database.db);
    handler = buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
      ).call,
      users: users,
      sessions: sessions,
    );
    final login = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/auth/login'),
        body: jsonEncode({
          'email': 'admin@acessilia.ufg.br',
          'password': 'Temp@123456',
        }),
        headers: {'content-type': 'application/json'},
      ),
    );
    expect(login.statusCode, 200);
    token =
        (jsonDecode(await login.readAsString())
                as Map<String, dynamic>)['token']
            as String;
  });

  tearDown(() {
    database.close();
    tempDir.deleteSync(recursive: true);
  });

  Future<Response> download(int id, String format) async => handler(
    Request(
      'GET',
      Uri.parse(
        'http://localhost/api/v1/materials/$id/download?format=$format',
      ),
      headers: {'authorization': 'Bearer $token'},
    ),
  );

  Future<List<int>> bytesOf(Response response) async =>
      response.read().expand((chunk) => chunk).toList();

  test('HTML e TXT trazem o texto real, sem caminho interno', () async {
    final html = await download(materialId, 'html');
    expect(html.statusCode, 200);
    final htmlText = await html.readAsString();
    expect(htmlText, contains('<html lang="pt-BR">'));
    expect(htmlText, contains('Acessibilidade digital é um direito.'));
    expect(htmlText, isNot(contains(sourcePath)));
    expect(htmlText, isNot(contains(tempDir.path)));

    final txt = await download(materialId, 'txt');
    expect(txt.statusCode, 200);
    final txtText = await txt.readAsString();
    expect(txtText, contains('leitores de tela'));
    expect(txtText, isNot(contains(sourcePath)));
  });

  test('DOCX é um pacote OOXML válido (PK + partes obrigatórias)', () async {
    final response = await download(materialId, 'docx');
    expect(response.statusCode, 200);
    final bytes = await bytesOf(response);
    expect(bytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]); // PK\x03\x04
    final archive = ZipDecoder().decodeBytes(bytes);
    final names = archive.files.map((f) => f.name).toSet();
    expect(
      names,
      containsAll([
        '[Content_Types].xml',
        '_rels/.rels',
        'word/document.xml',
        'word/styles.xml',
      ]),
    );
    final document = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'word/document.xml').content,
    );
    expect(document, contains('Acessibilidade digital é um direito.'));
    expect(document, isNot(contains(sourcePath)));
  });

  test('PDF e PDF/UA são PDFs válidos; UA é tagueado', () async {
    for (final format in ['pdf', 'pdf_ua']) {
      final response = await download(materialId, format);
      expect(response.statusCode, 200, reason: format);
      final bytes = await bytesOf(response);
      final text = latin1.decode(bytes);
      expect(text, startsWith('%PDF-'), reason: format);
      expect(text, contains('%%EOF'), reason: format);
      expect(text, contains('/Lang (pt-BR)'), reason: format);
      expect(text, isNot(contains(sourcePath)), reason: format);
      if (format == 'pdf_ua') {
        expect(text, contains('/StructTreeRoot'));
        expect(text, contains('/MarkInfo << /Marked true >>'));
        expect(text, contains('/S /H1'));
        expect(text, contains('/Tabs /S'));
        // Conteúdo marcado de verdade (streams são FlateDecode).
        final inflated = StringBuffer();
        for (final match in RegExp(
          r'stream\n([\s\S]*?)\nendstream',
        ).allMatches(text)) {
          try {
            inflated.write(
              latin1.decode(zlib.decode(latin1.encode(match.group(1)!))),
            );
          } catch (_) {
            inflated.write(match.group(1));
          }
        }
        expect(inflated.toString(), contains('/H1 << /MCID 0 >> BDC'));
        final hasSystemFont = [
          '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
          '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
          '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
        ].any((path) => File(path).existsSync());
        if (hasSystemFont) {
          // Declaração PDF/UA só com fonte embutida de verdade.
          expect(text, contains('pdfuaid:part'));
          expect(text, contains('/FontFile2'));
          expect(text, contains('/ToUnicode'));
          expect(text, contains('/CIDFontType2'));
          expect(text, contains('/Identity-H'));
          expect(inflated.toString(), contains('beginbfchar'));
        } else {
          expect(text, isNot(contains('pdfuaid:part')));
        }
      }
    }
  });

  test('ZIP reúne os formatos disponíveis com LEIA-ME', () async {
    final response = await download(materialId, 'zip');
    expect(response.statusCode, 200);
    final bytes = await bytesOf(response);
    expect(bytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
    final archive = ZipDecoder().decodeBytes(bytes);
    final names = archive.files.map((f) => f.name).toList();
    expect(names.where((n) => n.endsWith('.html')), hasLength(1));
    expect(names.where((n) => n.endsWith('.docx')), hasLength(1));
    expect(names.where((n) => n.endsWith('.pdf')), hasLength(1));
    expect(names, contains('LEIA-ME.txt'));
    final readme = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'LEIA-ME.txt').content,
    );
    expect(readme, contains('Formatos incluídos'));
    expect(readme, isNot(contains(sourcePath)));
  });

  test('MP3 é áudio MPEG de verdade (ID3 ou frame sync)', () async {
    // A imagem de produção instala espeak-ng + ffmpeg; sem eles o
    // formato responde 503 honesto, então o teste pula.
    var toolsAvailable = true;
    for (final tool in ['espeak-ng', 'ffmpeg']) {
      try {
        final result = await Process.run(tool, ['--version']);
        if (result.exitCode != 0 && tool == 'espeak-ng') {
          // espeak-ng --version pode sair != 0 em algumas versões;
          // só a ausência do binário (ProcessException) pula.
        }
      } on ProcessException {
        toolsAvailable = false;
      }
    }
    if (!toolsAvailable) {
      markTestSkipped('espeak-ng/ffmpeg ausentes neste ambiente');
      return;
    }
    final response = await download(materialId, 'mp3');
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], contains('audio/mpeg'));
    final bytes = await bytesOf(response);
    expect(bytes.length, greaterThan(1000));
    // Texto curto não pode virar minutos de áudio (regressão:
    // stdin.write(bytes) soletrava a lista de bytes).
    expect(bytes.length, lessThan(500000));
    final isId3 =
        bytes.length > 3 &&
        bytes[0] == 0x49 && // I
        bytes[1] == 0x44 && // D
        bytes[2] == 0x33; // 3
    final isFrameSync = bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0;
    expect(isId3 || isFrameSync, isTrue, reason: 'assinatura MP3');
  });

  test('material visual sem texto: honesto, sem caminho, MP3 503', () async {
    final txt = await download(imageMaterialId, 'txt');
    expect(txt.statusCode, 200);
    final txtText = await txt.readAsString();
    expect(txtText, contains('ainda não tem texto extraível'));
    expect(txtText, isNot(contains(tempDir.path)));

    final html = await download(imageMaterialId, 'html');
    final htmlText = await html.readAsString();
    expect(htmlText, isNot(contains(tempDir.path)));
    expect(htmlText, isNot(contains('extrator por tipo MIME')));

    final mp3 = await download(imageMaterialId, 'mp3');
    expect(mp3.statusCode, 503);
    final body = jsonDecode(await mp3.readAsString()) as Map<String, dynamic>;
    expect(body['message'], contains('ainda não tem texto'));
    expect(body['message'], isNot(contains(tempDir.path)));
  });

  test('raiz é página inicial real; /login/ redireciona', () async {
    final home = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/'),
        headers: {'accept': 'text/html'},
      ),
    );
    expect(home.statusCode, 200);
    final homeHtml = await home.readAsString();
    expect(homeHtml, contains('<h1>Acessília</h1>'));
    expect(homeHtml, contains('href="login"'));
    expect(homeHtml, isNot(contains('Página não encontrada')));

    final slash = await handler(
      Request('GET', Uri.parse('http://localhost/login/')),
    );
    expect(slash.statusCode, 302);
    expect(slash.headers['location'], '../login');
  });

  test('404 acessível pt-BR: rota inexistente', () async {
    for (final path in ['/pagina-que-nao-existe']) {
      final response = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost$path'),
          headers: {'accept': 'text/html'},
        ),
      );
      expect(response.statusCode, 404, reason: path);
      expect(
        response.headers['content-type'],
        contains('text/html'),
        reason: path,
      );
      final body = await response.readAsString();
      expect(body, contains('<html lang="pt-BR">'), reason: path);
      expect(body, contains('<title>Página não encontrada'), reason: path);
      expect(body, contains('<h1>Página não encontrada</h1>'), reason: path);
      expect(body, contains('página inicial'), reason: path);
      expect(body, contains('Entrar na sua conta'), reason: path);
      expect(body, isNot(contains('Route not found')), reason: path);
    }
  });

  test('sob prefixo /app: home real, redirect e 404 com links reais', () async {
    // Como o proxy entrega: requestedUri com /app, url sem prefixo.
    Request prefixed(String requested, String routed) => Request(
      'GET',
      Uri.parse('http://localhost$requested'),
      url: Uri.parse(routed),
      headers: {'accept': 'text/html'},
    );
    // /app sem barra e /app/ servem a mesma página inicial.
    for (final requested in ['/app', '/app/']) {
      final response = await handler(prefixed(requested, ''));
      expect(response.statusCode, 200, reason: requested);
      final body = await response.readAsString();
      expect(body, contains('<h1>Acessília</h1>'), reason: requested);
      expect(body, contains('href="/app/login"'), reason: requested);
      expect(body, isNot(contains('Página não encontrada')), reason: requested);
    }
    // /app/login/ redireciona para a página canônica no prefixo.
    final slash = await handler(prefixed('/app/login/', 'login/'));
    expect(slash.statusCode, 302);
    expect(slash.headers['location'], '/app/login');
    // Desconhecida: 404 cujos links apontam para páginas reais.
    final response = await handler(prefixed('/app/nao-existe', 'nao-existe'));
    expect(response.statusCode, 404);
    final body = await response.readAsString();
    expect(body, contains('<html lang="pt-BR">'));
    expect(body, contains('href="/app/"'));
    expect(body, contains('href="/app/login"'));
  });

  test('rota de API inexistente continua JSON 404', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/nao-existe')),
    );
    expect(response.statusCode, 404);
    expect(response.headers['content-type'], contains('application/json'));
    final body = jsonDecode(await response.readAsString()) as Map;
    expect(body['error'], 'not_found');
  });

  test('429 do login no navegador é HTML acessível, API é JSON', () async {
    final users = UserRepository(database.db);
    final sessions = SessionManager(database.db);
    final limited = buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
      ).call,
      users: users,
      sessions: sessions,
      rateLimiter: RateLimiter(limit: 1),
    );
    Request loginPost(String accept) => Request(
      'POST',
      Uri.parse('http://localhost/login'),
      body: 'email=a%40b.com&password=x',
      headers: {
        'content-type': 'application/x-www-form-urlencoded',
        'accept': accept,
      },
    );
    final first = await limited(loginPost('text/html'));
    await first.readAsString();
    final limitedHtml = await limited(loginPost('text/html'));
    expect(limitedHtml.statusCode, 429);
    expect(limitedHtml.headers['content-type'], contains('text/html'));
    expect(limitedHtml.headers['retry-after'], isNotNull);
    final body = await limitedHtml.readAsString();
    expect(body, contains('<html lang="pt-BR">'));
    expect(body, contains('<title>Muitas tentativas'));
    expect(body, contains('Aguarde'));
    expect(body, contains('Entrar na sua conta'));
    expect(body, isNot(contains('"success"')));
  });

  test('login: mostrar senha, recuperação visível, foco único', () async {
    final page = await handler(
      Request('GET', Uri.parse('http://localhost/login')),
    );
    final html = await page.readAsString();
    expect(html, contains('id="show-password" type="checkbox"'));
    expect(html, contains('<label for="show-password">Mostrar senha</label>'));
    expect(html, contains('href="recuperar-senha"'));
    expect(html, contains('Esqueci minha senha'));
    expect(html, isNot(contains('autofocus')));

    final error = await handler(
      Request('GET', Uri.parse('http://localhost/login?error=invalid')),
    );
    final errorHtml = await error.readAsString();
    // Um único destino de foco: o script no alerta, sem autofocus.
    expect(errorHtml, contains("getElementById('login-error').focus()"));
    expect(errorHtml, isNot(contains('autofocus')));

    final recovery = await handler(
      Request('GET', Uri.parse('http://localhost/recuperar-senha')),
    );
    expect(recovery.statusCode, 200);
    final recoveryHtml = await recovery.readAsString();
    expect(recoveryHtml, contains('<html lang="pt-BR">'));
    expect(recoveryHtml, contains('<h1>Esqueci minha senha</h1>'));
    expect(recoveryHtml, contains('administração'));
    expect(recoveryHtml, contains('href="login"'));
    // Contato clicável (site do projeto; sem e-mail inventado).
    expect(recoveryHtml, contains('href="https://acessilia.org"'));
  });

  test('login preserva o e-mail após erro', () async {
    final failed = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/login'),
        body: 'email=maria%40ufg.br&password=<redacted>',
        headers: {'content-type': 'application/x-www-form-urlencoded'},
      ),
    );
    expect(failed.statusCode, 302);
    expect(
      failed.headers['location'],
      'login?error=invalid&email=maria%40ufg.br',
    );
    final page = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/login?error=invalid&email=maria%40ufg.br'),
      ),
    );
    final html = await page.readAsString();
    expect(html, contains('value="maria@ufg.br"'));
    // Valor malicioso não é refletido.
    final evil = await handler(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/login?error=invalid&email=%22%3E%3Cscript%3E',
        ),
      ),
    );
    expect(await evil.readAsString(), isNot(contains('<script>alert')));
  });

  test('estrutura do HTML processado sobrevive em TXT/DOCX/PDF', () async {
    final txt = await download(structuredMaterialId, 'txt');
    final txtText = await txt.readAsString();
    expect(txtText, contains('Introdução à Acessibilidade'));
    expect(txtText, contains('Princípios\n----------'));
    expect(txtText, contains('- Perceptível'));
    expect(txtText, contains('1. Primeiro passo'));
    expect(txtText, contains('site do projeto (https://acessilia.org)'));
    expect(txtText, contains('> Citação importante.'));

    final docx = await download(structuredMaterialId, 'docx');
    final archive = ZipDecoder().decodeBytes(await bytesOf(docx));
    String part(String name) =>
        utf8.decode(archive.files.firstWhere((f) => f.name == name).content);
    final document = part('word/document.xml');
    expect(document, contains('w:val="Heading2"')); // h1 do conteúdo
    expect(document, contains('w:val="Heading3"')); // h2 do conteúdo
    expect(document, contains('<w:numPr>'));
    expect(document, contains('<w:hyperlink'));
    expect(part('word/numbering.xml'), contains('w:numFmt w:val="bullet"'));
    expect(part('word/numbering.xml'), contains('w:numFmt w:val="decimal"'));
    expect(
      part('word/_rels/document.xml.rels'),
      contains('Target="https://acessilia.org"'),
    );
    expect(part('word/styles.xml'), contains('w:styleId="Heading2"'));

    final pdf = await download(structuredMaterialId, 'pdf_ua');
    final pdfText = latin1.decode(await bytesOf(pdf));
    expect(pdfText, contains('/S /H1'));
    expect(pdfText, contains('/S /H2'));
    expect(pdfText, contains('/S /H3'));
    expect(pdfText, contains('/S /L '));
    expect(pdfText, contains('/S /LI '));
    expect(pdfText, contains('/S /Lbl '));
    expect(pdfText, contains('/S /LBody '));
    expect(pdfText, contains('/S /Link '));
    expect(pdfText, contains('/Subtype /Link'));
    expect(pdfText, contains('/URI (https://acessilia.org)'));
    expect(pdfText, contains('/S /BlockQuote '));
  });

  test('tela do material oferece download em todos os formatos', () async {
    // Formato preferido do admin: PDF acessível.
    database.db.execute(
      'INSERT INTO user_ui_preferences (user_id, preferred_download_format) '
      "VALUES (1, 'pdf_ua') ON CONFLICT(user_id) DO UPDATE SET "
      "preferred_download_format = 'pdf_ua'",
    );
    final response = await handler(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/api/v1/screens/material_detail'
          '?id=$structuredMaterialId',
        ),
        headers: {'authorization': 'Bearer $token'},
      ),
    );
    expect(response.statusCode, 200);
    final payload =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    final rfwtxt = payload['rfwtxt'] as String;
    expect(rfwtxt, contains('Baixar este material'));
    expect(rfwtxt, contains('event "download"'));
    final data = payload['initialData'] as Map<String, dynamic>;
    expect(data['downloadState'], 'ready');
    final options = (data['downloadOptions'] as List)
        .cast<Map<String, dynamic>>();
    expect(options.map((o) => o['format']), [
      'pdf_ua',
      'html',
      'txt',
      'docx',
      'mp3',
      'zip',
    ]);
    expect(options.first['kind'], 'preferred');
    expect(options.first['label'], contains('seu formato preferido'));
    for (final option in options) {
      expect(
        option['url'],
        '/api/v1/materials/$structuredMaterialId/download'
        '?format=${option['format']}',
      );
      expect(option['filename'], isNotEmpty);
    }
    // E o endpoint por trás de cada botão responde.
    for (final format in ['html', 'txt', 'docx', 'pdf_ua', 'zip']) {
      final file = await download(structuredMaterialId, format);
      expect(file.statusCode, 200, reason: format);
      await bytesOf(file);
    }

    // Lista de materiais: botão no formato preferido por cartão.
    final list = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/screens/materials'),
        headers: {'authorization': 'Bearer $token'},
      ),
    );
    final listPayload =
        jsonDecode(await list.readAsString()) as Map<String, dynamic>;
    expect(listPayload['rfwtxt'], contains('event "download"'));
    final items = ((listPayload['initialData'] as Map)['items'] as List)
        .cast<Map<String, dynamic>>();
    final item = items.firstWhere((i) => i['id'] == '$structuredMaterialId');
    expect(item['downloadState'], 'ready');
    expect(
      item['downloadUrl'],
      '/api/v1/materials/$structuredMaterialId/download?format=pdf_ua',
    );
    expect(item['downloadLabel'], contains('Material Estruturado'));
  });
}
