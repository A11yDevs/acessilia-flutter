part of 'screen_builders.dart';

// Telas de conta: preferências, proibido e não encontrado.
// Etapa 12: extraído de screen_builders.dart sem mudar comportamento;
// os builders eram métodos estáticos de ScreenBuilders e viraram
// funções privadas da mesma biblioteca (part).

RfwScreenPayload _buildPreferencesScreen(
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

RfwScreenPayload _buildForbiddenScreen(Map<String, Object> data) {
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

RfwScreenPayload _buildNotFoundScreen(Map<String, Object> data) {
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
