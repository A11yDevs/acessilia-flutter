// Ponte entre o Flutter web e o web-tree-sitter (WASM).
//
// Expõe globalThis.acessiliaTreeSitter. Cada linguagem tem o seu analisador e a
// sua última árvore, identificados por um número (handle):
//   create(grammarUrl)                      -> Promise<number>  (handle)
//   parse(handle, source, start, oldEnd, newEnd) -> string (CST em JSON, mesmo
//                                          formato de tool/code_reader/semantic_reference.mjs --cst)
//   dispose(handle)                         -> void
// Passe start = -1 para um parse completo. Com uma edição, a árvore anterior é
// editada (tree.edit) e reaproveitada: o reparse é incremental.
// Pedir a mesma gramática duas vezes cria dois analisadores independentes.
//
// web-tree-sitter usa índices e colunas em unidades UTF-16, as mesmas do Dart.
import { Parser, Language } from './tree-sitter.js';

let runtimeReady = null;
const languages = new Map(); // grammarUrl -> Language (carregada uma vez)
const sessions = new Map(); // handle -> { parser, oldTree, oldSource }
let nextHandle = 1;

function pointAt(text, index) {
  let row = 0;
  let lineStart = 0;
  for (let i = 0; i < index; i++) {
    if (text.charCodeAt(i) === 10) { row++; lineStart = i + 1; }
  }
  return { row, column: index - lineStart };
}

function toCst(node, field) {
  const children = [];
  for (let i = 0; i < node.childCount; i++) {
    children.push(toCst(node.child(i), node.fieldNameForChild(i)));
  }
  return {
    type: node.type,
    named: node.isNamed,
    field: field ?? null,
    error: node.type === 'ERROR',
    missing: node.isMissing,
    start: { line: node.startPosition.row, column: node.startPosition.column },
    end: { line: node.endPosition.row, column: node.endPosition.column },
    startOffset: node.startIndex,
    endOffset: node.endIndex,
    children,
  };
}

const api = {
  async create(grammarUrl) {
    runtimeReady ??= Parser.init();
    await runtimeReady;
    let language = languages.get(grammarUrl);
    if (!language) {
      language = await Language.load(grammarUrl);
      languages.set(grammarUrl, language);
    }
    const parser = new Parser();
    parser.setLanguage(language);
    const handle = nextHandle++;
    sessions.set(handle, { parser, oldTree: null, oldSource: null });
    return handle;
  },

  parse(handle, source, start, oldEnd, newEnd) {
    const session = sessions.get(handle);
    if (!session) throw new Error('acessiliaTreeSitter.create() não foi chamado para este handle');
    let previous = null;
    if (start >= 0 && session.oldTree && session.oldSource !== null) {
      session.oldTree.edit({
        startIndex: start,
        oldEndIndex: oldEnd,
        newEndIndex: newEnd,
        startPosition: pointAt(session.oldSource, start),
        oldEndPosition: pointAt(session.oldSource, oldEnd),
        newEndPosition: pointAt(source, newEnd),
      });
      previous = session.oldTree;
    }
    const tree = session.parser.parse(source, previous);
    if (session.oldTree && session.oldTree !== tree) session.oldTree.delete();
    session.oldTree = tree;
    session.oldSource = source;
    return JSON.stringify(toCst(tree.rootNode, null));
  },

  dispose(handle) {
    const session = sessions.get(handle);
    if (!session) return;
    session.oldTree?.delete();
    session.parser.delete();
    sessions.delete(handle);
  },
};

globalThis.acessiliaTreeSitter = api;
export default api;
