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
      text: "Bem-vindo, [data.userName]",
    ),
    SizedBox(height: 8.0),
    Text(
      text: "Perfil: [data.userRole]",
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
    final highContrast = queryParams['highContrast'] == 'true';
    final fontSize = int.tryParse(queryParams['fontSize'] ?? '16') ?? 16;
    final dyslexiaFont = queryParams['dyslexiaFont'] == 'true';

    return RfwScreenPayload(
      screenId: 'preferences',
      title: 'Preferências de Acessibilidade',
      initialData: <String, Object>{
        'userId': userId,
        'form': <String, Object>{
          'highContrast': highContrast,
          'fontSize': fontSize,
          'dyslexiaFont': dyslexiaFont,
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
            text: "Tamanho da Fonte: [data.form.fontSize]px",
            style: { fontWeight: "w500" },
          ),
          SizedBox(height: 8.0),
          Slider(
            value: data.form.fontSize.toDouble(),
            min: 12.0,
            max: 28.0,
            divisions: 16,
            label: "[data.form.fontSize]px",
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
      child: Text(text: "Cancelar"),
    ),
  ],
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
    final materials = snapshot.data as List<dynamic>;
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
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/materials/[data.materialId]'),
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

widget root = FutureBuilder(
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/materials/[data.materialId]/tts/chunks'),
  builder: (context, snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Erro ao carregar áudio"),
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
    final chunks = snapshot.data as List<dynamic>;
    if (chunks.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SemanticHeader(text: "Nenhum áudio disponível"),
            SizedBox(height: 16.0),
            Text(text: "Este material não possui chunks de áudio gerados."),
            SizedBox(height: 24.0),
            OutlinedButton(
              onPressed: event "back" {},
              child: Text(text: "Voltar"),
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: [16.0],
      children: [
        SemanticHeader(text: "Reproduzir Áudio"),
        SizedBox(height: 16.0),
        ...chunks.map((chunk) => Column(
          children: [
            ListTile(
              title: Text(text: "Chunk ${chunk['index']}"),
              subtitle: Text(text: chunk['text'] as String? ?? ''),
              trailing: IconButton(
                icon: Icon(Icons.play_arrow),
                onPressed: () => print('Play chunk: ${chunk['url']}'),
              ),
            ),
            Divider(),
          ],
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
    final courses = snapshot.data as List<dynamic>;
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
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/academic/courses/[data.courseId]'),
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
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/academic/courses/[data.courseId]/classes'),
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
    final classes = snapshot.data as List<dynamic>;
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
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/academic/classes/[data.classId]/enrollments'),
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
    final enrollments = snapshot.data as List<dynamic>;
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
    final reviews = snapshot.data as List<dynamic>;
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
    final certificates = snapshot.data as List<dynamic>;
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
                onPressed: event "submit" { endpoint: "/api/v1/accessibility_requests" },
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
  future: httpGet('https://www.acessilia3.inf.ufg.br/app/api/v1/certificates/[data.certificateId]'),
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
}
