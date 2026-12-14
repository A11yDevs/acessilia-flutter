import 'dart:convert';
import 'dart:io';

import '../data/repositories/material_repository.dart';
import '../integrations/bot_acess/bot_acess_client.dart';
import '../services/meta_parser_service.dart';

/// Serviço de documentos processados portado do `acessilia-ufg`
/// (`src/services/processed-document.service.js`).
///
/// Responsabilidades:
/// - Resolver o caminho de armazenamento de um documento processado (`storage_path`),
///   que pode ser uma URL remota do Core (http/https) ou um caminho local relativo
///   a `uploads/`.
/// - Carregar o HTML processado, priorizando cópia local em disco e fazendo fetch
///   remoto do Core (via [BotAcessClient]) como fallback, com gravação de cópia local
///   para uso futuro.
/// - Enriquecer o HTML processado com o [MetaParser] (sanitização, cards de audiodescrição
///   e de código) para exibição acessível ao aluno.
class ProcessedDocumentService {
  ProcessedDocumentService({
    required this.materials,
    required this.botAcessClient,
    this.uploadDir = 'uploads',
  });

  final MaterialRepository materials;
  final BotAcessClient botAcessClient;
  final String uploadDir;

  /// Resolve o caminho de armazenamento de um documento processado.
  ///
  /// Retorna `null` quando [storagePath] é uma URL http/https (remota), pois nesse
  /// caso o documento deve ser buscado via fetch no Core. Para caminhos locais
  /// (`/uploads/...`), resolve relativo ao diretório de upload do projeto
  /// (não como caminho absoluto do sistema de arquivos).
  String? resolveStoragePath(String? storagePath) {
    if (storagePath == null || storagePath.isEmpty) return null;
    final lower = storagePath.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return null; // URL remota do Core — requer fetch
    }
    // Caminho local relativo à raiz do projeto (ex: /uploads/accessible_xxx.html)
    final rel = storagePath.startsWith('/') ? storagePath.substring(1) : storagePath;
    return '${Directory.current.path}/$rel';
  }

  /// Retorna a lista de candidatos a arquivos HTML processados para uma versão,
  /// em ordem de preferência (cópia local primeiro).
  List<String> processedHtmlCandidates(MaterialVersion version) {
    final candidates = <String>[];

    // 1. Caminho resolvido do storage_path (se local)
    final resolved = resolveStoragePath(version.storagePath);
    if (resolved != null) {
      candidates.add(resolved);
    }

    // 2. uploads/accessible_<storage_key sem prefixo proc_>.html
    final keyWithoutPrefix = version.storageKey.replaceFirst(RegExp(r'^proc_'), '');
    candidates.add('$uploadDir/accessible_$keyWithoutPrefix.html');

    // 3. uploads/accessible_<version.id>.html
    candidates.add('$uploadDir/accessible_${version.id}.html');

    // 4. public/uploads/accessible_<version.id>.html
    candidates.add('public/$uploadDir/accessible_${version.id}.html');

    return candidates;
  }

  /// Verifica se um candidato é um arquivo existente e legível.
  bool _isFile(String candidate) {
    try {
      return File(candidate).existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Carrega o HTML processado de uma versão de material.
  ///
  /// Tenta, em ordem:
  /// 1. Candidatos locais em disco (`processedHtmlCandidates`);
  /// 2. Fetch remoto do Core via [BotAcessClient.fetchProcessedFile], extraindo o
  ///    token de download do `storage_path` (ou `job_token`/`external_job_id`),
  ///    gravando uma cópia local em `uploads/accessible_<version.id>.html`.
  ///
  /// Retorna `null` quando não há documento processado disponível.
  Future<String?> loadProcessedHtml(MaterialVersion version) async {
    // 1. Tenta candidatos locais primeiro
    for (final candidate in processedHtmlCandidates(version)) {
      if (_isFile(candidate)) {
        try {
          return File(candidate).readAsStringSync();
        } catch (_) {
          continue;
        }
      }
    }

    // 2. Fallback: fetch remoto do Core
    final token = _extractDownloadToken(version);
    if (token == null || token.isEmpty) return null;

    try {
      final bytes = await botAcessClient.fetchProcessedFile(token);
      final html = utf8.decode(bytes);

      // Grava cópia local para uso futuro
      final versionFile = File('$uploadDir/accessible_${version.id}.html');
      try {
        versionFile.parent.createSync(recursive: true);
        await versionFile.writeAsString(html);
      } catch (_) {}

      return html;
    } catch (_) {
      return null;
    }
  }

  /// Extrai o token de download do Core a partir dos dados de uma versão.
  ///
  /// O token pode estar embutido no `storage_path` (URL de download do Core),
  /// ou inferido a partir da `storage_key` (`proc_<external_job_id>`).
  String? _extractDownloadToken(MaterialVersion version) {
    final storagePath = version.storagePath;
    if (storagePath.isNotEmpty) {
      // Tenta extrair token de URL tipo /api/v1/download/{token}/html
      final tokenMatch = RegExp(r'\/download\/([A-Za-z0-9._\-~]+)').firstMatch(storagePath);
      if (tokenMatch != null) {
        return tokenMatch.group(1);
      }
      // Se storage_path for uma URL completa do Core, tenta usar como token direto
      if (storagePath.startsWith('http://') || storagePath.startsWith('https://')) {
        return storagePath.split('/').last;
      }
    }

    // Infere a partir da storage_key: proc_<external_job_id>
    final key = version.storageKey;
    if (key.startsWith('proc_')) {
      return key.substring(5);
    }
    if (key.startsWith('processed_bot_')) {
      return key.substring('processed_bot_'.length);
    }
    return null;
  }

  /// Carrega o HTML processado de uma versão e o enriquece com o [MetaParser]
  /// para exibição acessível (sanitização, cards de audiodescrição e código).
  ///
  /// Retorna `null` quando não há documento processado disponível.
  Future<String?> loadProcessedHtmlEnhanced(MaterialVersion version) async {
    final html = await loadProcessedHtml(version);
    if (html == null) return null;
    return MetaParser.enhanceAccessibleHtml(html);
  }

  /// Extrai metadados do bloco `<aside class="meta">` do HTML processado de uma
  /// versão, usando o [MetaParser].
  ///
  /// Retorna `null` quando não há documento processado ou não há bloco de meta.
  Future<Map<String, dynamic>?> loadProcessedMeta(MaterialVersion version) async {
    final html = await loadProcessedHtml(version);
    if (html == null) return null;
    return MetaParser.parseAsideMeta(html);
  }

  /// Busca a versão processada (PROCESSADO_BOT) mais recente de um material.
  MaterialVersion? findProcessedVersion(int materialId) {
    final versions = materials.versions(materialId);
    return versions.firstWhere(
      (v) => v.versionType == 'PROCESSADO_BOT',
      orElse: () => throw StateError('Versão processada não encontrada para o material $materialId'),
    );
  }

  /// Busca a versão processada (PROCESSADO_BOT) mais recente de um material,
  /// retornando `null` quando não existe.
  MaterialVersion? findProcessedVersionOrNull(int materialId) {
    final versions = materials.versions(materialId);
    try {
      return versions.firstWhere((v) => v.versionType == 'PROCESSADO_BOT');
    } catch (_) {
      return null;
    }
  }
}
