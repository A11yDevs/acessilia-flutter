import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Persistent JSON-backed store replicating the core backend domain of acessilia-ufg
/// (accessibility preferences, materials + TTS chunks, webhooks, and SSE notifications).
class AcessiliaStore {
  AcessiliaStore({String? storagePath, bool enablePersistence = true})
      : _storageFile = enablePersistence
            ? File(
                storagePath ??
                    Platform.environment['DATA_FILE'] ??
                    'data/acessilia_db.json',
              )
            : null {
    _loadOrSeed();
  }

  final File? _storageFile;

  final Map<String, Map<String, dynamic>> _preferencesByUser =
      <String, Map<String, dynamic>>{};

  final List<Map<String, dynamic>> _materials = <Map<String, dynamic>>[];
  final Map<String, Map<String, dynamic>> _jobsByExternalId =
      <String, Map<String, dynamic>>{};

  final StreamController<Map<String, dynamic>> _notificationController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get notificationsStream =>
      _notificationController.stream;

  void _loadOrSeed() {
    final file = _storageFile;
    if (file != null && file.existsSync()) {
      try {
        final raw = jsonDecode(file.readAsStringSync());
        if (raw is Map<String, dynamic>) {
          final prefs = raw['preferences'];
          if (prefs is Map) {
            prefs.forEach((key, value) {
              if (value is Map) {
                _preferencesByUser[key.toString()] =
                    Map<String, dynamic>.from(value);
              }
            });
          }
          final mats = raw['materials'];
          if (mats is List) {
            for (final item in mats) {
              if (item is Map) {
                _materials.add(Map<String, dynamic>.from(item));
              }
            }
          }
          final jobs = raw['jobs'];
          if (jobs is Map) {
            jobs.forEach((key, value) {
              if (value is Map) {
                _jobsByExternalId[key.toString()] =
                    Map<String, dynamic>.from(value);
              }
            });
          }
          if (_preferencesByUser.isNotEmpty && _materials.isNotEmpty) {
            return;
          }
        }
      } catch (_) {
        // If file is corrupted or unreadable, fall back to seed data.
      }
    }

    _seedData();
    _persist();
  }

  void _persist() {
    final file = _storageFile;
    if (file == null) return;
    if (!file.parent.existsSync()) {
      file.parent.createSync(recursive: true);
    }
    final payload = <String, dynamic>{
      'preferences': _preferencesByUser,
      'materials': _materials,
      'jobs': _jobsByExternalId,
    };
    file.writeAsStringSync(jsonEncode(payload));
  }

  void _seedData() {
    _preferencesByUser['default'] = <String, dynamic>{
      'contrastMode': 'normal',
      'fontSize': 16,
      'dyslexiaFont': false,
      'preferredDownloadFormat': 'HTML',
    };

    _materials.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'id': 1,
        'title': 'Introdução à Acessibilidade Digital',
        'description':
            'Guia prático sobre WCAG, leitores de tela e semântica.',
        'status': 'PUBLICADO',
        'htmlContent':
            '<h1>Introdução à Acessibilidade Digital</h1>'
            '<p>Acessibilidade garante que todas as pessoas possam navegar e compreender conteúdos digitais.</p>'
            '<p>O uso correto de cabeçalhos e rótulos semânticos melhora a experiência em leitores de tela.</p>',
      },
      <String, dynamic>{
        'id': 2,
        'title': 'Documentos Acessíveis na UFG',
        'description':
            'Boas práticas para conversão de PDFs e materiais acadêmicos.',
        'status': 'AGUARDANDO_REVISAO',
        'htmlContent':
            '<h1>Documentos Acessíveis na UFG</h1>'
            '<p>Materiais acadêmicos devem possuir texto selecionável, estrutura hierárquica e descrições alternativas.</p>',
      },
    ]);

    _jobsByExternalId['job-demo-1'] = <String, dynamic>{
      'externalJobId': 'job-demo-1',
      'materialId': 2,
      'status': 'PROCESSING',
    };
  }

  Map<String, dynamic> getPreferences([String userId = 'default']) {
    return Map<String, dynamic>.from(
      _preferencesByUser[userId] ?? _preferencesByUser['default']!,
    );
  }

  void savePreferences(
    Map<String, dynamic> prefs, {
    String userId = 'default',
  }) {
    final current = getPreferences(userId);
    if (prefs['contrastMode'] != null) {
      current['contrastMode'] = prefs['contrastMode'];
    }
    if (prefs['fontSize'] != null) {
      current['fontSize'] = prefs['fontSize'];
    }
    if (prefs['dyslexiaFont'] != null) {
      current['dyslexiaFont'] = prefs['dyslexiaFont'];
    }
    if (prefs['preferredDownloadFormat'] != null) {
      current['preferredDownloadFormat'] = prefs['preferredDownloadFormat'];
    }
    _preferencesByUser[userId] = current;
    _persist();
  }

  List<Map<String, dynamic>> listMaterials() =>
      List<Map<String, dynamic>>.unmodifiable(_materials);

  Map<String, dynamic>? findMaterialById(int id) {
    for (final material in _materials) {
      if (material['id'] == id) return material;
    }
    return null;
  }

  List<Map<String, dynamic>> createTtsChunksFromHtml(String html) {
    final stripped = html
        .replaceAll(RegExp(r'<[^>]+>'), '\n')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    return List<Map<String, dynamic>>.generate(
      stripped.length,
      (index) => <String, dynamic>{
        'index': index,
        'text': stripped[index],
      },
    );
  }

  List<String> getAvailableVoices() => const <String>[
        'pt_BR-faber-medium',
        'pt_BR-edresson-low',
      ];

  Map<String, dynamic>? findJob(String externalJobId) =>
      _jobsByExternalId[externalJobId];

  void completeJob(String externalJobId, String status) {
    final job = _jobsByExternalId[externalJobId];
    if (job == null) return;
    job['status'] = status;

    final materialId = job['materialId'] as int?;
    if (materialId != null) {
      final material = findMaterialById(materialId);
      if (material != null) {
        material['status'] =
            status == 'COMPLETED' ? 'AGUARDANDO_REVISAO' : 'ERRO';
      }
    }

    _persist();

    emitNotification(<String, dynamic>{
      'type': 'JOB_$status',
      'externalJobId': externalJobId,
      'materialId': materialId,
      'message': status == 'COMPLETED'
          ? 'Processamento concluído para o material $materialId.'
          : 'Falha no processamento do material $materialId.',
    });
  }

  void emitNotification(Map<String, dynamic> event) {
    if (!_notificationController.isClosed) {
      _notificationController.add(event);
    }
  }
}
