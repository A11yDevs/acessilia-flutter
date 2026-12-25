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
class ScreenBuilders {
  static RfwScreenPayload? buildScreen(
    String screenId, {
    Map<String, String> queryParams = const <String, String>{},
    Map<String, Object> data = const <String, Object>{},
  }) {
    switch (screenId) {
      case 'home':
        return _buildHomeScreen();
      case 'dashboard':
        return _buildDashboardScreen(queryParams);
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
  static const String _loadingState = '''
widget loadingState = Center(
  child: AccessibleLoading(label: "Carregando, aguarde"),
);
''';

  /// Error state: heading, server-provided message and a retry button
  /// (plus an optional navigation button back to a safe screen).
  static String _errorState(
    String title, {
    String? backScreen,
    String backLabel = 'Voltar',
  }) {
    final backButton = backScreen == null
        ? ''
        : '''
        SizedBox(height: 12.0),
        OutlinedButton(
          onPressed: event "navigate" { screenId: "$backScreen" },
          child: Text(text: "$backLabel"),
        ),''';
    return '''
widget errorState = Center(
  child: Padding(
    padding: [24.0],
    child: Column(
      mainAxisAlignment: "center",
      crossAxisAlignment: "center",
      children: [
        SemanticHeader(text: "$title", level: 1),
        SizedBox(height: 16.0),
        Text(text: data.errorMessage, textAlign: "center"),
        SizedBox(height: 24.0),
        ElevatedButton(
          onPressed: event "refresh" {},
          child: Text(text: "Tentar Novamente"),
        ),$backButton
      ],
    ),
  ),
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
    return '''
widget emptyState = Center(
  child: Padding(
    padding: [24.0],
    child: Column(
      mainAxisAlignment: "center",
      crossAxisAlignment: "center",
      children: [
        SemanticHeader(text: "$title", level: 1),
        SizedBox(height: 16.0),
        Text(text: "$message", textAlign: "center"),$action
      ],
    ),
  ),
);
''';
  }

  // ---------------------------------------------------------------------
  // Static / already-valid screens (kept, with heading levels added and
  // the dashboard's literal interpolation replaced by text concatenation,
  // since RFW strings do not interpolate).
  // ---------------------------------------------------------------------

  static RfwScreenPayload _buildHomeScreen() {
    return const RfwScreenPayload(
      screenId: 'home',
      title: 'Acessilia',
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = Center(
  child: Padding(
    padding: [24.0],
    child: Column(
      mainAxisAlignment: "center",
      crossAxisAlignment: "center",
      children: [
        SemanticHeader(
          text: "Bem-vindo ao Acessilia",
          level: 1,
        ),
        SizedBox(height: 12.0),
        Text(
          text: "Transformando documentos. Gerando acessibilidade.",
          textAlign: "center",
        ),
        SizedBox(height: 32.0),
        ElevatedButton(
          onPressed: event "navigate" { screenId: "login" },
          child: Padding(
            padding: [16.0, 12.0],
            child: Text(text: "Entrar na sua conta"),
          ),
        ),
      ],
    ),
  ),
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
      level: 1,
    ),
    SizedBox(height: 8.0),
    Text(
      text: "Informe seu e-mail institucional e senha para continuar.",
    ),
    SizedBox(height: 24.0),
    AccessibleTextField(
      label: "E-mail",
      hint: "exemplo@ufg.br",
      initialValue: data.form.email,
      onChanged: event "fieldChanged" { key: "email" },
    ),
    SizedBox(height: 16.0),
    AccessibleTextField(
      label: "Senha",
      hint: "Digite sua senha",
      obscureText: true,
      initialValue: data.form.password,
      onChanged: event "fieldChanged" { key: "password" },
    ),
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "submit" { endpoint: "/api/v1/actions/login" },
      child: Text(text: "Entrar"),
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
        ? 'Os campos enviam eventos fieldChanged para atualizar o DynamicContent no cliente e submetem os dados via POST para o servidor Dart Shelf.'
        : 'A biblioteca local acessilia.accessibility expõe SemanticHeader e AccessibleCard com Semantics nativo do Flutter para leitores de tela.';

    return RfwScreenPayload(
      screenId: 'details',
      title: 'Detalhes',
      initialData: <String, Object>{
        'itemId': itemId,
        'heading': heading,
        'description': description,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = Padding(
  padding: [16.0],
  child: Column(
    crossAxisAlignment: "start",
    children: [
      SemanticHeader(
        text: data.heading,
        level: 1,
      ),
      SizedBox(height: 12.0),
      Text(
        text: ["Item: ", data.itemId],
        style: { fontWeight: "w600" },
      ),
      SizedBox(height: 12.0),
      Text(
        text: data.description,
      ),
      SizedBox(height: 24.0),
      Row(
        children: [
          ElevatedButton(
            onPressed: event "navigate" { screenId: "form" },
            child: Text(text: "Testar Formulário"),
          ),
          SizedBox(width: 12.0),
          OutlinedButton(
            onPressed: event "back" {},
            child: Text(text: "Voltar"),
          ),
        ],
      ),
    ],
  ),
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
      level: 1,
    ),
    SizedBox(height: 16.0),
    AccessibleTextField(
      label: "Seu nome",
      hint: "Ex.: Maria Silva",
      initialValue: data.form.name,
      onChanged: event "fieldChanged" { key: "name" },
    ),
    SizedBox(height: 12.0),
    AccessibleTextField(
      label: "Mensagem",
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
    ElevatedButton(
      onPressed: event "submit" { endpoint: "/api/v1/actions/submit" },
      child: Text(text: "Enviar para o Servidor"),
    ),
  ],
);
''',
    );
  }

  static RfwScreenPayload _buildDashboardScreen(
    Map<String, String> queryParams,
  ) {
    final userName = queryParams['userName'] ?? 'Usuário';
    final userRole = queryParams['role'] ?? 'DISCENTE';

    return RfwScreenPayload(
      screenId: 'dashboard',
      title: 'Painel do Usuário',
      initialData: <String, Object>{
        'userName': userName,
        'userRole': userRole,
        // SemanticHeader takes a single string, so compose it here.
        'heading': 'Bem-vindo, $userName',
        'roleLabel': 'Perfil: $userRole',
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(
      text: data.heading,
      level: 1,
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
            text: "Ações Rápidas",
            level: 2,
          ),
          SizedBox(height: 12.0),
          ElevatedButton(
            onPressed: event "navigate" { screenId: "materials" },
            child: Padding(
              padding: [16.0, 12.0],
              child: Text(text: "Materiais Acadêmicos"),
            ),
          ),
          SizedBox(height: 12.0),
          ElevatedButton(
            onPressed: event "navigate" { screenId: "courses" },
            child: Padding(
              padding: [16.0, 12.0],
              child: Text(text: "Meus Cursos"),
            ),
          ),
          SizedBox(height: 12.0),
          ElevatedButton(
            onPressed: event "navigate" { screenId: "preferences" },
            child: Padding(
              padding: [16.0, 12.0],
              child: Text(text: "Preferências de Acessibilidade"),
            ),
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    OutlinedButton(
      onPressed: event "navigate" { screenId: "home" },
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
      title: 'Player de Áudio',
      initialData: _merge(<String, Object>{
        'materialId': materialId,
        'materialTitle': '',
        'materialText': '',
      }, data),
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Player de Áudio", level: 1),
    SizedBox(height: 16.0),
    SemanticHeader(text: data.materialTitle, level: 2),
    SizedBox(height: 16.0),
    Text(text: data.materialText, maxLines: 8, overflow: "ellipsis"),
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "tts" { text: data.materialText },
      child: Text(text: "Sintetizar Áudio"),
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
        'form': <String, Object>{
          'contrastMode': 'normal',
          'highContrast': false,
          'dyslexiaFont': false,
          'fontSize': 16.0,
          'fontSizeLabel': 'Tamanho da Fonte: 16px',
          'preferredDownloadFormat': 'HTML',
          'readingRuler': false,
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
      text: "Preferências de Acessibilidade",
      level: 1,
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
            level: 2,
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
          Text(
            text: data.form.fontSizeLabel,
            style: { fontWeight: "w500" },
          ),
          SizedBox(height: 8.0),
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
            level: 2,
          ),
          SizedBox(height: 16.0),
          AccessibleSwitchTile(
            title: "Régua de Leitura",
            subtitle: "Linha guia para focar na linha atual (Alt+R)",
            value: data.form.readingRuler,
            onChanged: event "fieldChanged" { key: "readingRuler" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "submit" { endpoint: "/api/v1/usuarios/preferencias" },
      child: Padding(
        padding: [16.0, 12.0],
        child: Text(text: "Salvar Preferências"),
      ),
    ),
    SizedBox(height: 12.0),
    OutlinedButton(
      onPressed: event "navigate" { screenId: "dashboard" },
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

${_errorState('Erro ao carregar materiais')}
${_emptyState('Nenhum material disponível', 'Nenhum material acadêmico cadastrado no momento.', actionScreen: 'dashboard', actionLabel: 'Voltar ao Painel')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Materiais Acadêmicos", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 16.0],
      child: AccessibleCard(
        label: item.label,
        child: Column(
          crossAxisAlignment: "start",
          children: [
            SemanticHeader(
              text: item.title,
              level: 2,
            ),
            SizedBox(height: 8.0),
            Text(
              text: item.description,
              maxLines: 2,
              overflow: "ellipsis",
            ),
            SizedBox(height: 12.0),
            Row(
              children: [
                Text(
                  text: item.subjectLabel,
                  style: { fontWeight: "w600" },
                ),
                SizedBox(width: 8.0),
                Text(text: item.metaLabel),
                Expanded(child: SizedBox()),
                ElevatedButton(
                  onPressed: event "navigate" {
                    screenId: "material_detail",
                    id: item.id
                  },
                  child: Text(text: "Abrir"),
                ),
                SizedBox(width: 8.0),
                ElevatedButton(
                  onPressed: event "navigate" {
                    screenId: "tts_player",
                    id: item.id
                  },
                  child: Text(text: "Ouvir"),
                ),
              ],
            ),
          ],
        ),
      ),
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
        'materialTitle': 'Sem título',
        'subjectLabel': '',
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

${_errorState('Erro ao carregar material')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(
      text: data.materialTitle,
      level: 1,
    ),
    SizedBox(height: 8.0),
    Text(
      text: data.subjectLabel,
      style: { fontWeight: "w600" },
    ),
    SizedBox(height: 16.0),
    Text(text: data.description),
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "navigate" { screenId: "tts_player", id: data.materialId },
      child: Text(text: "Ouvir este material"),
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

  static RfwScreenPayload _buildCoursesScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'courses',
      title: 'Meus Cursos',
      initialData: _merge(<String, Object>{
        'state': 'empty',
        'errorMessage': '',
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
    SemanticHeader(text: "Meus Cursos", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 16.0],
      child: AccessibleCard(
        label: item.label,
        child: Column(
          crossAxisAlignment: "start",
          children: [
            SemanticHeader(
              text: item.name,
              level: 2,
            ),
            SizedBox(height: 8.0),
            Text(text: item.description),
            SizedBox(height: 12.0),
            Row(
              children: [
                Text(
                  text: item.codeLabel,
                  style: { fontWeight: "w600" },
                ),
                SizedBox(width: 8.0),
                Text(text: item.metaLabel),
                Expanded(child: SizedBox()),
                ElevatedButton(
                  onPressed: event "navigate" {
                    screenId: "course_detail",
                    id: item.id
                  },
                  child: Text(text: "Abrir"),
                ),
              ],
            ),
          ],
        ),
      ),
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
      level: 1,
    ),
    SizedBox(height: 8.0),
    Text(
      text: data.codeLabel,
      style: { fontWeight: "w600" },
    ),
    SizedBox(height: 16.0),
    Text(text: data.description),
    SizedBox(height: 24.0),
    SemanticHeader(text: "Turmas", level: 2),
    SizedBox(height: 12.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.name,
          subtitle: item.subtitle,
          trailing: ElevatedButton(
            onPressed: event "navigate" {
              screenId: "classes",
              courseId: data.courseId
            },
            child: Text(text: "Ver Turma"),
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
    SemanticHeader(text: "Turmas", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.name,
          subtitle: item.subtitle,
          trailing: ElevatedButton(
            onPressed: event "navigate" {
              screenId: "enrollments",
              id: item.id
            },
            child: Text(text: "Matrículas"),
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
    SemanticHeader(text: "Matrículas", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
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
      title: 'Avaliações',
      initialData: _merge(<String, Object>{
        'state': 'empty',
        'errorMessage': '',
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

${_errorState('Erro ao carregar avaliações')}
${_emptyState('Nenhuma avaliação', 'Nenhuma avaliação disponível no momento.', actionScreen: 'dashboard', actionLabel: 'Voltar ao Painel')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Avaliações", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 16.0],
      child: AccessibleCard(
        label: item.label,
        child: Column(
          crossAxisAlignment: "start",
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    text: item.title,
                    style: { fontWeight: "w600" },
                  ),
                ),
                Icon(
                  icon: 0xE838,
                  fontFamily: "MaterialIcons",
                  color: 4294951175,
                  size: 16.0,
                  semanticLabel: item.ratingLabel,
                ),
                SizedBox(width: 4.0),
                Text(text: item.ratingLabel),
              ],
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
    SemanticHeader(text: "Certificados", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.title,
          subtitle: item.subtitle,
          trailing: ElevatedButton(
            onPressed: event "navigate" {
              screenId: "certificate_detail",
              id: item.id
            },
            child: Text(text: "Ver"),
          ),
        ),
      ),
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
      level: 1,
    ),
    SizedBox(height: 8.0),
    Text(text: data.issuedLabel),
    SizedBox(height: 16.0),
    Text(text: data.description),
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "navigate" { screenId: "certificates" },
      child: Text(text: "Ver PDF do Certificado"),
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
        'items': <Map<String, Object>>[],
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
    SemanticHeader(text: "Solicitações de Acessibilidade", level: 1),
    SizedBox(height: 16.0),
    switch data.listState {
      "empty": Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Nenhuma solicitação", level: 2),
          SizedBox(height: 8.0),
          Text(text: "Você não possui solicitações de acessibilidade."),
        ],
      ),
      default: Column(
        crossAxisAlignment: "start",
        children: [
          ...for item in data.items: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              label: item.label,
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
        ],
      ),
    },
    SizedBox(height: 24.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Nova Solicitação", level: 2),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Tipo de Acessibilidade",
            hint: "Ex.: Leitor de tela, Alto contraste, Legendas",
            initialValue: data.form.type,
            onChanged: event "fieldChanged" { key: "type" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Descrição",
            hint: "Descreva sua necessidade",
            maxLines: 3,
            initialValue: data.form.description,
            onChanged: event "fieldChanged" { key: "description" },
          ),
          SizedBox(height: 16.0),
          ElevatedButton(
            onPressed: event "submit" { endpoint: "/api/v1/accessibility-requests" },
            child: Text(text: "Enviar Solicitação"),
          ),
        ],
      ),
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
    SemanticHeader(text: "Notificações", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          leading: Icon(
            icon: item.iconCode,
            fontFamily: "MaterialIcons",
            color: item.iconColor,
            semanticLabel: item.readLabel,
          ),
          title: item.title,
          subtitle: item.message,
          trailing: Text(
            text: item.createdLabel,
            style: { fontSize: 12.0 },
          ),
        ),
      ),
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
widget emptyState = Center(
  child: Padding(
    padding: [24.0],
    child: Column(
      mainAxisAlignment: "center",
      crossAxisAlignment: "center",
      children: [
        SemanticHeader(text: "Nenhuma instituição cadastrada", level: 1),
        SizedBox(height: 16.0),
        Text(text: "Nenhuma instituição encontrada.", textAlign: "center"),
        SizedBox(height: 24.0),
        ElevatedButton(
          onPressed: event "navigate" { screenId: "admin_institutions_form" },
          child: Text(text: "Criar Instituição"),
        ),
      ],
    ),
  ),
);
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Gerenciar Instituições", level: 1),
    SizedBox(height: 16.0),
    ElevatedButton(
      onPressed: event "navigate" { screenId: "admin_institutions_form" },
      child: Text(text: "Criar Instituição"),
    ),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.name,
          subtitle: item.subtitle,
          trailing: ElevatedButton(
            onPressed: event "navigate" {
              screenId: "admin_institutions_form",
              id: item.id
            },
            child: Text(text: "Editar"),
          ),
        ),
      ),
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
${_emptyState('Nenhum campus cadastrado', 'Nenhum campus encontrado para esta instituição.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Gerenciar Campi", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.name,
          subtitle: item.subtitle,
          trailing: ElevatedButton(
            onPressed: event "navigate" {
              screenId: "admin_campuses_form",
              id: item.id,
              institutionId: data.institutionId
            },
            child: Text(text: "Editar"),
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
${_emptyState('Nenhum departamento cadastrado', 'Nenhum departamento encontrado para este campus.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Gerenciar Departamentos", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.name,
          subtitle: item.subtitle,
          trailing: ElevatedButton(
            onPressed: event "navigate" {
              screenId: "admin_departments_form",
              id: item.id,
              campusId: data.campusId
            },
            child: Text(text: "Editar"),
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
${_emptyState('Nenhum período acadêmico cadastrado', 'Nenhum período acadêmico encontrado.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Períodos Acadêmicos", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.name,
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

  static RfwScreenPayload _buildAdminRolesScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'admin_roles',
      title: 'Roles do Sistema',
      initialData: _merge(<String, Object>{
        'state': 'empty',
        'errorMessage': '',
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

${_errorState('Erro ao carregar roles')}
${_emptyState('Nenhuma role cadastrada', 'Nenhuma role encontrada.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Roles do Sistema", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.name,
          subtitle: item.subtitle,
          trailing: Row(
            mainAxisSize: "min",
            children: [
              Text(
                text: item.statusLabel,
                style: { fontWeight: "w600" },
              ),
              SizedBox(width: 8.0),
              ElevatedButton(
                onPressed: event "navigate" {
                  screenId: "admin_roles_form",
                  id: item.id
                },
                child: Text(text: "Editar"),
              ),
            ],
          ),
        ),
      ),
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
    SemanticHeader(text: "Permissões", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.name,
          subtitle: item.subtitle,
          trailing: AccessibleIcon(
            icon: "info",
            label: item.infoLabel,
          ),
        ),
      ),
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
        'state': 'empty',
        'errorMessage': '',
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
    SemanticHeader(text: "Gerenciar Usuários", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.name,
          subtitle: item.subtitle,
          trailing: ElevatedButton(
            onPressed: event "navigate" {
              screenId: "admin_users_form",
              id: item.id
            },
            child: Text(text: "Editar"),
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

  static RfwScreenPayload _buildAdminUserRolesScreen(
    Map<String, String> queryParams,
    Map<String, Object> data,
  ) {
    final targetUserId = queryParams['targetUserId'] ?? '';

    return RfwScreenPayload(
      screenId: 'admin_user_roles',
      title: 'Roles do Usuário',
      initialData: _merge(<String, Object>{
        'targetUserId': targetUserId,
        'state': 'ready',
        'listState': 'empty',
        'errorMessage': '',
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

${_errorState('Erro ao carregar roles do usuário')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Roles atuais", level: 1),
    SizedBox(height: 16.0),
    switch data.listState {
      "empty": Text(text: "Este usuário não possui roles atribuídas."),
      default: Column(
        crossAxisAlignment: "start",
        children: [
          ...for item in data.items: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              label: item.label,
              child: AccessibleListTile(
                title: item.name,
                subtitle: item.subtitle,
                trailing: Icon(
                  icon: 0xE872,
                  fontFamily: "MaterialIcons",
                  color: 4294198070,
                  semanticLabel: item.removeLabel,
                ),
              ),
            ),
          ),
        ],
      ),
    },
    SizedBox(height: 24.0),
    SemanticHeader(text: "Adicionar Role", level: 2),
    SizedBox(height: 8.0),
    Text(text: "Funcionalidade de adicionar role em desenvolvimento."),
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
    SemanticHeader(text: "Logs de Auditoria", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
        child: AccessibleListTile(
          title: item.title,
          subtitle: item.subtitle,
          trailing: Text(text: item.indexLabel),
        ),
      ),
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
      title: 'Jobs de Processamento (bot-acess)',
      initialData: _merge(<String, Object>{
        'state': 'empty',
        'errorMessage': '',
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

${_errorState('Erro ao carregar jobs de processamento')}
${_emptyState('Nenhum job de processamento', 'Nenhum job do bot-acess encontrado.', backAction: true)}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Jobs de Processamento (bot-acess)", level: 1),
    SizedBox(height: 16.0),
    ...for item in data.items: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        label: item.label,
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

  static RfwScreenPayload _buildAdminBackupsScreen(Map<String, Object> data) {
    return RfwScreenPayload(
      screenId: 'admin_backups',
      title: 'Backups do Sistema',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'listState': 'empty',
        'errorMessage': '',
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

${_errorState('Erro ao carregar backups')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: "Backups do Sistema", level: 1),
    SizedBox(height: 16.0),
    switch data.listState {
      "empty": Text(text: "Nenhum backup encontrado."),
      default: Column(
        crossAxisAlignment: "start",
        children: [
          ...for item in data.items: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              label: item.label,
              child: AccessibleListTile(
                title: item.title,
                subtitle: item.subtitle,
                trailing: AccessibleIcon(
                  icon: "download",
                  label: item.downloadLabel,
                ),
              ),
            ),
          ),
        ],
      ),
    },
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "submit" { endpoint: "/api/v1/admin/backups" },
      child: Text(text: "Criar Backup Manual"),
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
        'versionLabel': 'Versão do Sistema: 1.0.0',
        'environmentLabel': 'Ambiente: production',
        'debugLabel': 'Debug Mode: Não',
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
    SemanticHeader(text: "Configurações do Sistema", level: 1),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Configurações Globais", level: 2),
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
          SemanticHeader(text: "Parâmetros de Integração", level: 2),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Bot-acess Webhook URL",
            hint: "URL do webhook do bot-acess",
            initialValue: data.form.botAcessWebhookUrl,
            onChanged: event "fieldChanged" { key: "botAcessWebhookUrl" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "URL Base SDUI",
            hint: "URL base do servidor SDUI",
            initialValue: data.form.sduiBaseUrl,
            onChanged: event "fieldChanged" { key: "sduiBaseUrl" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "submit" { endpoint: "/api/v1/admin/system-config" },
      child: Text(text: "Salvar Configurações"),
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
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar Instituição' : 'Nova Instituição',
        'submitLabel': isEditing ? 'Atualizar' : 'Criar',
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
    SemanticHeader(text: data.formTitle, level: 1),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados da Instituição", level: 2),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Código",
            hint: "Ex.: UFG",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Nome",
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
    Row(
      children: [
        Expanded(
          child: ElevatedButton(
            onPressed: event "submit" { endpoint: data.submitEndpoint },
            child: Text(text: data.submitLabel),
          ),
        ),
        SizedBox(width: 12.0),
        Expanded(
          child: OutlinedButton(
            onPressed: event "navigate" { screenId: "admin_institutions" },
            child: Text(text: "Cancelar"),
          ),
        ),
      ],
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
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar Campus' : 'Novo Campus',
        'submitLabel': isEditing ? 'Atualizar' : 'Criar',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/campuses?id=$campusId'
            : '/api/v1/admin/campuses',
        'form': <String, Object>{
          'id': campusId,
          'institutionId': institutionId,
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
    SemanticHeader(text: data.formTitle, level: 1),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados do Campus", level: 2),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Instituição (ID)",
            hint: "ID da instituição",
            initialValue: data.form.institutionId,
            onChanged: event "fieldChanged" { key: "institutionId" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Código",
            hint: "Ex.: GOI",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Nome",
            hint: "Ex.: Campus Goiânia",
            initialValue: data.form.name,
            onChanged: event "fieldChanged" { key: "name" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Cidade",
            hint: "Ex.: Goiânia",
            initialValue: data.form.city,
            onChanged: event "fieldChanged" { key: "city" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Estado (UF)",
            hint: "Ex.: GO",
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
    Row(
      children: [
        Expanded(
          child: ElevatedButton(
            onPressed: event "submit" { endpoint: data.submitEndpoint },
            child: Text(text: data.submitLabel),
          ),
        ),
        SizedBox(width: 12.0),
        Expanded(
          child: OutlinedButton(
            onPressed: event "navigate" {
              screenId: "admin_campuses",
              institutionId: data.form.institutionId
            },
            child: Text(text: "Cancelar"),
          ),
        ),
      ],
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
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar Departamento' : 'Novo Departamento',
        'submitLabel': isEditing ? 'Atualizar' : 'Criar',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/departments?id=$departmentId'
            : '/api/v1/admin/departments',
        'form': <String, Object>{
          'id': departmentId,
          'campusId': campusId,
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
    SemanticHeader(text: data.formTitle, level: 1),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados do Departamento", level: 2),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Campus (ID)",
            hint: "ID do campus",
            initialValue: data.form.campusId,
            onChanged: event "fieldChanged" { key: "campusId" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Código",
            hint: "Ex.: INF",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Nome",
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
    Row(
      children: [
        Expanded(
          child: ElevatedButton(
            onPressed: event "submit" { endpoint: data.submitEndpoint },
            child: Text(text: data.submitLabel),
          ),
        ),
        SizedBox(width: 12.0),
        Expanded(
          child: OutlinedButton(
            onPressed: event "navigate" {
              screenId: "admin_departments",
              campusId: data.form.campusId
            },
            child: Text(text: "Cancelar"),
          ),
        ),
      ],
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
        'isEditing': isEditing,
        'formTitle': isEditing
            ? 'Editar Período Acadêmico'
            : 'Novo Período Acadêmico',
        'submitLabel': isEditing ? 'Atualizar' : 'Criar',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/academic-periods?id=$periodId'
            : '/api/v1/admin/academic-periods',
        'form': <String, Object>{
          'id': periodId,
          'institutionId': institutionId,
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
    SemanticHeader(text: data.formTitle, level: 1),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados do Período", level: 2),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Instituição (ID)",
            hint: "ID da instituição",
            initialValue: data.form.institutionId,
            onChanged: event "fieldChanged" { key: "institutionId" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Código",
            hint: "Ex.: 2024.1",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Data Início (YYYY-MM-DD)",
            hint: "Ex.: 2024-02-01",
            initialValue: data.form.startDate,
            onChanged: event "fieldChanged" { key: "startDate" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Data Fim (YYYY-MM-DD)",
            hint: "Ex.: 2024-07-31",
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
    Row(
      children: [
        Expanded(
          child: ElevatedButton(
            onPressed: event "submit" { endpoint: data.submitEndpoint },
            child: Text(text: data.submitLabel),
          ),
        ),
        SizedBox(width: 12.0),
        Expanded(
          child: OutlinedButton(
            onPressed: event "navigate" {
              screenId: "admin_academic_periods",
              institutionId: data.form.institutionId
            },
            child: Text(text: "Cancelar"),
          ),
        ),
      ],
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
      title: isEditing ? 'Editar Role' : 'Nova Role',
      initialData: _merge(<String, Object>{
        'state': 'ready',
        'errorMessage': '',
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar Role' : 'Nova Role',
        'submitLabel': isEditing ? 'Atualizar' : 'Criar',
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

${_errorState('Erro ao carregar role')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.formTitle, level: 1),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados da Role", level: 2),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Código",
            hint: "Ex.: ADMIN",
            initialValue: data.form.code,
            onChanged: event "fieldChanged" { key: "code" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Nome",
            hint: "Ex.: Administrador",
            initialValue: data.form.name,
            onChanged: event "fieldChanged" { key: "name" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Descrição",
            hint: "Descrição da role",
            initialValue: data.form.description,
            onChanged: event "fieldChanged" { key: "description" },
          ),
          SizedBox(height: 12.0),
          AccessibleSwitchTile(
            title: "Role do Sistema",
            subtitle: "Roles do sistema não podem ser removidas",
            value: data.form.isSystem,
            onChanged: event "fieldChanged" { key: "isSystem" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    Row(
      children: [
        Expanded(
          child: ElevatedButton(
            onPressed: event "submit" { endpoint: data.submitEndpoint },
            child: Text(text: data.submitLabel),
          ),
        ),
        SizedBox(width: 12.0),
        Expanded(
          child: OutlinedButton(
            onPressed: event "navigate" { screenId: "admin_roles" },
            child: Text(text: "Cancelar"),
          ),
        ),
      ],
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
        'isEditing': isEditing,
        'formTitle': isEditing ? 'Editar Usuário' : 'Novo Usuário',
        'submitLabel': isEditing ? 'Atualizar' : 'Criar',
        'submitEndpoint': isEditing
            ? '/api/v1/admin/users?id=$userId'
            : '/api/v1/admin/users',
        'passwordLabel': isEditing ? 'Nova Senha (opcional)' : 'Senha',
        'passwordHint': isEditing
            ? 'Deixe em branco para não alterar'
            : 'Ex.: Temp@123456',
        'form': <String, Object>{
          'id': userId,
          'name': '',
          'email': '',
          'password': '',
          'status': 'ACTIVE',
          'institutionId': '',
          'campusId': '',
          'departmentId': '',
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
    SemanticHeader(text: data.formTitle, level: 1),
    SizedBox(height: 16.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(text: "Dados Pessoais", level: 2),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Nome",
            hint: "Ex.: João Silva",
            initialValue: data.form.name,
            onChanged: event "fieldChanged" { key: "name" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "E-mail",
            hint: "Ex.: joao@ufg.br",
            initialValue: data.form.email,
            onChanged: event "fieldChanged" { key: "email" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: data.passwordLabel,
            hint: data.passwordHint,
            obscureText: true,
            initialValue: data.form.password,
            onChanged: event "fieldChanged" { key: "password" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Status",
            hint: "ACTIVE, INACTIVE, BLOCKED",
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
          SemanticHeader(text: "Vínculo Institucional (opcional)", level: 2),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Instituição (ID)",
            hint: "ID da instituição",
            initialValue: data.form.institutionId,
            onChanged: event "fieldChanged" { key: "institutionId" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Campus (ID)",
            hint: "ID do campus",
            initialValue: data.form.campusId,
            onChanged: event "fieldChanged" { key: "campusId" },
          ),
          SizedBox(height: 12.0),
          AccessibleTextField(
            label: "Departamento (ID)",
            hint: "ID do departamento",
            initialValue: data.form.departmentId,
            onChanged: event "fieldChanged" { key: "departmentId" },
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
            text: "Roles (códigos separados por vírgula)",
            level: 2,
          ),
          SizedBox(height: 16.0),
          AccessibleTextField(
            label: "Roles",
            hint: "Ex.: ADMINISTRADOR, PROFESSOR, ALUNO",
            initialValue: data.form.roleCodes,
            onChanged: event "fieldChanged" { key: "roleCodes" },
          ),
        ],
      ),
    ),
    SizedBox(height: 24.0),
    Row(
      children: [
        Expanded(
          child: ElevatedButton(
            onPressed: event "submit" { endpoint: data.submitEndpoint },
            child: Text(text: data.submitLabel),
          ),
        ),
        SizedBox(width: 12.0),
        Expanded(
          child: OutlinedButton(
            onPressed: event "navigate" { screenId: "admin_users" },
            child: Text(text: "Cancelar"),
          ),
        ),
      ],
    ),
  ],
);
''',
    );
  }
}
