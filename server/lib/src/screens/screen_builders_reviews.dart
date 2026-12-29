part of 'screen_builders.dart';

// Telas de revisão, certificados, solicitações e notificações.
// Etapa 12: extraído de screen_builders.dart sem mudar comportamento;
// os builders eram métodos estáticos de ScreenBuilders e viraram
// funções privadas da mesma biblioteca (part).

RfwScreenPayload _buildReviewsScreen(Map<String, Object> data) {
  return RfwScreenPayload(
    screenId: 'reviews',
    title: 'Revisões',
    initialData: _merge(<String, Object>{
      'state': 'empty',
      'errorMessage': '',
      'errorAction': 'retry',
      'queueState': 'empty',
      'queueItems': <Map<String, Object>>[],
      'activeState': 'empty',
      'activeItems': <Map<String, Object>>[],
      'historyState': 'empty',
      'items': <Map<String, Object>>[],
      'canEvaluateState': 'none',
      'canConcludeState': 'none',
      'concludeNotice': '',
      'concludeNoticeState': 'none',
      // Padrão honesto para quem só visualiza (canEvaluateState
      // none): a fila está oculta por permissão, não vazia.
      'emptyMessage':
          'Não há revisões em andamento nem concluídas para '
          'visualizar. A fila de materiais aguardando revisão só '
          'aparece para quem tem permissão para avaliar.',
      'form': <String, Object>{'reviewNotes': ''},
    }, data),
    rfwtxt:
        '''
$_importsForms
widget root = switch data.state {
  "error": errorState(),
  "empty": emptyState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar revisões')}
widget emptyState = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(text: "Nenhuma revisão", level: 2),
    SizedBox(height: 16.0),
    Text(text: data.emptyMessage),
    SizedBox(height: 24.0),
    OutlinedButton(
      onPressed: event "navigate" { screenId: "dashboard", discardForm: true },
      child: Text(text: "Voltar ao Painel"),
    ),
  ],
);
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    switch data.canEvaluateState {
      "ready": Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Materiais aguardando revisão", level: 2),
          SizedBox(height: 8.0),
          Text(text: "Materiais já processados, prontos para o revisor iniciar a revisão."),
          SizedBox(height: 16.0),
          switch data.queueState {
            "empty": Text(text: "Nenhum material processado aguardando revisão no momento."),
            default: Column(
              crossAxisAlignment: "start",
              children: [
                ...for item in data.queueItems: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Column(
                crossAxisAlignment: "start",
                children: [
                  AccessibleButton(
                    label: item.startLabel,
                    headingLevel: 3,
                    isLoading: data.isSubmitting,
                    busyKey: item.startEndpoint,
                    onPressed: event "submit" { endpoint: item.startEndpoint, busyKey: item.startEndpoint },
                  ),
                  SizedBox(height: 8.0),
                  Text(text: item.subtitle),
                  switch item.compareState {
                    "ready": Padding(
                      padding: [0.0, 12.0, 0.0, 0.0],
                      child: OutlinedButton(
                        onPressed: event "navigate" {
                          screenId: "review_compare",
                          id: item.materialId
                        },
                        child: Text(text: item.compareLabel),
                      ),
                    ),
                    default: SizedBox(height: 0.0),
                  },
                ],
              ),
            ),
          ),
            ],
          ),
          },
        ],
      ),
      default: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Revisões", level: 2),
          SizedBox(height: 8.0),
          Text(text: "Você está no modo somente leitura: pode acompanhar as revisões em andamento e concluídas, mas a fila de materiais aguardando revisão, iniciar e concluir revisões exigem permissão para avaliar."),
        ],
      ),
    },
    SizedBox(height: 24.0),
    SemanticHeader(text: "Revisões em andamento", level: 2),
    SizedBox(height: 16.0),
    switch data.activeState {
      "empty": Text(text: "Nenhuma revisão em andamento."),
      default: Column(
        crossAxisAlignment: "start",
        children: [
          switch data.canConcludeState {
            "ready": Column(
              crossAxisAlignment: "start",
              children: [
                AccessibleTextField(
                  label: "Justificativa da conclusão",
                  required: true,
                  hint: "Obrigatória para aprovar, reprovar ou solicitar correção. Ex.: descrições conferidas e texto acessível.",
                  maxLines: 3,
                  initialValue: data.form.reviewNotes,
                  onChanged: event "fieldChanged" { key: "reviewNotes" },
                ),
                SizedBox(height: 16.0),
              ],
            ),
            default: switch data.concludeNoticeState {
              "ready": Column(
                crossAxisAlignment: "start",
                children: [
                  Text(text: data.concludeNotice),
                  SizedBox(height: 16.0),
                ],
              ),
              default: SizedBox(height: 0.0),
            },
          },
          ...for item in data.activeItems: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Column(
                crossAxisAlignment: "start",
                children: [
                  AccessibleListTile(
                    title: item.title,
                    subtitle: item.subtitle,
                  ),
                  switch item.supersededNoticeState {
                    "ready": Padding(
                      padding: [0.0, 12.0, 0.0, 0.0],
                      child: Text(text: item.supersededNotice),
                    ),
                    default: SizedBox(height: 0.0),
                  },
                  switch item.compareState {
                    "ready": Padding(
                      padding: [0.0, 12.0, 0.0, 0.0],
                      child: OutlinedButton(
                        onPressed: event "navigate" {
                          screenId: "review_compare",
                          id: item.materialId
                        },
                        child: Text(text: item.compareLabel),
                      ),
                    ),
                    default: SizedBox(height: 0.0),
                  },
                  ...for action in item.concludeActions: Padding(
                    padding: [0.0, 12.0, 0.0, 0.0],
                    child: AccessibleButton(
                      label: action.label,
                      isLoading: data.isSubmitting,
                      busyKey: action.endpoint,
                      onPressed: event "submit" {
                        busyKey: action.endpoint,
                        endpoint: action.endpoint,
                        materialTitle: item.title,
                        decisionLabel: action.decisionLabel
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    },
    SizedBox(height: 24.0),
    SemanticHeader(text: "Revisões concluídas", level: 2),
    SizedBox(height: 16.0),
    switch data.historyState {
      "empty": Text(text: "Nenhuma revisão concluída ainda."),
      default: Column(
        crossAxisAlignment: "start",
        children: [
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 16.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            SemanticHeader(text: item.title, level: 3),
            SizedBox(height: 4.0),
            Text(
              text: item.statusLabel,
              style: { fontWeight: "w600" },
            ),
            SizedBox(height: 8.0),
            Text(text: item.comment),
            SizedBox(height: 8.0),
            Text(
              text: item.createdLabel,
              style: { fontSize: 12.0 },
            ),
          ],
        ),
      ),
    ),
        ],
      ),
    },
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "back" {},
      child: Text(text: "Voltar"),
    ),
  ],
);
''',
  );
}

RfwScreenPayload _buildCertificatesScreen(Map<String, Object> data) {
  return RfwScreenPayload(
    screenId: 'certificates',
    title: 'Certificados',
    initialData: _merge(<String, Object>{
      'state': 'empty',
      'errorMessage': '',
      'errorAction': 'retry',
      'items': <Map<String, Object>>[],
    }, data),
    rfwtxt:
        '''
$_imports
widget root = switch data.state {
  "error": errorState(),
  "empty": emptyState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar certificados')}
${_emptyState('Nenhum certificado', 'Você não possui certificados emitidos.', actionScreen: 'dashboard', actionLabel: 'Voltar ao Painel')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Certificados emitidos para você", level: 2),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "certificate_detail",
                id: item.id
              },
              child: Text(text: item.viewLabel),
            ),
            SizedBox(height: 8.0),
            Text(text: item.subtitle),
          ],
        ),
      ),
    ),
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "back" {},
      child: Text(text: "Voltar"),
    ),
  ],
);
''',
  );
}

RfwScreenPayload _buildCertificateDetailScreen(
  Map<String, String> queryParams,
  Map<String, Object> data,
) {
  final certificateId = queryParams['id'] ?? '';

  return RfwScreenPayload(
    screenId: 'certificate_detail',
    title: 'Detalhes do Certificado',
    initialData: _merge(<String, Object>{
      'certificateId': certificateId,
      'state': 'error',
      'errorMessage': 'Certificado não encontrado.',
      'errorAction': 'none',
      'certificateTitle': 'Sem nome',
      'issuedLabel': '',
      'description': '',
    }, data),
    rfwtxt:
        '''
$_imports
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar certificado')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(
      text: data.certificateTitle,
      level: 2,
    ),
    SizedBox(height: 8.0),
    Text(text: data.issuedLabel),
    SizedBox(height: 16.0),
    Text(text: data.description),
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "navigate" { screenId: "certificates", discardForm: true },
      child: Text(text: "Voltar aos certificados"),
    ),
  ],
);
''',
  );
}

RfwScreenPayload _buildAccessibilityRequestsScreen(
  Map<String, String> queryParams,
  Map<String, Object> data,
) {
  final materialId = queryParams['materialId'] ?? queryParams['id'] ?? '';

  return RfwScreenPayload(
    screenId: 'accessibility_requests',
    title: 'Solicitações de Acessibilidade',
    initialData: _merge(<String, Object>{
      'state': 'ready',
      'listState': 'empty',
      'errorMessage': '',
      'errorAction': 'retry',
      'items': <Map<String, Object>>[],
      // Material the request is about: pre-filled (and visible in
      // the form) when arriving from a material, otherwise chosen
      // from the picker buttons or typed by code below.
      'selectedMaterialId': materialId,
      'selectedMaterialState': materialId.isEmpty ? 'empty' : 'ready',
      'selectedMaterialLabel': materialId.isEmpty
          ? ''
          : 'Material selecionado: código $materialId',
      'materialOptions': <Map<String, Object>>[],
      'materialPickerState': 'empty',
      // Sem permissão conhecida, nada de formulário nem de fila:
      // a rota liga cada estado conforme criar/gerenciar.
      'canCreateState': 'none',
      'canManageState': 'none',
      'heading': 'Solicitações enviadas',
      'emptyLabel': 'Você não possui solicitações de acessibilidade.',
      'form': <String, Object>{
        'materialId': materialId,
        'type': '',
        'description': '',
      },
    }, data),
    rfwtxt:
        '''
$_importsForms
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar solicitações')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.heading, level: 2),
    SizedBox(height: 16.0),
    switch data.listState {
      "empty": Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Nenhuma solicitação", level: 3),
          SizedBox(height: 8.0),
          Text(text: data.emptyLabel),
        ],
      ),
      default: Column(
        crossAxisAlignment: "start",
        children: [
          ...for item in data.items: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Column(
                crossAxisAlignment: "start",
                children: [
                  AccessibleListTile(
                    title: item.title,
                    subtitle: item.subtitle,
                    trailing: Text(
                      text: item.statusLabel,
                      style: { fontWeight: "w600" },
                    ),
                  ),
                  // Botões de status: a rota só manda ações para
                  // quem pode gerenciar (fila do revisor/gestor).
                  ...for action in item.statusActions: Padding(
                    padding: [0.0, 12.0, 0.0, 0.0],
                    child: AccessibleButton(
                      label: action.label,
                      variant: "outlined",
                      isLoading: data.isSubmitting,
                      busyKey: action.endpoint,
                      onPressed: event "submit" { endpoint: action.endpoint, busyKey: action.endpoint },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    },
    switch data.canCreateState {
      "ready": Padding(
        padding: [0.0, 24.0, 0.0, 0.0],
        child: AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Nova Solicitação", level: 3),
          SizedBox(height: 16.0),
          switch data.selectedMaterialState {
            "ready": Column(
              crossAxisAlignment: "start",
              children: [
                AccessibleText(
                  text: data.selectedMaterialLabel,
                  liveRegion: true,
                  style: { fontWeight: "w600" },
                ),
                SizedBox(height: 12.0),
              ],
            ),
            default: SizedBox(height: 0.0),
          },
          switch data.materialPickerState {
            "ready": Column(
              crossAxisAlignment: "start",
              children: [
                SemanticHeader(text: "Escolher o material", level: 4),
                SizedBox(height: 8.0),
                Text(text: "Toque em um material para selecioná-lo, ou informe o código dele no campo abaixo."),
                SizedBox(height: 12.0),
                ...for option in data.materialOptions: Padding(
                  padding: [0.0, 0.0, 0.0, 12.0],
                  child: AccessibleListTile(
                    title: option.label,
                    selected: option.selected,
                    onTap: event "navigate" {
                      screenId: "accessibility_requests",
                      materialId: option.id
                    },
                  ),
                ),
              ],
            ),
            default: SizedBox(height: 0.0),
          },
          AccessibleTextField(
            label: "Código do material",
            required: true,
            kind: "integer",
            hint: "Código numérico do material. Ex.: 42. Ao abrir a solicitação a partir de um material, já vem preenchido.",
            initialValue: data.form.materialId,
            onChanged: event "fieldChanged" { key: "materialId" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Tipo de Acessibilidade",
            required: true,
            hint: "Ex.: Leitor de tela, Alto contraste, Legendas",
            initialValue: data.form.type,
            onChanged: event "fieldChanged" { key: "type" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Descrição",
            required: true,
            hint: "Descreva sua necessidade",
            maxLines: 3,
            initialValue: data.form.description,
            onChanged: event "fieldChanged" { key: "description" },
          ),
          SizedBox(height: 16.0),
              AccessibleButton(
                label: "Enviar Solicitação",
                isLoading: data.isSubmitting,
                busyKey: "/api/v1/accessibility-requests",
                onPressed: event "submit" { endpoint: "/api/v1/accessibility-requests", busyKey: "/api/v1/accessibility-requests" },
              ),
            ],
          ),
        ),
      ),
      default: SizedBox(height: 0.0),
    },
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "back" {},
      child: Text(text: "Voltar"),
    ),
  ],
);
''',
  );
}

RfwScreenPayload _buildNotificationsScreen(Map<String, Object> data) {
  return RfwScreenPayload(
    screenId: 'notifications',
    title: 'Notificações',
    initialData: _merge(<String, Object>{
      'state': 'empty',
      'errorMessage': '',
      'errorAction': 'retry',
      'items': <Map<String, Object>>[],
    }, data),
    rfwtxt:
        '''
$_imports
widget root = switch data.state {
  "error": errorState(),
  "empty": emptyState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar notificações')}
${_emptyState('Nenhuma notificação', 'Você não possui notificações no momento.', actionScreen: 'dashboard', actionLabel: 'Voltar ao Painel')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Avisos para você", level: 2),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: AccessibleListTile(
          leading: Icon(
            icon: item.iconCode,
            fontFamily: "MaterialIcons",
            color: item.iconColor,
          ),
          title: item.title,
          subtitle: item.message,
          headingLevel: 3,
          trailing: Text(
            text: item.createdLabel,
            style: { fontSize: 12.0 },
          ),
        ),
      ),
    ),
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "back" {},
      child: Text(text: "Voltar"),
    ),
  ],
);
''',
  );
}

/// Comparação de versões para revisão (etapa 13): o diff real da
/// etapa 11 (`MaterialDiffService`) em tela, não só no REST.
/// Resumo falado primeiro (quantas linhas entraram/saíram),
/// metadados alterados e cada linha adicionada/removida nomeando
/// versão e número da linha — sinal +/− sozinho não diz nada para
/// quem ouve. Versão binária sem texto declara isso; comparação
/// idêntica também. Os botões de outra comparação nomeiam as duas
/// versões e marcam a atual no rótulo.
RfwScreenPayload _buildReviewCompareScreen(
  Map<String, String> queryParams,
  Map<String, Object> data,
) {
  final materialId = queryParams['id'] ?? '';
  return RfwScreenPayload(
    screenId: 'review_compare',
    title: 'Comparar versões',
    initialData: _merge(<String, Object>{
      'materialId': materialId,
      'state': 'error',
      'errorMessage': 'Material não encontrado.',
      'errorAction': 'none',
      'heading': 'Comparar versões do material',
      'summaryLabel': '',
      'metadataState': 'empty',
      'metadataItems': <Map<String, Object>>[],
      'metadataEmptyLabel': 'Nenhum metadado mudou entre as versões.',
      'changesState': 'empty',
      'changeItems': <Map<String, Object>>[],
      'changesEmptyLabel': '',
      'changesNotice': '',
      'changesNoticeState': 'none',
      'optionsState': 'empty',
      'compareOptions': <Map<String, Object>>[],
    }, data),
    rfwtxt:
        '''
$_importsForms
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao comparar versões')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.heading, level: 2),
    SizedBox(height: 8.0),
    Text(text: data.summaryLabel),
    SizedBox(height: 24.0),
    SemanticHeader(text: "Metadados alterados", level: 3),
    SizedBox(height: 8.0),
    switch data.metadataState {
      "ready": Column(
        crossAxisAlignment: "start",
        children: [
          ...for item in data.metadataItems: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Text(text: item.label),
            ),
          ),
        ],
      ),
      default: Text(text: data.metadataEmptyLabel),
    },
    SizedBox(height: 24.0),
    SemanticHeader(text: "Linhas alteradas", level: 3),
    SizedBox(height: 8.0),
    switch data.changesState {
      "ready": Column(
        crossAxisAlignment: "start",
        children: [
          ...for item in data.changeItems: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Column(
                crossAxisAlignment: "start",
                children: [
                  SemanticHeader(text: item.heading, level: 4),
                  SizedBox(height: 4.0),
                  Text(text: item.text),
                ],
              ),
            ),
          ),
          switch data.changesNoticeState {
            "ready": Text(text: data.changesNotice),
            default: SizedBox(height: 0.0),
          },
        ],
      ),
      default: Text(text: data.changesEmptyLabel),
    },
    switch data.optionsState {
      "ready": Padding(
        padding: [0.0, 24.0, 0.0, 0.0],
        child: Column(
          crossAxisAlignment: "start",
          children: [
            SemanticHeader(text: "Comparar com outra versão", level: 3),
            SizedBox(height: 12.0),
            ...for option in data.compareOptions: Padding(
              padding: [0.0, 0.0, 0.0, 12.0],
              child: OutlinedButton(
                onPressed: event "navigate" {
                  screenId: "review_compare",
                  id: data.materialId,
                  v1: option.v1,
                  v2: option.v2
                },
                child: Text(text: option.label),
              ),
            ),
          ],
        ),
      ),
      default: SizedBox(height: 0.0),
    },
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "back" {},
      child: Text(text: "Voltar"),
    ),
  ],
);
''',
  );
}
