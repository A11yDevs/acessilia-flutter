part of 'sdui_routes.dart';

// Helpers de dados de tela SDUI (escopo, rótulos, opções).
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

/// Status aceitos pela tabela `accessibility_requests` (CHECK).
const _requestStatuses = <String>{
  'SOLICITADA',
  'EM_ATENDIMENTO',
  'PROCESSANDO',
  'EM_REVISAO',
  'CONCLUIDA',
  'CANCELADA',
};

extension _SduiScreenHelpers on _SduiContext {
  // --- SDUI screen data ---
  //
  // The RFW templates in screen_builders.dart contain no data fetching:
  // this provider resolves everything server-side and the result is
  // merged into the screen's initialData (state/errorMessage/items/form).
  // Permission checks mirror the equivalent REST endpoints, so a screen
  // never exposes data its REST counterpart would refuse. The client
  // must send its session credentials (Authorization: Bearer or cookie)
  // when fetching screens, exactly as it does for the REST API.

  // The admin screens read the migrated columns (status/city/state)
  // directly here; AdminRepository targets the same real columns, so
  // screens and REST endpoints agree on the schema.
  List<Map<String, Object?>> screenRows(
    String sql, [
    List<Object?> params = const [],
  ]) => db.db
      .select(sql, params)
      .map((row) => Map<String, Object?>.from(row))
      .toList();

  bool rowActive(Map<String, Object?> row) =>
      row['status'] == 'ACTIVE' || row['is_active'] == 1;

  /// Error state for a screen. [action] picks the primary button the
  /// template renders: 'login' (anonymous: "Entrar", no retry loop),
  /// 'none' (retrying cannot help) or 'retry' (transient failure).
  Map<String, Object> screenError(
    String message, {
    String action = 'retry',
    String? kind,
  }) => <String, Object>{
    'state': 'error',
    'errorMessage': message,
    'errorAction': action,
    'errorKind': ?kind,
  };

  /// Anonymous visitor on a protected screen.
  Map<String, Object> loginRequiredError() => screenError(
    'Você precisa entrar na sua conta para ver esta tela.',
    action: 'login',
  );

  /// Logged in, but without the required permission. Human message,
  /// no internal permission codes, no retry loop.
  Map<String, Object> forbiddenError() => screenError(
    'Você não tem permissão para acessar esta tela. '
    'Se você acha que isso é um erro, fale com a administração.',
    action: 'none',
    kind: 'forbidden',
  );

  /// Detalhe inexistente: vira a tela dedicada `not_found` na rota
  /// de telas (com esta mensagem específica), não o erro genérico
  /// da tela alvo.
  Map<String, Object> notFoundError(String message) =>
      screenError(message, action: 'none', kind: 'not_found');

  bool canAny(Request request, List<String> permissions) {
    final user = AcessiliaContext.identityOf(request)?.user;
    return user != null && permissions.any(user.can);
  }

  Map<String, Object>? deniedUnless(Request request, List<String> permissions) {
    if (canAny(request, permissions)) return null;
    if (AcessiliaContext.identityOf(request) == null) {
      return loginRequiredError();
    }
    return forbiddenError();
  }

  /// Disciplinas no escopo de [user] — mesmo desenho do escopo de
  /// materiais (etapa 5): supervisão (admin/gestor/revisor/
  /// coordenador) vê o catálogo; professor, as que leciona; monitor,
  /// as que monitora (ACTIVE); aluno, as das turmas em que está
  /// matriculado (MATRICULADO). Papéis acumulam (união). Sem vínculo
  /// nenhum, lista vazia — nunca o catálogo inteiro por ter só a
  /// permissão `disciplinas.visualizar`. Vale para a tela `subjects`
  /// e para `GET /api/v1/academic/subjects`, para a tela não mostrar
  /// o que o REST recusaria (nem o contrário).
  /// Supervisão (etapa 5): vê o catálogo inteiro de disciplinas e
  /// turmas. Um só lugar para [scopedSubjects] e [scopedClasses]
  /// nunca divergirem sobre quem é supervisão.
  bool hasSupervisionScope(AppUser user) =>
      user.isAdmin ||
      user.roles.contains('GESTOR_ACESSIBILIDADE') ||
      user.roles.contains('REVISOR') ||
      user.roles.contains('COORDENADOR');

  List<Subject> scopedSubjects(
    AppUser user, {
    int? departmentId,
    String? status,
  }) {
    final supervision = hasSupervisionScope(user);
    // Busca larga e corta depois do filtro de escopo: cortar em 200
    // antes faria a disciplina vinculada sumir se ela estivesse
    // além das 200 primeiras do catálogo em ordem alfabética.
    final all = academic.listSubjects(
      departmentId: departmentId,
      status: status,
      limit: 1000,
    );
    if (supervision) return all.take(200).toList();
    final links = <String>[];
    final params = <Object?>[];
    if (user.roles.contains('PROFESSOR')) {
      links.add(
        'EXISTS (SELECT 1 FROM classes c '
        'JOIN class_teachers ct ON ct.class_id = c.id '
        'WHERE c.subject_id = s.id AND ct.teacher_user_id = ?)',
      );
      params.add(user.id);
    }
    if (user.roles.contains('MONITOR')) {
      links.add(
        'EXISTS (SELECT 1 FROM classes c '
        'JOIN class_monitors cm ON cm.class_id = c.id '
        "WHERE c.subject_id = s.id AND cm.monitor_user_id = ? "
        "AND cm.status = 'ACTIVE')",
      );
      params.add(user.id);
    }
    if (user.roles.contains('ALUNO')) {
      links.add(
        'EXISTS (SELECT 1 FROM classes c '
        'JOIN class_students cs ON cs.class_id = c.id '
        "WHERE c.subject_id = s.id AND cs.student_user_id = ? "
        "AND cs.status = 'MATRICULADO')",
      );
      params.add(user.id);
    }
    if (links.isEmpty) return const <Subject>[];
    final ids = db.db
        .select(
          'SELECT s.id FROM subjects s WHERE (${links.join(' OR ')})',
          params,
        )
        .map((row) => row['id'] as int)
        .toSet();
    return all.where((subject) => ids.contains(subject.id)).take(200).toList();
  }

  /// Turmas no escopo de [user] — o mesmo vínculo/supervisão de
  /// [scopedSubjects], mas o vínculo é com a própria turma (como no
  /// escopo de materiais): supervisão vê todas; professor, as que
  /// leciona; monitor, as que monitora (ACTIVE); aluno, as em que
  /// está matriculado (MATRICULADO). Papéis acumulam (união). Sem
  /// vínculo, lista vazia — a permissão `turmas.visualizar` sozinha
  /// não enumera turma de disciplina alheia por `subjectId`/`courseId`
  /// nem na listagem sem filtro. Vale para a tela `classes`, para os
  /// itens de `course_detail` e para `GET /api/v1/academic/classes`,
  /// para nenhuma via mostrar o que outra recusaria.
  List<Class> scopedClasses(
    AppUser user, {
    int? courseId,
    int? subjectId,
    int? academicPeriodId,
    String? status,
  }) {
    // Busca larga e corta depois do filtro de escopo, como em
    // scopedSubjects: cortar em 200 antes faria a turma vinculada
    // sumir se ela estivesse além das 200 primeiras por código.
    final all = academic.listClasses(
      courseId: courseId,
      subjectId: subjectId,
      academicPeriodId: academicPeriodId,
      status: status,
      limit: 1000,
    );
    if (hasSupervisionScope(user)) return all.take(200).toList();
    final links = <String>[];
    final params = <Object?>[];
    if (user.roles.contains('PROFESSOR')) {
      links.add(
        'EXISTS (SELECT 1 FROM class_teachers ct '
        'WHERE ct.class_id = c.id AND ct.teacher_user_id = ?)',
      );
      params.add(user.id);
    }
    if (user.roles.contains('MONITOR')) {
      links.add(
        'EXISTS (SELECT 1 FROM class_monitors cm '
        'WHERE cm.class_id = c.id AND cm.monitor_user_id = ? '
        "AND cm.status = 'ACTIVE')",
      );
      params.add(user.id);
    }
    if (user.roles.contains('ALUNO')) {
      links.add(
        'EXISTS (SELECT 1 FROM class_students cs '
        'WHERE cs.class_id = c.id AND cs.student_user_id = ? '
        "AND cs.status = 'MATRICULADO')",
      );
      params.add(user.id);
    }
    if (links.isEmpty) return const <Class>[];
    final ids = db.db
        .select(
          'SELECT c.id FROM classes c WHERE (${links.join(' OR ')})',
          params,
        )
        .map((row) => row['id'] as int)
        .toSet();
    return all.where((cls) => ids.contains(cls.id)).take(200).toList();
  }

  /// Escopo das solicitações: quem pode gerenciar vê a fila inteira
  /// (e pode filtrar por solicitante); os demais só veem as próprias,
  /// mesmo que peçam outro `requesterId` na query.
  int? scopedRequesterId(AppUser user, int? requested) =>
      user.can('solicitacoes.gerenciar') ? requested : user.id;

  /// Botões de status da fila (só para quem gerencia): endpoint
  /// pré-composto validado pelo cliente, como remover função.
  List<Map<String, Object>> requestStatusActions(
    AccessibilityRequest r,
    String title,
  ) {
    const targets = <String, String>{
      'EM_ATENDIMENTO': 'em atendimento',
      'EM_REVISAO': 'em revisão',
      'CONCLUIDA': 'concluída',
      'CANCELADA': 'cancelada',
    };
    return [
      for (final target in targets.entries)
        if (target.key != r.status)
          <String, Object>{
            'label': 'Marcar solicitação de $title como ${target.value}',
            'endpoint':
                '/api/v1/solicitacoes/status?id=${r.id}&status=${target.key}',
          },
    ];
  }

  String twoDigits(int value) => value.toString().padLeft(2, '0');

  /// Brazilian date (dd/mm/aaaa), never raw ISO.
  String dateLabel(DateTime value) =>
      '${twoDigits(value.day)}/${twoDigits(value.month)}/${value.year}';

  String dateTimeLabel(DateTime value) =>
      '${dateLabel(value)} às ${twoDigits(value.hour)}:${twoDigits(value.minute)}';

  /// Parses a date typed/displayed as dd/mm/aaaa (ISO still accepted
  /// for API clients). Data inexistente (31/02) é inválida: o
  /// DateTime cru rolaria para o mês seguinte em silêncio.
  DateTime? parseBrDate(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return null;
    final br = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(text);
    final int day, month, year;
    if (br != null) {
      day = int.parse(br.group(1)!);
      month = int.parse(br.group(2)!);
      year = int.parse(br.group(3)!);
    } else if (iso != null) {
      year = int.parse(iso.group(1)!);
      month = int.parse(iso.group(2)!);
      day = int.parse(iso.group(3)!);
    } else {
      return null;
    }
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  /// Internal status codes -> pt-BR labels for display. Unknown codes
  /// are humanized (EM_ANDAMENTO -> "Em andamento"), never shown raw.
  String statusLabelPt(Object? raw) {
    final code = (raw ?? '').toString().trim().toUpperCase();
    const labels = <String, String>{
      'ACTIVE': 'Ativo',
      'INACTIVE': 'Inativo',
      'BLOCKED': 'Bloqueado',
      'SUSPENDED': 'Suspenso',
      'PENDING': 'Pendente',
      'PENDENTE': 'Pendente',
      'PROCESSING': 'Processando',
      'RUNNING': 'Em execução',
      'QUEUED': 'Na fila',
      'COMPLETED': 'Concluído',
      'CONCLUIDO': 'Concluído',
      'FAILED': 'Falhou',
      'ERROR': 'Erro',
      'UNKNOWN': 'Desconhecido',
      'EM_ANDAMENTO': 'Em andamento',
      'APROVADO': 'Aprovado',
      'REPROVADO': 'Reprovado',
      'CORRECAO_SOLICITADA': 'Correção solicitada',
      'SUPERADA': 'Superada',
      'PUBLICADO': 'Publicado',
      'RASCUNHO': 'Rascunho',
      'MATRICULADO': 'Matriculado',
      'TRANCADO': 'Trancado',
      'CANCELADO': 'Cancelado',
      'VALIDO': 'Válido',
      'EMITIDO': 'Emitido',
      'REVOGADO': 'Revogado',
      'SOLICITADA': 'Solicitada',
      'EM_ATENDIMENTO': 'Em atendimento',
      'EM_REVISAO': 'Em revisão',
      'PROCESSADO': 'Processado',
      'AGUARDANDO_REVISAO': 'Aguardando revisão',
      'CONCLUIDA': 'Concluída',
      'CANCELADA': 'Cancelada',
      'ATENDIDA': 'Atendida',
      'RECUSADA': 'Recusada',
      'CUSTOM': 'Personalizada',
      'PRODUCTION': 'Produção',
      'DEVELOPMENT': 'Desenvolvimento',
    };
    final known = labels[code];
    if (known != null) return known;
    if (code.isEmpty) return '';
    final words = code.toLowerCase().replaceAll('_', ' ');
    return words[0].toUpperCase() + words.substring(1);
  }

  /// Audit action codes -> pt-BR.
  String auditActionPt(Object? raw) {
    final code = (raw ?? '').toString().trim().toUpperCase();
    const labels = <String, String>{
      'LOGIN_SUCCESS': 'Entrou no sistema',
      'LOGIN_FAILED': 'Tentativa de entrada recusada',
      'LOGIN_BLOCKED': 'Entrada bloqueada',
      'LOGOUT': 'Saiu do sistema',
      'ACCESSIBILITY_REQUEST_CREATED': 'Criou solicitação de acessibilidade',
      'ACCESSIBILITY_REQUEST_STATUS': 'Alterou solicitação de acessibilidade',
      'FEEDBACK_CREATED': 'Enviou feedback',
      'MATERIAL_UPLOADED': 'Enviou material',
      'REVIEW_STARTED': 'Iniciou revisão',
      'REVIEW_CONCLUDED': 'Concluiu revisão',
      'REVIEW_COMMENT_ADDED': 'Comentou em revisão',
    };
    return labels[code] ?? statusLabelPt(code);
  }

  /// Audit details map -> short human text (no raw JSON/codes).
  String auditDetailsPt(Object? raw) {
    if (raw == null) return '';
    if (raw is Map) {
      const keys = <String, String>{
        'reason': 'Motivo',
        'status': 'Status',
        'email': 'E-mail',
      };
      const values = <String, String>{
        'invalid_password': 'senha inválida',
        'user_not_found': 'usuário não encontrado',
        'account_blocked': 'conta bloqueada',
        'account_inactive': 'conta inativa',
      };
      final parts = <String>[
        for (final entry in raw.entries)
          '${keys[entry.key] ?? statusLabelPt(entry.key)}: '
              '${values[entry.value] ?? statusLabelPt(entry.value)}',
      ];
      return parts.join('; ');
    }
    return raw.toString();
  }

  /// Resolves an institution/campus/department typed by name or code
  /// (the form no longer asks for raw IDs) to its numeric id. Numeric
  /// input that exists is accepted for API clients.
  int? resolveNamedId(String table, Object? raw) {
    final text = (raw ?? '').toString().trim();
    if (text.isEmpty) return null;
    final asInt = int.tryParse(text);
    if (asInt != null) {
      final found = screenRows('SELECT id FROM $table WHERE id = ?', [asInt]);
      if (found.isNotEmpty) return asInt;
    }
    final rows = screenRows(
      'SELECT id FROM $table WHERE LOWER(code) = LOWER(?) '
      'OR LOWER(name) = LOWER(?) LIMIT 1',
      [text, text],
    );
    return rows.isEmpty ? null : rows.first['id'] as int?;
  }

  String? namedValue(String table, Object? id) {
    final numeric = id is int ? id : int.tryParse('${id ?? ''}');
    if (numeric == null) return null;
    final rows = screenRows('SELECT name FROM $table WHERE id = ?', [numeric]);
    return rows.isEmpty ? null : '${rows.first['name']}';
  }

  /// Opções de seletor fechado a partir de uma tabela nomeada
  /// (instituições/campi): valor é o nome (o que o formulário já
  /// mandava e resolveNamedId aceita), rótulo nome + código.
  List<Map<String, Object>> namedOptions(String table) {
    return screenRows('SELECT code, name FROM $table ORDER BY name LIMIT 500')
        .map(
          (row) => <String, Object>{
            'value': '${row['name']}',
            'label': '${row['name']} (${row['code']})',
          },
        )
        .toList();
  }

  /// Opções de função a partir do banco, funções criadas pelo
  /// admin incluídas: valor é o código, rótulo é o nome.
  List<Map<String, Object>> roleOptions() {
    return screenRows('SELECT code, name FROM roles ORDER BY name LIMIT 500')
        .map(
          (row) => <String, Object>{
            'value': '${row['code']}',
            'label': '${row['name']}',
          },
        )
        .toList();
  }

  Map<String, Object> listData(List<Map<String, Object>> items) =>
      <String, Object>{
        'state': items.isEmpty ? 'empty' : 'ready',
        'items': items,
      };

  /// Download buttons for a material, in the order the detail
  /// screen renders them: the user's preferred format first
  /// (highlighted), then the other formats the download endpoint
  /// really generates. Empty when the user may not download this
  /// material (same scope check as the endpoint itself), so a
  /// screen never offers a button that would answer 403.
  /// Conteúdo acessível só existe após o processamento: oferecer
  /// Ouvir/Baixar em ENVIADO/PROCESSANDO/FALHA gera erro ou
  /// arquivo fingindo versão pronta.
  bool materialContentReady(String status) => !const {
    'ENVIADO',
    'AGUARDANDO_PROCESSAMENTO',
    'PROCESSANDO',
    'FALHA_PROCESSAMENTO',
  }.contains(status);

  String materialStatusMessage(String status) => switch (status) {
    'FALHA_PROCESSAMENTO' =>
      'O processamento deste material falhou. '
          'Ouvir e baixar ficam disponíveis após novo envio '
          'ou correção pela equipe.',
    'ENVIADO' || 'AGUARDANDO_PROCESSAMENTO' || 'PROCESSANDO' =>
      'Este material ainda está sendo processado. '
          'Ouvir e baixar ficam disponíveis quando o '
          'processamento terminar.',
    _ =>
      'O download deste material não está disponível para a '
          'sua conta. Se você acha que isso é um erro, fale '
          'com a administração.',
  };

  List<Map<String, Object>> materialDownloadOptions(
    Material material,
    int userId,
  ) {
    final check = materialDownload.checkDownloadScope(
      materialId: material.id,
      userId: userId,
      format: DownloadFormat.html,
    );
    if (!check.allowed || !materialContentReady(material.currentStatus)) {
      return const [];
    }
    final prefs = users.getPreferences(userId);
    final preferred = parseDownloadFormat(
      (prefs['preferredDownloadFormat'] as String? ?? 'html').toString(),
    );
    // 'pdf' as a preference means the accessible PDF (the
    // preferences screen offers "PDF acessível", stored as pdf_ua).
    final preferredFormat = preferred == DownloadFormat.pdf
        ? DownloadFormat.pdfUa
        : preferred;
    const offered = <DownloadFormat>[
      DownloadFormat.html,
      DownloadFormat.txt,
      DownloadFormat.docx,
      DownloadFormat.pdfUa,
      DownloadFormat.mp3,
      DownloadFormat.zip,
    ];
    final ordered = <DownloadFormat>[
      if (preferredFormat != null && offered.contains(preferredFormat))
        preferredFormat,
      ...offered.where((format) => format != preferredFormat),
    ];
    String formatName(DownloadFormat format) => switch (format) {
      DownloadFormat.html => 'HTML acessível',
      DownloadFormat.txt => 'TXT (texto simples)',
      DownloadFormat.docx => 'DOCX (Word)',
      DownloadFormat.pdf => 'PDF',
      DownloadFormat.pdfUa => 'PDF acessível',
      DownloadFormat.mp3 => 'MP3 (áudio)',
      DownloadFormat.zip => 'ZIP (todos os formatos)',
    };
    String formatParam(DownloadFormat format) =>
        format == DownloadFormat.pdfUa ? 'pdf_ua' : format.name;
    final baseFilename = material.title
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .trim();
    return [
      for (final format in ordered)
        <String, Object>{
          'format': formatParam(format),
          'label':
              'Baixar em ${formatName(format)}'
              '${format == preferredFormat ? ' (seu formato preferido)' : ''}',
          'url':
              '/api/v1/materials/${material.id}/download'
              '?format=${formatParam(format)}',
          'filename':
              '${baseFilename.isEmpty ? 'material' : baseFilename}'
              '${format.extension}',
          'kind': format == preferredFormat ? 'preferred' : 'other',
        },
    ];
  }

  // --- Etapa 13: detalhe rico, compare e relatório LBI em tela ---

  /// Texto comparável de uma versão para o diff — mesma regra da
  /// rota REST `/diff`: versão processada ou arquivo textual tem
  /// texto; binário original (PDF) não, e o diff declara isso em
  /// vez de inventar conteúdo.
  Future<String?> versionDiffText(MaterialVersion version) async {
    final name = version.originalFilename.toLowerCase();
    final textual =
        version.versionType != 'ORIGINAL' ||
        version.mimeType.startsWith('text/') ||
        name.endsWith('.txt') ||
        name.endsWith('.html') ||
        name.endsWith('.htm') ||
        name.endsWith('.md');
    if (!textual) return null;
    return processedDocumentService.loadProcessedHtml(version);
  }

  /// Seções do detalhe rico (audiodescrição + matemática
  /// verbalizada + botão de comparar) para `material_detail`.
  /// O escopo já foi conferido por quem chama, antes de qualquer
  /// leitura do documento processado — como no player TTS.
  /// Material ainda processando não busca o Core: o vazio diz
  /// que aparece depois do processamento.
  Future<Map<String, Object>> richDetailScreenData(Material material) async {
    final versions = materials.versions(material.id);
    final compare = <String, Object>{
      'compareState': versions.length >= 2 ? 'ready' : 'none',
      // Sem repetir o título: ele já é o H2 da tela.
      'compareLabel': versions.length >= 2
          ? 'Comparar versões deste material'
          : '',
    };
    if (!materialContentReady(material.currentStatus)) {
      final waiting = material.currentStatus == 'FALHA_PROCESSAMENTO'
          ? 'O processamento deste material falhou, por isso ainda '
                'não há descrições nem fórmulas para mostrar aqui.'
          : 'As descrições das imagens e as fórmulas verbalizadas '
                'aparecem aqui quando o processamento terminar.';
      return <String, Object>{
        ...compare,
        'images': const <Map<String, Object>>[],
        'imagesState': 'empty',
        'imagesNotice': '',
        'imagesNoticeState': 'none',
        'imagesEmptyLabel': waiting,
        'formulas': const <Map<String, Object>>[],
        'formulasState': 'empty',
        'formulasNotice': '',
        'formulasNoticeState': 'none',
        'formulasEmptyLabel': waiting,
      };
    }
    final processedVersion = processedDocumentService
        .findProcessedVersionOrNull(material.id);
    final html = processedVersion == null
        ? null
        : await processedDocumentService.loadProcessedHtml(processedVersion);
    final rich = const MaterialRichDetailService().build(
      processedHtml: html,
      altTextRows: processedVersion == null
          ? const []
          : materials.listAltTexts(processedVersion.id),
    );
    final hasContent = rich['hasProcessedContent'] == true;
    final images = rich['images']! as List<Map<String, Object>>;
    final formulas = rich['formulas']! as List<Map<String, Object>>;
    return <String, Object>{
      ...compare,
      'images': images,
      'imagesState': images.isEmpty ? 'empty' : 'ready',
      'imagesNotice': rich['imagesNotice']! as String,
      'imagesNoticeState': (rich['imagesNotice']! as String).isEmpty
          ? 'none'
          : 'ready',
      'imagesEmptyLabel': hasContent
          ? 'Nenhuma imagem com descrição foi encontrada neste '
                'material processado.'
          : 'O conteúdo processado deste material ainda não está '
                'disponível para mostrar as descrições das imagens.',
      'formulas': formulas,
      'formulasState': formulas.isEmpty ? 'empty' : 'ready',
      'formulasNotice': rich['formulasNotice']! as String,
      'formulasNoticeState': (rich['formulasNotice']! as String).isEmpty
          ? 'none'
          : 'ready',
      'formulasEmptyLabel': hasContent
          ? 'Nenhuma fórmula foi encontrada neste material processado.'
          : 'O conteúdo processado deste material ainda não está '
                'disponível para mostrar as fórmulas verbalizadas.',
    };
  }

  /// Dados da tela `review_compare`: diff real entre duas versões
  /// (padrão: penúltima × mais recente), com resumo falado,
  /// metadados em português e linhas nomeando versão e número.
  /// Escopo/permissão são conferidos por quem chama, espelhando a
  /// rota REST `/diff`.
  Future<Map<String, Object>> reviewCompareScreenData(
    Material material,
    Map<String, String> query,
  ) async {
    final versions = materials.versions(material.id)
      ..sort((a, b) => a.versionNumber.compareTo(b.versionNumber));
    final heading = 'Comparar versões de ${material.title}';
    if (versions.length < 2) {
      return <String, Object>{
        'state': 'ready',
        'heading': heading,
        'summaryLabel':
            'Este material tem só uma versão registrada, por isso '
            'ainda não há o que comparar. Quando uma nova versão '
            'for enviada ou processada, a comparação aparece aqui.',
        'metadataState': 'empty',
        'metadataItems': const <Map<String, Object>>[],
        'metadataEmptyLabel': 'Sem uma segunda versão, nenhum metadado muda.',
        'changesState': 'empty',
        'changeItems': const <Map<String, Object>>[],
        'changesEmptyLabel': 'Sem uma segunda versão, nenhuma linha muda.',
        'changesNotice': '',
        'changesNoticeState': 'none',
        'optionsState': 'empty',
        'compareOptions': const <Map<String, Object>>[],
      };
    }
    MaterialVersion? byNumber(int number) {
      for (final version in versions) {
        if (version.versionNumber == number) return version;
      }
      return null;
    }

    final requestedV1 = int.tryParse(query['v1'] ?? '');
    final requestedV2 = int.tryParse(query['v2'] ?? '');
    if ((query.containsKey('v1') && requestedV1 == null) ||
        (query.containsKey('v2') && requestedV2 == null)) {
      return notFoundError(
        'Informe o número das versões a comparar, por exemplo '
        'a versão ${versions[versions.length - 2].versionNumber} '
        'com a versão ${versions.last.versionNumber}.',
      );
    }
    final from = requestedV1 == null
        ? versions[versions.length - 2]
        : byNumber(requestedV1);
    final to = requestedV2 == null ? versions.last : byNumber(requestedV2);
    if (from == null || to == null) {
      return notFoundError(
        'A versão ${from == null ? requestedV1 : requestedV2} não '
        'existe neste material. Versões existentes: '
        '${versions.map((v) => v.versionNumber).join(', ')}.',
      );
    }

    final result = const MaterialDiffService().diff(
      from: from,
      to: to,
      fromText: await versionDiffText(from),
      toText: await versionDiffText(to),
    );
    final summary = result['summary']! as Map<String, Object?>;
    final added = summary['addedLines']! as int;
    final removed = summary['removedLines']! as int;
    final unchanged = summary['unchangedLines']! as int;
    final identical = result['identical'] == true;
    final textAvailable = result['textAvailable'] == true;

    String humanBytes(Object? raw) {
      final bytes = raw is int ? raw : int.tryParse('$raw') ?? 0;
      if (bytes < 1024) return '$bytes bytes';
      if (bytes < 1024 * 1024) {
        return '${(bytes / 1024).toStringAsFixed(1).replaceAll('.', ',')} KB';
      }
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
    }

    String metadataValue(String field, Object? value) => switch (field) {
      'fileSizeBytes' => humanBytes(value),
      'sha256Hash' => () {
        final hash = '$value';
        return hash.length > 12 ? '${hash.substring(0, 12)}…' : hash;
      }(),
      'versionType' => switch ('$value') {
        'ORIGINAL' => 'arquivo original',
        'PROCESSADO_BOT' => 'processado pelo Core',
        _ => statusLabelPt(value),
      },
      _ => '$value',
    };
    const metadataNames = <String, String>{
      'originalFilename': 'Nome do arquivo',
      'mimeType': 'Tipo do arquivo',
      'fileSizeBytes': 'Tamanho do arquivo',
      'sha256Hash': 'Impressão digital SHA-256',
      'versionType': 'Tipo de versão',
    };
    final metadataItems = <Map<String, Object>>[
      for (final change
          in (result['metadataChanges']! as List<Map<String, Object?>>))
        <String, Object>{
          'label':
              '${metadataNames[change['field']] ?? change['field']}: '
              'de ${metadataValue('${change['field']}', change['from'])} '
              'para ${metadataValue('${change['field']}', change['to'])}.',
        },
    ];

    const maxChangeItems = 100;
    final allChanges = result['changes']! as List<Map<String, Object?>>;
    final changeItems = <Map<String, Object>>[
      for (final change in allChanges.take(maxChangeItems))
        <String, Object>{
          'heading': change['type'] == 'added'
              ? 'Linha adicionada na versão ${to.versionNumber}, '
                    'linha ${change['toLine']}'
              : 'Linha removida da versão ${from.versionNumber}, '
                    'linha ${change['fromLine']}',
          'text': '${change['text']}',
        },
    ];
    final noticeParts = <String>[
      if (allChanges.length > maxChangeItems)
        'Mostrando as primeiras $maxChangeItems de '
            '${allChanges.length} linhas alteradas.',
      if (result['truncated'] == true)
        'A comparação foi truncada pelo tamanho do documento; '
            'o resumo acima conta só a parte comparada.',
    ];

    final latest = versions.last;
    final compareOptions = <Map<String, Object>>[
      for (final version in versions)
        if (version.versionNumber != latest.versionNumber)
          <String, Object>{
            'v1': '${version.versionNumber}',
            'v2': '${latest.versionNumber}',
            'label':
                'Comparar a versão ${version.versionNumber} com a '
                'versão ${latest.versionNumber} (mais recente)'
                '${version.versionNumber == from.versionNumber && latest.versionNumber == to.versionNumber ? ' — comparação atual' : ''}',
          },
    ];

    return <String, Object>{
      'state': 'ready',
      'heading': heading,
      'summaryLabel': identical
          ? 'As versões ${from.versionNumber} e ${to.versionNumber} '
                'são idênticas no conteúdo e nos metadados comparados.'
          : textAvailable
          ? 'Da versão ${from.versionNumber} para a versão '
                '${to.versionNumber}: $added linhas adicionadas, '
                '$removed linhas removidas, $unchanged linhas sem '
                'alteração e ${metadataItems.length} itens de '
                'metadado mudaram.'
          : 'Da versão ${from.versionNumber} para a versão '
                '${to.versionNumber}: ${metadataItems.length} itens '
                'de metadado mudaram. O texto de uma das versões '
                'não está disponível para comparar linha a linha.',
      'metadataState': metadataItems.isEmpty ? 'empty' : 'ready',
      'metadataItems': metadataItems,
      'metadataEmptyLabel':
          'Nenhum metadado mudou da versão ${from.versionNumber} '
          'para a versão ${to.versionNumber}.',
      'changesState': changeItems.isEmpty ? 'empty' : 'ready',
      'changeItems': changeItems,
      'changesEmptyLabel': !textAvailable
          ? 'O texto de uma das versões não está disponível para '
                'comparar linha a linha (arquivo binário). '
                'Compare os metadados acima.'
          : 'Nenhuma linha mudou da versão ${from.versionNumber} '
                'para a versão ${to.versionNumber}.',
      'changesNotice': noticeParts.join(' '),
      'changesNoticeState': noticeParts.isEmpty ? 'none' : 'ready',
      'optionsState': compareOptions.isEmpty ? 'empty' : 'ready',
      'compareOptions': compareOptions,
    };
  }

  /// Dados da tela `admin_lbi_report`: mesmos números/checklist
  /// do relatório HTML, compostos como textos únicos por item
  /// (status em palavras, nunca só cor).
  Map<String, Object> lbiReportScreenData() {
    final report = reportService.lbiReportData();
    String percent(Object? raw) {
      final value = raw is num ? raw.toDouble() : 0.0;
      return '${value.toStringAsFixed(1).replaceAll('.', ',')}%';
    }

    final byCategory = report['byCategory']! as List<Map<String, Object?>>;
    final checklist = report['checklist']! as List<Map<String, Object?>>;
    return <String, Object>{
      'state': 'ready',
      'heading': 'Conformidade com a Lei Brasileira de Inclusão',
      'periodLabel':
          'Instituição: ${report['institutionName']}. '
          'Período: ${report['periodLabel']}.',
      'metricItems': <Map<String, Object>>[
        {'label': 'Total de materiais: ${report['totalMaterials']}'},
        {
          'label':
              'Materiais processados pelo Core: '
              '${report['processedMaterials']}',
        },
        {
          'label':
              'Materiais revisados humanamente: '
              '${report['reviewedMaterials']}',
        },
        {'label': 'Materiais aprovados: ${report['approvedMaterials']}'},
        {'label': 'Materiais certificados: ${report['certifiedMaterials']}'},
        {
          'label':
              'Taxa de conformidade: '
              '${percent(report['complianceRate'])} '
              '(certificados sobre o total de materiais)',
        },
      ],
      'categoryState': byCategory.isEmpty ? 'empty' : 'ready',
      'categoryItems': <Map<String, Object>>[
        for (final category in byCategory)
          <String, Object>{
            'label':
                'Categoria ${statusLabelPt(category['category'])}: '
                '${category['total']} materiais no total, '
                '${category['processed']} processados, '
                '${category['reviewed']} revisados, '
                '${category['approved']} aprovados e '
                '${category['certified']} certificados; taxa de '
                'aprovação de ${percent(category['approvalRate'])}.',
          },
      ],
      'categoryEmptyLabel':
          'Nenhum material registrado no período do relatório.',
      'checklistItems': <Map<String, Object>>[
        for (final item in checklist)
          <String, Object>{
            'heading': '${item['requirement']}',
            'label':
                '${item['description']}. Situação: '
                '${item['compliant'] == true ? 'Conforme' : 'Pendente'}. '
                'Evidência: ${item['evidence']}.',
          },
      ],
    };
  }
}
