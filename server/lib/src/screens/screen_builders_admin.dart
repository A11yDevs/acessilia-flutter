part of 'screen_builders.dart';

// Telas administrativas de listagem.
// Etapa 12: extraído de screen_builders.dart sem mudar comportamento;
// os builders eram métodos estáticos de ScreenBuilders e viraram
// funções privadas da mesma biblioteca (part).

RfwScreenPayload _buildAdminInstitutionsScreen(Map<String, Object> data) {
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

RfwScreenPayload _buildAdminCampusesScreen(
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

RfwScreenPayload _buildAdminDepartmentsScreen(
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

RfwScreenPayload _buildAdminAcademicPeriodsScreen(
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

RfwScreenPayload _buildAdminRolesScreen(Map<String, Object> data) {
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

RfwScreenPayload _buildAdminPermissionsScreen(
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

RfwScreenPayload _buildAdminUsersScreen(Map<String, Object> data) {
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

RfwScreenPayload _buildAdminUserRolesScreen(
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

RfwScreenPayload _buildAdminAuditLogsScreen(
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

RfwScreenPayload _buildAdminProcessingJobsScreen(Map<String, Object> data) {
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

RfwScreenPayload _buildAdminBackupsScreen(Map<String, Object> data) {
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

RfwScreenPayload _buildAdminSystemConfigScreen(Map<String, Object> data) {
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

/// Relatório de conformidade LBI em tela (etapa 13): antes só
/// existia o HTML para baixar, que no aplicativo não abria como
/// tela navegável por leitor de tela. Mesmos números e checklist
/// do relatório HTML (`ReportService.lbiReportData`), com status
/// em texto ("Conforme"/"Pendente" + evidência), nunca só cor, e
/// o download do HTML continua oferecido para assinatura/arquivo.
RfwScreenPayload _buildAdminLbiReportScreen(Map<String, Object> data) {
  return RfwScreenPayload(
    screenId: 'admin_lbi_report',
    title: 'Relatório de Conformidade LBI',
    initialData: _merge(<String, Object>{
      'state': 'ready',
      'errorMessage': '',
      'errorAction': 'retry',
      'heading': 'Conformidade com a Lei Brasileira de Inclusão',
      'periodLabel': '',
      'metricItems': <Map<String, Object>>[],
      'categoryState': 'empty',
      'categoryItems': <Map<String, Object>>[],
      'categoryEmptyLabel':
          'Nenhum material registrado no período do relatório.',
      'checklistItems': <Map<String, Object>>[],
      'downloadUrl': '/api/v1/reports/conformidade-lbi.html',
      'downloadFilename': 'conformidade-lbi.html',
    }, data),
    rfwtxt:
        '''
$_importsForms
widget root = switch data.state {
  "error": errorState(),
  "loading": loadingState(),
  default: contentState(),
};

${_errorState('Erro ao carregar o relatório LBI')}
$_loadingState
widget contentState = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.heading, level: 2),
    SizedBox(height: 8.0),
    Text(text: data.periodLabel),
    SizedBox(height: 24.0),
    SemanticHeader(text: "Sumário executivo", level: 3),
    SizedBox(height: 8.0),
    ...for item in data.metricItems: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Text(text: item.label),
      ),
    ),
    SizedBox(height: 12.0),
    SemanticHeader(text: "Materiais por categoria", level: 3),
    SizedBox(height: 8.0),
    switch data.categoryState {
      "ready": Column(
        crossAxisAlignment: "start",
        children: [
          ...for item in data.categoryItems: Padding(
            padding: [0.0, 0.0, 0.0, 12.0],
            child: AccessibleCard(
              child: Text(text: item.label),
            ),
          ),
        ],
      ),
      default: Text(text: data.categoryEmptyLabel),
    },
    SizedBox(height: 24.0),
    SemanticHeader(text: "Checklist de requisitos da LBI", level: 3),
    SizedBox(height: 8.0),
    ...for item in data.checklistItems: Padding(
      padding: [0.0, 0.0, 0.0, 12.0],
      child: AccessibleCard(
        child: Column(
          crossAxisAlignment: "start",
          children: [
            SemanticHeader(text: item.heading, level: 4),
            SizedBox(height: 4.0),
            Text(text: item.label),
          ],
        ),
      ),
    ),
    SizedBox(height: 12.0),
    AccessibleButton(
      label: "Baixar o relatório LBI em HTML",
      variant: "outlined",
      isLoading: data.isDownloading,
      busyKey: data.downloadUrl,
      onPressed: event "download" {
        busyKey: data.downloadUrl,
        url: data.downloadUrl,
        filename: data.downloadFilename
      },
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
