part of 'screen_builders.dart';

// Telas iniciais: home, login, detalhes, formulário e dashboard.
// Etapa 12: extraído de screen_builders.dart sem mudar comportamento;
// os builders eram métodos estáticos de ScreenBuilders e viraram
// funções privadas da mesma biblioteca (part).

RfwScreenPayload _buildHomeScreen(Map<String, Object> data) {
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
      onPressed: event "navigate" { screenId: "code_reader" },
      child: Text(text: "Leitor de código acessível"),
    ),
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

RfwScreenPayload _buildLoginScreen() {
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

RfwScreenPayload _buildDetailsScreen(Map<String, String> queryParams) {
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

RfwScreenPayload _buildFormScreen() {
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

RfwScreenPayload _buildDashboardScreen(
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
      'errorMessage': 'Você precisa entrar na sua conta para ver o seu painel.',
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
