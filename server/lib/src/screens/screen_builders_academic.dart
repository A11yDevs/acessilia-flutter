part of 'screen_builders.dart';

// Telas acadêmicas: cursos, turmas, matrículas e disciplinas.
// Etapa 12: extraído de screen_builders.dart sem mudar comportamento;
// os builders eram métodos estáticos de ScreenBuilders e viraram
// funções privadas da mesma biblioteca (part).

RfwScreenPayload _buildCoursesScreen(Map<String, Object> data) {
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

RfwScreenPayload _buildCourseDetailScreen(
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

RfwScreenPayload _buildClassesScreen(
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

RfwScreenPayload _buildEnrollmentsScreen(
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

/// Disciplinas fora do admin (paridade UFG): lista somente leitura
/// das disciplinas no escopo de quem está logado (a rota filtra por
/// permissão `disciplinas.visualizar` + vínculo, espelhando o escopo
/// de materiais da etapa 5). Cada item é título de nível 3 (o nome
/// aparece uma vez) e o botão nomeia a disciplina ao abrir as
/// turmas dela; gerenciar continua no admin/REST com
/// `disciplinas.gerenciar`, sem botão morto aqui. O nome aparece
/// uma vez só: no botão-título de nível 3 ("Ver turmas de X"),
/// nunca também como heading do card (leitura duplicada).
RfwScreenPayload _buildSubjectsScreen(Map<String, Object> data) {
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
