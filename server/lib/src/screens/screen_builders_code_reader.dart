part of 'screen_builders.dart';

// Leitor de código acessível. A tela é uma moldura: a árvore, o editor
// e as opções são o widget local `CodeNavigator` (acessilia.code), que
// vive no cliente (app/lib/src/code_reader).

/// Exemplo em JavaScript. É o mesmo código da árvore embutida no app
/// (assets/code_reader/samples), então a tela funciona em modo somente
/// leitura mesmo sem a biblioteca nativa do Tree-sitter.
const String _codeReaderSampleJavaScript = '''
function calcularFrete(peso, destino) {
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

/// Exemplo em Python (samples/exemplo.python.cst.json).
const String _codeReaderSamplePython = '''
def calcular_frete(peso, destino):
    taxa_base = 10
    if peso > 30 and destino != "local":
        return taxa_base + peso * 1.5
    elif peso == 0:
        return 0
    ajustar = lambda valor: valor * 1.1
    return ajustar(taxa_base)
''';

/// Exemplo em Java (samples/exemplo.java.cst.json).
const String _codeReaderSampleJava = '''
public class Frete {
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

RfwScreenPayload _buildCodeReaderScreen(Map<String, String> queryParams) {
  // `language` escolhe o exemplo inicial. Sem ele, a linguagem não vai no
  // payload e o app usa a preferida da pessoa (o seletor troca na tela).
  final (String? language, String source, String title) =
      switch (queryParams['language']) {
        'python' => ('python', _codeReaderSamplePython, 'calcular_frete.py'),
        'java' => ('java', _codeReaderSampleJava, 'Frete.java'),
        'javascript' => (
          'javascript',
          _codeReaderSampleJavaScript,
          'calcular-frete.js',
        ),
        _ => (null, _codeReaderSampleJavaScript, 'calcular-frete.js'),
      };
  return RfwScreenPayload(
    screenId: 'code_reader',
    title: 'Leitor de código',
    initialData: <String, Object>{
      'code': <String, Object>{
        'source': source,
        'title': queryParams['title'] ?? title,
        'language': ?language,
      },
    },
    // Exceção ao contrato "a raiz rola sozinha": aqui a raiz ocupa a
    // altura da tela e quem rola são a árvore e o editor, cada um no
    // seu painel. Uma rolagem por fora deixaria os dois sem altura.
    rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.code;

widget root = Column(
  crossAxisAlignment: "stretch",
  children: [
    Padding(
      padding: [16.0, 8.0, 16.0, 0.0],
      child: Row(
        children: [
          OutlinedButton(
            onPressed: event "back" {},
            child: Text(text: "Voltar"),
          ),
        ],
      ),
    ),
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
