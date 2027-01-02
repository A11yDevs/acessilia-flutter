/// Atalhos do leitor: (tecla, o que faz). A janela é HTML na web e um diálogo
/// do Flutter no nativo; as duas mostram esta lista.
const List<(String, String)> shortcutKeys = <(String, String)>[
  ('Seta para baixo / para cima', 'Próximo / anterior item visível, mesmo de outro bloco'),
  ('] / [', 'Próximo / anterior item no mesmo nível'),
  ('O', 'Onde estou: caminho do item atual'),
  ('Seta para a direita', 'Expandir e entrar no bloco'),
  ('Seta para a esquerda', 'Recolher ou voltar ao pai'),
  ('Home / End', 'Primeiro / último item da árvore'),
  ('Enter', 'Selecionar o trecho no editor'),
  ('Espaço', 'Detalhe do nó'),
  ('L', 'Alternar Estrutural / Literal no nó'),
  ('T, D, R', 'Tipo, declaração, referências'),
  ('V', 'Ver a última versão sem erros'),
  ('*', 'Expandir todos os irmãos'),
  ('F6', 'Ir para a estrutura (da estrutura, vai ao editor)'),
  ('F8', 'Ir para as opções: linguagem, modo de leitura, sons'),
];

const String shortcutsTitle = 'Atalhos do leitor de código';

const String shortcutsNote = 'VoiceOver no macOS: desligue a Navegação Rápida para as setas chegarem à árvore.';
