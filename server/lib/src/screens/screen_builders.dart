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
        return _buildHomeScreen();
      case 'details':
        return _buildDetailsScreen(queryParams);
      case 'form':
        return _buildFormScreen();
      default:
        return null;
    }
  }

  static RfwScreenPayload _buildHomeScreen() {
    return const RfwScreenPayload(
      screenId: 'home',
      title: 'Acessilia RFW',
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(
      text: "Bem-vindo ao Acessilia",
    ),
    SizedBox(height: 8.0),
    Text(
      text: "Interface renderizada com Remote Flutter Widgets (RFW) oficial do Flutter.",
      textDirection: "ltr",
    ),
    SizedBox(height: 16.0),
    AccessibleCard(
      label: "Acessibilidade e Contraste. Componentes com suporte a Semantics e leitores de tela.",
      hint: "Toque para ver detalhes",
      onTap: event "navigate" { screenId: "details", id: "accessibility" },
      child: Column(
        crossAxisAlignment: "start",
        children: [
          Text(
            text: "Acessibilidade & Semantics",
            style: { fontSize: 18.0, fontWeight: "w600" },
          ),
          SizedBox(height: 8.0),
          Text(
            text: "Wrappers semânticos via LocalWidgetLibrary nativa.",
          ),
        ],
      ),
    ),
    SizedBox(height: 12.0),
    AccessibleCard(
      label: "Formulários Dinâmicos. Envie dados estruturados para o servidor.",
      hint: "Toque para ver detalhes",
      onTap: event "navigate" { screenId: "details", id: "forms" },
      child: Column(
        crossAxisAlignment: "start",
        children: [
          Text(
            text: "Formulários Dinâmicos",
            style: { fontSize: 18.0, fontWeight: "w600" },
          ),
          SizedBox(height: 8.0),
          Text(
            text: "Campos interativos sincronizados com DynamicContent.",
          ),
        ],
      ),
    ),
    SizedBox(height: 20.0),
    Row(
      mainAxisAlignment: "spaceBetween",
      children: [
        ElevatedButton(
          onPressed: event "navigate" { screenId: "form" },
          child: Text(text: "Abrir Formulário"),
        ),
        OutlinedButton(
          onPressed: event "refresh" {},
          child: Text(text: "Atualizar Tela"),
        ),
      ],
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
}
