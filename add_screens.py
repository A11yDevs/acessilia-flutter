# Read the file
with open(r"server\lib\src\screens\screen_builders.dart", 'r', encoding='utf-8') as f:
    content = f.read()

# First, add the two new cases to the switch statement
old_switch = """    switch (screenId) {
      case 'home':
        return _buildHomeScreen(queryParams);
      case 'dashboard':
        return _buildDashboardScreen(queryParams);
      case 'preferences':
        return _buildPreferencesScreen(queryParams);
      case 'materials':
        return _buildMaterialsScreen(queryParams);
      case 'login':"""

new_switch = """    switch (screenId) {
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
      case 'login':"""

if old_switch in content:
    content = content.replace(old_switch, new_switch)
    print("Switch statement updated")
else:
    print("Switch pattern not found")

# Find the exact end of the class (before the final closing brace)
old_end = "''',\n    );\n  }\n}"

new_methods = '''

  static RfwScreenPayload _buildMaterialDetailScreen(Map<String, String> queryParams) {
    final materialId = queryParams['id'] ?? '1';

    return RfwScreenPayload(
      screenId: 'material_detail',
      title: 'Material Acadêmico',
      initialData: <String, Object>{
        'materialId': materialId,
        'material': <String, Object>{},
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
            SizedBox(height: 12.0),
            OutlinedButton(
              onPressed: event "navigate" { screenId: "materials" },
              child: Text(text: "Voltar à Lista"),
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
          ],
        ),
        SizedBox(height: 16.0),
        Text(
          text: material['description'] as String? ?? '',
        ),
        SizedBox(height: 24.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(
                text: "Conteúdo",
              ),
              SizedBox(height: 12.0),
              HtmlView(
                data: material['htmlContent'] as String? ?? '',
              ),
            ],
          ),
        ),
        SizedBox(height: 24.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              Row(
                children: [
                  SemanticHeader(
                    text: "Leitura em Voz",
                  ),
                  Expanded(child: SizedBox()),
                  ElevatedButton(
                    onPressed: event "navigate" { 
                      screenId: "tts_player" 
                      id: "[data.materialId]"
                    },
                    child: Row(
                      children: [
                        Icon(icon: Icons.volume_up),
                        SizedBox(width: 8.0),
                        Text(text: "Ouvir Material"),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: 12.0),
              Text(
                text: "Toque em \"Ouvir Material\" para reproduzir o conteúdo com síntese de voz.",
              ),
            ],
          ),
        ),
        SizedBox(height: 24.0),
        Row(
          children: [
            ElevatedButton(
              onPressed: event "navigate" { screenId: "materials" },
              child: Text(text: "Voltar à Lista"),
            ),
            SizedBox(width: 12.0),
            ElevatedButton(
              onPressed: event "navigate" { 
                screenId: "tts_player" 
                id: "[data.materialId]"
              },
              child: Text(text: "Player de Áudio"),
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

  static RfwScreenPayload _buildTtsPlayerScreen(Map<String, String> queryParams) {
    final materialId = queryParams['id'] ?? '1';

    return RfwScreenPayload(
      screenId: 'tts_player',
      title: 'Player de Áudio',
      initialData: <String, Object>{
        'materialId': materialId,
        'ttsData': <String, Object>{},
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
            SizedBox(height: 12.0),
            OutlinedButton(
              onPressed: event "navigate" { 
                screenId: "material_detail" 
                id: "[data.materialId]"
              },
              child: Text(text: "Voltar ao Material"),
            ),
          ],
        ),
      );
    }
    final ttsData = snapshot.data as Map<String, dynamic>;
    final chunks = ttsData['chunks'] as List<dynamic>? ?? [];
    final voices = ttsData['voices'] as List<dynamic>? ?? ['pt_BR-faber-medium'];
    final totalDuration = ttsData['totalDuration'] as int? ?? 0;

    return ListView(
      padding: [16.0],
      children: [
        SemanticHeader(
          text: "Player de Áudio - TTS",
        ),
        SizedBox(height: 8.0),
        Text(
          text: "Duração total: ${(totalDuration / 60).toStringAsFixed(1)} min",
        ),
        SizedBox(height: 16.0),
        AccessibleCard(
          child: Column(
            crossAxisAlignment: "start",
            children: [
              SemanticHeader(
                text: "Voz Disponível",
              ),
              SizedBox(height: 12.0),
              DropdownButton<String>(
                value: voices.first,
                items: voices.map((v) => DropdownMenuItem(
                  value: v as String,
                  child: Text(text: v as String),
                )).toList(),
                onChanged: (value) {},
              ),
            ],
          ),
        ),
        SizedBox(height: 24.0),
        SemanticHeader(
          text: "Capítulos / Segmentos",
        ),
        SizedBox(height: 12.0),
        ListView.separated(
          shrinkWrap: true,
          physics: NeverScrollableScrollPhysics(),
          itemCount: chunks.length,
          separatorBuilder: (context, index) => SizedBox(height: 8.0),
          itemBuilder: (context, index) {
            final chunk = chunks[index] as Map<String, dynamic>;
            return AccessibleCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          text: chunk['title'] as String? ?? 'Segmento ${index + 1}',
                          style: { fontWeight: "w600" },
                        ),
                        Text(
                          text: "Início: ${chunk['startTime']?.toString() ?? '0'}s - Fim: ${chunk['endTime']?.toString() ?? '0'}s",
                        ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      IconButton(
                        icon: Icons.play_arrow,
                        onPressed: () {
                          // Tocar chunk específico
                        },
                      ),
                      IconButton(
                        icon: Icons.download,
                        onPressed: () {
                          // Baixar chunk
                        },
                      ),
                    ],
                  ),
                ],
              );
          },
        ),
        SizedBox(height: 24.0),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                icon: Icon(icon: Icons.play_arrow),
                label: Text(text: "Tocar Tudo"),
                onPressed: () {
                  // Tocar todos os chunks em sequência
                },
              ),
            ),
            SizedBox(width: 12.0),
            OutlinedButton(
              onPressed: event "navigate" { 
                screenId: "material_detail" 
                id: "[data.materialId]"
              },
              child: Text(text: "Voltar"),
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
'''

# Find and replace the exact end
old_end = "''',\n    );\n  }\n}"

if old_end in content:
    content = content.replace(old_end, new_methods + "\n}")
    print("Replaced successfully")
else:
    print("Pattern not found")
    print(repr(content[-50:]))

with open(r"server\lib\src\screens\screen_builders.dart", 'w', encoding='utf-8') as f:
    f.write(content)

print("Done")
