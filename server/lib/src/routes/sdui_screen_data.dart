part of 'sdui_routes.dart';

// Provedor de dados das telas SDUI (screenData).
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

extension _SduiScreenData on _SduiContext {
  Future<Map<String, Object>> screenData(
    Request request,
    String screenId,
    Map<String, String> query,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    try {
      switch (screenId) {
        case 'home':
          // A home reconhece quem já entrou: voltar ao início depois
          // do login não pode mostrar a boas-vindas anônima com
          // "Entrar na sua conta" como se a sessão não existisse.
          if (identity == null) {
            return <String, Object>{
              'authState': 'anonymous',
              'heading': 'Bem-vindo à Acessília',
              'subheading': 'Transformando documentos. Gerando acessibilidade.',
            };
          }
          return <String, Object>{
            'authState': 'authenticated',
            'heading': 'Bem-vindo, ${identity.user.name}',
            'subheading': 'Você já entrou na sua conta.',
          };
        case 'dashboard':
          if (identity == null) return loginRequiredError();
          final user = identity.user;
          final role = user.roles.isNotEmpty ? user.roles.first : '';
          // Menu mirrors each screen's own permission check in this
          // switch: the dashboard only offers screens the signed-in
          // user can actually open (no dead-end forbidden entries).
          bool canAnyOf(List<String> permissions) => permissions.any(user.can);
          Map<String, Object> menuEntry(String screenId, String label) =>
              <String, Object>{'screenId': screenId, 'label': label};
          final menuItems = <Map<String, Object>>[
            if (canAnyOf(['materiais.visualizar']))
              menuEntry('materials', 'Materiais Acadêmicos'),
            if (canAnyOf([
              'cursos.visualizar',
              'materiais.visualizar',
              'usuarios.visualizar',
            ]))
              menuEntry('courses', 'Meus Cursos'),
            if (canAnyOf(['disciplinas.visualizar']))
              menuEntry('subjects', 'Disciplinas'),
            menuEntry('notifications', 'Notificações'),
            if (user.can('revisoes.visualizar'))
              menuEntry('reviews', 'Avaliações'),
            if (admin.hasPermission(user.id, 'certificate_access'))
              menuEntry('certificates', 'Certificados'),
            if (canAnyOf([
              'solicitacoes.visualizar',
              'solicitacoes.criar',
              'solicitacoes.gerenciar',
            ]))
              menuEntry(
                'accessibility_requests',
                'Solicitações de Acessibilidade',
              ),
            // Ferramenta pública, sem permissão: quem entrou não volta à
            // home, então o painel também precisa oferecê-la.
            menuEntry('code_reader', 'Leitor de código acessível'),
            menuEntry('preferences', 'Preferências de Acessibilidade'),
            menuEntry('details', 'Sobre a acessibilidade do aplicativo'),
          ];
          final adminMenuItems = <Map<String, Object>>[
            if (user.can('instituicoes.gerenciar'))
              menuEntry('admin_institutions', 'Instituições'),
            if (user.can('campuses.gerenciar'))
              menuEntry('admin_campuses', 'Campi'),
            if (user.can('departamentos.gerenciar'))
              menuEntry('admin_departments', 'Departamentos'),
            if (user.can('cursos.gerenciar'))
              menuEntry('admin_academic_periods', 'Períodos Acadêmicos'),
            if (user.can('usuarios.gerenciar'))
              menuEntry('admin_roles', 'Funções'),
            if (user.can('usuarios.gerenciar'))
              menuEntry('admin_permissions', 'Permissões'),
            if (user.can('usuarios.visualizar'))
              menuEntry('admin_users', 'Usuários'),
            if (user.can('auditoria.visualizar'))
              menuEntry('admin_audit_logs', 'Logs de Auditoria'),
            if (user.can('auditoria.visualizar'))
              menuEntry('admin_lbi_report', 'Relatório de Conformidade LBI'),
            if (user.can('processing_jobs.gerenciar'))
              menuEntry('admin_processing_jobs', 'Processamentos de Materiais'),
            if (user.can('backups.gerenciar'))
              menuEntry('admin_backups', 'Backups do Sistema'),
            if (user.can('configuracoes.gerenciar'))
              menuEntry('admin_system_config', 'Configurações do Sistema'),
          ];
          return <String, Object>{
            'state': 'ready',
            'userName': user.name,
            'userRole': role,
            'heading': 'Bem-vindo, ${user.name}',
            'roleLabel': role.isEmpty ? '' : 'Perfil: ${statusLabelPt(role)}',
            'menuItems': menuItems,
            'adminMenuItems': adminMenuItems,
            'adminMenuState': adminMenuItems.isEmpty ? 'empty' : 'ready',
          };
        case 'preferences':
          if (identity == null) return loginRequiredError();
          final userId = identity.user.id;
          final prefs = users.getPreferences(userId);
          final contrastMode = prefs['contrastMode'] as String? ?? 'normal';
          final fontSize = (prefs['fontSize'] as num?)?.toInt() ?? 16;
          return <String, Object>{
            'state': 'ready',
            'form': <String, Object>{
              'contrastMode': contrastMode,
              'highContrast': contrastMode == 'high',
              'dyslexiaFont': prefs['dyslexiaFont'] == true,
              'fontSize': fontSize.toDouble(),
              'preferredDownloadFormat':
                  (prefs['preferredDownloadFormat'] as String? ?? 'HTML')
                      .toUpperCase(),
              'readingRuler': prefs['readingRuler'] == true,
              'currentPassword': '',
              'newPassword': '',
              'confirmPassword': '',
            },
          };
        case 'materials':
          final denied = deniedUnless(request, ['materiais.visualizar']);
          if (denied != null) return denied;
          final user = identity!.user;
          final data = listData(
            materials.listScoped(user: user, limit: 200).map((m) {
              final subject = m.subjectName ?? m.category;
              // One download button per card, in the user's
              // preferred format; the detail screen offers every
              // format. No button when the scope check refuses.
              final downloads = materialDownloadOptions(m, user.id);
              final preferred = downloads.isEmpty ? null : downloads.first;
              return <String, Object>{
                'id': m.id.toString(),
                'title': m.title,
                'description': m.description ?? '',
                'subjectLabel': subject,
                'metaLabel': 'Status: ${statusLabelPt(m.currentStatus)}',
                'openLabel': 'Abrir ${m.title}',
                'listenLabel': 'Ouvir ${m.title}',
                'listenState': materialContentReady(m.currentStatus)
                    ? 'ready'
                    : 'none',
                'requestLabel': 'Solicitar acessibilidade para ${m.title}',
                'downloadState': preferred == null ? 'none' : 'ready',
                'downloadLabel': preferred == null
                    ? ''
                    : '${preferred['label']} — ${m.title}',
                'downloadUrl': preferred?['url'] ?? '',
                'downloadFilename': preferred?['filename'] ?? '',
              };
            }).toList(),
          );
          data['canUploadState'] = user.can('materiais.enviar')
              ? 'ready'
              : 'none';
          // Botão "Solicitar acessibilidade" só para quem pode criar.
          data['canRequestState'] = user.can('solicitacoes.criar')
              ? 'ready'
              : 'none';
          return data;
        case 'material_detail':
        case 'tts_player':
          if (identity == null) return loginRequiredError();
          final materialId = int.tryParse(query['id'] ?? '');
          if (materialId == null) {
            return notFoundError('Material não encontrado.');
          }
          final check = materials.checkScope(
            materialId: materialId,
            userId: identity.user.id,
            users: users,
            requirePublished: identity.user.roles.contains('ALUNO'),
          );
          if (!check.allowed || check.material == null) {
            return check.reason == 'Material não encontrado'
                ? notFoundError('Material não encontrado.')
                : forbiddenError();
          }
          final material = check.material!;
          if (screenId == 'tts_player') {
            // O texto ouvido é o conteúdo processado (OCR) do
            // material, nunca a descrição: ela é metadado de
            // catálogo e lê-la como se fosse o material engana o
            // aluno. Sem versão processada legível, erro honesto
            // abaixo — sem fallback para a descrição. O escopo já
            // foi conferido pelo checkScope acima, antes de
            // qualquer leitura do documento processado.
            final processedVersion = processedDocumentService
                .findProcessedVersionOrNull(material.id);
            final enhanced = processedVersion == null
                ? null
                : await processedDocumentService.loadProcessedHtmlEnhanced(
                    processedVersion,
                  );
            final chunks = createTtsChunksFromHtml(enhanced ?? '');
            final text = chunks.map((c) => c['text'] as String).join('\n');
            if (text.trim().isEmpty) {
              return screenError(
                'Este material ainda não tem texto disponível para '
                'leitura em áudio.',
                action: 'none',
              );
            }
            final materialTitle = material.title.trim().isEmpty
                ? 'Material sem título'
                : material.title;
            return <String, Object>{
              'state': 'ready',
              'materialTitle': materialTitle,
              // Texto corrido que o botão de TTS fala: intacto.
              'materialText': text,
              // O mesmo conteúdo em blocos estruturados do HTML
              // processado (parágrafos/cabeçalhos/listas), para a
              // tela renderizar um nó de semântica por parágrafo
              // com cabeçalhos navegáveis, sem repetir o título —
              // nunca um Text gigante com o material inteiro.
              'materialBlocks': materialScreenBlocks(
                html: enhanced,
                text: text,
                title: materialTitle,
              ),
            };
          }
          final downloadOptions = materialDownloadOptions(
            material,
            identity.user.id,
          );
          return <String, Object>{
            'state': 'ready',
            // Audiodescrição, matemática verbalizada e comparar
            // versões (etapa 13), depois do escopo conferido.
            ...await richDetailScreenData(material),
            'materialTitle': material.title,
            'subjectLabel': material.subjectName ?? material.category,
            'description': material.description ?? '',
            'downloadOptions': downloadOptions,
            'downloadState': downloadOptions.isEmpty ? 'none' : 'ready',
            'listenState': materialContentReady(material.currentStatus)
                ? 'ready'
                : 'none',
            'statusMessage': materialStatusMessage(material.currentStatus),
            'canRequestState': identity.user.can('solicitacoes.criar')
                ? 'ready'
                : 'none',
          };
        case 'courses':
          final denied = deniedUnless(request, [
            'cursos.visualizar',
            'materiais.visualizar',
            'usuarios.visualizar',
          ]);
          if (denied != null) return denied;
          return listData(
            academic.listCourses().map((c) {
              final description = <String>[
                c.modality,
                '${c.durationSemesters} semestres',
                if (c.departmentName != null) c.departmentName!,
              ].join(' - ');
              return <String, Object>{
                'id': c.id.toString(),
                'name': c.name,
                'description': description,
                'codeLabel': 'Código: ${c.code}',
                'metaLabel': statusLabelPt(c.status),
                'openLabel': 'Abrir ${c.name}',
              };
            }).toList(),
          );
        case 'course_detail':
          final denied = deniedUnless(request, [
            'cursos.visualizar',
            'materiais.visualizar',
            'usuarios.visualizar',
          ]);
          if (denied != null) return denied;
          final courseId = int.tryParse(query['id'] ?? '');
          final course = courseId == null
              ? null
              : academic.findCourseById(courseId);
          if (course == null) {
            return notFoundError('Curso não encontrado.');
          }
          return <String, Object>{
            'state': 'ready',
            'courseName': course.name,
            'codeLabel': 'Código: ${course.code}',
            'description': <String>[
              course.modality,
              '${course.durationSemesters} semestres',
              if (course.departmentName != null) course.departmentName!,
              statusLabelPt(course.status),
            ].join(' - '),
            // Turmas do curso no mesmo escopo da tela classes:
            // enumerar courseId não lista turma sem vínculo.
            'items': scopedClasses(identity!.user, courseId: course.id)
                .map(
                  (cls) => <String, Object>{
                    'id': cls.id.toString(),
                    'name': cls.subjectName ?? cls.code,
                    'subtitle':
                        'Turma ${cls.code} - Professor: '
                        '${(cls.teacherNames ?? const []).join(', ')}',
                    'viewLabel': 'Ver turma ${cls.subjectName ?? cls.code}',
                  },
                )
                .toList(),
          };
        case 'classes':
          final denied = deniedUnless(request, ['turmas.visualizar']);
          if (denied != null) return denied;
          final courseId = int.tryParse(query['courseId'] ?? query['id'] ?? '');
          final subjectId = int.tryParse(query['subjectId'] ?? '');
          // Mesmo escopo de disciplinas: subjectId/courseId enumerado
          // (ou listagem sem filtro) só entrega turma com vínculo,
          // ou todas para supervisão.
          return listData(
            scopedClasses(
              identity!.user,
              courseId: courseId,
              subjectId: subjectId,
            ).map((cls) {
              final name = cls.subjectName ?? cls.code;
              final teachers = (cls.teacherNames ?? const []).join(', ');
              final schedule = cls.scheduleDescription ?? '';
              return <String, Object>{
                'id': cls.id.toString(),
                'name': name,
                'subtitle':
                    'Turma ${cls.code} - Professor: $teachers'
                    '${schedule.isEmpty ? '' : ' - $schedule'}',
                'enrollmentsLabel': 'Matrículas de $name',
              };
            }).toList(),
          );
        case 'enrollments':
          if (identity == null) return loginRequiredError();
          final classId = int.tryParse(query['id'] ?? '');
          final enrollments = identity.user.can('usuarios.visualizar')
              ? academic.listEnrollments(classId: classId)
              : academic.listEnrollments(
                  classId: classId,
                  studentUserId: identity.user.id,
                );
          return listData(
            enrollments.map((e) {
              final name = e.studentName ?? 'Aluno ${e.studentUserId}';
              return <String, Object>{
                'id': e.id.toString(),
                'title': name,
                'subtitle': 'Matrícula em ${dateLabel(e.enrolledAt)}',
                'statusLabel': statusLabelPt(e.status),
              };
            }).toList(),
          );
        case 'reviews':
          final denied = deniedUnless(request, ['revisoes.visualizar']);
          if (denied != null) return denied;
          final user = identity!.user;
          final canEvaluate = user.can('revisoes.avaliar');
          final canApprove = user.can('revisoes.aprovar');
          // Fila só para quem avalia: materiais PROCESSADO com
          // botão pré-composto (query estrita validada no cliente).
          final queueItems = !canEvaluate
              ? const <Map<String, Object>>[]
              : reviews.listQueue(limit: 200).map((q) {
                  // Status no subtítulo, não em trailing: texto
                  // longo no trailing estoura o tile a 200%.
                  final subtitle = <String>[
                    'Aguardando revisão',
                    if (q.subjectName != null) q.subjectName!,
                    if (q.teacherName != null) 'Professor: ${q.teacherName}',
                    'Processado em ${dateLabel(q.updatedAt)}',
                  ].join(' - ');
                  return <String, Object>{
                    'id': q.materialId.toString(),
                    'title': q.title,
                    'subtitle': subtitle,
                    'statusLabel': 'Aguardando revisão',
                    'startLabel': 'Iniciar revisão de ${q.title}',
                    'startEndpoint':
                        '/api/v1/reviews/iniciar'
                        '?materialVersionId=${q.materialVersionId}',
                    'materialId': q.materialId.toString(),
                    'compareLabel': 'Comparar versões de ${q.title}',
                    'compareState': user.can('materiais.visualizar')
                        ? 'ready'
                        : 'none',
                  };
                }).toList();
          // Em andamento: concluir com justificativa. Correção para
          // quem avalia a própria revisão; aprovar/reprovar só com
          // revisoes.aprovar (o servidor exige de novo no POST).
          // Revisão de versão superada por reprocessamento não
          // oferece conclusão normal: só o aviso e encerrar como
          // superada (sem publicar/reprovar; a versão nova volta
          // à fila). O servidor impõe o mesmo no POST.
          final activeReviews = reviews.list(
            status: 'EM_ANDAMENTO',
            limit: 200,
          );
          final activeItems = activeReviews.map((r) {
            final title = r.materialTitle ?? 'Material em revisão';
            final own = r.reviewerUserId == user.id;
            // decisionLabel alimenta a confirmação no cliente
            // (material + decisão + justificativa antes de
            // concluir); o endpoint segue sendo o alvo validado.
            Map<String, Object> action(
              String label,
              String status,
              String decisionLabel,
            ) => <String, Object>{
              'label': '$label $title',
              'decisionLabel': decisionLabel,
              'endpoint':
                  '/api/v1/reviews/concluir'
                  '?reviewId=${r.id}&status=$status',
            };
            return <String, Object>{
              'id': r.id.toString(),
              'title': title,
              'subtitle':
                  '${r.superseded ? 'Versão superada por reprocessamento' : 'Em revisão'}'
                  ' - Revisor: '
                  '${r.reviewerName ?? r.reviewerUserId} - '
                  'iniciada em ${dateLabel(r.createdAt)}',
              'statusLabel': r.superseded ? 'Revisão superada' : 'Em revisão',
              'supersededNotice': r.superseded
                  ? 'Atenção: este material foi reprocessado '
                        'durante a revisão e a versão revisada '
                        'foi superada. Aprovar, reprovar ou '
                        'solicitar correção nesta versão não '
                        'publica nem reprova o material. Encerre '
                        'esta revisão como superada para a '
                        'versão nova voltar à fila e ser '
                        'revisada.'
                  : '',
              'supersededNoticeState': r.superseded ? 'ready' : 'none',
              'materialId': '${r.materialId ?? ''}',
              'compareLabel': 'Comparar versões de $title',
              'compareState':
                  r.materialId != null && user.can('materiais.visualizar')
                  ? 'ready'
                  : 'none',
              'concludeActions': r.superseded
                  ? <Map<String, Object>>[
                      if (canEvaluate && (own || canApprove))
                        action(
                          'Encerrar revisão superada de',
                          'SUPERADA',
                          'encerrar como superada a revisão de',
                        ),
                    ]
                  : <Map<String, Object>>[
                      if (canEvaluate && canApprove)
                        action('Aprovar', 'APROVADO', 'aprovar e publicar'),
                      if (canEvaluate && canApprove)
                        action('Reprovar', 'REPROVADO', 'reprovar'),
                      if (canEvaluate && (own || canApprove))
                        action(
                          'Solicitar correção de',
                          'CORRECAO_SOLICITADA',
                          'solicitar correção de',
                        ),
                    ],
            };
          }).toList();
          // Histórico: concluídas (ativas já aparecem acima).
          final historyItems = reviews
              .list(limit: 200)
              .where((r) => r.status != ReviewStatus.emAndamento)
              .map((r) {
                final title = r.materialTitle ?? 'Material revisado';
                return <String, Object>{
                  'id': r.id.toString(),
                  'title': title,
                  'statusLabel': statusLabelPt(r.status.value),
                  'comment': r.generalNotes ?? '',
                  'createdLabel':
                      'Revisão de ${r.reviewerName ?? 'revisor'} em '
                      '${dateLabel(r.finishedAt ?? r.createdAt)}',
                };
              })
              .toList();
          final hasAny =
              queueItems.isNotEmpty ||
              activeItems.isNotEmpty ||
              historyItems.isNotEmpty;
          // Campo de justificativa só quando alguma revisão NÃO
          // superada tem conclusão normal PARA ESTE usuário:
          // visualizador (e avaliador sem ação nas revisões dos
          // outros) não vê campo que não pode usar, e encerrar
          // revisão superada dispensa justificativa.
          final canConclude = activeReviews.any(
            (r) =>
                !r.superseded &&
                canEvaluate &&
                (canApprove || r.reviewerUserId == user.id),
          );
          final hasAnyAction = activeItems.any(
            (item) => (item['concludeActions']! as List<Object?>).isNotEmpty,
          );
          // Sem nenhuma ação, texto honesto em vez de campo morto.
          // Visualizador já recebe o aviso de somente leitura no
          // lugar da fila; aqui é o avaliador cuja revisão em
          // andamento é de outro revisor.
          final concludeNotice =
              canEvaluate && activeItems.isNotEmpty && !hasAnyAction
              ? 'As revisões em andamento são de outro revisor e você '
                    'não tem permissão para aprovar ou reprovar, por '
                    'isso não há conclusão disponível para você.'
              : '';
          return <String, Object>{
            'state': hasAny ? 'ready' : 'empty',
            'queueState': queueItems.isEmpty ? 'empty' : 'ready',
            'queueItems': queueItems,
            'activeState': activeItems.isEmpty ? 'empty' : 'ready',
            'activeItems': activeItems,
            'historyState': historyItems.isEmpty ? 'empty' : 'ready',
            'items': historyItems,
            'canEvaluateState': canEvaluate ? 'ready' : 'none',
            'canConcludeState': canConclude ? 'ready' : 'none',
            'concludeNotice': concludeNotice,
            'concludeNoticeState': concludeNotice.isEmpty ? 'none' : 'ready',
            // Vazio honesto: para quem só visualiza, a fila está
            // oculta por permissão — dizer "não há materiais
            // aguardando" seria falso se a fila tiver itens.
            'emptyMessage': canEvaluate
                ? 'Não há materiais aguardando revisão nem revisões '
                      'registradas.'
                : 'Não há revisões em andamento nem concluídas para '
                      'visualizar. A fila de materiais aguardando '
                      'revisão só aparece para quem tem permissão '
                      'para avaliar.',
            'form': <String, Object>{'reviewNotes': ''},
          };
        case 'review_compare':
          final deniedCompare = deniedUnless(request, [
            'materiais.visualizar',
          ]);
          if (deniedCompare != null) return deniedCompare;
          final compareMaterialId = int.tryParse(query['id'] ?? '');
          if (compareMaterialId == null) {
            return notFoundError('Material não encontrado.');
          }
          final compareCheck = materials.checkScope(
            materialId: compareMaterialId,
            userId: identity!.user.id,
            users: users,
            requirePublished: identity.user.roles.contains('ALUNO'),
          );
          if (!compareCheck.allowed || compareCheck.material == null) {
            return compareCheck.reason == 'Material não encontrado'
                ? notFoundError('Material não encontrado.')
                : forbiddenError();
          }
          return await reviewCompareScreenData(compareCheck.material!, query);
        case 'admin_lbi_report':
          final deniedLbi = deniedUnless(request, ['auditoria.visualizar']);
          if (deniedLbi != null) return deniedLbi;
          return lbiReportScreenData();
        case 'certificates':
          if (identity == null) return loginRequiredError();
          if (!admin.hasPermission(identity.user.id, 'certificate_access')) {
            return forbiddenError();
          }
          return listData(
            certificates.listCertificates(limit: 200).map((c) {
              final title = c.materialTitle ?? 'Certificado ${c.id}';
              return <String, Object>{
                'id': c.id.toString(),
                'title': title,
                'subtitle': 'Emitido em ${dateLabel(c.issuedAt)}',
                'viewLabel': 'Ver $title',
              };
            }).toList(),
          );
        case 'certificate_detail':
          if (identity == null) return loginRequiredError();
          if (!admin.hasPermission(identity.user.id, 'certificate_access')) {
            return forbiddenError();
          }
          final certificateId = int.tryParse(query['id'] ?? '');
          final cert = certificateId == null
              ? null
              : certificates.findById(certificateId);
          if (cert == null) {
            return notFoundError('Certificado não encontrado.');
          }
          return <String, Object>{
            'state': 'ready',
            'certificateTitle': cert.materialTitle ?? 'Certificado ${cert.id}',
            'issuedLabel': 'Emitido em ${dateLabel(cert.issuedAt)}',
            'description': 'Status: ${statusLabelPt(cert.status)}',
          };
        case 'accessibility_requests':
          final denied = deniedUnless(request, [
            'solicitacoes.visualizar',
            'solicitacoes.criar',
            'solicitacoes.gerenciar',
          ]);
          if (denied != null) return denied;
          final user = identity!.user;
          final canManage = user.can('solicitacoes.gerenciar');
          // Gerenciar vê a fila inteira; os demais, só as próprias.
          final items = reqNotif
              .listRequests(
                requesterId: scopedRequesterId(user, null),
                limit: 200,
              )
              .map((r) {
                final title = r.materialTitle ?? 'Solicitação ${r.id}';
                final requester = r.requesterName;
                return <String, Object>{
                  'id': r.id.toString(),
                  'title': title,
                  'subtitle':
                      'Solicitado em ${dateLabel(r.createdAt)}'
                      '${canManage && requester != null ? ' por $requester' : ''}',
                  'statusLabel': statusLabelPt(r.status),
                  'statusActions': canManage
                      ? requestStatusActions(r, title)
                      : const <Map<String, Object>>[],
                };
              })
              .toList();
          final selectedMaterialId = int.tryParse(
            query['materialId'] ?? query['id'] ?? '',
          );
          // Pré-selecionado só dentro do escopo de solicitação
          // (sem publicação): título fora do escopo não vaza.
          final selectedMaterial = selectedMaterialId == null
              ? null
              : materials
                    .checkScope(
                      materialId: selectedMaterialId,
                      userId: user.id,
                      users: users,
                      requirePublished: false,
                    )
                    .material;
          final materialOptions =
              user.can('solicitacoes.criar') && user.can('materiais.visualizar')
              ? materials
                    .listScoped(
                      user: user,
                      limit: 50,
                      studentRequirePublished: false,
                    )
                    .map((m) {
                      final selected = m.id == selectedMaterial?.id;
                      return <String, Object>{
                        'id': m.id.toString(),
                        // Programmatic selected state for the picker
                        // (AccessibleListTile `selected`), mirrored in
                        // the visible label so it is never color-only.
                        'selected': selected,
                        'label': selected
                            ? '${m.title} (selecionado)'
                            : 'Selecionar ${m.title}',
                      };
                    })
                    .toList()
              : const <Map<String, Object>>[];
          return <String, Object>{
            'state': 'ready',
            'listState': items.isEmpty ? 'empty' : 'ready',
            'items': items,
            // Formulário só para quem pode criar; fila/botões de
            // status só para quem pode gerenciar.
            'canCreateState': user.can('solicitacoes.criar') ? 'ready' : 'none',
            'canManageState': canManage ? 'ready' : 'none',
            'heading': canManage
                ? 'Fila de solicitações de acessibilidade'
                : 'Solicitações enviadas',
            'emptyLabel': canManage
                ? 'A fila está vazia no momento.'
                : 'Você não possui solicitações de acessibilidade.',
            'selectedMaterialId': selectedMaterial?.id.toString() ?? '',
            'selectedMaterialState': selectedMaterial == null
                ? 'empty'
                : 'ready',
            'selectedMaterialLabel': selectedMaterial == null
                ? ''
                : 'Material selecionado: ${selectedMaterial.title} '
                      '(código ${selectedMaterial.id})',
            'materialOptions': materialOptions,
            'materialPickerState': materialOptions.isEmpty ? 'empty' : 'ready',
            'form': <String, Object>{
              'materialId': selectedMaterial?.id.toString() ?? '',
            },
          };
        case 'notifications':
          if (identity == null) return loginRequiredError();
          return listData(
            reqNotif
                .listNotifications(userId: identity.user.id, limit: 200)
                .map(
                  (n) => <String, Object>{
                    'id': n.id.toString(),
                    'title': n.title,
                    'message': n.isRead ? n.message : '${n.message} (não lida)',
                    'createdLabel': dateLabel(n.createdAt),
                    // MaterialIcons drafts (read) / email (unread).
                    'iconCode': n.isRead ? 57681 : 57534,
                    'iconColor': n.isRead ? 4288585374 : 4280391411,
                  },
                )
                .toList(),
          );
        case 'subjects':
          // Disciplinas fora do admin: permissão de visualizar +
          // escopo por vínculo (scopedSubjects). Só ativas na tela:
          // disciplina encerrada não é caminho de navegação do aluno
          // nem do professor (o catálogo completo, com status, segue
          // no REST para quem tem escopo de supervisão).
          final denied = deniedUnless(request, ['disciplinas.visualizar']);
          if (denied != null) return denied;
          return listData(
            scopedSubjects(identity!.user, status: 'ACTIVE')
                .map(
                  (subject) => <String, Object>{
                    'id': subject.id.toString(),
                    'name': subject.name,
                    'subtitle': <String>[
                      'Código: ${subject.code}',
                      if (subject.departmentName != null)
                        subject.departmentName!,
                      'Carga horária: ${subject.workloadHours} horas',
                      if (subject.description != null &&
                          subject.description!.trim().isNotEmpty)
                        subject.description!.trim(),
                    ].join(' - '),
                    'classesLabel': 'Ver turmas de ${subject.name}',
                  },
                )
                .toList(),
          );
        case 'forbidden':
        case 'not_found':
          // Telas dedicadas de erro: alcançáveis direto (link/deep
          // link) e como destino das recusas das outras telas. A
          // mensagem é a padrão da tela; authState decide a saída
          // oferecida (painel x entrar/início).
          return <String, Object>{
            'state': 'error',
            'errorKind': screenId,
            'errorAction': 'none',
            'authState': identity == null ? 'anonymous' : 'authenticated',
          };
        case 'admin_institutions':
          final denied = deniedUnless(request, ['instituicoes.gerenciar']);
          if (denied != null) return denied;
          return listData(
            screenRows(
              'SELECT * FROM institutions ORDER BY name LIMIT 200',
            ).map((i) {
              final status = rowActive(i) ? 'Ativa' : 'Inativa';
              return <String, Object>{
                'id': '${i['id']}',
                'name': '${i['name']}',
                'subtitle': 'Código: ${i['code']} - $status',
                'editLabel': 'Editar ${i['name']}',
              };
            }).toList(),
          );
        case 'admin_campuses':
          final denied = deniedUnless(request, ['campuses.gerenciar']);
          if (denied != null) return denied;
          final institutionId = int.tryParse(query['institutionId'] ?? '');
          return listData(
            screenRows(
              'SELECT * FROM campuses '
              '${institutionId == null ? '' : 'WHERE institution_id = ? '}'
              'ORDER BY name LIMIT 200',
              [?institutionId],
            ).map((c) {
              final status = rowActive(c) ? 'Ativo' : 'Inativo';
              final place = <String>[
                if (c['city'] != null) '${c['city']}',
                if (c['state'] != null) '${c['state']}',
              ].join('/');
              return <String, Object>{
                'id': '${c['id']}',
                'name': '${c['name']}',
                'subtitle': 'Código: ${c['code']} - $place - $status',
                'editLabel': 'Editar ${c['name']}',
              };
            }).toList(),
          );
        case 'admin_departments':
          final denied = deniedUnless(request, ['departamentos.gerenciar']);
          if (denied != null) return denied;
          final campusId = int.tryParse(query['campusId'] ?? '');
          return listData(
            screenRows(
              'SELECT * FROM departments '
              '${campusId == null ? '' : 'WHERE campus_id = ? '}'
              'ORDER BY name LIMIT 200',
              [?campusId],
            ).map((d) {
              final status = rowActive(d) ? 'Ativo' : 'Inativo';
              return <String, Object>{
                'id': '${d['id']}',
                'name': '${d['name']}',
                'subtitle': 'Código: ${d['code']} - $status',
                'editLabel': 'Editar ${d['name']}',
              };
            }).toList(),
          );
        case 'admin_academic_periods':
          final denied = deniedUnless(request, ['cursos.gerenciar']);
          if (denied != null) return denied;
          return listData(
            academic
                .listPeriods(
                  institutionId: int.tryParse(query['institutionId'] ?? ''),
                )
                .map((p) {
                  final status = p.isActive ? 'Ativo' : 'Inativo';
                  return <String, Object>{
                    'id': p.id.toString(),
                    'name': p.code,
                    'subtitle':
                        'Início: ${dateLabel(p.startDate)} - Fim: ${dateLabel(p.endDate)}',
                    'statusLabel': status,
                    'editLabel': 'Editar período ${p.code}',
                  };
                })
                .toList(),
          );
        case 'admin_roles':
          final denied = deniedUnless(request, ['usuarios.gerenciar']);
          if (denied != null) return denied;
          return listData(
            screenRows('SELECT * FROM roles ORDER BY name LIMIT 200').map((r) {
              final kind = r['is_system'] == 1 ? 'Do sistema' : 'Personalizada';
              return <String, Object>{
                'id': '${r['id']}',
                'name': '${r['name']}',
                'subtitle': 'Código: ${r['code']} - ${r['description'] ?? ''}',
                'statusLabel': kind,
                'editLabel': 'Editar ${r['name']}',
              };
            }).toList(),
          );
        case 'admin_permissions':
          final denied = deniedUnless(request, ['usuarios.gerenciar']);
          if (denied != null) return denied;
          final module = query['module'] ?? '';
          return listData(
            screenRows(
                  'SELECT * FROM permissions '
                  '${module.isEmpty ? '' : 'WHERE module = ? '}'
                  'ORDER BY module, code LIMIT 500',
                  [if (module.isNotEmpty) module],
                )
                .map(
                  (p) => <String, Object>{
                    'id': '${p['id']}',
                    'name': '${p['name']}',
                    'subtitle': 'Código: ${p['code']} - Módulo: ${p['module']}',
                  },
                )
                .toList(),
          );
        case 'admin_users':
          final denied = deniedUnless(request, ['usuarios.visualizar']);
          if (denied != null) return denied;
          return <String, Object>{
            ...listData(
              screenRows(
                    'SELECT id, name, email, status FROM users '
                    'ORDER BY name LIMIT 200',
                  )
                  .map(
                    (u) => <String, Object>{
                      'id': '${u['id']}',
                      'name': '${u['name']}',
                      'subtitle':
                          '${u['email']} - ${statusLabelPt(u['status'])}',
                      'editLabel': 'Editar ${u['name']}',
                      'rolesLabel': 'Funções de ${u['name']}',
                    },
                  )
                  .toList(),
            ),
            'createUserState': identity!.user.can('usuarios.criar')
                ? 'ready'
                : 'empty',
          };
        case 'admin_user_roles':
          final denied = deniedUnless(request, ['usuarios.visualizar']);
          if (denied != null) return denied;
          final targetUserId = int.tryParse(query['targetUserId'] ?? '');
          if (targetUserId == null) {
            return screenError(
              'Não foi possível identificar o usuário. '
              'Volte e abra as funções a partir da lista de usuários.',
              action: 'none',
            );
          }
          final target = screenRows(
            'SELECT id, name, email FROM users WHERE id = ?',
            [targetUserId],
          );
          if (target.isEmpty) {
            return notFoundError('Usuário não encontrado.');
          }
          final targetName = '${target.first['name']}';
          final targetEmail = '${target.first['email']}';
          final items =
              screenRows(
                'SELECT r.code, r.name FROM user_roles ur '
                'JOIN roles r ON r.id = ur.role_id WHERE ur.user_id = ? '
                'ORDER BY r.name',
                [targetUserId],
              ).map((row) {
                final code = '${row['code']}';
                final roleName = '${row['name']}';
                return <String, Object>{
                  'name': roleName,
                  'userName': targetName,
                  'subtitle': 'Função de $targetName - código: $code',
                  'removeLabel': 'Remover $roleName de $targetName',
                  'removeEndpoint':
                      '/api/v1/admin/user-roles/remove'
                      '?targetUserId=$targetUserId&roleCode=$code',
                };
              }).toList();
          return <String, Object>{
            'state': 'ready',
            'listState': items.isEmpty ? 'empty' : 'ready',
            'items': items,
            'targetUserName': targetName,
            'targetUserHeading': 'Funções de $targetName',
            'targetUserLabel': 'Usuário: $targetName ($targetEmail)',
            'emptyRolesLabel': '$targetName não possui funções atribuídas.',
            'addRoleHeading': 'Adicionar função a $targetName',
            'addRoleLabel': 'Adicionar a função selecionada a $targetName',
            'roleOptions': roleOptions(),
            'form': <String, Object>{
              'targetUserId': targetUserId.toString(),
              'roleCode': '',
            },
          };
        case 'admin_audit_logs':
          final denied = deniedUnless(request, ['auditoria.visualizar']);
          if (denied != null) return denied;
          final limit = int.tryParse(query['limit'] ?? '') ?? 100;
          final offset = int.tryParse(query['offset'] ?? '') ?? 0;
          final logs = audit.list(limit: limit, offset: offset);
          return listData(
            List<Map<String, Object>>.generate(logs.length, (index) {
              final log = logs[index];
              final who =
                  (log['userName'] as String?)?.trim().isNotEmpty == true
                  ? log['userName']
                  : 'Sistema';
              final when = DateTime.tryParse('${log['createdAt'] ?? ''}');
              final details = auditDetailsPt(log['details']);
              return <String, Object>{
                'id': '${log['id'] ?? ''}',
                'title': '$who — ${auditActionPt(log['action'])}',
                'subtitle': <String>[
                  if (when != null) dateTimeLabel(when),
                  if (details.isNotEmpty) details,
                ].join(' - '),
              };
            }),
          );
        case 'admin_processing_jobs':
          final denied = deniedUnless(request, ['processing_jobs.gerenciar']);
          if (denied != null) return denied;
          return listData(
            monitoring.listRecentJobs(limit: 200).map((job) {
              final external = job['external_job_id'] ?? job['id'] ?? '';
              return <String, Object>{
                'id': '${job['id'] ?? ''}',
                'title': 'Processamento $external',
                'subtitle':
                    'Versão do material: ${job['material_version_id'] ?? ''}',
                'statusLabel': statusLabelPt(job['status']),
              };
            }).toList(),
          );
        case 'admin_backups':
          final denied = deniedUnless(request, ['backups.gerenciar']);
          if (denied != null) return denied;
          final items = monitoring
              .listBackups(limit: 200)
              .map(
                (b) => <String, Object>{
                  'id': b.id.toString(),
                  'title': b.filename,
                  'subtitle':
                      'Tamanho: ${b.sizeHuman} - ${dateLabel(b.createdAt)}',
                  'downloadLabel': 'Baixar backup ${b.filename}',
                  'downloadUrl': '/api/v1/admin/backups/${b.id}/download',
                },
              )
              .toList();
          return <String, Object>{
            'state': 'ready',
            'listState': items.isEmpty ? 'empty' : 'ready',
            'items': items,
          };
        case 'admin_system_config':
          final denied = deniedUnless(request, ['configuracoes.gerenciar']);
          if (denied != null) return denied;
          final config = <String, String>{
            for (final entry in monitoring.listConfig()) entry.key: entry.value,
          };
          return <String, Object>{
            'state': 'ready',
            'versionLabel':
                'Versão do Sistema: ${config['version'] ?? '1.0.0'}',
            'environmentLabel':
                'Ambiente: ${statusLabelPt(config['environment'] ?? 'production')}',
            'debugLabel':
                'Modo de depuração: ${config['debug'] == 'true' ? 'Sim' : 'Não'}',
            'form': <String, Object>{
              'botAcessWebhookUrl': config['botAcessWebhookUrl'] ?? '',
              'sduiBaseUrl': config['sduiBaseUrl'] ?? '',
            },
          };
        case 'admin_institutions_form':
          final denied = deniedUnless(request, ['instituicoes.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) return const <String, Object>{};
          final rows = screenRows('SELECT * FROM institutions WHERE id = ?', [
            id,
          ]);
          if (rows.isEmpty) {
            return notFoundError('Instituição não encontrada.');
          }
          final institution = rows.first;
          return <String, Object>{
            'state': 'ready',
            'form': <String, Object>{
              'code': '${institution['code']}',
              'name': '${institution['name']}',
              'isActive': rowActive(institution),
            },
          };
        case 'admin_campuses_form':
          final denied = deniedUnless(request, ['campuses.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) {
            final preset = namedValue('institutions', query['institutionId']);
            return <String, Object>{
              'institutionOptions': namedOptions('institutions'),
              if (preset != null)
                'form': <String, Object>{'institutionName': preset},
            };
          }
          final rows = screenRows('SELECT * FROM campuses WHERE id = ?', [id]);
          if (rows.isEmpty) {
            return notFoundError('Campus não encontrado.');
          }
          final campus = rows.first;
          return <String, Object>{
            'state': 'ready',
            'institutionOptions': namedOptions('institutions'),
            'form': <String, Object>{
              'institutionId': '${campus['institution_id']}',
              'institutionName':
                  namedValue('institutions', campus['institution_id']) ?? '',
              'code': '${campus['code']}',
              'name': '${campus['name']}',
              'city': '${campus['city'] ?? ''}',
              'state': '${campus['state'] ?? ''}',
              'isActive': rowActive(campus),
            },
          };
        case 'admin_departments_form':
          final denied = deniedUnless(request, ['departamentos.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) {
            final preset = namedValue('campuses', query['campusId']);
            return <String, Object>{
              'campusOptions': namedOptions('campuses'),
              if (preset != null)
                'form': <String, Object>{'campusName': preset},
            };
          }
          final rows = screenRows('SELECT * FROM departments WHERE id = ?', [
            id,
          ]);
          if (rows.isEmpty) {
            return notFoundError('Departamento não encontrado.');
          }
          final department = rows.first;
          return <String, Object>{
            'state': 'ready',
            'campusOptions': namedOptions('campuses'),
            'form': <String, Object>{
              'campusId': '${department['campus_id']}',
              'campusName':
                  namedValue('campuses', department['campus_id']) ?? '',
              'code': '${department['code']}',
              'name': '${department['name']}',
              'isActive': rowActive(department),
            },
          };
        case 'admin_academic_periods_form':
          final denied = deniedUnless(request, ['cursos.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) {
            final preset = namedValue('institutions', query['institutionId']);
            return <String, Object>{
              'institutionOptions': namedOptions('institutions'),
              if (preset != null)
                'form': <String, Object>{'institutionName': preset},
            };
          }
          final period = academic.findPeriodById(id);
          if (period == null) {
            return notFoundError('Período acadêmico não encontrado.');
          }
          return <String, Object>{
            'state': 'ready',
            'institutionOptions': namedOptions('institutions'),
            'form': <String, Object>{
              'institutionId': period.institutionId.toString(),
              'institutionName':
                  namedValue('institutions', period.institutionId) ?? '',
              'code': period.code,
              'startDate': dateLabel(period.startDate),
              'endDate': dateLabel(period.endDate),
              'isActive': period.isActive,
            },
          };
        case 'admin_roles_form':
          final denied = deniedUnless(request, ['usuarios.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) return const <String, Object>{};
          final rows = screenRows('SELECT * FROM roles WHERE id = ?', [id]);
          if (rows.isEmpty) {
            return notFoundError('Função não encontrada.');
          }
          final role = rows.first;
          return <String, Object>{
            'state': 'ready',
            'form': <String, Object>{
              'code': '${role['code']}',
              'name': '${role['name']}',
              'description': '${role['description'] ?? ''}',
              'isSystem': role['is_system'] == 1,
            },
          };
        case 'admin_users_form':
          final editing = (query['id'] ?? '').isNotEmpty;
          final denied = deniedUnless(request, [
            editing ? 'usuarios.editar' : 'usuarios.criar',
          ]);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) {
            return <String, Object>{'roleOptions': roleOptions()};
          }
          final rows = screenRows(
            'SELECT id, name, email, status FROM users WHERE id = ?',
            [id],
          );
          if (rows.isEmpty) {
            return notFoundError('Usuário não encontrado.');
          }
          final user = rows.first;
          final roleCodes = screenRows(
            'SELECT r.code FROM user_roles ur '
            'JOIN roles r ON r.id = ur.role_id WHERE ur.user_id = ? '
            'ORDER BY r.name',
            [id],
          ).map((row) => '${row['code']}').join(', ');
          return <String, Object>{
            'state': 'ready',
            'roleOptions': roleOptions(),
            'form': <String, Object>{
              'name': '${user['name']}',
              'email': '${user['email']}',
              'status': statusLabelPt(user['status']),
              'roleCodes': roleCodes,
            },
          };
        default:
          return const <String, Object>{};
      }
    } catch (_) {
      return screenError('Erro interno ao carregar a tela.');
    }
  }
}
