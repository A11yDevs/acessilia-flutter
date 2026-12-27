import 'dart:convert';
import 'dart:io';

import 'package:acessilia_sdui_server/src/auth/middleware.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa 5: a tela `tts_player` lê o texto processado (OCR), não a
/// descrição do material.
///
/// A descrição é metadado de catálogo; lê-la como se fosse o
/// conteúdo enganava o aluno. Sem versão processada legível a tela
/// mostra o erro honesto de "ainda não tem texto" — sem fallback
/// para a descrição — e o `checkScope` continua barrando quem não
/// tem acesso antes de qualquer leitura do documento.
void main() {
  late AcessiliaDatabase database;
  late Handler handler;
  late MaterialRepository materials;
  final processedFiles = <File>[];

  const descriptionSentinel = 'DESCRICAO-DE-CATALOGO-NAO-LER';
  const ocrSentinel = 'Texto OCR processado do capitulo um.';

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
  int demoSubjectId() =>
      idOf("SELECT id FROM subjects WHERE code = 'ACESS101'");
  int demoClassId() => idOf(
    'SELECT c.id FROM classes c WHERE c.subject_id = ?',
    [demoSubjectId()],
  );
  int profId() => idOf(
    "SELECT id FROM users WHERE email = 'carlos.professor@acessilia.ufg.br'",
  );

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

  /// Material da turma demo com descrição-sentinela; com
  /// [processed], grava a versão PROCESSADO_BOT apontando para um
  /// HTML local em `uploads/` (onde `loadProcessedHtmlEnhanced`
  /// procura a cópia local) com o texto OCR-sentinela.
  int makeMaterial({required bool processed, String status = 'PUBLICADO'}) {
    final material = materials.create(
      subjectId: demoSubjectId(),
      classId: demoClassId(),
      teacherUserId: profId(),
      title: 'Aula OCR',
      description: descriptionSentinel,
      category: 'OUTRO',
    );
    if (processed) {
      final name =
          'accessible_tts-player-ocr-test-${material.id}-'
          '${DateTime.now().microsecondsSinceEpoch}.html';
      final file = File('uploads/$name');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        '<html lang="pt-BR"><head><title>Aula OCR</title></head>'
        '<body><h1>Capitulo um</h1><p>$ocrSentinel</p></body></html>',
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
        uploadedByUserId: profId(),
      );
    }
    materials.update(material.id, currentStatus: status);
    return material.id;
  }

  Future<Map<String, dynamic>> ttsPlayerData(int materialId) async {
    final response = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/screens/tts_player?id=$materialId'),
        context: alunoCtx(),
      ),
    );
    final text = await response.readAsString();
    // 200 na tela do player; 403 com a tela forbidden quando o
    // escopo recusa (material não publicado para o aluno).
    expect(response.statusCode, anyOf(200, 403), reason: text);
    final body = jsonDecode(text) as Map<String, dynamic>;
    return body['initialData'] as Map<String, dynamic>;
  }

  test('materialText vem do OCR processado, nao da descricao', () async {
    final data = await ttsPlayerData(makeMaterial(processed: true));

    expect(data['state'], 'ready');
    expect(data['materialText'], contains(ocrSentinel));
    expect(data['materialText'], isNot(contains(descriptionSentinel)));
  });

  test('sem versao processada nao cai para a descricao', () async {
    final data = await ttsPlayerData(makeMaterial(processed: false));

    expect(data['state'], 'error');
    expect(
      data['errorMessage'],
      contains('ainda não tem texto disponível para leitura em áudio'),
    );
    expect(data['materialText'], isNot(contains(descriptionSentinel)));
  });

  test('checkScope preservado: nao publicado nao vaza o OCR', () async {
    final data = await ttsPlayerData(
      makeMaterial(processed: true, status: 'PROCESSADO'),
    );

    expect(data['state'], 'error');
    expect(data['errorKind'], 'forbidden');
    expect(data['errorMessage'], contains('não tem permissão'));
    expect(data['materialText'], isNot(contains(ocrSentinel)));
    expect(data['materialText'], isNot(contains(descriptionSentinel)));
  });
}
