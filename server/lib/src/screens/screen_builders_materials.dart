part of 'screen_builders.dart';

// Telas de materiais e do player TTS.
// Etapa 12: extraído de screen_builders.dart sem mudar comportamento;
// os builders eram métodos estáticos de ScreenBuilders e viraram
// funções privadas da mesma biblioteca (part).

RfwScreenPayload _buildTtsPlayerScreen(
  Map<String, String> queryParams,
  Map<String, Object> data,
) {
  final materialId = queryParams['id'] ?? '';

  return RfwScreenPayload(
    screenId: 'tts_player',
    title: 'Ouvir material',
    initialData: _merge(<String, Object>{
      'materialId': materialId,
      // Without route data there is nothing to play: error state with
      // a way back, never an empty heading or a dead play button.
      'state': 'error',
      'errorMessage':
          'Não foi possível carregar o áudio deste material. '
          'Volte e tente abrir o material novamente.',
      'errorAction': 'none',
      'materialTitle': 'Material sem título',
      'materialText': '',
      'materialBlocks': <Object>[],
    }, data),
    rfwtxt:
        '''
$_importsForms
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Áudio indisponível')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.materialTitle, level: 2),
    SizedBox(height: 16.0),
    AccessibleLongText(
      blocks: data.materialBlocks,
      text: data.materialText,
      title: data.materialTitle,
    ),
    SizedBox(height: 24.0),
    AccessibleButton(
      label: "Ouvir o texto do material",
      isLoading: data.isGeneratingAudio,
      busyKey: "tts:material",
      onPressed: event "tts" { text: data.materialText, busyKey: "tts:material" },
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

// ---------------------------------------------------------------------
// User screens. Data is resolved by the route layer and injected via
// initialData; see the contract documented on the class.
// ---------------------------------------------------------------------

RfwScreenPayload _buildMaterialsScreen(Map<String, Object> data) {
  return RfwScreenPayload(
    screenId: 'materials',
    title: 'Materiais Acadêmicos',
    initialData: _merge(<String, Object>{
      'state': 'empty',
      'errorMessage': '',
      'errorAction': 'retry',
      'items': <Map<String, Object>>[],
      'canUploadState': 'none',
      'canRequestState': 'none',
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

${_errorState('Erro ao carregar materiais')}
widget emptyState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Nenhum material disponível", level: 2),
    SizedBox(height: 8.0),
    Text(text: "Nenhum material acadêmico cadastrado no momento."),
    switch data.canUploadState {
      "ready": Padding(
        padding: [0.0, 24.0, 0.0, 0.0],
        child: ElevatedButton(
          onPressed: event "uploadMaterial" {},
          child: Text(text: "Enviar material"),
        ),
      ),
      default: SizedBox(height: 0.0),
    },
    SizedBox(height: 12.0),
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
    SemanticHeader(text: "Materiais disponíveis para estudo", level: 2),
    switch data.canUploadState {
      "ready": Padding(
        padding: [0.0, 16.0, 0.0, 0.0],
        child: ElevatedButton(
          onPressed: event "uploadMaterial" {},
          child: Text(text: "Enviar material"),
        ),
      ),
      default: SizedBox(height: 0.0),
    },
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 16.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            AccessibleButton(
              label: item.openLabel,
              headingLevel: 3,
              onPressed: event "navigate" {
                screenId: "material_detail",
                id: item.id
              },
            ),
            SizedBox(height: 8.0),
            Text(text: item.description),
            SizedBox(height: 12.0),
            Text(
              text: item.subjectLabel,
              style: { fontWeight: "w600" },
            ),
            SizedBox(height: 4.0),
            Text(text: item.metaLabel),
            SizedBox(height: 12.0),
            switch item.listenState {
              "ready": OutlinedButton(
                onPressed: event "navigate" {
                  screenId: "tts_player",
                  id: item.id
                },
                child: Text(text: item.listenLabel),
              ),
              default: SizedBox(height: 0.0),
            },
            switch data.canRequestState {
              "ready": Padding(
                padding: [0.0, 12.0, 0.0, 0.0],
                child: OutlinedButton(
                  onPressed: event "navigate" {
                    screenId: "accessibility_requests",
                    materialId: item.id
                  },
                  child: Text(text: item.requestLabel),
                ),
              ),
              default: SizedBox(height: 0.0),
            },
            switch item.downloadState {
              "ready": Padding(
                padding: [0.0, 12.0, 0.0, 0.0],
                child: AccessibleButton(
                  label: item.downloadLabel,
                  isLoading: data.isDownloading,
                  busyKey: item.downloadUrl,
                  onPressed: event "download" {
                    busyKey: item.downloadUrl,
                    url: item.downloadUrl,
                    filename: item.downloadFilename
                  },
                ),
              ),
              default: SizedBox(height: 0.0),
            },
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

RfwScreenPayload _buildMaterialDetailScreen(
  Map<String, String> queryParams,
  Map<String, Object> data,
) {
  final materialId = queryParams['id'] ?? '';

  return RfwScreenPayload(
    screenId: 'material_detail',
    title: 'Detalhes do Material',
    initialData: _merge(<String, Object>{
      'materialId': materialId,
      'state': 'error',
      'errorMessage': 'Material não encontrado.',
      'errorAction': 'none',
      'materialTitle': 'Sem título',
      'subjectLabel': '',
      'description': '',
      'downloadOptions': <Map<String, Object>>[],
      'downloadState': 'none',
      'listenState': 'none',
      'statusMessage': '',
      'canRequestState': 'none',
      // Detalhe rico (etapa 13): audiodescrição e matemática
      // verbalizada da versão processada, compostas pela rota.
      // Sem dados da rota, o vazio honesto é "ainda não
      // processado" — nunca lista vazia sem explicação.
      'images': <Map<String, Object>>[],
      'imagesState': 'empty',
      'imagesNotice': '',
      'imagesNoticeState': 'none',
      'imagesEmptyLabel':
          'As descrições das imagens aparecem aqui depois do '
          'processamento deste material.',
      'formulas': <Map<String, Object>>[],
      'formulasState': 'empty',
      'formulasNotice': '',
      'formulasNoticeState': 'none',
      'formulasEmptyLabel':
          'As fórmulas verbalizadas aparecem aqui depois do '
          'processamento deste material.',
      'compareState': 'none',
      'compareLabel': '',
    }, data),
    rfwtxt:
        '''
$_importsForms
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar material')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(
      text: data.materialTitle,
      level: 2,
    ),
    SizedBox(height: 8.0),
    Text(
      text: data.subjectLabel,
      style: { fontWeight: "w600" },
    ),
    SizedBox(height: 16.0),
    Text(text: data.description),
    SizedBox(height: 24.0),
    switch data.listenState {
      "ready": ElevatedButton(
        onPressed: event "navigate" { screenId: "tts_player", id: data.materialId },
        child: Text(text: "Ouvir este material"),
      ),
      default: SizedBox(height: 0.0),
    },
    SizedBox(height: 24.0),
    SemanticHeader(text: "Audiodescrição das imagens", level: 3),
    SizedBox(height: 8.0),
    switch data.imagesState {
      "ready": Column(
        crossAxisAlignment: "start",
        children: [
          ...for image in data.images: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Column(
                crossAxisAlignment: "start",
                children: [
                  SemanticHeader(text: image.heading, level: 4),
                  SizedBox(height: 4.0),
                  Text(text: image.description),
                  SizedBox(height: 4.0),
                  Text(text: image.provenanceLabel),
                ],
              ),
            ),
          ),
          switch data.imagesNoticeState {
            "ready": Text(text: data.imagesNotice),
            default: SizedBox(height: 0.0),
          },
        ],
      ),
      default: Text(text: data.imagesEmptyLabel),
    },
    SizedBox(height: 24.0),
    SemanticHeader(text: "Matemática verbalizada", level: 3),
    SizedBox(height: 8.0),
    switch data.formulasState {
      "ready": Column(
        crossAxisAlignment: "start",
        children: [
          ...for formula in data.formulas: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Column(
                crossAxisAlignment: "start",
                children: [
                  SemanticHeader(text: formula.heading, level: 4),
                  SizedBox(height: 4.0),
                  Text(text: formula.original),
                  SizedBox(height: 4.0),
                  Text(text: formula.spokenLabel),
                ],
              ),
            ),
          ),
          switch data.formulasNoticeState {
            "ready": Text(text: data.formulasNotice),
            default: SizedBox(height: 0.0),
          },
        ],
      ),
      default: Text(text: data.formulasEmptyLabel),
    },
    SizedBox(height: 24.0),
    SemanticHeader(text: "Baixar este material", level: 3),
    SizedBox(height: 8.0),
    switch data.downloadState {
      "ready": Column(
        crossAxisAlignment: "start",
        children: [
          Text(text: "Escolha o formato. O seu formato preferido vem primeiro, destacado."),
          SizedBox(height: 12.0),
          ...for option in data.downloadOptions: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: switch option.kind {
              "preferred": AccessibleButton(
                label: option.label,
                isLoading: data.isDownloading,
                busyKey: option.url,
                onPressed: event "download" {
                  busyKey: option.url,
                  url: option.url,
                  filename: option.filename
                },
              ),
              default: AccessibleButton(
                label: option.label,
                variant: "outlined",
                isLoading: data.isDownloading,
                busyKey: option.url,
                onPressed: event "download" {
                  busyKey: option.url,
                  url: option.url,
                  filename: option.filename
                },
              ),
            },
          ),
        ],
      ),
      default: Text(text: data.statusMessage),
    },
    switch data.compareState {
      "ready": Padding(
        padding: [0.0, 12.0, 0.0, 0.0],
        child: OutlinedButton(
          onPressed: event "navigate" {
            screenId: "review_compare",
            id: data.materialId
          },
          child: Text(text: data.compareLabel),
        ),
      ),
      default: SizedBox(height: 0.0),
    },
    switch data.canRequestState {
      "ready": Padding(
        padding: [0.0, 12.0, 0.0, 0.0],
        child: OutlinedButton(
          onPressed: event "navigate" {
            screenId: "accessibility_requests",
            materialId: data.materialId
          },
          child: Text(text: "Solicitar acessibilidade para este material"),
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
