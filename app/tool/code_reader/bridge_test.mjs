// Testa a ponte WASM (web/code_reader/acessilia_tree_sitter.js) no Node, sem navegador:
// três analisadores (JavaScript, Python e Java) ao mesmo tempo, CST igual às fixtures e
// reparse incremental. Uso: npm run bridge-test   (a partir de tool/code_reader)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
const root = process.argv[2] ?? path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const api = (await import(root + '/web/code_reader/acessilia_tree_sitter.js')).default;
const shape = n => ({ t: n.type, f: n.field, s: n.startOffset, e: n.endOffset, k: n.children.map(shape) });
let ok = true;
const check = (name, cond) => { console.log((cond ? 'ok   ' : 'FALHA'), name); if (!cond) ok = false; };

const js = await api.create(root + '/web/code_reader/tree-sitter-javascript.wasm');
const py = await api.create(root + '/web/code_reader/tree-sitter-python.wasm');
const java = await api.create(root + '/web/code_reader/tree-sitter-java.wasm');
check('handles distintos', new Set([js, py, java]).size === 3);

for (const [h, dir, files] of [[js, '', ['exemplo', 'construcoes']], [py, 'python/', ['exemplo', 'construcoes', 'variacoes']], [java, 'java/', ['exemplo', 'construcoes', 'quebrado']]]) {
  for (const f of files) {
    const fx = JSON.parse(fs.readFileSync(`${root}/test/code_reader/fixtures/${dir}${f}.cst.json`, 'utf8'));
    const got = JSON.parse(api.parse(h, fx.source, -1, -1, -1));
    check(`${dir}${f}: CST igual à fixture`, JSON.stringify(shape(got)) === JSON.stringify(shape(fx.root)));
  }
}
// intercalando linguagens: o estado de uma não afeta a outra
const a = 'x = 1\nprint(x)\n', b = 'x = 1\nprint(x, 2)\n';
const c1 = JSON.parse(api.parse(py, a, -1, -1, -1));
api.parse(js, 'const a = 1;', -1, -1, -1);
let s = 0; while (a[s] === b[s]) s++;
let oe = a.length, ne = b.length; while (oe > s && ne > s && a[oe - 1] === b[ne - 1]) { oe--; ne--; }
const c2 = JSON.parse(api.parse(py, b, s, oe, ne));
const find = (n, t) => n.type === t ? n : n.children.map(c => find(c, t)).find(Boolean);
check('python incremental depois de parse em js', find(c2, 'argument_list').children.filter(c => c.named).length === 2 && c1.endOffset === a.length);
const full = JSON.parse(api.parse(await api.create(root + '/web/code_reader/tree-sitter-python.wasm'), b, -1, -1, -1));
check('incremental == completo', JSON.stringify(shape(c2)) === JSON.stringify(shape(full)));
api.dispose(js); api.dispose(py); api.dispose(java);
let threw = false; try { api.parse(js, 'a', -1, -1, -1); } catch { threw = true; }
check('handle descartado falha', threw);
process.exit(ok ? 0 : 1);
