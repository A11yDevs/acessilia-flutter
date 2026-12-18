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
class ScreenBuilders {
  static RfwScreenPayload? buildScreen(
    String screenId, {
    Map<String, String> queryParams = const <String, String>{},
  }) {
    switch (screenId) {
      case 'home':
        return _buildHomeScreen(queryParams);
      case 'dashboard':
        return _buildDashboardScreen(queryParams);
      case 'preferences':
        return _buildPreferencesScreen(queryParams);
      case 'materials':
        return _buildMaterialsScreen(queryParams);
      case 'material_detail':
        return _buildMaterialDetailScreen(queryParams);
      case 'tts_player':
        return _buildTtsPlayerScreen(queryParams);
      case 'login':
        return _buildLoginScreen();
      case 'details':
        return _buildDetailsScreen(queryParams);
      case 'form':
        return _buildFormScreen();
      case 'courses':
        return _buildCoursesScreen(queryParams);
      case 'course_detail':
        return _buildCourseDetailScreen(queryParams);
      case 'classes':
        return _buildClassesScreen(queryParams);
      case 'enrollments':
        return _buildEnrollmentsScreen(queryParams);
      case 'reviews':
        return _buildReviewsScreen(queryParams);
      case 'certificates':
        return _buildCertificatesScreen(queryParams);
      case 'certificate_detail':
        return _buildCertificateDetailScreen(queryParams);
      case 'accessibility_requests':
        return _buildAccessibilityRequestsScreen(queryParams);
      case 'notifications':
        return _buildNotificationsScreen(queryParams);
      case 'admin_institutions':
        return _buildAdminInstitutionsScreen(queryParams);
      case 'admin_institutions_form':
        return _buildAdminInstitutionFormScreen(queryParams);
      case 'admin_campuses':
        return _buildAdminCampusesScreen(queryParams);
      case 'admin_campuses_form':
        return _buildAdminCampusFormScreen(queryParams);
      case 'admin_departments':
        return _buildAdminDepartmentsScreen(queryParams);
      case 'admin_departments_form':
        return _buildAdminDepartmentFormScreen(queryParams);
      case 'admin_academic_periods':
        return _buildAdminAcademicPeriodsScreen(queryParams);
      case 'admin_academic_periods_form':
        return _buildAdminAcademicPeriodFormScreen(queryParams);
      case 'admin_roles':
        return _buildAdminRolesScreen(queryParams);
      case 'admin_roles_form':
        return _buildAdminRoleFormScreen(queryParams);
      case 'admin_permissions':
        return _buildAdminPermissionsScreen(queryParams);
      case 'admin_users':
        return _buildAdminUsersScreen(queryParams);
      case 'admin_users_form':
        return _buildAdminUserFormScreen(queryParams);
      case 'admin_user_roles':
        return _buildAdminUserRolesScreen(queryParams);
      case 'admin_audit_logs':
        return _buildAdminAuditLogsScreen(queryParams);
      case 'admin_processing_jobs':
        return _buildAdminProcessingJobsScreen(queryParams);
      case 'admin_backups':
        return _buildAdminBackupsScreen(queryParams);
      case 'admin_system_config':
        return _buildAdminSystemConfigScreen(queryParams);
      case 'code_reader':
        return _buildCodeReaderScreen(queryParams);
      default:
        return null;
    }
  }

  static RfwScreenPayload _buildHomeScreen(Map<String, String> queryParams) {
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
        SizedBox(height: 12.0),
        OutlinedButton(
          onPressed: event "navigate" { screenId: "code_reader" },
          child: Padding(
            padding: [16.0, 12.0],
            child: Text(text: "Leitor de código acessível"),
          ),
        ),
      ],
    ),
  ),
);
''',
    );
  }

  /// Exemplo do Acessilia Code Reader. É o mesmo código da CST embutida no
  /// app (assets/code_reader/samples), então a tela funciona em modo somente
  /// leitura mesmo sem a biblioteca nativa do Tree-sitter.
  static const String codeReaderSample = '''function calcularFrete(peso, destino) {
  const taxaBase = 10;
  if (peso > 30 && destino !== "local") {
    return taxaBase + peso * 1.5;
  } else if (peso === 0) {
    return 0;
  }
  const ajustar = (valor) => valor * 1.1;
  return ajustar(taxaBase);
}
''';

  /// Exemplo em Python, o mesmo da CST embutida (samples/exemplo.python.cst.json).
  static const String codeReaderSamplePython = '''def calcular_frete(peso, destino):
    taxa_base = 10
    if peso > 30 and destino != "local":
        return taxa_base + peso * 1.5
    elif peso == 0:
        return 0
    ajustar = lambda valor: valor * 1.1
    return ajustar(taxa_base)
''';

  /// Exemplo em Java, o mesmo da CST embutida (samples/exemplo.java.cst.json).
  static const String codeReaderSampleJava = '''public class Frete {
    public static double calcularFrete(double peso, String destino) {
        double taxaBase = 10;
        if (peso > 30 && !destino.equals("local")) {
            return taxaBase + peso * 1.5;
        } else if (peso == 0) {
            return 0;
        }
        Function<Double, Double> ajustar = valor -> valor * 1.1;
        return ajustar.apply(taxaBase);
    }
}
''';

  static RfwScreenPayload _buildCodeReaderScreen(Map<String, String> queryParams) {
    // `language` escolhe o exemplo inicial. Sem ele, a linguagem não vai no
    // payload e o app usa a preferida da pessoa (o seletor troca na tela).
    final (language, source, title) = switch (queryParams['language']) {
      'python' => ('python', codeReaderSamplePython, 'calcular_frete.py'),
      'java' => ('java', codeReaderSampleJava, 'Frete.java'),
      'javascript' => ('javascript', codeReaderSample, 'calcular-frete.js'),
      _ => (null, codeReaderSample, 'calcular-frete.js'),
    };
    return RfwScreenPayload(
      screenId: 'code_reader',
      title: 'Leitor de código',
      initialData: <String, Object>{
        'code': <String, Object>{
          'source': source,
          'title': queryParams['title'] ?? title,
          if (language != null) 'language': language,
        },
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.code;

widget root = Column(
  crossAxisAlignment: "stretch",
  children: [
    Expanded(
      child: CodeNavigator(
        source: data.code.source,
        title: data.code.title,
        language: data.code.language,
        locale: "pt-BR",
      ),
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
        'form': <String, Object>{
          'email': '',
          'password': '',
        },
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

  static RfwScreenPayload _buildDashboardScreen(Map<String, String> queryParams) {
    final userName = queryParams['userName'] ?? 'Usuário';
    final userRole = queryParams['role'] ?? 'DISCENTE';

    return RfwScreenPayload(
      screenId: 'dashboard',
      title: 'Painel do Usuário',
      initialData: <String, Object>{
        'userName': userName,
        'userRole': userRole,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = ListView(
  padding: [24.0],
  children: [
    SemanticHeader(
      text: "Bem-vindo, \${data.userName}",
    ),
    SizedBox(height: 8.0),
    Text(
      text: "Perfil: \${data.userRole}",
    ),
    SizedBox(height: 24.0),
    AccessibleCard(
      child: Column(
        crossAxisAlignment: "start",
        children: [
          SemanticHeader(
            text: "Ações Rápidas",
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

  static RfwScreenPayload _buildPreferencesScreen(Map<String, String> queryParams) {
    final userId = queryParams['userId'] ?? 'default';

    return RfwScreenPayload(
      screenId: 'preferences',
      title: 'Preferências de Acessibilidade',
      initialData: <String, Object>{
        'userId': userId,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/usuarios/preferencias?userId=\${data.userId}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar preferências"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final data = snapshot.data as Map<String, dynamic>;
    if (data.containsKey('error')) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Permissão negada"),
            SizedBox(height: 16.0),
            Text(text: data['error'] as String),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "navigate" { screenId: "dashboard" },
              child: Text(text: "Voltar ao Painel"),
            ),
          ],
        ),
      );
    }
    final contrastMode = data['contrastMode'] as String? ?? 'normal';
    final fontSize = data['fontSize'] as int? ?? 16;
    final dyslexiaFont = data['dyslexiaFont'] as bool? ?? false;
    final preferredDownloadFormat = data['preferredDownloadFormat'] as String? ?? 'HTML';
    final highContrast = contrastMode == 'high';

    return ListView(
      padding: [24.0],
      children: [
        SemanticHeader(
          text: "Preferências de Acessibilidade",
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
              ),
              SizedBox(height: 16.0),
              AccessibleSwitchTile(
                title: "Alto Contraste",
                subtitle: "Aumenta o contraste das cores para melhor legibilidade",
                value: highContrast,
                onChanged: event "fieldChanged" { key: "contrastMode" value: (highContrast ? "normal" : "high") },
              ),
              SizedBox(height: 12.0),
              AccessibleSwitchTile(
                title: "Fonte para Dislexia",
                subtitle: "Usa fonte OpenDyslexic para facilitar leitura",
                value: dyslexiaFont,
                onChanged: event "fieldChanged" { key: "dyslexiaFont" },
              ),
              SizedBox(height: 16.0),
              Text(
                text: "Tamanho da Fonte: [fontSize]px",
                style: { fontWeight: "w500" },
              ),
              SizedBox(height: 8.0),
              Slider(
                value: fontSize.toDouble(),
                min: 12.0,
                max: 28.0,
                divisions: 16,
                label: "[fontSize]px",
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
              ),
              SizedBox(height: 16.0),
              AccessibleSwitchTile(
                title: "Régua de Leitura",
                subtitle: "Linha guia para focar na linha atual (Alt+R)",
                value: false,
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
  },
);
''',
    );
  }

  static RfwScreenPayload _buildMaterialsScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'materials',
      title: 'Materiais Acadêmicos',
      initialData: <String, Object>{
        'materials': <List<Map<String, Object>>>[],
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/materials'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar materiais"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final materials = snapshot.data['materials'] as List<dynamic>;
    if (materials.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum material disponível"),
            SizedBox(height: 16.0),
            Text(text: "Nenhum material acadêmico cadastrado no momento."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "navigate" { screenId: "dashboard" },
              child: Text(text: "Voltar ao Painel"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: materials.length,
      itemBuilder: (context, index) {
        final material = materials[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(
                text: material['title'] as String? ?? 'Sem título',
              ),
              SizedBox(height: 8.0),
              Text(
                text: material['description'] as String? ?? '',
                maxLines: 2,
                overflow: "ellipsis",
              ),
              SizedBox(height: 12.0),
              Row(
                children: [
                  if (material['subject'] != null)
                    Chip(
                      label: Text(text: material['subject'] as String),
                    ),
                  SizedBox(width: 8.0),
                  if (material['difficulty'] != null)
                    Chip(
                      label: Text(text: "Nível: ${material['difficulty']}"),
                    ),
                  Expanded(child: SizedBox()),
                  ElevatedButton(
                    onPressed: event "navigate" { 
                      screenId: "material_detail" 
                      id: material['id'].toString()
                    },
                    child: Text(text: "Abrir"),
                  ),
                  SizedBox(width: 8.0),
                  ElevatedButton(
                    onPressed: event "navigate" { 
                      screenId: "tts_player" 
                      id: material['id'].toString()
                    },
                    child: Text(text: "Ouvir"),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildMaterialDetailScreen(Map<String, String> queryParams) {
    final materialId = queryParams['id'] ?? '';

    return RfwScreenPayload(
      screenId: 'material_detail',
      title: 'Detalhes do Material',
      initialData: <String, Object>{
        'materialId': materialId,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/materials/\${data.materialId}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar material"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final material = snapshot.data as Map<String, dynamic>;
    return ListView(
      padding: [16.0],
      children: [
        SemanticHeader(
          text: material['title'] as String? ?? 'Sem título',
        ),
        SizedBox(height: 8.0),
        if (material['subject'] != null)
          Chip(label: Text(text: material['subject'] as String)),
        SizedBox(height: 16.0),
        Text(text: material['description'] as String? ?? ''),
        SizedBox(height: 24.0),
        ElevatedButton(
          onPressed: event "navigate" { screenId: "tts_player" id: data.materialId },
          child: Text(text: "Ouvir este material"),
        ),
        SizedBox(height: 12.0),
        OutlinedButton(
          onPressed: event "back" {},
          child: Text(text: "Voltar"),
        ),
      ],
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildTtsPlayerScreen(Map<String, String> queryParams) {
    final materialId = queryParams['id'] ?? '';

    return RfwScreenPayload(
      screenId: 'tts_player',
      title: 'Player de Áudio',
      initialData: <String, Object>{
        'materialId': materialId,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = Column(
  crossAxisAlignment: "start",
  children: [
    SemanticHeader(text: "Player de Áudio"),
    SizedBox(height: 16.0),
    Text(text: data.materialTitle),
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

  static RfwScreenPayload _buildCoursesScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'courses',
      title: 'Meus Cursos',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/academic/courses'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar cursos"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final data = snapshot.data as Map<String, dynamic>;
    if (data.containsKey('error')) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Permissão negada"),
            SizedBox(height: 16.0),
            Text(text: data['error'] as String),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "navigate" { screenId: "dashboard" },
              child: Text(text: "Voltar ao Painel"),
            ),
          ],
        ),
      );
    }
    final courses = data['courses'] as List<dynamic>;
    if (courses.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum curso disponível"),
            SizedBox(height: 16.0),
            Text(text: "Você não está matriculado em nenhum curso no momento."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "navigate" { screenId: "dashboard" },
              child: Text(text: "Voltar ao Painel"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: courses.length,
      itemBuilder: (context, index) {
        final course = courses[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(
                text: course['name'] as String? ?? 'Sem nome',
              ),
              SizedBox(height: 8.0),
              Text(
                text: course['description'] as String? ?? '',
                maxLines: 2,
                overflow: "ellipsis",
              ),
              SizedBox(height: 12.0),
              Row(
                children: [
                  if (course['code'] != null)
                    Chip(label: Text(text: course['code'] as String)),
                  SizedBox(width: 8.0),
                  if (course['semester'] != null)
                    Chip(label: Text(text: course['semester'] as String)),
                  Expanded(child: SizedBox()),
                  ElevatedButton(
                    onPressed: event "navigate" { 
                      screenId: "course_detail" 
                      id: course['id'].toString()
                    },
                    child: Text(text: "Abrir"),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildCourseDetailScreen(Map<String, String> queryParams) {
    final courseId = queryParams['id'] ?? '';

    return RfwScreenPayload(
      screenId: 'course_detail',
      title: 'Detalhes do Curso',
      initialData: <String, Object>{
        'courseId': courseId,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/academic/courses/\${data.courseId}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar curso"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final course = snapshot.data as Map<String, dynamic>;
    return ListView(
      padding: [16.0],
      children: [
        SemanticHeader(
          text: course['name'] as String? ?? 'Sem nome',
        ),
        SizedBox(height: 8.0),
        if (course['code'] != null)
          Chip(label: Text(text: course['code'] as String)),
        SizedBox(height: 16.0),
        Text(text: course['description'] as String? ?? ''),
        SizedBox(height: 24.0),
        SemanticHeader(text: "Turmas"),
        SizedBox(height: 12.0),
        ...((course['classes'] as List<dynamic>? ?? [])).map((cls) => AccessibleCard(
          margin: [0.0, 0.0, 0.0, 12.0],
          child: ListTile(
            title: Text(text: cls['name'] as String? ?? ''),
            subtitle: Text(text: "Professor: ${cls['teacher'] ?? ''}"),
            trailing: ElevatedButton(
              onPressed: event "navigate" { screenId: "classes" id: cls['id'].toString() },
              child: Text(text: "Ver Turma"),
            ),
          ),
        )).toList(),
        SizedBox(height: 24.0),
        OutlinedButton(
          onPressed: event "back" {},
          child: Text(text: "Voltar"),
        ),
      ],
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildClassesScreen(Map<String, String> queryParams) {
    final courseId = queryParams['courseId'] ?? '';

    return RfwScreenPayload(
      screenId: 'classes',
      title: 'Turmas',
      initialData: <String, Object>{
        'courseId': courseId,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/academic/courses/\${data.courseId}/classes'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar turmas"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final classes = snapshot.data['classes'] as List<dynamic>;
    if (classes.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhuma turma disponível"),
            SizedBox(height: 16.0),
            Text(text: "Este curso não possui turmas cadastradas."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "back" {},
              child: Text(text: "Voltar"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: classes.length,
      itemBuilder: (context, index) {
        final cls = classes[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: cls['name'] as String? ?? ''),
            subtitle: Text(text: "Professor: ${cls['teacher'] ?? ''} - ${cls['schedule'] ?? ''}"),
            trailing: ElevatedButton(
              onPressed: event "navigate" { screenId: "enrollments" id: cls['id'].toString() },
              child: Text(text: "Matrículas"),
            ),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildEnrollmentsScreen(Map<String, String> queryParams) {
    final classId = queryParams['id'] ?? '';

    return RfwScreenPayload(
      screenId: 'enrollments',
      title: 'Matrículas',
      initialData: <String, Object>{
        'classId': classId,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/academic/classes/\${data.classId}/enrollments'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar matrículas"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final enrollments = snapshot.data['enrollments'] as List<dynamic>;
    if (enrollments.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhuma matrícula"),
            SizedBox(height: 16.0),
            Text(text: "Esta turma não possui alunos matriculados."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "back" {},
              child: Text(text: "Voltar"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: enrollments.length,
      itemBuilder: (context, index) {
        final enrollment = enrollments[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: enrollment['student_name'] as String? ?? ''),
            subtitle: Text(text: "Status: ${enrollment['status'] ?? ''} - ${enrollment['enrolled_at'] ?? ''}"),
            trailing: Chip(label: Text(text: enrollment['status'] as String? ?? '')),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildReviewsScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'reviews',
      title: 'Avaliações',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/reviews'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar avaliações"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final reviews = snapshot.data['reviews'] as List<dynamic>;
    if (reviews.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhuma avaliação"),
            SizedBox(height: 16.0),
            Text(text: "Nenhuma avaliação disponível no momento."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "navigate" { screenId: "dashboard" },
              child: Text(text: "Voltar ao Painel"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: reviews.length,
      itemBuilder: (context, index) {
        final review = reviews[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: Column(
            crossAxisAlignment: "start",
            children: [
              Row(
                children: [
                  Expanded(child: Text(text: review['user_name'] as String? ?? '', style: { fontWeight: "w600" })),
                  Row(
                    children: List.generate(5, (i) => Icon(
                      Icons.star,
                      color: i < (review['rating'] as int? ?? 0) ? Colors.amber : Colors.grey,
                      size: 16,
                    )),
                  ),
                ],
              ),
              SizedBox(height: 8.0),
              Text(text: review['comment'] as String? ?? ''),
              SizedBox(height: 8.0),
              Text(text: review['created_at'] as String? ?? '', style: { fontSize: 12.0, color: "gray" }),
            ],
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildCertificatesScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'certificates',
      title: 'Certificados',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/certificates'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar certificados"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final certificates = snapshot.data['certificates'] as List<dynamic>;
    if (certificates.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum certificado"),
            SizedBox(height: 16.0),
            Text(text: "Você não possui certificados emitidos."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "navigate" { screenId: "dashboard" },
              child: Text(text: "Voltar ao Painel"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: certificates.length,
      itemBuilder: (context, index) {
        final cert = certificates[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: cert['course_name'] as String? ?? ''),
            subtitle: Text(text: "Emitido em: ${cert['issued_at'] ?? ''}"),
            trailing: ElevatedButton(
              onPressed: event "navigate" { screenId: "certificate_detail" id: cert['id'].toString() },
              child: Text(text: "Ver"),
            ),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAccessibilityRequestsScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'accessibility_requests',
      title: 'Solicitações de Acessibilidade',
      initialData: <String, Object>{
        'form': <String, Object>{
          'type': '',
          'description': '',
        },
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/accessibility_requests'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar solicitações"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final requests = snapshot.data as List<dynamic>;
    return Column(
      children: [
        if (requests.isEmpty)
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SemanticHeader(text: "Nenhuma solicitação"),
                  SizedBox(height: 16.0),
                  Text(text: "Você não possui solicitações de acessibilidade."),
                ],
              ),
            )
        else
          Expanded(
            child: ListView.builder(
              padding: [16.0],
              itemCount: requests.length,
              itemBuilder: (context, index) {
                final req = requests[index] as Map<String, dynamic>;
                return AccessibleCard(
                  margin: [0.0, 0.0, 0.0, 16.0],
                  child: ListTile(
                    title: Text(text: req['type'] as String? ?? ''),
                    subtitle: Text(text: "Status: ${req['status'] ?? ''} - ${req['created_at'] ?? ''}"),
                    trailing: Chip(label: Text(text: req['status'] as String? ?? '')),
                  ),
                );
              },
            ),
          ),
        SizedBox(height: 24.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Nova Solicitação"),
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
  },
);
''',
    );
  }

  static RfwScreenPayload _buildNotificationsScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'notifications',
      title: 'Notificações',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/notifications'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar notificações"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final notifications = snapshot.data as List<dynamic>;
    if (notifications.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhuma notificação"),
            SizedBox(height: 16.0),
            Text(text: "Você não possui notificações no momento."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "navigate" { screenId: "dashboard" },
              child: Text(text: "Voltar ao Painel"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: notifications.length,
      itemBuilder: (context, index) {
        final notif = notifications[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            leading: Icon(
              notif['read'] == true ? Icons.mark_email_read : Icons.mark_email_unread,
              color: notif['read'] == true ? Colors.grey : Colors.blue,
            ),
            title: Text(text: notif['title'] as String? ?? ''),
            subtitle: Text(text: notif['message'] as String? ?? ''),
            trailing: Text(text: notif['created_at'] as String? ?? '', style: { fontSize: 12.0 }),
            onTap: () => print('Notification tapped: ${notif['id']}'),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildCertificateDetailScreen(Map<String, String> queryParams) {
    final certificateId = queryParams['id'] ?? '';

    return RfwScreenPayload(
      screenId: 'certificate_detail',
      title: 'Detalhes do Certificado',
      initialData: <String, Object>{
        'certificateId': certificateId,
      },
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/certificates/\${data.certificateId}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar certificado"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final cert = snapshot.data as Map<String, dynamic>;
    return ListView(
      padding: [16.0],
      children: [
        SemanticHeader(
          text: cert['course_name'] as String? ?? 'Sem nome',
        ),
        SizedBox(height: 8.0),
        Text(text: "Emitido em: ${cert['issued_at'] ?? ''}"),
        SizedBox(height: 16.0),
        Text(text: cert['description'] as String? ?? ''),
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
  },
);
''',
    );
  }

  // ==================== ADMIN SCREEN BUILDERS ====================

  static RfwScreenPayload _buildAdminInstitutionsScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'admin_institutions',
      title: 'Gerenciar Instituições',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/institutions'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar instituições"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final institutions = (snapshot.data as Map<String, dynamic>)['institutions'] as List<dynamic>? ?? [];
    if (institutions.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhuma instituição cadastrada"),
            SizedBox(height: 16.0),
            Text(text: "Nenhuma instituição encontrada."),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "navigate" { screenId: "admin_institutions_form" },
              child: Text(text: "Criar Instituição"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: institutions.length,
      itemBuilder: (context, index) {
        final inst = institutions[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: inst['name'] as String? ?? ''),
            subtitle: Text(text: "Código: ${inst['code'] ?? ''} - ${inst['status'] ?? ''}"),
            trailing: ElevatedButton(
              onPressed: event "navigate" { screenId: "admin_institutions_form" id: inst['id'].toString() },
              child: Text(text: "Editar"),
            ),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminCampusesScreen(Map<String, String> queryParams) {
    final institutionId = queryParams['institutionId'] ?? '';
    return RfwScreenPayload(
      screenId: 'admin_campuses',
      title: 'Gerenciar Campi',
      initialData: <String, Object>{'institutionId': institutionId},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/campuses?institutionId=\${data.institutionId}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar campi"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final campuses = (snapshot.data as Map<String, dynamic>)['campuses'] as List<dynamic>? ?? [];
    if (campuses.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum campus cadastrado"),
            SizedBox(height: 16.0),
            Text(text: "Nenhum campus encontrado para esta instituição."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "back" {},
              child: Text(text: "Voltar"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: campuses.length,
      itemBuilder: (context, index) {
        final campus = campuses[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: campus['name'] as String? ?? ''),
            subtitle: Text(text: "Código: ${campus['code'] ?? ''} - ${campus['city'] ?? ''}/${campus['state'] ?? ''}"),
            trailing: ElevatedButton(
              onPressed: event "navigate" { screenId: "admin_campuses_form" id: campus['id'].toString() institutionId: data.institutionId },
              child: Text(text: "Editar"),
            ),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminDepartmentsScreen(Map<String, String> queryParams) {
    final campusId = queryParams['campusId'] ?? '';
    return RfwScreenPayload(
      screenId: 'admin_departments',
      title: 'Gerenciar Departamentos',
      initialData: <String, Object>{'campusId': campusId},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/departments?campusId=\${data.campusId}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar departamentos"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final departments = (snapshot.data as Map<String, dynamic>)['departments'] as List<dynamic>? ?? [];
    if (departments.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum departamento cadastrado"),
            SizedBox(height: 16.0),
            Text(text: "Nenhum departamento encontrado para este campus."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "back" {},
              child: Text(text: "Voltar"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: departments.length,
      itemBuilder: (context, index) {
        final dept = departments[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: dept['name'] as String? ?? ''),
            subtitle: Text(text: "Código: ${dept['code'] ?? ''}"),
            trailing: ElevatedButton(
              onPressed: event "navigate" { screenId: "admin_departments_form" id: dept['id'].toString() campusId: data.campusId },
              child: Text(text: "Editar"),
            ),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminAcademicPeriodsScreen(Map<String, String> queryParams) {
    final institutionId = queryParams['institutionId'] ?? '';
    return RfwScreenPayload(
      screenId: 'admin_academic_periods',
      title: 'Períodos Acadêmicos',
      initialData: <String, Object>{'institutionId': institutionId},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/academic-periods?institutionId=\${data.institutionId}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar períodos acadêmicos"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final periods = (snapshot.data as Map<String, dynamic>)['academicPeriods'] as List<dynamic>? ?? [];
    if (periods.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum período acadêmico cadastrado"),
            SizedBox(height: 16.0),
            Text(text: "Nenhum período acadêmico encontrado."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "back" {},
              child: Text(text: "Voltar"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: periods.length,
      itemBuilder: (context, index) {
        final period = periods[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: period['code'] as String? ?? ''),
            subtitle: Text(text: "Início: ${period['startDate'] ?? ''} - Fim: ${period['endDate'] ?? ''}"),
            trailing: Chip(label: Text(text: period['isActive'] == 1 ? 'Ativo' : 'Inativo')),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminRolesScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'admin_roles',
      title: 'Roles do Sistema',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/roles'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar roles"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final roles = (snapshot.data as Map<String, dynamic>)['roles'] as List<dynamic>? ?? [];
    return ListView.builder(
      padding: [16.0],
      itemCount: roles.length,
      itemBuilder: (context, index) {
        final role = roles[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: role['name'] as String? ?? ''),
            subtitle: Text(text: "Código: ${role['code'] ?? ''} - ${role['description'] ?? ''}"),
            trailing: Chip(label: Text(text: role['isSystem'] == 1 ? 'Sistema' : 'Custom')),
            onTap: () => print('Role selected: ${role['code']}'),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminPermissionsScreen(Map<String, String> queryParams) {
    final module = queryParams['module'] ?? '';
    return RfwScreenPayload(
      screenId: 'admin_permissions',
      title: 'Permissões',
      initialData: <String, Object>{'module': module},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/permissions?module=\${data.module}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar permissões"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final permissions = (snapshot.data as Map<String, dynamic>)['permissions'] as List<dynamic>? ?? [];
    return ListView.builder(
      padding: [16.0],
      itemCount: permissions.length,
      itemBuilder: (context, index) {
        final perm = permissions[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: perm['name'] as String? ?? ''),
            subtitle: Text(text: "Código: ${perm['code'] ?? ''} - Módulo: ${perm['module'] ?? ''}"),
            trailing: IconButton(
              icon: Icon(Icons.info_outline),
              onPressed: () => print('Permission: ${perm['code']}'),
            ),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminUsersScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'admin_users',
      title: 'Gerenciar Usuários',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/users'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar usuários"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final users = (snapshot.data as Map<String, dynamic>)['users'] as List<dynamic>? ?? [];
    if (users.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum usuário cadastrado"),
            SizedBox(height: 16.0),
            Text(text: "Nenhum usuário encontrado."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "back" {},
              child: Text(text: "Voltar"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: users.length,
      itemBuilder: (context, index) {
        final user = users[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 16.0],
          child: ListTile(
            title: Text(text: user['name'] as String? ?? ''),
            subtitle: Text(text: "${user['email'] ?? ''} - ${user['status'] ?? ''}"),
            trailing: ElevatedButton(
              onPressed: event "navigate" { screenId: "admin_users_form" id: user['id'].toString() },
              child: Text(text: "Editar"),
            ),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminUserRolesScreen(Map<String, String> queryParams) {
    final targetUserId = queryParams['targetUserId'] ?? '';
    return RfwScreenPayload(
      screenId: 'admin_user_roles',
      title: 'Roles do Usuário',
      initialData: <String, Object>{'targetUserId': targetUserId},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/user-roles?targetUserId=\${data.targetUserId}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar roles do usuário"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final roles = (snapshot.data as Map<String, dynamic>)['roles'] as List<dynamic>? ?? [];
    return ListView(
      padding: [16.0],
      children: [
        SemanticHeader(text: "Roles atuais"),
        SizedBox(height: 16.0),
        if (roles.isEmpty)
          Text(text: "Este usuário não possui roles atribuídas.")
        else
          ...roles.map((role) => AccessibleCard(
            margin: [0.0, 0.0, 0.0, 12.0],
            child: ListTile(
              title: Text(text: role['name'] as String? ?? ''),
              subtitle: Text(text: "Código: ${role['code'] ?? ''}"),
              trailing: IconButton(
                icon: Icon(Icons.delete_outline, color: Colors.red),
                onPressed: () => print('Remove role: ${role['code']} from user: \${data.targetUserId}'),
              ),
            ),
          )).toList(),
        SizedBox(height: 24.0),
        SemanticHeader(text: "Adicionar Role"),
        SizedBox(height: 16.0),
        Text(text: "Funcionalidade de adicionar role em desenvolvimento."),
      ],
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminAuditLogsScreen(Map<String, String> queryParams) {
    final limit = queryParams['limit'] ?? '100';
    final offset = queryParams['offset'] ?? '0';
    return RfwScreenPayload(
      screenId: 'admin_audit_logs',
      title: 'Logs de Auditoria',
      initialData: <String, Object>{'limit': limit, 'offset': offset},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/audit-logs?limit=\${data.limit}&offset=\${data.offset}'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar logs de auditoria"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final logs = (snapshot.data as Map<String, dynamic>)['logs'] as List<dynamic>? ?? [];
    if (logs.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum log de auditoria"),
            SizedBox(height: 16.0),
            Text(text: "Nenhum log encontrado para os filtros atuais."),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: logs.length,
      itemBuilder: (context, index) {
        final log = logs[index] as Map<String, dynamic>;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 12.0],
          child: ListTile(
            title: Text(text: "${log['userId'] ?? ''} - ${log['action'] ?? ''}"),
            subtitle: Text(text: "Timestamp: ${log['timestamp'] ?? ''} - Details: ${log['details'] ?? ''}"),
            trailing: Text(text: "${index + 1}"),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminProcessingJobsScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'admin_processing_jobs',
      title: 'Jobs de Processamento (bot-acess)',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/processing-jobs'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar jobs de processamento"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final jobs = (snapshot.data as Map<String, dynamic>)['jobs'] as List<dynamic>? ?? [];
    if (jobs.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum job de processamento"),
            SizedBox(height: 16.0),
            Text(text: "Nenhum job do bot-acess encontrado."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "back" {},
              child: Text(text: "Voltar"),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: [16.0],
      itemCount: jobs.length,
      itemBuilder: (context, index) {
        final job = jobs[index] as Map<String, dynamic>;
        final status = job['status'] as String? ?? 'UNKNOWN';
        Color statusColor = status == 'COMPLETED' ? Colors.green : 
                            status == 'FAILED' ? Colors.red : Colors.orange;
        return AccessibleCard(
          margin: [0.0, 0.0, 0.0, 12.0],
          child: ListTile(
            title: Text(text: "Job: ${job['externalJobId'] ?? ''}"),
            subtitle: Text(text: "Material ID: ${job['materialId'] ?? ''}"),
            trailing: Chip(
              label: Text(text: status),
              backgroundColor: statusColor.withOpacity(0.2),
            ),
          ),
        );
      },
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminBackupsScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'admin_backups',
      title: 'Backups do Sistema',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/backups'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar backups"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final backups = (snapshot.data as Map<String, dynamic>)['backups'] as List<dynamic>? ?? [];
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: [16.0],
            itemCount: backups.length,
            itemBuilder: (context, index) {
              final backup = backups[index] as Map<String, dynamic>;
              return AccessibleCard(
                margin: [0.0, 0.0, 0.0, 12.0],
                child: ListTile(
                  title: Text(text: backup['name'] as String? ?? ''),
                  subtitle: Text(text: "Tamanho: ${backup['size'] ?? ''} - ${backup['createdAt'] ?? ''}"),
                  trailing: IconButton(
                    icon: Icon(Icons.download),
                    onPressed: () => print('Download backup: ${backup['name']}'),
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: [16.0],
          child: ElevatedButton(
            onPressed: event "submit" { endpoint: "/api/v1/admin/backups" },
            child: Text(text: "Criar Backup Manual"),
          ),
        ),
        SizedBox(height: 12.0),
        OutlinedButton(
          onPressed: event "back" {},
          child: Text(text: "Voltar"),
        ),
      ],
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminSystemConfigScreen(Map<String, String> queryParams) {
    return RfwScreenPayload(
      screenId: 'admin_system_config',
      title: 'Configurações do Sistema',
      initialData: <String, Object>{},
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/system-config'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar configurações"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    final config = snapshot.data as Map<String, dynamic>;
    return ListView(
      padding: [16.0],
      children: [
        SemanticHeader(text: "Configurações Globais"),
        SizedBox(height: 16.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              Text(text: "Versão do Sistema: ${config['version'] ?? '1.0.0'}"),
              SizedBox(height: 8.0),
              Text(text: "Ambiente: ${config['environment'] ?? 'production'}"),
              SizedBox(height: 8.0),
              Text(text: "Debug Mode: ${config['debug'] == true ? 'Sim' : 'Não'}"),
              SizedBox(height: 16.0),
              SemanticHeader(text: "Parâmetros de Integração"),
              SizedBox(height: 8.0),
              AccessibleTextField(
                label: "Bot-acess Webhook URL",
                hint: "URL do webhook do bot-acess",
                initialValue: config['botAcessWebhookUrl'] ?? '',
                onChanged: event "fieldChanged" { key: "botAcessWebhookUrl" },
              ),
              SizedBox(height: 12.0),
              AccessibleTextField(
                label: "URL Base SDUI",
                hint: "URL base do servidor SDUI",
                initialValue: config['sduiBaseUrl'] ?? '',
                onChanged: event "fieldChanged" { key: "sduiBaseUrl" },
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
          ),
        ),
      ],
    );
  },
);
''',
    );
  }

  // ==================== ADMIN FORM SCREEN BUILDERS ====================

  static RfwScreenPayload _buildAdminInstitutionFormScreen(Map<String, String> queryParams) {
    final institutionId = queryParams['id'] ?? '';
    final isEditing = institutionId.isNotEmpty;
    final initialData = <String, Object>{
      'form': <String, Object>{
        'id': institutionId,
        'code': '',
        'name': '',
        'isActive': true,
      },
      'isEditing': isEditing,
    };

    return RfwScreenPayload(
      screenId: 'admin_institutions_form',
      title: isEditing ? 'Editar Instituição' : 'Nova Instituição',
      initialData: initialData,
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = FutureBuilder(
  future: data.isEditing == true
      ? httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/institutions')
      : Future.value(null),
  builder: (context, snapshot) {
    if (data.isEditing == true && snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (data.isEditing == true && snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar instituição"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    // Pre-populate form if editing
    if (data.isEditing == true && snapshot.hasData) {
      final institutions = (snapshot.data as Map<String, dynamic>)['institutions'] as List<dynamic>;
      final inst = institutions.firstWhere((i) => i['id'].toString() == data.form.id, orElse: () => null);
      if (inst != null) {
        data.form.code = inst['code'] ?? '';
        data.form.name = inst['name'] ?? '';
        data.form.isActive = inst['isActive'] == true;
      }
    }
    return ListView(
      padding: [24.0],
      children: [
        SemanticHeader(
          text: data.isEditing == true ? "Editar Instituição" : "Nova Instituição",
        ),
        SizedBox(height: 8.0),
        Text(
          text: data.isEditing == true
              ? "Atualize os dados da instituição."
              : "Preencha os campos para criar uma nova instituição.",
        ),
        SizedBox(height: 24.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Dados da Instituição"),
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
              SizedBox(height: 16.0),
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
                onPressed: event "submit" { endpoint: data.isEditing == true ? "/api/v1/admin/institutions" + "?id=" + data.form.id : "/api/v1/admin/institutions" },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: data.isEditing == true ? "Atualizar" : "Criar"),
                ),
              ),
            ),
            SizedBox(width: 12.0),
            Expanded(
              child: OutlinedButton(
                onPressed: event "navigate" { screenId: "admin_institutions" },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: "Cancelar"),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminCampusFormScreen(Map<String, String> queryParams) {
    final campusId = queryParams['id'] ?? '';
    final institutionId = queryParams['institutionId'] ?? '';
    final isEditing = campusId.isNotEmpty;
    final initialData = <String, Object>{
      'form': <String, Object>{
        'id': campusId,
        'institutionId': institutionId,
        'code': '',
        'name': '',
        'city': '',
        'state': '',
        'isActive': true,
      },
      'isEditing': isEditing,
    };

    return RfwScreenPayload(
      screenId: 'admin_campuses_form',
      title: isEditing ? 'Editar Campus' : 'Novo Campus',
      initialData: initialData,
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = FutureBuilder(
  future: data.isEditing == true
      ? httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/campuses?institutionId=\${data.form.institutionId}')
      : Future.value(null),
  builder: (context, snapshot) {
    if (data.isEditing == true && snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (data.isEditing == true && snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar campus"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    if (data.isEditing == true && snapshot.hasData) {
      final campuses = (snapshot.data as Map<String, dynamic>)['campuses'] as List<dynamic>;
      final campus = campuses.firstWhere((c) => c['id'].toString() == data.form.id, orElse: () => null);
      if (campus != null) {
        data.form.code = campus['code'] ?? '';
        data.form.name = campus['name'] ?? '';
        data.form.city = campus['city'] ?? '';
        data.form.state = campus['state'] ?? '';
        data.form.isActive = campus['isActive'] == true;
      }
    }
    return ListView(
      padding: [24.0],
      children: [
        SemanticHeader(
          text: data.isEditing == true ? "Editar Campus" : "Novo Campus",
        ),
        SizedBox(height: 8.0),
        Text(
          text: data.isEditing == true
              ? "Atualize os dados do campus."
              : "Preencha os campos para criar um novo campus.",
        ),
        SizedBox(height: 24.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Dados do Campus"),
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
              SizedBox(height: 16.0),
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
                onPressed: event "submit" { endpoint: data.isEditing == true ? "/api/v1/admin/campuses" + "?id=" + data.form.id : "/api/v1/admin/campuses" },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: data.isEditing == true ? "Atualizar" : "Criar"),
                ),
              ),
            ),
            SizedBox(width: 12.0),
            Expanded(
              child: OutlinedButton(
                onPressed: event "navigate" { screenId: "admin_campuses" institutionId: data.form.institutionId },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: "Cancelar"),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminDepartmentFormScreen(Map<String, String> queryParams) {
    final departmentId = queryParams['id'] ?? '';
    final campusId = queryParams['campusId'] ?? '';
    final isEditing = departmentId.isNotEmpty;
    final initialData = <String, Object>{
      'form': <String, Object>{
        'id': departmentId,
        'campusId': campusId,
        'code': '',
        'name': '',
        'isActive': true,
      },
      'isEditing': isEditing,
    };

    return RfwScreenPayload(
      screenId: 'admin_departments_form',
      title: isEditing ? 'Editar Departamento' : 'Novo Departamento',
      initialData: initialData,
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = FutureBuilder(
  future: data.isEditing == true
      ? httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/departments?campusId=\${data.form.campusId}')
      : Future.value(null),
  builder: (context, snapshot) {
    if (data.isEditing == true && snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (data.isEditing == true && snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar departamento"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    if (data.isEditing == true && snapshot.hasData) {
      final departments = (snapshot.data as Map<String, dynamic>)['departments'] as List<dynamic>;
      final dept = departments.firstWhere((d) => d['id'].toString() == data.form.id, orElse: () => null);
      if (dept != null) {
        data.form.code = dept['code'] ?? '';
        data.form.name = dept['name'] ?? '';
        data.form.isActive = dept['isActive'] == true;
      }
    }
    return ListView(
      padding: [24.0],
      children: [
        SemanticHeader(
          text: data.isEditing == true ? "Editar Departamento" : "Novo Departamento",
        ),
        SizedBox(height: 8.0),
        Text(
          text: data.isEditing == true
              ? "Atualize os dados do departamento."
              : "Preencha os campos para criar um novo departamento.",
        ),
        SizedBox(height: 24.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Dados do Departamento"),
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
              SizedBox(height: 16.0),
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
                onPressed: event "submit" { endpoint: data.isEditing == true ? "/api/v1/admin/departments" + "?id=" + data.form.id : "/api/v1/admin/departments" },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: data.isEditing == true ? "Atualizar" : "Criar"),
                ),
              ),
            ),
            SizedBox(width: 12.0),
            Expanded(
              child: OutlinedButton(
                onPressed: event "navigate" { screenId: "admin_departments" campusId: data.form.campusId },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: "Cancelar"),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminAcademicPeriodFormScreen(Map<String, String> queryParams) {
    final periodId = queryParams['id'] ?? '';
    final institutionId = queryParams['institutionId'] ?? '';
    final isEditing = periodId.isNotEmpty;
    final initialData = <String, Object>{
      'form': <String, Object>{
        'id': periodId,
        'institutionId': institutionId,
        'code': '',
        'startDate': '',
        'endDate': '',
        'isActive': false,
      },
      'isEditing': isEditing,
    };

    return RfwScreenPayload(
      screenId: 'admin_academic_periods_form',
      title: isEditing ? 'Editar Período Acadêmico' : 'Novo Período Acadêmico',
      initialData: initialData,
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = FutureBuilder(
  future: data.isEditing == true
      ? httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/academic-periods?institutionId=\${data.form.institutionId}')
      : Future.value(null),
  builder: (context, snapshot) {
    if (data.isEditing == true && snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (data.isEditing == true && snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar período acadêmico"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    if (data.isEditing == true && snapshot.hasData) {
      final periods = (snapshot.data as Map<String, dynamic>)['academicPeriods'] as List<dynamic>;
      final period = periods.firstWhere((p) => p['id'].toString() == data.form.id, orElse: () => null);
      if (period != null) {
        data.form.code = period['code'] ?? '';
        data.form.startDate = period['startDate'] ?? '';
        data.form.endDate = period['endDate'] ?? '';
        data.form.isActive = period['isActive'] == 1;
      }
    }
    return ListView(
      padding: [24.0],
      children: [
        SemanticHeader(
          text: data.isEditing == true ? "Editar Período Acadêmico" : "Novo Período Acadêmico",
        ),
        SizedBox(height: 8.0),
        Text(
          text: data.isEditing == true
              ? "Atualize os dados do período acadêmico."
              : "Preencha os campos para criar um novo período acadêmico.",
        ),
        SizedBox(height: 24.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Dados do Período"),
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
              SizedBox(height: 16.0),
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
                onPressed: event "submit" { endpoint: data.isEditing == true ? "/api/v1/admin/academic-periods" + "?id=" + data.form.id : "/api/v1/admin/academic-periods" },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: data.isEditing == true ? "Atualizar" : "Criar"),
                ),
              ),
            ),
            SizedBox(width: 12.0),
            Expanded(
              child: OutlinedButton(
                onPressed: event "navigate" { screenId: "admin_academic_periods" institutionId: data.form.institutionId },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: "Cancelar"),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminRoleFormScreen(Map<String, String> queryParams) {
    final roleId = queryParams['id'] ?? '';
    final isEditing = roleId.isNotEmpty;
    final initialData = <String, Object>{
      'form': <String, Object>{
        'id': roleId,
        'code': '',
        'name': '',
        'description': '',
        'isSystem': false,
      },
      'isEditing': isEditing,
    };

    return RfwScreenPayload(
      screenId: 'admin_roles_form',
      title: isEditing ? 'Editar Role' : 'Nova Role',
      initialData: initialData,
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = FutureBuilder(
  future: data.isEditing == true
      ? httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/roles')
      : Future.value(null),
  builder: (context, snapshot) {
    if (data.isEditing == true && snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (data.isEditing == true && snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar role"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    if (data.isEditing == true && snapshot.hasData) {
      final roles = (snapshot.data as Map<String, dynamic>)['roles'] as List<dynamic>;
      final role = roles.firstWhere((r) => r['id'].toString() == data.form.id, orElse: () => null);
      if (role != null) {
        data.form.code = role['code'] ?? '';
        data.form.name = role['name'] ?? '';
        data.form.description = role['description'] ?? '';
        data.form.isSystem = role['isSystem'] == 1;
      }
    }
    return ListView(
      padding: [24.0],
      children: [
        SemanticHeader(
          text: data.isEditing == true ? "Editar Role" : "Nova Role",
        ),
        SizedBox(height: 8.0),
        Text(
          text: data.isEditing == true
              ? "Atualize os dados da role."
              : "Preencha os campos para criar uma nova role.",
        ),
        SizedBox(height: 24.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Dados da Role"),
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
                maxLines: 3,
                initialValue: data.form.description,
                onChanged: event "fieldChanged" { key: "description" },
              ),
              SizedBox(height: 16.0),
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
                onPressed: event "submit" { endpoint: data.isEditing == true ? "/api/v1/admin/roles" + "?id=" + data.form.id : "/api/v1/admin/roles" },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: data.isEditing == true ? "Atualizar" : "Criar"),
                ),
              ),
            ),
            SizedBox(width: 12.0),
            Expanded(
              child: OutlinedButton(
                onPressed: event "navigate" { screenId: "admin_roles" },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: "Cancelar"),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  },
);
''',
    );
  }

  static RfwScreenPayload _buildAdminUserFormScreen(Map<String, String> queryParams) {
    final userId = queryParams['id'] ?? '';
    final isEditing = userId.isNotEmpty;
    final initialData = <String, Object>{
      'form': <String, Object>{
        'id': userId,
        'name': '',
        'email': '',
        'password': '',
        'status': 'ATIVO',
        'institutionId': '',
        'campusId': '',
        'departmentId': '',
        'roleCodes': <String>[],
      },
      'isEditing': isEditing,
    };

    return RfwScreenPayload(
      screenId: 'admin_users_form',
      title: isEditing ? 'Editar Usuário' : 'Novo Usuário',
      initialData: initialData,
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;

widget root = FutureBuilder(
  future: data.isEditing == true
      ? httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/admin/users')
      : Future.value(null),
  builder: (context, snapshot) {
    if (data.isEditing == true && snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (data.isEditing == true && snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar usuário"),
            SizedBox(height: 16.0),
            Text(text: "[snapshot.error]"),
            SizedBox(height: 24.0),
            ElevatedButton(
              onPressed: event "refresh" {},
              child: Text(text: "Tentar Novamente"),
            ),
          ],
        ),
      );
    }
    if (data.isEditing == true && snapshot.hasData) {
      final users = (snapshot.data as Map<String, dynamic>)['users'] as List<dynamic>;
      final user = users.firstWhere((u) => u['id'].toString() == data.form.id, orElse: () => null);
      if (user != null) {
        data.form.name = user['name'] ?? '';
        data.form.email = user['email'] ?? '';
        data.form.status = user['status'] ?? 'ATIVO';
        data.form.institutionId = user['institutionId']?.toString() ?? '';
        data.form.campusId = user['campusId']?.toString() ?? '';
        data.form.departmentId = user['departmentId']?.toString() ?? '';
        data.form.roleCodes = (user['roles'] as List<dynamic>? ?? []).cast<String>();
      }
    }
    return ListView(
      padding: [24.0],
      children: [
        SemanticHeader(
          text: data.isEditing == true ? "Editar Usuário" : "Novo Usuário",
        ),
        SizedBox(height: 8.0),
        Text(
          text: data.isEditing == true
              ? "Atualize os dados do usuário."
              : "Preencha os campos para criar um novo usuário.",
        ),
        SizedBox(height: 24.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Dados Pessoais"),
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
                label: data.isEditing == true ? "Nova Senha (opcional)" : "Senha",
                hint: data.isEditing == true ? "Deixe em branco para não alterar" : "Ex.: Temp@123456",
                obscureText: true,
                initialValue: '',
                onChanged: event "fieldChanged" { key: "password" },
              ),
              SizedBox(height: 12.0),
              AccessibleTextField(
                label: "Status",
                hint: "ATIVO, INATIVO, BLOQUEADO",
                initialValue: data.form.status,
                onChanged: event "fieldChanged" { key: "status" },
              ),
            ],
          ),
        ),
        SizedBox(height: 16.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Vínculo Institucional (opcional)"),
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
        SizedBox(height: 16.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(text: "Roles (códigos separados por vírgula)"),
              SizedBox(height: 16.0),
              AccessibleTextField(
                label: "Roles",
                hint: "Ex.: ADMIN, DOCENTE, DISCENTE",
                initialValue: (data.form.roleCodes as List).join(','),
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
                onPressed: event "submit" { endpoint: data.isEditing == true ? "/api/v1/admin/users" + "?id=" + data.form.id : "/api/v1/admin/users" },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: data.isEditing == true ? "Atualizar" : "Criar"),
                ),
              ),
            ),
            SizedBox(width: 12.0),
            Expanded(
              child: OutlinedButton(
                onPressed: event "navigate" { screenId: "admin_users" },
                child: Padding(
                  padding: [16.0, 12.0],
                  child: Text(text: "Cancelar"),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  },
);
''',
    );
  }
}
