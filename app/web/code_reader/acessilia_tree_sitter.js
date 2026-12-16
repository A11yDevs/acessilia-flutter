// Ponte entre o Flutter web e o web-tree-sitter (WASM).
//
// Expõe globalThis.acessiliaTreeSitter com duas funções:
//   init(grammarUrl)                  -> Promise<void>
//   parse(source, start, oldEnd, newEnd) -> string (CST em JSON, mesmo formato
//                                          de tool/code_reader/semantic_reference.mjs --cst)
// Passe start = -1 para um parse completo. Com uma edição, a árvore anterior é
// editada (tree.edit) e reaproveitada: o reparse é incremental.
//
// web-tree-sitter usa índices e colunas em unidades UTF-16, as mesmas do Dart.
import { Parser, Language } from './tree-sitter.js';

let parser = null;
let oldTree = null;
let oldSource = null;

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
  async init(grammarUrl) {
    if (parser) return;
    await Parser.init();
    const language = await Language.load(grammarUrl);
    parser = new Parser();
    parser.setLanguage(language);
  },

  parse(source, start, oldEnd, newEnd) {
    if (!parser) throw new Error('acessiliaTreeSitter.init() não foi chamado');
    let previous = null;
    if (start >= 0 && oldTree && oldSource !== null) {
      oldTree.edit({
        startIndex: start,
        oldEndIndex: oldEnd,
        newEndIndex: newEnd,
        startPosition: pointAt(oldSource, start),
        oldEndPosition: pointAt(oldSource, oldEnd),
        newEndPosition: pointAt(source, newEnd),
      });
      previous = oldTree;
    }
    const tree = parser.parse(source, previous);
    if (oldTree && oldTree !== tree) oldTree.delete();
    oldTree = tree;
    oldSource = source;
    return JSON.stringify(toCst(tree.rootNode, null));
  },
};

globalThis.acessiliaTreeSitter = api;
export default api;
