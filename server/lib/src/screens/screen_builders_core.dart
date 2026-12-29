part of 'screen_builders.dart';

// Constantes e estados compartilhados (loading/erro/vazio) das telas SDUI.
// Etapa 12: extraído de screen_builders.dart sem mudar comportamento;
// os builders eram métodos estáticos de ScreenBuilders e viraram
// funções privadas da mesma biblioteca (part).

Map<String, Object> _merge(
  Map<String, Object> defaults,
  Map<String, Object> data,
) {
  final merged = <String, Object>{...defaults, ...data};
  final defaultForm = defaults['form'];
  final dataForm = data['form'];
  if (defaultForm is Map && dataForm is Map) {
    merged['form'] = <String, Object>{
      for (final e in defaultForm.entries) e.key.toString(): e.value as Object,
      for (final e in dataForm.entries) e.key.toString(): e.value as Object,
    };
  }
  return merged;
}

/// Opções fechadas dos seletores. A rota pode substituir
/// roleOptions/institutionOptions/campusOptions pelos registros
/// reais do banco (funções criadas pelo admin incluídas); estes
/// padrões mantêm a tela renderizável sozinha.

const List<Map<String, Object>> _roleOptions = <Map<String, Object>>[
  {'value': 'ADMINISTRADOR', 'label': 'Administrador do Sistema'},
  {'value': 'GESTOR_ACESSIBILIDADE', 'label': 'Gestor de Acessibilidade'},
  {'value': 'COORDENADOR', 'label': 'Coordenador de Curso'},
  {'value': 'PROFESSOR', 'label': 'Professor'},
  {'value': 'REVISOR', 'label': 'Revisor de Acessibilidade'},
  {'value': 'MONITOR', 'label': 'Monitor Acadêmico'},
  {'value': 'ALUNO', 'label': 'Estudante'},
];

const List<Map<String, Object>> _statusOptions = <Map<String, Object>>[
  {'value': 'Ativo', 'label': 'Ativo'},
  {'value': 'Inativo', 'label': 'Inativo'},
  {'value': 'Suspenso', 'label': 'Suspenso'},
  {'value': 'Bloqueado', 'label': 'Bloqueado'},
];

const List<Map<String, Object>> _downloadFormatOptions = <Map<String, Object>>[
  {'value': 'HTML', 'label': 'HTML'},
  {'value': 'PDF_UA', 'label': 'PDF acessível'},
  {'value': 'DOCX', 'label': 'DOCX'},
  {'value': 'TXT', 'label': 'TXT (texto)'},
  {'value': 'MP3', 'label': 'MP3 (áudio)'},
  {'value': 'ZIP', 'label': 'ZIP'},
];

const List<Map<String, Object>> _ufOptions = <Map<String, Object>>[
  {'value': 'AC', 'label': 'AC - Acre'},
  {'value': 'AL', 'label': 'AL - Alagoas'},
  {'value': 'AP', 'label': 'AP - Amapá'},
  {'value': 'AM', 'label': 'AM - Amazonas'},
  {'value': 'BA', 'label': 'BA - Bahia'},
  {'value': 'CE', 'label': 'CE - Ceará'},
  {'value': 'DF', 'label': 'DF - Distrito Federal'},
  {'value': 'ES', 'label': 'ES - Espírito Santo'},
  {'value': 'GO', 'label': 'GO - Goiás'},
  {'value': 'MA', 'label': 'MA - Maranhão'},
  {'value': 'MT', 'label': 'MT - Mato Grosso'},
  {'value': 'MS', 'label': 'MS - Mato Grosso do Sul'},
  {'value': 'MG', 'label': 'MG - Minas Gerais'},
  {'value': 'PA', 'label': 'PA - Pará'},
  {'value': 'PB', 'label': 'PB - Paraíba'},
  {'value': 'PR', 'label': 'PR - Paraná'},
  {'value': 'PE', 'label': 'PE - Pernambuco'},
  {'value': 'PI', 'label': 'PI - Piauí'},
  {'value': 'RJ', 'label': 'RJ - Rio de Janeiro'},
  {'value': 'RN', 'label': 'RN - Rio Grande do Norte'},
  {'value': 'RS', 'label': 'RS - Rio Grande do Sul'},
  {'value': 'RO', 'label': 'RO - Rondônia'},
  {'value': 'RR', 'label': 'RR - Roraima'},
  {'value': 'SC', 'label': 'SC - Santa Catarina'},
  {'value': 'SP', 'label': 'SP - São Paulo'},
  {'value': 'SE', 'label': 'SE - Sergipe'},
  {'value': 'TO', 'label': 'TO - Tocantins'},
];

// ---------------------------------------------------------------------
// RFW fragments shared by the data-driven screens. These are plain
// RFW text, composed server-side; the client only ever sees the
// resulting library.
// ---------------------------------------------------------------------

const String _imports = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
''';

const String _importsForms = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;
''';

/// Loading state announced to screen readers via semanticsLabel.
// States are ListViews (scrollable), never Center+Column: with a
// large system font a centered fixed column clips its heading,
// message and buttons instead of reflowing (WCAG 1.4.10).

const String _loadingState = '''
widget loadingState = ListView(
  padding: [24.0],
  children: [
    AccessibleLoading(label: "Carregando, aguarde"),
    SizedBox(height: 24.0),
    OutlinedButton(
      onPressed: event "back" {},
      child: Text(text: "Voltar"),
    ),
  ],
);
''';

/// Error state: heading, server-provided message and ONE primary
/// action chosen by the route layer through `data.errorAction`:
/// `"login"` (anonymous on a protected screen: button "Entrar", no
/// retry loop), `"none"` (retrying cannot help, e.g. forbidden) or
/// anything else (transient failure: "Tentar novamente").
/// SEMPRE há um botão "Voltar" com texto depois da ação primária
/// (regra de Jonathan: sem seta na barra, o erro não pode ser beco
/// sem saída): ou o retorno a uma tela segura ([backScreen]), ou o
/// voltar de verdade (`event "back"`) — nunca os dois.

String _errorState(
  String title, {
  String? backScreen,
  String backLabel = 'Voltar',
}) {
  final backButton = backScreen == null
      ? '''
        SizedBox(height: 12.0),
        OutlinedButton(
          onPressed: event "back" {},
          child: Text(text: "Voltar"),
        ),'''
      : '''
        SizedBox(height: 12.0),
        OutlinedButton(
          onPressed: event "navigate" { screenId: "$backScreen" },
          child: Text(text: "$backLabel"),
        ),''';
  return '''
widget errorState = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(text: "$title", level: 2),
    SizedBox(height: 16.0),
    Text(text: data.errorMessage),
    SizedBox(height: 24.0),
    switch data.errorAction {
      "login": ElevatedButton(
        onPressed: event "navigate" { screenId: "login" },
        child: Text(text: "Entrar"),
      ),
      "none": SizedBox(height: 0.0),
      default: ElevatedButton(
        onPressed: event "refresh" {},
        child: Text(text: "Tentar novamente"),
      ),
    },$backButton
  ],
);
''';
}

/// Empty-list state with an optional call to action.

String _emptyState(
  String title,
  String message, {
  String? actionScreen,
  String? actionLabel,
  bool backAction = false,
  bool alsoBack = false,
}) {
  final String action;
  if (backAction) {
    action =
        '''
        SizedBox(height: 24.0),
        OutlinedButton(
          onPressed: event "back" {},
          child: Text(text: "${actionLabel ?? 'Voltar'}"),
        ),''';
  } else if (actionScreen != null) {
    action =
        '''
        SizedBox(height: 24.0),
        OutlinedButton(
          onPressed: event "navigate" { screenId: "$actionScreen" },
          child: Text(text: "${actionLabel ?? 'Voltar'}"),
        ),''';
  } else {
    action = '';
  }
  final back = alsoBack
      ? '''
        SizedBox(height: 12.0),
        OutlinedButton(
          onPressed: event "back" {},
          child: Text(text: "Voltar"),
        ),'''
      : '';
  return '''
widget emptyState = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(text: "$title", level: 2),
    SizedBox(height: 16.0),
    Text(text: "$message"),$action$back
  ],
);
''';
}

// ---------------------------------------------------------------------
// Static / already-valid screens (kept, with heading levels added and
// the dashboard's literal interpolation replaced by text concatenation,
// since RFW strings do not interpolate).
// ---------------------------------------------------------------------

/// Home ciente da sessão: quem já entrou não cai de novo na tela
/// de boas-vindas anônima ("Entrar na sua conta") ao voltar para
/// o início — a home reconhece a conta e oferece o painel. Sem
/// sessão, é a boas-vindas pública de sempre. A identidade vem da
/// camada de rotas (sessão), nunca de query params.
