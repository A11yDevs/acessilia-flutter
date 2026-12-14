import 'dart:io';

import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/integrations/bot_acess/bot_acess_client.dart';
import 'package:acessilia_sdui_server/src/services/processed_document_service.dart';
import 'package:test/test.dart';

final _now = DateTime.now();

void main() {
  group('ProcessedDocumentService', () {
    late MaterialRepository materials;
    late BotAcessClient botAcessClient;
    late ProcessedDocumentService service;
    late Directory tmpDir;
    late AcessiliaDatabase database;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('processed_document_test_');
      database = AcessiliaDatabase.inMemory();
      materials = MaterialRepository(database.db);
      botAcessClient = BotAcessClient(baseUrl: 'http://localhost:9999');
      service = ProcessedDocumentService(
        materials: materials,
        botAcessClient: botAcessClient,
        uploadDir: tmpDir.path,
      );
    });

    tearDown(() async {
      database.close();
      await tmpDir.delete(recursive: true);
    });

    test('resolveStoragePath returns null for http/https URLs', () {
      expect(service.resolveStoragePath('https://core.example.com/download/xyz/html'), isNull);
      expect(service.resolveStoragePath('http://core.example.com/download/xyz/html'), isNull);
    });

    test('resolveStoragePath returns null for null/empty', () {
      expect(service.resolveStoragePath(null), isNull);
      expect(service.resolveStoragePath(''), isNull);
    });

    test('resolveStoragePath resolves local path relative to project root', () {
      final result = service.resolveStoragePath('/uploads/accessible_xyz.html');
      expect(result, isNotNull);
      expect(result!.endsWith('/uploads/accessible_xyz.html'), isTrue);
    });

    test('processedHtmlCandidates returns ordered candidates', () {
      final version = MaterialVersion(
        id: 42,
        materialId: 7,
        versionNumber: 1,
        storageProvider: 'LOCAL_DISK',
        storageKey: 'proc_job-123',
        storagePath: '/uploads/accessible_job-123.html',
        originalFilename: 'doc.pdf',
        mimeType: 'text/html',
        fileSizeBytes: 100,
        sha256Hash: 'abc',
        versionType: 'PROCESSADO_BOT',
        uploadedByUserId: 1,
        createdAt: _now,
      );

      final candidates = service.processedHtmlCandidates(version);
      expect(candidates, hasLength(4));
      expect(candidates.first, contains('accessible_job-123.html'));
      expect(candidates.last, endsWith('accessible_42.html'));
    });

    test('loadProcessedHtml returns null when no local file and no token', () async {
      final version = MaterialVersion(
        id: 1,
        materialId: 1,
        versionNumber: 1,
        storageProvider: 'LOCAL_DISK',
        storageKey: 'some_key',
        storagePath: '',
        originalFilename: 'doc.pdf',
        mimeType: 'text/html',
        fileSizeBytes: 0,
        sha256Hash: 'abc',
        versionType: 'PROCESSADO_BOT',
        uploadedByUserId: 1,
        createdAt: _now,
      );

      final html = await service.loadProcessedHtml(version);
      expect(html, isNull);
    });
  });
}
