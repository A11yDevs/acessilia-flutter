import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../data/repositories/material_repository.dart';
import '../data/repositories/user_repository.dart';

/// Download service providing multi-format export with scope checks.
class MaterialDownloadService {
  MaterialDownloadService({
    required Database db,
    required UserRepository users,
    required MaterialRepository materials,
  })  : _db = db,
        _users = users,
        _materials = materials;

  final Database _db;
  final UserRepository _users;
  final MaterialRepository _materials;

  /// Checks if [userId] can download [materialId] in the requested format.
  ScopeCheck checkDownloadScope({
    required int materialId,
    required int userId,
    required DownloadFormat format,
  }) {
    final check = _materials.checkScope(
      materialId: materialId,
      userId: userId,
      users: _users,
      requirePublished: true,
    );
    if (!check.allowed) {
      return check;
    }
    // Additional format-specific checks could go here
    return check;
  }

  /// Generates the download content for a material.
  ///
  /// Returns the file bytes and suggested filename.
  Future<(List<int> bytes, String filename)> generateDownload(
    int materialId,
    DownloadFormat format,
  ) async {
    final material = _materials.findById(materialId);
    if (material == null) {
      throw StateError('Material não encontrado');
    }

    final latestVersion = _materials.latestVersion(materialId);
    if (latestVersion == null) {
      throw StateError('Material sem versão disponível');
    }

    final file = File(latestVersion.storagePath);
    if (!file.existsSync()) {
      throw StateError('Arquivo do material não encontrado no armazenamento');
    }

    final baseFilename = _sanitizeFilename(material.title);
    final extension = format.extension;
    final filename = '$baseFilename$extension';

    switch (format) {
      case DownloadFormat.html:
        return (await _generateHtml(material, latestVersion, file), filename);
      case DownloadFormat.txt:
        return (await _generateTxt(material, latestVersion, file), filename);
      case DownloadFormat.docx:
        return (await _generateDocx(material, latestVersion, file), filename);
      case DownloadFormat.pdf:
      case DownloadFormat.pdfUa:
        return (await _generatePdf(material, latestVersion, file, format), filename);
      case DownloadFormat.mp3:
        return (await _generateMp3(material, latestVersion, file), filename);
      case DownloadFormat.zip:
        return (await _generateZip(material, latestVersion, file), filename);
    }
  }

  Future<List<int>> _generateHtml(
    Material material,
    MaterialVersion version,
    File sourceFile,
  ) async {
    // For HTML source, return as-is with accessibility wrapper
    if (version.mimeType == 'text/html') {
      final content = sourceFile.readAsStringSync();
      return utf8.encode(_wrapHtml(content, material));
    }
    // For other types, extract text and wrap
    final text = await _extractText(sourceFile, version.mimeType);
    return utf8.encode(_wrapHtml(text, material));
  }

  Future<List<int>> _generateTxt(
    Material material,
    MaterialVersion version,
    File sourceFile,
  ) async {
    if (version.mimeType == 'text/plain') {
      return sourceFile.readAsBytesSync();
    }
    final text = await _extractText(sourceFile, version.mimeType);
    return utf8.encode(text);
  }

  Future<List<int>> _generateDocx(
    Material material,
    MaterialVersion version,
    File sourceFile,
  ) async {
    // TODO: Implement DOCX generation using a library like `docx` or convert from HTML
    // For now, return the source file if it's already DOCX, or generate basic DOCX
    if (version.mimeType ==
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document') {
      return sourceFile.readAsBytesSync();
    }
    final text = await _extractText(sourceFile, version.mimeType);
    return _basicDocx(text, material);
  }

  Future<List<int>> _generatePdf(
    Material material,
    MaterialVersion version,
    File sourceFile,
    DownloadFormat format,
  ) async {
    // TODO: Implement PDF/UA generation with tagged PDF, accessible structure
    // For now, if source is PDF, return as-is
    if (version.mimeType == 'application/pdf') {
      return sourceFile.readAsBytesSync();
    }
    final text = await _extractText(sourceFile, version.mimeType);
    final html = _wrapHtml(text, material);
    return _htmlToPdf(html, isUa: format == DownloadFormat.pdfUa);
  }

  Future<List<int>> _generateMp3(
    Material material,
    MaterialVersion version,
    File sourceFile,
  ) async {
    // TODO: Implement TTS audio generation (Piper/edge-tts) - Fase 4
    // Placeholder: return a minimal MP3 or redirect to TTS endpoint
    throw UnsupportedError('Geração de MP3 será implementada na Fase 4 (TTS)');
  }

  Future<List<int>> _generateZip(
    Material material,
    MaterialVersion version,
    File sourceFile,
  ) async {
    // TODO: Implement ZIP with multiple formats (HTML, TXT, PDF/UA, MP3)
    throw UnsupportedError('Geração de ZIP será implementada na Fase 4');
  }

  String _sanitizeFilename(String name) {
    return name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .substring(0, name.length.clamp(0, 100));
  }

  String _wrapHtml(String content, Material material) {
    return '''<!DOCTYPE html>
<html lang="pt-BR">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${_escapeHtml(material.title)}</title>
  <style>
    body { font-family: system-ui, sans-serif; line-height: 1.6; max-width: 800px; margin: 2rem auto; padding: 0 1rem; }
    header { border-bottom: 2px solid #0b5cad; padding-bottom: 1rem; margin-bottom: 2rem; }
    h1 { color: #1b1b1b; }
    .meta { color: #4a4a4a; font-size: 0.9rem; }
    .content { white-space: pre-wrap; }
    .selo { margin-top: 3rem; padding: 1rem; border: 1px solid #0b5cad; border-radius: 0.5rem; text-align: center; }
    .selo img { max-width: 120px; }
  </style>
</head>
<body>
  <header>
    <h1>${_escapeHtml(material.title)}</h1>
    <div class="meta">
      Disciplina: ${material.subjectName ?? '—'} •
      Categoria: ${material.category} •
      Status: ${material.currentStatus}
    </div>
  </header>
  <main class="content">${_escapeHtml(content)}</main>
  <footer class="selo">
    <p><strong>Selo Acessilia</strong></p>
    <p>Material processado para acessibilidade digital</p>
    <p>Hash SHA-256: ${_materials.versions(material.id).isNotEmpty ? _materials.versions(material.id).first.sha256Hash : 'N/A'}</p>
  </footer>
</body>
</html>''';
  }

  String _escapeHtml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  Future<String> _extractText(File file, String mimeType) async {
    // TODO: Use appropriate extractor per mime type (PDF, DOCX, PPTX, etc.)
    // For now, return placeholder
    return '[Conteúdo do material: ${file.path} — extrator por tipo MIME a ser implementado]';
  }

  List<int> _basicDocx(String text, Material material) {
    // Minimal DOCX XML structure
    final xml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>${_escapeXml(material.title)}</w:t></w:r></w:p>
    <w:p><w:r><w:t>${_escapeXml(text)}</w:t></w:r></w:p>
  </w:body>
</w:document>''';
    return utf8.encode(xml);
  }

  String _escapeXml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  List<int> _htmlToPdf(String html, {required bool isUa}) {
    // TODO: Use a PDF generator (pdf package, puppeteer, or system wkhtmltopdf)
    // For PDF/UA, need tagged PDF with structure
    throw UnsupportedError('Geração de PDF será implementada na Fase 4');
  }
}
