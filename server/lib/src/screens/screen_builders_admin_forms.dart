part of 'screen_builders.dart';

// Formulários administrativos.
// Etapa 12: extraído de screen_builders.dart sem mudar comportamento;
// os builders eram métodos estáticos de ScreenBuilders e viraram
// funções privadas da mesma biblioteca (part).

RfwScreenPayload _buildAdminInstitutionFormScreen(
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

RfwScreenPayload _buildAdminCampusFormScreen(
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
      'submitLabel': isEditing ? 'Salvar alterações do campus' : 'Criar campus',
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

RfwScreenPayload _buildAdminDepartmentFormScreen(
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

RfwScreenPayload _buildAdminAcademicPeriodFormScreen(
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

RfwScreenPayload _buildAdminRoleFormScreen(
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
      'submitLabel': isEditing ? 'Salvar alterações da função' : 'Criar função',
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

RfwScreenPayload _buildAdminUserFormScreen(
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
