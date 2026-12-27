/// Represents an RFW screen payload served by the backend.
class RfwScreenPayload {
  const RfwScreenPayload({
    required this.screenId,
    required this.title,
    required this.rfwtxt,
    this.initialData = const <String, Object>{},
  });

  final String screenId;
  final String title;
  final String rfwtxt;
  final Map<String, Object> initialData;

  Map<String, Object?> toJson() => <String, Object?>{
    'screenId': screenId,
    'title': title,
    'rfwtxt': rfwtxt,
    'initialData': initialData,
  };
}

/// Builds Remote Flutter Widgets (.rfwtxt) screen payloads.
///
/// Every [RfwScreenPayload.rfwtxt] is a valid RFW text library: it only
/// uses widget constructors, `data.*` references, `switch`, list loops
/// (`[...for item in data.items: ...]`) and `event "..." { ... }`
/// handlers, so the client's `parseLibraryFile` accepts it. There is no
/// Dart code (no async builders, HTTP calls or closures) in templates:
/// the server resolves all data up front and ships it in
/// [RfwScreenPayload.initialData], which the client loads into its
/// DynamicContent.
///
/// Data contract shared by the data-driven screens:
/// * `state`: `"ready"`, `"empty"`, `"error"` or `"loading"` — selects
///   which top-level widget the root `switch` renders. The route layer
///   (see `sdui_routes.dart`) injects the real state and items; the
///   defaults declared here keep every screen renderable on its own.
/// * `errorMessage`: human-readable message shown in the error state.
/// * `items`: list of display-ready maps (all values are strings,
///   numbers or booleans; ids are strings) rendered with a list loop.
/// * `form`: initial form values; the client seeds its form state from
///   it and reports edits through `fieldChanged` events.
/// * Botões de submit/TTS/download são `AccessibleButton` com
///   `isLoading: data.isSubmitting` (ou `isGeneratingAudio`/
///   `isDownloading`) E `busyKey` igual no botão e no evento
///   (endpoint/URL daquele botão): o cliente injeta o estado por
///   tipo nos dados e a chave em andamento no escopo, então só o
///   botão apertado anuncia "carregando, aguarde" desabilitado
///   focável — os outros do mesmo tipo aguardam, sem spinner.
///   Valores fechados (função, status, UF, formato, instituição,
///   campus) são seletores (`AccessibleSelectField`/
///   `AccessibleMultiSelectField`) com `options` {value, label}
///   nos dados — nunca texto livre para digitar de memória.
/// * Per-item action labels (`openLabel`, `listenLabel`, `viewLabel`,
///   `editLabel`, `enrollmentsLabel`, `downloadLabel`, `removeLabel`)
///   are composed by the route layer with the item's name/title
///   ("Abrir" seguido do título), so repeated buttons are distinct in the
///   screen reader's button list. The item title then appears ONLY
///   in its button, never also as a card heading/text, so it is not
///   read twice.
/// * Long lists (up to 200 items): on materials, the review queue
///   (plus review history), notifications and processing jobs
///   each item title is a level-3 heading (`headingLevel: 3` on the
///   item button/tile, or a `SemanticHeader` level 3), under the
///   section H2, so screen-reader heading navigation jumps item to
///   item. The title still appears once: the heading IS the item
///   button/tile title, never an extra copy of it. There is no
///   search or pagination yet — that needs a server query contract
///   (filter/page params in `screenData()` plus a search field in
///   the template) per screen; heading navigation plus the item
///   count announced on load are the current mitigation. Reviews in
///   progress are the exception: their conclude buttons already name
///   the material, so a title heading would read it twice.
/// * `tts_player`: `materialBlocks` carries the processed content as
///   structured blocks (`{kind, text, level?, ordered?, listIndex?,
///   listDepth?}` — paragraph/heading/listItem/blockquote/
///   preformatted) composed by the route layer from the processed
///   HTML, headings re-levelled under the H2 material title and a
///   leading title repeat already dropped. The screen renders them
///   with `AccessibleLongText` (one selectable semantics node per
///   paragraph, headings navigable); `materialText` stays the flat
///   string the TTS button speaks, unchanged.
class ScreenBuilders {
  static RfwScreenPayload? buildScreen(
    String screenId, {
    Map<String, String> queryParams = const <String, String>{},
    Map<String, Object> data = const <String, Object>{},
  }) {
    switch (screenId) {
      case 'home':
        return _buildHomeScreen(data);
      case 'dashboard':
        return _buildDashboardScreen(queryParams, data);
      case 'preferences':
        return _buildPreferencesScreen(queryParams, data);
      case 'materials':
        return _buildMaterialsScreen(data);
      case 'material_detail':
        return _buildMaterialDetailScreen(queryParams, data);
      case 'tts_player':
        return _buildTtsPlayerScreen(queryParams, data);
      case 'login':
        return _buildLoginScreen();
      case 'details':
        return _buildDetailsScreen(queryParams);
      case 'form':
        return _buildFormScreen();
      case 'courses':
        return _buildCoursesScreen(data);
      case 'course_detail':
        return _buildCourseDetailScreen(queryParams, data);
      case 'classes':
        return _buildClassesScreen(queryParams, data);
      case 'enrollments':
        return _buildEnrollmentsScreen(queryParams, data);
      case 'reviews':
        return _buildReviewsScreen(data);
      case 'certificates':
        return _buildCertificatesScreen(data);
      case 'certificate_detail':
        return _buildCertificateDetailScreen(queryParams, data);
      case 'accessibility_requests':
        return _buildAccessibilityRequestsScreen(queryParams, data);
      case 'notifications':
        return _buildNotificationsScreen(data);
      case 'subjects':
        return _buildSubjectsScreen(data);
      case 'forbidden':
        return _buildForbiddenScreen(data);
      case 'not_found':
        return _buildNotFoundScreen(data);
      case 'admin_institutions':
        return _buildAdminInstitutionsScreen(data);
      case 'admin_institutions_form':
        return _buildAdminInstitutionFormScreen(queryParams, data);
      case 'admin_campuses':
        return _buildAdminCampusesScreen(queryParams, data);
      case 'admin_campuses_form':
        return _buildAdminCampusFormScreen(queryParams, data);
      case 'admin_departments':
        return _buildAdminDepartmentsScreen(queryParams, data);
      case 'admin_departments_form':
        return _buildAdminDepartmentFormScreen(queryParams, data);
      case 'admin_academic_periods':
        return _buildAdminAcademicPeriodsScreen(queryParams, data);
      case 'admin_academic_periods_form':
        return _buildAdminAcademicPeriodFormScreen(queryParams, data);
      case 'admin_roles':
        return _buildAdminRolesScreen(data);
      case 'admin_roles_form':
        return _buildAdminRoleFormScreen(queryParams, data);
      case 'admin_permissions':
        return _buildAdminPermissionsScreen(queryParams, data);
      case 'admin_users':
        return _buildAdminUsersScreen(data);
      case 'admin_users_form':
        return _buildAdminUserFormScreen(queryParams, data);
      case 'admin_user_roles':
        return _buildAdminUserRolesScreen(queryParams, data);
      case 'admin_audit_logs':
        return _buildAdminAuditLogsScreen(queryParams, data);
      case 'admin_processing_jobs':
        return _buildAdminProcessingJobsScreen(data);
      case 'admin_backups':
        return _buildAdminBackupsScreen(data);
      case 'admin_system_config':
        return _buildAdminSystemConfigScreen(data);
      default:
        return null;
    }
  }

  /// Merges route-injected [data] over a screen's [defaults].
  ///
  /// The nested `form` map is merged key by key so the route layer can
  /// override individual field values without dropping the others.
  static Map<String, Object> _merge(
    Map<String, Object> defaults,
    Map<String, Object> data,
  ) {
    final merged = <String, Object>{...defaults, ...data};
    final defaultForm = defaults['form'];
    final dataForm = data['form'];
    if (defaultForm is Map && dataForm is Map) {
      merged['form'] = <String, Object>{
        for (final e in defaultForm.entries)
          e.key.toString(): e.value as Object,
        for (final e in dataForm.entries) e.key.toString(): e.value as Object,
      };
    }
    return merged;
  }

  /// Opções fechadas dos seletores. A rota pode substituir
  /// roleOptions/institutionOptions/campusOptions pelos registros
  /// reais do banco (funções criadas pelo admin incluídas); estes
  /// padrões mantêm a tela renderizável sozinha.
  static const List<Map<String, Object>> _roleOptions = <Map<String, Object>>[
    {'value': 'ADMINISTRADOR', 'label': 'Administrador do Sistema'},
    {'value': 'GESTOR_ACESSIBILIDADE', 'label': 'Gestor de Acessibilidade'},
    {'value': 'COORDENADOR', 'label': 'Coordenador de Curso'},
    {'value': 'PROFESSOR', 'label': 'Professor'},
    {'value': 'REVISOR', 'label': 'Revisor de Acessibilidade'},
    {'value': 'MONITOR', 'label': 'Monitor Acadêmico'},
    {'value': 'ALUNO', 'label': 'Estudante'},
  ];

  static const List<Map<String, Object>> _statusOptions = <Map<String, Object>>[
    {'value': 'Ativo', 'label': 'Ativo'},
    {'value': 'Inativo', 'label': 'Inativo'},
    {'value': 'Suspenso', 'label': 'Suspenso'},
    {'value': 'Bloqueado', 'label': 'Bloqueado'},
  ];

  static const List<Map<String, Object>> _downloadFormatOptions =
      <Map<String, Object>>[
        {'value': 'HTML', 'label': 'HTML'},
        {'value': 'PDF_UA', 'label': 'PDF acessível'},
        {'value': 'DOCX', 'label': 'DOCX'},
        {'value': 'TXT', 'label': 'TXT (texto)'},
        {'value': 'MP3', 'label': 'MP3 (áudio)'},
        {'value': 'ZIP', 'label': 'ZIP'},
      ];

  static const List<Map<String, Object>> _ufOptions = <Map<String, Object>>[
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

  static const String _imports = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
''';

  static const String _importsForms = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;
''';

  /// Loading state announced to screen readers via semanticsLabel.
  // States are ListViews (scrollable), never Center+Column: with a
  // large system font a centered fixed column clips its heading,
  // message and buttons instead of reflowing (WCAG 1.4.10).
  static const String _loadingState = '''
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
  static String _errorState(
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
  static String _emptyState(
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
  static RfwScreenPayload _buildHomeScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'home',
      title: 'Acessília',
      initialData: _merge(<String, Object>{
        'authState': 'anonymous',
        'heading': 'Bem-vindo à Acessília',
        'subheading': 'Transformando documentos. Gerando acessibilidade.',
      }, data),
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(
      text: data.heading,
      level: 2,
    ),
    SizedBox(height: 12.0),
    Text(
      text: data.subheading,
    ),
    SizedBox(height: 32.0),
    switch data.authState {
      "authenticated": ElevatedButton(
        onPressed: event "navigate" { screenId: "dashboard" },
        child: Padding(
          padding: [16.0, 12.0],
          child: Text(text: "Ir para o painel"),
        ),
      ),
      default: ElevatedButton(
        onPressed: event "navigate" { screenId: "login" },
        child: Padding(
          padding: [16.0, 12.0],
          child: Text(text: "Entrar na sua conta"),
        ),
      ),
    },
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "navigate" { screenId: "details" },
      child: Text(text: "Sobre a acessibilidade do aplicativo"),
    ),
  ],
);
''',
    );
  }

  static RfwScreenPayload _buildLoginScreen() {
    return const RfwScreenPayload(
      screenId: 'login',
      title: 'Entrar na sua conta',
      initialData: <String, Object>{
        'form': <String, Object>{'email': '', 'password': ''},
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(
      text: "Acesse sua conta",
      level: 2,
    ),
    SizedBox(height: 8.0),
    Text(
      text: "Informe seu e-mail institucional e senha para continuar.",
    ),
    SizedBox(height: 24.0),
    AccessibleTextField(
      label: "E-mail",
      hint: "exemplo@ufg.br",
      required: true,
      kind: "email",
      initialValue: data.form.email,
      onChanged: event "fieldChanged" { key: "email" },
    ),
    SizedBox(height: 16.0),
    AccessibleTextField(
      label: "Senha",
      hint: "Digite sua senha",
      required: true,
      kind: "password",
      obscureText: true,
      initialValue: data.form.password,
      onChanged: event "fieldChanged" { key: "password" },
    ),
    SizedBox(height: 24.0),
    AccessibleButton(
      label: "Entrar",
      isLoading: data.isSubmitting,
      busyKey: "/api/v1/actions/login",
      onPressed: event "submit" { endpoint: "/api/v1/actions/login", busyKey: "/api/v1/actions/login" },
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

  static RfwScreenPayload _buildDetailsScreen(Map<String, String> queryParams) {
    final itemId = queryParams['id'] ?? 'accessibility';
    final isForms = itemId == 'forms';

    final heading = isForms
        ? 'Formulários Dinâmicos no RFW'
        : 'Acessibilidade em Primeiro Lugar';
    final description = isForms
        ? 'Os campos guardam o que você digita e, ao enviar, os dados vão para o servidor da Acessília.'
        : 'As telas usam títulos, rótulos e botões identificados para leitores de tela, navegação por teclado e foco visível.';

    return RfwScreenPayload(
      screenId: 'details',
      title: heading,
      initialData: <String, Object>{
        'itemId': itemId,
        'heading': heading,
        'description': description,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(
      text: data.heading,
      level: 2,
    ),
    SizedBox(height: 12.0),
    Text(
      text: data.description,
    ),
    SizedBox(height: 24.0),
    Wrap(
      spacing: 12.0,
      runSpacing: 12.0,
      children: [
        ElevatedButton(
          onPressed: event "navigate" { screenId: "form" },
          child: Text(text: "Testar Formulário"),
        ),
        OutlinedButton(
          onPressed: event "back" {},
          child: Text(text: "Voltar"),
        ),
      ],
    ),
  ],
);
''',
    );
  }

  static RfwScreenPayload _buildFormScreen() {
    return const RfwScreenPayload(
      screenId: 'form',
      title: 'Enviar Feedback',
      initialData: <String, Object>{
        'form': <String, Object>{
          'name': '',
          'message': '',
          'highContrast': false,
        },
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(
      text: "Conte sua experiência",
      level: 2,
    ),
    SizedBox(height: 16.0),
    AccessibleTextField(
      label: "Seu nome",
      required: true,
      hint: "Ex.: Maria Silva",
      initialValue: data.form.name,
      onChanged: event "fieldChanged" { key: "name" },
    ),
    SizedBox(height: 12.0),
    AccessibleTextField(
      label: "Mensagem",
      required: true,
      hint: "Escreva seu feedback sobre o aplicativo",
      maxLines: 3,
      initialValue: data.form.message,
      onChanged: event "fieldChanged" { key: "message" },
    ),
    SizedBox(height: 12.0),
    AccessibleSwitchTile(
      title: "Prefere modo alto contraste",
      subtitle: "Salvar preferência de acessibilidade no envio",
      value: data.form.highContrast,
      onChanged: event "fieldChanged" { key: "highContrast" },
    ),
    SizedBox(height: 24.0),
    AccessibleButton(
      label: "Enviar feedback",
      isLoading: data.isSubmitting,
      busyKey: "/api/v1/actions/submit",
      onPressed: event "submit" { endpoint: "/api/v1/actions/submit", busyKey: "/api/v1/actions/submit" },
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

  static RfwScreenPayload _buildDashboardScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    // Identity comes from the route layer (session), never from query
    // params: an anonymous visitor gets the login error state instead
    // of a fake "Usuário/DISCENTE" dashboard. Query values only seed
    // the standalone defaults.
    final userName = queryParams['userName'] ?? '';
    final userRole = queryParams['role'] ?? '';

    return RfwScreenPayload(
      screenId: 'dashboard',
      title: 'Painel do Usuário',
      initialData: _merge(<String, Object>{
        'state': 'error',
        'errorMessage':
            'Você precisa entrar na sua conta para ver o seu painel.',
        'errorAction': 'login',
        'userName': userName,
        'userRole': userRole,
        // SemanticHeader takes a single string, so compose it here.
        'heading': userName.isEmpty ? 'Bem-vindo' : 'Bem-vindo, $userName',
        'roleLabel': userRole.isEmpty ? '' : 'Perfil: $userRole',
        // Menu entries are composed by the route layer from the
        // signed-in user's permissions (only screens they can open);
        // standalone defaults stay empty rather than offering admin
        // screens to everyone.
        'menuItems': <Map<String, Object>>[],
        'adminMenuItems': <Map<String, Object>>[],
        'adminMenuState': 'empty',
      }, data),
      rfwtxt:
          '''
$_imports
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Entre para continuar')}
$_loadingState
widget contentState = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(
      text: data.heading,
      level: 2,
    ),
    SizedBox(height: 8.0),
    Text(
      text: data.roleLabel,
    ),
    SizedBox(height: 24.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(
            text: "Menu principal",
            level: 3,
          ),
          SizedBox(height: 12.0),
          ...for item in data.menuItems: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: ElevatedButton(
              onPressed: event "navigate" { screenId: item.screenId },
              child: Padding(
                padding: [16.0, 12.0],
                child: Text(text: item.label),
              ),
            ),
          ),
        ],
      ),
    ),
    switch data.adminMenuState {
      "ready": Column(
        crossAxisAlignment: "start",
        children: [
          SizedBox(height: 24.0),
          AccessibleCard(
            child: Column(
              crossAxisAlignment: "start",
              children: [
                SemanticHeader(
                  text: "Administração",
                  level: 3,
                ),
                SizedBox(height: 12.0),
                ...for item in data.adminMenuItems: Padding(
                  padding: [0.0, 0.0, 0.0, 12.0],
                  child: ElevatedButton(
                    onPressed: event "navigate" { screenId: item.screenId },
                    child: Padding(
                      padding: [16.0, 12.0],
                      child: Text(text: item.label),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      default: SizedBox(height: 0.0),
    },
    SizedBox(height: 24.0),
    OutlinedButton(
      onPressed: event "navigate" { screenId: "home", discardForm: true },
      child: Text(text: "Voltar ao início"),
    ),
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "logout" {},
      child: Text(text: "Sair"),
    ),
  ],
);
''',
    );
  }

  static RfwScreenPayload _buildTtsPlayerScreen(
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

  static RfwScreenPayload _buildPreferencesScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final userId = queryParams['userId'] ?? 'default';

    return RfwScreenPayload(
      screenId: 'preferences',
      title: 'Preferências de Acessibilidade',
      initialData: _merge(<String, Object>{
        'userId': userId,
        'state': 'ready',
        'errorMessage': '',
        'errorAction': 'retry',
        'downloadFormatOptions': _downloadFormatOptions,
        'form': <String, Object>{
          'contrastMode': 'normal',
          'highContrast': false,
          'dyslexiaFont': false,
          'fontSize': 16.0,
          'preferredDownloadFormat': 'HTML',
          'readingRuler': false,
          'currentPassword': '',
          'newPassword': '',
          'confirmPassword': '',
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

${_errorState('Erro ao carregar preferências', backScreen: 'dashboard', backLabel: 'Voltar ao Painel')}
$_loadingState
widget contentState = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(
      text: "Ajustes de leitura e aparência",
      level: 2,
    ),
    SizedBox(height: 8.0),
    Text(
      text: "Ajuste a aparência e leitura conforme sua necessidade.",
    ),
    SizedBox(height: 24.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(
            text: "Visual",
            level: 3,
          ),
          SizedBox(height: 16.0),
          AccessibleSwitchTile(
            title: "Alto Contraste",
            subtitle: "Aumenta o contraste das cores para melhor legibilidade",
            value: data.form.highContrast,
            onChanged: event "fieldChanged" { key: "highContrast" },
          ),
          SizedBox(height: 12.0),
          AccessibleSwitchTile(
            title: "Fonte para Dislexia",
            subtitle: "Usa fonte OpenDyslexic para facilitar leitura",
            value: data.form.dyslexiaFont,
            onChanged: event "fieldChanged" { key: "dyslexiaFont" },
          ),
          SizedBox(height: 16.0),
          AccessibleSlider(
            label: "Tamanho da fonte",
            value: data.form.fontSize,
            min: 12.0,
            max: 28.0,
            divisions: 16,
            unit: "px",
            onChanged: event "fieldChanged" { key: "fontSize" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(
            text: "Leitura",
            level: 3,
          ),
          SizedBox(height: 16.0),
          AccessibleSwitchTile(
            title: "Régua de Leitura",
            subtitle: "Linha guia para focar na linha atual (Alt+R)",
            value: data.form.readingRuler,
            onChanged: event "fieldChanged" { key: "readingRuler" },
          ),
          SizedBox(height: 16.0),
          AccessibleSelectField(
            label: "Formato de download preferido",
            hint: "Selecione um formato",
            options: data.downloadFormatOptions,
            initialValue: data.form.preferredDownloadFormat,
            onChanged: event "fieldChanged" { key: "preferredDownloadFormat" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    AccessibleButton(
      label: "Salvar Preferências",
      isLoading: data.isSubmitting,
      busyKey: "/api/v1/usuarios/preferencias",
      onPressed: event "submit" { endpoint: "/api/v1/usuarios/preferencias", busyKey: "/api/v1/usuarios/preferencias" },
    ),
    SizedBox(height: 24.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(
            text: "Senha",
            level: 3,
          ),
          SizedBox(height: 8.0),
          Text(
            text: "Troque a sua senha aqui. Use pelo menos 10 caracteres, com letras, números e uma letra maiúscula ou símbolo, ou uma frase-senha de pelo menos 16 caracteres. Ao trocar, as outras sessões da sua conta são encerradas.",
          ),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Senha atual",
            hint: "Digite a sua senha atual",
            kind: "password",
            obscureText: true,
            initialValue: data.form.currentPassword,
            onChanged: event "fieldChanged" { key: "currentPassword" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Nova senha",
            hint: "Digite a nova senha",
            kind: "newPassword",
            obscureText: true,
            initialValue: data.form.newPassword,
            onChanged: event "fieldChanged" { key: "newPassword" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Confirmar senha",
            hint: "Digite a nova senha de novo",
            kind: "newPassword",
            obscureText: true,
            initialValue: data.form.confirmPassword,
            onChanged: event "fieldChanged" { key: "confirmPassword" },
          ),
          SizedBox(height: 16.0),
          AccessibleButton(
            label: "Alterar senha",
            isLoading: data.isSubmitting,
            busyKey: "/api/v1/auth/change-password",
            onPressed: event "submit" { endpoint: "/api/v1/auth/change-password", busyKey: "/api/v1/auth/change-password" },
          ),
        ],
      ),
    ),
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "navigate" { screenId: "dashboard", discardForm: true },
      child: Text(text: "Voltar ao Painel"),
    ),
  ],
);
''',
    );
  }

  static RfwScreenPayload _buildMaterialsScreen(Map<String, Object> data) {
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

  static RfwScreenPayload _buildMaterialDetailScreen(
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

  static RfwScreenPayload _buildCoursesScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'courses',
      title: 'Meus Cursos',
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

${_errorState('Erro ao carregar cursos', backScreen: 'dashboard', backLabel: 'Voltar ao Painel')}
${_emptyState('Nenhum curso disponível', 'Você não está matriculado em nenhum curso no momento.', actionScreen: 'dashboard', actionLabel: 'Voltar ao Painel')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Cursos em que você está matriculado", level: 2),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 16.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "course_detail",
                id: item.id
              },
              child: Text(text: item.openLabel),
            ),
            SizedBox(height: 8.0),
            Text(text: item.description),
            SizedBox(height: 12.0),
            Text(
              text: item.codeLabel,
              style: { fontWeight: "w600" },
            ),
            SizedBox(height: 4.0),
            Text(text: item.metaLabel),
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

  static RfwScreenPayload _buildCourseDetailScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final courseId = queryParams['id'] ?? '';

    return RfwScreenPayload(
      screenId: 'course_detail',
      title: 'Detalhes do Curso',
      initialData: _merge(<String, Object>{
        'courseId': courseId,
        'state': 'error',
        'errorMessage': 'Curso não encontrado.',
        'errorAction': 'none',
        'courseName': 'Sem nome',
        'codeLabel': '',
        'description': '',
        'items': <Map<String, Object>>[],
      }, data),
      rfwtxt:
          '''
$_imports
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar curso')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(
      text: data.courseName,
      level: 2,
    ),
    SizedBox(height: 8.0),
    Text(
      text: data.codeLabel,
      style: { fontWeight: "w600" },
    ),
    SizedBox(height: 16.0),
    Text(text: data.description),
    SizedBox(height: 24.0),
    SemanticHeader(text: "Turmas", level: 3),
    SizedBox(height: 12.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "classes",
                courseId: data.courseId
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

  static RfwScreenPayload _buildClassesScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final courseId = queryParams['courseId'] ?? queryParams['id'] ?? '';

    return RfwScreenPayload(
      screenId: 'classes',
      title: 'Turmas',
      initialData: _merge(<String, Object>{
        'courseId': courseId,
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

${_errorState('Erro ao carregar turmas')}
${_emptyState('Nenhuma turma disponível', 'Este curso não possui turmas cadastradas.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Turmas deste curso", level: 2),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "enrollments",
                id: item.id
              },
              child: Text(text: item.enrollmentsLabel),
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

  static RfwScreenPayload _buildEnrollmentsScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final classId = queryParams['id'] ?? '';

    return RfwScreenPayload(
      screenId: 'enrollments',
      title: 'Matrículas',
      initialData: _merge(<String, Object>{
        'classId': classId,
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

${_errorState('Erro ao carregar matrículas')}
${_emptyState('Nenhuma matrícula', 'Esta turma não possui alunos matriculados.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Alunos matriculados nesta turma", level: 2),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: AccessibleListTile(
          title: item.title,
          subtitle: item.subtitle,
          trailing: Text(
            text: item.statusLabel,
            style: { fontWeight: "w600" },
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

  static RfwScreenPayload _buildReviewsScreen(Map<String, Object> data) {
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

  static RfwScreenPayload _buildCertificatesScreen(Map<String, Object> data) {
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

  static RfwScreenPayload _buildCertificateDetailScreen(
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

  static RfwScreenPayload _buildAccessibilityRequestsScreen(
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

  static RfwScreenPayload _buildNotificationsScreen(Map<String, Object> data) {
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

  /// Disciplinas fora do admin (paridade UFG): lista somente leitura
  /// das disciplinas no escopo de quem está logado (a rota filtra por
  /// permissão `disciplinas.visualizar` + vínculo, espelhando o escopo
  /// de materiais da etapa 5). Cada item é título de nível 3 (o nome
  /// aparece uma vez) e o botão nomeia a disciplina ao abrir as
  /// turmas dela; gerenciar continua no admin/REST com
  /// `disciplinas.gerenciar`, sem botão morto aqui. O nome aparece
  /// uma vez só: no botão-título de nível 3 ("Ver turmas de X"),
  /// nunca também como heading do card (leitura duplicada).
  static RfwScreenPayload _buildSubjectsScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'subjects',
      title: 'Disciplinas',
      initialData: _merge(<String, Object>{
        'state': 'empty',
        'errorMessage': '',
        'errorAction': 'retry',
        'items': <Map<String, Object>>[],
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

${_errorState('Erro ao carregar disciplinas', backScreen: 'dashboard', backLabel: 'Voltar ao Painel')}
${_emptyState('Nenhuma disciplina disponível', 'Não há disciplinas vinculadas à sua conta no momento. Se você acha que isso é um erro, fale com a coordenação do seu curso.', actionScreen: 'dashboard', actionLabel: 'Voltar ao Painel')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Disciplinas vinculadas à sua conta", level: 2),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            AccessibleButton(
              label: item.classesLabel,
              headingLevel: 3,
              onPressed: event "navigate" {
                screenId: "classes",
                subjectId: item.id
              },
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

  /// Tela dedicada de acesso negado (paridade `auth/forbidden` do
  /// UFG): destino de qualquer tela que a rota recusa por permissão
  /// ou escopo, em vez do estado de erro genérico da tela alvo. O
  /// título anuncia o que aconteceu, a mensagem da rota explica sem
  /// código interno e há sempre saída: voltar, e ir ao painel (logado)
  /// ou entrar (anônimo) conforme `data.authState`. Sem "tentar
  /// novamente": repetir não muda a permissão.
  static RfwScreenPayload _buildForbiddenScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'forbidden',
      title: 'Acesso não permitido',
      initialData: _merge(<String, Object>{
        'state': 'error',
        'errorKind': 'forbidden',
        'errorAction': 'none',
        'errorMessage':
            'Você não tem permissão para acessar esta tela. '
            'Se você acha que isso é um erro, fale com a administração.',
        'authState': 'authenticated',
      }, data),
      rfwtxt:
          '''
$_imports
widget root = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(text: "Acesso não permitido", level: 2),
    SizedBox(height: 16.0),
    Text(text: data.errorMessage),
    SizedBox(height: 24.0),
    switch data.authState {
      "anonymous": ElevatedButton(
        onPressed: event "navigate" { screenId: "login" },
        child: Text(text: "Entrar na sua conta"),
      ),
      default: ElevatedButton(
        onPressed: event "navigate" { screenId: "dashboard" },
        child: Text(text: "Ir para o painel"),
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

  /// Tela dedicada de não encontrado (paridade `not-found` do UFG):
  /// destino de tela desconhecida e de detalhe inexistente (material,
  /// curso, certificado, registro admin), com a mensagem específica
  /// da rota. Nunca ecoa o endereço/id pedido. Saída sempre presente:
  /// voltar, e ir ao painel (logado) ou à página inicial (anônimo).
  static RfwScreenPayload _buildNotFoundScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'not_found',
      title: 'Não encontrado',
      initialData: _merge(<String, Object>{
        'state': 'error',
        'errorKind': 'not_found',
        'errorAction': 'none',
        'errorMessage':
            'O que você procura não existe ou foi movido. '
            'Confira o caminho ou use uma das opções abaixo.',
        'authState': 'authenticated',
      }, data),
      rfwtxt:
          '''
$_imports
widget root = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(text: "Não encontrado", level: 2),
    SizedBox(height: 16.0),
    Text(text: data.errorMessage),
    SizedBox(height: 24.0),
    switch data.authState {
      "anonymous": ElevatedButton(
        onPressed: event "navigate" { screenId: "home" },
        child: Text(text: "Ir para a página inicial"),
      ),
      default: ElevatedButton(
        onPressed: event "navigate" { screenId: "dashboard" },
        child: Text(text: "Ir para o painel"),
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

  // ---------------------------------------------------------------------
  // Admin list screens.
  // ---------------------------------------------------------------------

  static RfwScreenPayload _buildAdminInstitutionsScreen(
    Map<String, Object> data,
  ) {
    return RfwScreenPayload(
      screenId: 'admin_institutions',
      title: 'Gerenciar Instituições',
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

${_errorState('Erro ao carregar instituições')}
widget emptyState = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(text: "Nenhuma instituição cadastrada", level: 2),
    SizedBox(height: 16.0),
    Text(text: "Nenhuma instituição encontrada."),
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "navigate" { screenId: "admin_institutions_form" },
      child: Text(text: "Criar instituição"),
    ),
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "back" {},
      child: Text(text: "Voltar"),
    ),
  ],
);
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Instituições cadastradas", level: 2),
    SizedBox(height: 16.0),
    ElevatedButton(
      onPressed: event "navigate" { screenId: "admin_institutions_form" },
      child: Text(text: "Criar instituição"),
    ),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "admin_institutions_form",
                id: item.id
              },
              child: Text(text: item.editLabel),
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

  static RfwScreenPayload _buildAdminCampusesScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final institutionId = queryParams['institutionId'] ?? '';

    return RfwScreenPayload(
      screenId: 'admin_campuses',
      title: 'Gerenciar Campi',
      initialData: _merge(<String, Object>{
        'institutionId': institutionId,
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

${_errorState('Erro ao carregar campi')}
${_emptyState('Nenhum campus cadastrado', 'Nenhum campus encontrado para esta instituição.', actionScreen: 'admin_campuses_form', actionLabel: 'Criar campus', alsoBack: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Campi cadastrados", level: 2),
    SizedBox(height: 16.0),
    ElevatedButton(
      onPressed: event "navigate" {
        screenId: "admin_campuses_form",
        institutionId: data.institutionId
      },
      child: Text(text: "Criar campus"),
    ),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "admin_campuses_form",
                id: item.id,
                institutionId: data.institutionId
              },
              child: Text(text: item.editLabel),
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

  static RfwScreenPayload _buildAdminDepartmentsScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final campusId = queryParams['campusId'] ?? '';

    return RfwScreenPayload(
      screenId: 'admin_departments',
      title: 'Gerenciar Departamentos',
      initialData: _merge(<String, Object>{
        'campusId': campusId,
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

${_errorState('Erro ao carregar departamentos')}
${_emptyState('Nenhum departamento cadastrado', 'Nenhum departamento encontrado para este campus.', actionScreen: 'admin_departments_form', actionLabel: 'Criar departamento', alsoBack: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Departamentos cadastrados", level: 2),
    SizedBox(height: 16.0),
    ElevatedButton(
      onPressed: event "navigate" {
        screenId: "admin_departments_form",
        campusId: data.campusId
      },
      child: Text(text: "Criar departamento"),
    ),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "admin_departments_form",
                id: item.id,
                campusId: data.campusId
              },
              child: Text(text: item.editLabel),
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

  static RfwScreenPayload _buildAdminAcademicPeriodsScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final institutionId = queryParams['institutionId'] ?? '';

    return RfwScreenPayload(
      screenId: 'admin_academic_periods',
      title: 'Períodos Acadêmicos',
      initialData: _merge(<String, Object>{
        'institutionId': institutionId,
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

${_errorState('Erro ao carregar períodos acadêmicos')}
${_emptyState('Nenhum período acadêmico cadastrado', 'Nenhum período acadêmico encontrado.', actionScreen: 'admin_academic_periods_form', actionLabel: 'Criar período acadêmico', alsoBack: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Períodos cadastrados", level: 2),
    SizedBox(height: 16.0),
    ElevatedButton(
      onPressed: event "navigate" {
        screenId: "admin_academic_periods_form",
        institutionId: data.institutionId
      },
      child: Text(text: "Criar período acadêmico"),
    ),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "admin_academic_periods_form",
                id: item.id
              },
              child: Text(text: item.editLabel),
            ),
            SizedBox(height: 8.0),
            Text(text: item.subtitle),
            SizedBox(height: 4.0),
            Text(
              text: item.statusLabel,
              style: { fontWeight: "w600" },
            ),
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

  static RfwScreenPayload _buildAdminRolesScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'admin_roles',
      title: 'Funções do sistema',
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

${_errorState('Erro ao carregar funções')}
${_emptyState('Nenhuma função cadastrada', 'Nenhuma função encontrada.', actionScreen: 'admin_roles_form', actionLabel: 'Criar função', alsoBack: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Funções cadastradas", level: 2),
    SizedBox(height: 16.0),
    ElevatedButton(
      onPressed: event "navigate" { screenId: "admin_roles_form" },
      child: Text(text: "Criar função"),
    ),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "admin_roles_form",
                id: item.id
              },
              child: Text(text: item.editLabel),
            ),
            SizedBox(height: 8.0),
            Text(text: item.subtitle),
            SizedBox(height: 4.0),
            Text(
              text: item.statusLabel,
              style: { fontWeight: "w600" },
            ),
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

  static RfwScreenPayload _buildAdminPermissionsScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final module = queryParams['module'] ?? '';

    return RfwScreenPayload(
      screenId: 'admin_permissions',
      title: 'Permissões',
      initialData: _merge(<String, Object>{
        'module': module,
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

${_errorState('Erro ao carregar permissões')}
${_emptyState('Nenhuma permissão cadastrada', 'Nenhuma permissão encontrada.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Permissões por módulo", level: 2),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: AccessibleListTile(
          title: item.name,
          subtitle: item.subtitle,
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

  static RfwScreenPayload _buildAdminUsersScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'admin_users',
      title: 'Gerenciar Usuários',
      initialData: _merge(<String, Object>{
        // "Criar usuário" only for quem tem usuarios.criar (a lista
        // exige apenas usuarios.visualizar); a rota decide.
        'createUserState': 'empty',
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

${_errorState('Erro ao carregar usuários')}
${_emptyState('Nenhum usuário cadastrado', 'Nenhum usuário encontrado.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Usuários cadastrados", level: 2),
    SizedBox(height: 16.0),
    switch data.createUserState {
      "ready": Column(
        crossAxisAlignment: "start",
        children: [
          ElevatedButton(
            onPressed: event "navigate" { screenId: "admin_users_form" },
            child: Text(text: "Criar usuário"),
          ),
          SizedBox(height: 16.0),
        ],
      ),
      default: SizedBox(height: 0.0),
    },
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            ElevatedButton(
              onPressed: event "navigate" {
                screenId: "admin_users_form",
                id: item.id
              },
              child: Text(text: item.editLabel),
            ),
            SizedBox(height: 8.0),
            Text(text: item.subtitle),
            SizedBox(height: 12.0),
            OutlinedButton(
              onPressed: event "navigate" {
                screenId: "admin_user_roles",
                targetUserId: item.id
              },
              child: Text(text: item.rolesLabel),
            ),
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

  static RfwScreenPayload _buildAdminUserRolesScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final targetUserId = queryParams['targetUserId'] ?? '';

    return RfwScreenPayload(
      screenId: 'admin_user_roles',
      title: 'Funções do usuário',
      initialData: _merge(<String, Object>{
        'targetUserId': targetUserId,
        // A tela nomeia o usuário: título, cabeçalho, botões de
        // remover/adicionar e a confirmação dizem de quem são as
        // funções (a rota compõe a partir do banco).
        'targetUserName': '',
        'targetUserHeading': 'Funções do usuário',
        'targetUserLabel': '',
        'emptyRolesLabel': 'Este usuário não possui funções atribuídas.',
        'addRoleHeading': 'Adicionar função',
        'addRoleLabel': 'Adicionar a função selecionada',
        'roleOptions': _roleOptions,
        'state': 'ready',
        'listState': 'empty',
        'errorMessage': '',
        'errorAction': 'retry',
        'items': <Map<String, Object>>[],
        'form': <String, Object>{'targetUserId': targetUserId, 'roleCode': ''},
      }, data),
      rfwtxt:
          '''
$_importsForms
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar funções do usuário')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.targetUserHeading, level: 2),
    SizedBox(height: 8.0),
    Text(text: data.targetUserLabel),
    SizedBox(height: 16.0),
    SemanticHeader(text: "Funções atuais", level: 3),
    SizedBox(height: 12.0),
    switch data.listState {
      "empty": Text(text: data.emptyRolesLabel),
      default: Column(
        crossAxisAlignment: "start",
        children: [
          ...for item in data.items: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Column(
                crossAxisAlignment: "start",
                children: [
                  AccessibleButton(
                    label: item.removeLabel,
                    variant: "outlined",
                    isLoading: data.isSubmitting,
                    busyKey: item.removeEndpoint,
                    onPressed: event "submit" {
                      busyKey: item.removeEndpoint,
                      endpoint: item.removeEndpoint,
                      userName: item.userName,
                      roleLabel: item.name
                    },
                  ),
                  SizedBox(height: 8.0),
                  Text(text: item.subtitle),
                ],
              ),
            ),
          ),
        ],
      ),
    },
    SizedBox(height: 24.0),
    SemanticHeader(text: data.addRoleHeading, level: 3),
    SizedBox(height: 12.0),
    AccessibleSelectField(
      label: "Função a adicionar",
      required: true,
      hint: "Selecione a função",
      options: data.roleOptions,
      initialValue: data.form.roleCode,
      onChanged: event "fieldChanged" { key: "roleCode" },
    ),
    SizedBox(height: 16.0),
    AccessibleButton(
      label: data.addRoleLabel,
      isLoading: data.isSubmitting,
      busyKey: "/api/v1/admin/user-roles/add",
      onPressed: event "submit" { endpoint: "/api/v1/admin/user-roles/add", busyKey: "/api/v1/admin/user-roles/add" },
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

  static RfwScreenPayload _buildAdminAuditLogsScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final limit = queryParams['limit'] ?? '100';
    final offset = queryParams['offset'] ?? '0';

    return RfwScreenPayload(
      screenId: 'admin_audit_logs',
      title: 'Logs de Auditoria',
      initialData: _merge(<String, Object>{
        'limit': limit,
        'offset': offset,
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

${_errorState('Erro ao carregar logs de auditoria')}
${_emptyState('Nenhum log de auditoria', 'Nenhum log encontrado para os filtros atuais.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Registros de auditoria", level: 2),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: AccessibleListTile(
          title: item.title,
          subtitle: item.subtitle,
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

  static RfwScreenPayload _buildAdminProcessingJobsScreen(
    Map<String, Object> data,
  ) {
    return RfwScreenPayload(
      screenId: 'admin_processing_jobs',
      title: 'Processamentos de materiais',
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

${_errorState('Erro ao carregar processamentos')}
${_emptyState('Nenhum processamento', 'Nenhum material foi processado ainda.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Fila de processamento", level: 2),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: AccessibleListTile(
          title: item.title,
          subtitle: item.subtitle,
          headingLevel: 3,
          trailing: Text(
            text: item.statusLabel,
            style: { fontWeight: "w600" },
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

  static RfwScreenPayload _buildAdminBackupsScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'admin_backups',
      title: 'Backups do Sistema',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'listState': 'empty',
        'errorMessage': '',
        'errorAction': 'retry',
        'items': <Map<String, Object>>[],
      }, data),
      rfwtxt:
          '''
$_importsForms
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar backups')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Cópias de segurança disponíveis", level: 2),
    SizedBox(height: 16.0),
    switch data.listState {
      "empty": Text(text: "Nenhum backup encontrado."),
      default: Column(
        crossAxisAlignment: "start",
        children: [
          ...for item in data.items: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Column(
                crossAxisAlignment: "start",
                children: [
                  AccessibleButton(
                    label: item.downloadLabel,
                    variant: "outlined",
                    isLoading: data.isDownloading,
                    busyKey: item.downloadUrl,
                    onPressed: event "download" {
                      busyKey: item.downloadUrl,
                      url: item.downloadUrl,
                      filename: item.title
                    },
                  ),
                  SizedBox(height: 8.0),
                  Text(text: item.subtitle),
                ],
              ),
            ),
          ),
        ],
      ),
    },
    SizedBox(height: 24.0),
    AccessibleButton(
      label: "Criar Backup Manual",
      isLoading: data.isSubmitting,
      busyKey: "/api/v1/admin/backups",
      onPressed: event "submit" { endpoint: "/api/v1/admin/backups", busyKey: "/api/v1/admin/backups" },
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

  static RfwScreenPayload _buildAdminSystemConfigScreen(
    Map<String, Object> data,
  ) {
    return RfwScreenPayload(
      screenId: 'admin_system_config',
      title: 'Configurações do Sistema',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'errorMessage': '',
        'errorAction': 'retry',
        'versionLabel': 'Versão do Sistema: 1.0.0',
        'environmentLabel': 'Ambiente: Produção',
        'debugLabel': 'Modo de depuração: Não',
        'form': <String, Object>{'botAcessWebhookUrl': '', 'sduiBaseUrl': ''},
      }, data),
      rfwtxt:
          '''
$_importsForms
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar configurações')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Ajustes gerais da plataforma", level: 2),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Configurações Globais", level: 3),
          SizedBox(height: 16.0),
          Text(text: data.versionLabel),
          SizedBox(height: 8.0),
          Text(text: data.environmentLabel),
          SizedBox(height: 8.0),
          Text(text: data.debugLabel),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Parâmetros de Integração", level: 3),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "URL de integração (webhook)",
            kind: "url",
            hint: "Endereço que recebe os avisos de processamento",
            initialValue: data.form.botAcessWebhookUrl,
            onChanged: event "fieldChanged" { key: "botAcessWebhookUrl" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "URL base do aplicativo",
            kind: "url",
            hint: "Endereço base usado pelo aplicativo",
            initialValue: data.form.sduiBaseUrl,
            onChanged: event "fieldChanged" { key: "sduiBaseUrl" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    AccessibleButton(
      label: "Salvar Configurações",
      isLoading: data.isSubmitting,
      busyKey: "/api/v1/admin/system-config",
      onPressed: event "submit" { endpoint: "/api/v1/admin/system-config", busyKey: "/api/v1/admin/system-config" },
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
  // Admin form screens. The route layer loads the entity being edited
  // into `form` (or reports an error state); creating starts blank.
  // `submitEndpoint`/`submitLabel`/`formTitle` are composed server-side
  // because RFW has no string interpolation or ternaries.
  // ---------------------------------------------------------------------

  static RfwScreenPayload _buildAdminInstitutionFormScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final institutionId = queryParams['id'] ?? '';
    final isEditing = institutionId.isNotEmpty;

    return RfwScreenPayload(
      screenId: 'admin_institutions_form',
      title: isEditing ? 'Editar Instituição' : 'Nova Instituição',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'errorMessage': '',
        'errorAction': 'retry',
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar instituição' : 'Nova instituição',
        'submitLabel': isEditing
            ? 'Salvar alterações da instituição'
            : 'Criar instituição',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/institutions?id=$institutionId'
            : '/api/v1/admin/institutions',
        'form': <String, Object>{
          'id': institutionId,
          'code': '',
          'name': '',
          'isActive': true,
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

${_errorState('Erro ao carregar instituição')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.formTitle, level: 2),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados da Instituição", level: 3),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Código",
            required: true,
            hint: "Ex.: UFG",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Nome",
            required: true,
            hint: "Ex.: Universidade Federal de Goiás",
            initialValue: data.form.name,
            onChanged: event "fieldChanged" { key: "name" },
          ),
          SizedBox(height: 12.0),
          AccessibleSwitchTile(
            title: "Ativa",
            subtitle: "Instituição ativa no sistema",
            value: data.form.isActive,
            onChanged: event "fieldChanged" { key: "isActive" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    Wrap(
      spacing: 12.0,
      runSpacing: 12.0,
      children: [
        AccessibleButton(
          label: data.submitLabel,
          isLoading: data.isSubmitting,
          busyKey: data.submitEndpoint,
          onPressed: event "submit" { endpoint: data.submitEndpoint, busyKey: data.submitEndpoint },
        ),
        OutlinedButton(
          onPressed: event "navigate" { screenId: "admin_institutions", discardForm: true },
          child: Text(text: "Cancelar"),
        ),
      ],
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

  static RfwScreenPayload _buildAdminCampusFormScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final campusId = queryParams['id'] ?? '';
    final institutionId = queryParams['institutionId'] ?? '';
    final isEditing = campusId.isNotEmpty;

    return RfwScreenPayload(
      screenId: 'admin_campuses_form',
      title: isEditing ? 'Editar Campus' : 'Novo Campus',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'errorMessage': '',
        'errorAction': 'retry',
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar campus' : 'Novo campus',
        'submitLabel': isEditing
            ? 'Salvar alterações do campus'
            : 'Criar campus',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/campuses?id=$campusId'
            : '/api/v1/admin/campuses',
        'institutionOptions': <Map<String, Object>>[],
        'ufOptions': _ufOptions,
        'form': <String, Object>{
          'id': campusId,
          'institutionId': institutionId,
          'institutionName': '',
          'code': '',
          'name': '',
          'city': '',
          'state': '',
          'isActive': true,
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

${_errorState('Erro ao carregar campus')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.formTitle, level: 2),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados do Campus", level: 3),
          SizedBox(height: 16.0),
          AccessibleSelectField(
            label: "Instituição",
            required: true,
            hint: "Selecione a instituição",
            options: data.institutionOptions,
            initialValue: data.form.institutionName,
            onChanged: event "fieldChanged" { key: "institutionName" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Código",
            required: true,
            hint: "Ex.: GOI",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Nome",
            required: true,
            hint: "Ex.: Campus Goiânia",
            initialValue: data.form.name,
            onChanged: event "fieldChanged" { key: "name" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Cidade",
            required: true,
            hint: "Ex.: Goiânia",
            initialValue: data.form.city,
            onChanged: event "fieldChanged" { key: "city" },
          ),
          SizedBox(height: 12.0),
          AccessibleSelectField(
            label: "Estado (UF)",
            required: true,
            hint: "Selecione o estado",
            options: data.ufOptions,
            initialValue: data.form.state,
            onChanged: event "fieldChanged" { key: "state" },
          ),
          SizedBox(height: 12.0),
          AccessibleSwitchTile(
            title: "Ativo",
            subtitle: "Campus ativo no sistema",
            value: data.form.isActive,
            onChanged: event "fieldChanged" { key: "isActive" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    Wrap(
      spacing: 12.0,
      runSpacing: 12.0,
      children: [
        AccessibleButton(
          label: data.submitLabel,
          isLoading: data.isSubmitting,
          busyKey: data.submitEndpoint,
          onPressed: event "submit" { endpoint: data.submitEndpoint, busyKey: data.submitEndpoint },
        ),
        OutlinedButton(
          onPressed: event "navigate" {
        screenId: "admin_campuses",
        institutionId: data.form.institutionId,
        discardForm: true
        },
          child: Text(text: "Cancelar"),
        ),
      ],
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

  static RfwScreenPayload _buildAdminDepartmentFormScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final departmentId = queryParams['id'] ?? '';
    final campusId = queryParams['campusId'] ?? '';
    final isEditing = departmentId.isNotEmpty;

    return RfwScreenPayload(
      screenId: 'admin_departments_form',
      title: isEditing ? 'Editar Departamento' : 'Novo Departamento',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'errorMessage': '',
        'errorAction': 'retry',
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar departamento' : 'Novo departamento',
        'submitLabel': isEditing
            ? 'Salvar alterações do departamento'
            : 'Criar departamento',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/departments?id=$departmentId'
            : '/api/v1/admin/departments',
        'campusOptions': <Map<String, Object>>[],
        'form': <String, Object>{
          'id': departmentId,
          'campusId': campusId,
          'campusName': '',
          'code': '',
          'name': '',
          'isActive': true,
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

${_errorState('Erro ao carregar departamento')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.formTitle, level: 2),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados do Departamento", level: 3),
          SizedBox(height: 16.0),
          AccessibleSelectField(
            label: "Campus",
            required: true,
            hint: "Selecione o campus",
            options: data.campusOptions,
            initialValue: data.form.campusName,
            onChanged: event "fieldChanged" { key: "campusName" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Código",
            required: true,
            hint: "Ex.: INF",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Nome",
            required: true,
            hint: "Ex.: Instituto de Informática",
            initialValue: data.form.name,
            onChanged: event "fieldChanged" { key: "name" },
          ),
          SizedBox(height: 12.0),
          AccessibleSwitchTile(
            title: "Ativo",
            subtitle: "Departamento ativo no sistema",
            value: data.form.isActive,
            onChanged: event "fieldChanged" { key: "isActive" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    Wrap(
      spacing: 12.0,
      runSpacing: 12.0,
      children: [
        AccessibleButton(
          label: data.submitLabel,
          isLoading: data.isSubmitting,
          busyKey: data.submitEndpoint,
          onPressed: event "submit" { endpoint: data.submitEndpoint, busyKey: data.submitEndpoint },
        ),
        OutlinedButton(
          onPressed: event "navigate" {
        screenId: "admin_departments",
        campusId: data.form.campusId,
        discardForm: true
        },
          child: Text(text: "Cancelar"),
        ),
      ],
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

  static RfwScreenPayload _buildAdminAcademicPeriodFormScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final periodId = queryParams['id'] ?? '';
    final institutionId = queryParams['institutionId'] ?? '';
    final isEditing = periodId.isNotEmpty;

    return RfwScreenPayload(
      screenId: 'admin_academic_periods_form',
      title: isEditing ? 'Editar Período Acadêmico' : 'Novo Período Acadêmico',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'errorMessage': '',
        'errorAction': 'retry',
        'isEditing': isEditing,
        'formTitle': isEditing
            ? 'Editar período acadêmico'
            : 'Novo período acadêmico',
        'submitLabel': isEditing
            ? 'Salvar alterações do período acadêmico'
            : 'Criar período acadêmico',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/academic-periods?id=$periodId'
            : '/api/v1/admin/academic-periods',
        'institutionOptions': <Map<String, Object>>[],
        'form': <String, Object>{
          'id': periodId,
          'institutionId': institutionId,
          'institutionName': '',
          'code': '',
          'startDate': '',
          'endDate': '',
          'isActive': false,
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

${_errorState('Erro ao carregar período acadêmico')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.formTitle, level: 2),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados do Período", level: 3),
          SizedBox(height: 16.0),
          AccessibleSelectField(
            label: "Instituição",
            required: true,
            hint: "Selecione a instituição",
            options: data.institutionOptions,
            initialValue: data.form.institutionName,
            onChanged: event "fieldChanged" { key: "institutionName" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Código",
            required: true,
            hint: "Ex.: 2024.1",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Data de início",
            required: true,
            kind: "date",
            hint: "Dia/mês/ano. Ex.: 01/02/2024",
            initialValue: data.form.startDate,
            onChanged: event "fieldChanged" { key: "startDate" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Data de término",
            required: true,
            kind: "date",
            hint: "Dia/mês/ano. Ex.: 31/07/2024",
            initialValue: data.form.endDate,
            onChanged: event "fieldChanged" { key: "endDate" },
          ),
          SizedBox(height: 12.0),
          AccessibleSwitchTile(
            title: "Período Ativo",
            subtitle: "Marca este período como o atual",
            value: data.form.isActive,
            onChanged: event "fieldChanged" { key: "isActive" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    Wrap(
      spacing: 12.0,
      runSpacing: 12.0,
      children: [
        AccessibleButton(
          label: data.submitLabel,
          isLoading: data.isSubmitting,
          busyKey: data.submitEndpoint,
          onPressed: event "submit" { endpoint: data.submitEndpoint, busyKey: data.submitEndpoint },
        ),
        OutlinedButton(
          onPressed: event "navigate" {
        screenId: "admin_academic_periods",
        institutionId: data.form.institutionId,
        discardForm: true
        },
          child: Text(text: "Cancelar"),
        ),
      ],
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

  static RfwScreenPayload _buildAdminRoleFormScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final roleId = queryParams['id'] ?? '';
    final isEditing = roleId.isNotEmpty;

    return RfwScreenPayload(
      screenId: 'admin_roles_form',
      title: isEditing ? 'Editar função' : 'Nova função',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'errorMessage': '',
        'errorAction': 'retry',
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar função' : 'Nova função',
        'submitLabel': isEditing
            ? 'Salvar alterações da função'
            : 'Criar função',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/roles?id=$roleId'
            : '/api/v1/admin/roles',
        'form': <String, Object>{
          'id': roleId,
          'code': '',
          'name': '',
          'description': '',
          'isSystem': false,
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

${_errorState('Erro ao carregar função')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.formTitle, level: 2),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados da função", level: 3),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Código",
            required: true,
            hint: "Ex.: ADMIN",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Nome",
            required: true,
            hint: "Ex.: Administrador",
            initialValue: data.form.name,
            onChanged: event "fieldChanged" { key: "name" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Descrição",
            hint: "Descrição da função",
            initialValue: data.form.description,
            onChanged: event "fieldChanged" { key: "description" },
          ),
          SizedBox(height: 12.0),
          AccessibleSwitchTile(
            title: "Função do sistema",
            subtitle: "Funções do sistema não podem ser removidas",
            value: data.form.isSystem,
            onChanged: event "fieldChanged" { key: "isSystem" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    Wrap(
      spacing: 12.0,
      runSpacing: 12.0,
      children: [
        AccessibleButton(
          label: data.submitLabel,
          isLoading: data.isSubmitting,
          busyKey: data.submitEndpoint,
          onPressed: event "submit" { endpoint: data.submitEndpoint, busyKey: data.submitEndpoint },
        ),
        OutlinedButton(
          onPressed: event "navigate" { screenId: "admin_roles", discardForm: true },
          child: Text(text: "Cancelar"),
        ),
      ],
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

  static RfwScreenPayload _buildAdminUserFormScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final userId = queryParams['id'] ?? '';
    final isEditing = userId.isNotEmpty;

    return RfwScreenPayload(
      screenId: 'admin_users_form',
      title: isEditing ? 'Editar Usuário' : 'Novo Usuário',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'errorMessage': '',
        'errorAction': 'retry',
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar usuário' : 'Novo usuário',
        'submitLabel': isEditing
            ? 'Salvar alterações do usuário'
            : 'Criar usuário',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/users?id=$userId'
            : '/api/v1/admin/users',
        'passwordLabel': isEditing ? 'Nova senha (opcional)' : 'Senha',
        'passwordHint': isEditing
            ? 'Deixe em branco para não alterar'
            : 'Senha temporária: pelo menos 10 caracteres com letras, números e maiúscula ou símbolo',
        'passwordRequired': !isEditing,
        'statusOptions': _statusOptions,
        'roleOptions': _roleOptions,
        'form': <String, Object>{
          'id': userId,
          'name': '',
          'email': '',
          'password': '',
          'status': 'Ativo',
          'roleCodes': '',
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

${_errorState('Erro ao carregar usuário')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.formTitle, level: 2),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados Pessoais", level: 3),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Nome",
            required: true,
            hint: "Ex.: João Silva",
            initialValue: data.form.name,
            onChanged: event "fieldChanged" { key: "name" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "E-mail",
            required: true,
            hint: "Ex.: joao@ufg.br",
            initialValue: data.form.email,
            onChanged: event "fieldChanged" { key: "email" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: data.passwordLabel,
            hint: data.passwordHint,
            required: data.passwordRequired,
            kind: "password",
            obscureText: true,
            initialValue: data.form.password,
            onChanged: event "fieldChanged" { key: "password" },
          ),
          SizedBox(height: 12.0),
          AccessibleSelectField(
            label: "Status do usuário",
            required: true,
            hint: "Selecione o status",
            options: data.statusOptions,
            initialValue: data.form.status,
            onChanged: event "fieldChanged" { key: "status" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(
            text: "Atribuição de funções",
            level: 3,
          ),
          SizedBox(height: 16.0),
          AccessibleMultiSelectField(
            label: "Funções do usuário",
            required: true,
            helperText: "Marque todas as funções deste usuário.",
            options: data.roleOptions,
            initialValue: data.form.roleCodes,
            onChanged: event "fieldChanged" { key: "roleCodes" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    Wrap(
      spacing: 12.0,
      runSpacing: 12.0,
      children: [
        AccessibleButton(
          label: data.submitLabel,
          isLoading: data.isSubmitting,
          busyKey: data.submitEndpoint,
          onPressed: event "submit" { endpoint: data.submitEndpoint, busyKey: data.submitEndpoint },
        ),
        OutlinedButton(
          onPressed: event "navigate" { screenId: "admin_users", discardForm: true },
          child: Text(text: "Cancelar"),
        ),
      ],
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
}
