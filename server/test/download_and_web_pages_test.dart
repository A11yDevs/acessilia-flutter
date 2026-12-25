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
      Uri.parse('http://localhost/api/v1/materials/$id/download?format=$format'),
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
        expect(text, contains('pdfuaid:part'));
        expect(text, contains('/StructTreeRoot'));
        expect(text, contains('/MarkInfo << /Marked true >>'));
        expect(text, contains('BDC'));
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

  test('404 acessível pt-BR: raiz, /login/ e rota inexistente', () async {
    for (final path in ['/', '/login/', '/pagina-que-nao-existe']) {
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
    // De /login/ o link de login sobe um nível (não vira
    // /login/login).
    final slash = await handler(
      Request('GET', Uri.parse('http://localhost/login/')),
    );
    expect(await slash.readAsString(), contains('href="../login"'));
  });

  test('404 sob prefixo /app: links dentro do prefixo', () async {
    // Como o proxy entrega: requestedUri com /app, url sem prefixo.
    Request prefixed(String requested, String routed) => Request(
      'GET',
      Uri.parse('http://localhost$requested'),
      url: Uri.parse(routed),
      headers: {'accept': 'text/html'},
    );
    for (final (requested, routed) in [
      ('/app', ''),
      ('/app/', ''),
      ('/app/login/', 'login/'),
      ('/app/nao-existe', 'nao-existe'),
    ]) {
      final response = await handler(prefixed(requested, routed));
      expect(response.statusCode, 404, reason: requested);
      final body = await response.readAsString();
      expect(body, contains('<html lang="pt-BR">'), reason: requested);
      expect(body, contains('href="/app/"'), reason: requested);
      expect(body, contains('href="/app/login"'), reason: requested);
    }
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
  });
}
