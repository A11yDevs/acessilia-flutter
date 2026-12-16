// Implementação de referência (Node.js) do pipeline do Acessilia Code Reader:
//   código → Tree-sitter (web-tree-sitter) → CST neutra → JSON semântico.
//
// Serve para três coisas:
//   1. Gerar fixtures de CST real (`--cst`) para os testes Dart, sem precisar
//      de bibliotecas nativas no CI.
//   2. Gerar o JSON semântico "dourado" (`--semantic`) que os testes Dart
//      comparam com a saída do serializador em Dart.
//   3. Documentar o algoritmo numa forma executável e curta.
//
// Uso:
//   npm i web-tree-sitter@0.25 tree-sitter-javascript@0.25
//   node semantic_reference.mjs exemplo.js --cst cst.json --semantic sem.json [--mode literal] [--rules ../../assets/code_reader/rules/pt-BR.json]

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));

// ---------------------------------------------------------------------------
// 1. Tree-sitter → CST neutra
// ---------------------------------------------------------------------------

export async function parseWithTreeSitter(source, grammarWasm) {
  const { Parser, Language } = await import('web-tree-sitter');
  await Parser.init();
  const lang = await Language.load(grammarWasm);
  const parser = new Parser();
  parser.setLanguage(lang);
  const tree = parser.parse(source);
  return toCst(tree.rootNode, null);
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
    error: node.isError || node.type === 'ERROR',
    missing: node.isMissing,
    start: { line: node.startPosition.row, column: node.startPosition.column },
    end: { line: node.endPosition.row, column: node.endPosition.column },
    startOffset: node.startIndex,
    endOffset: node.endIndex,
    children,
  };
}

// ---------------------------------------------------------------------------
// 2. Política de navegabilidade (JavaScript)
// ---------------------------------------------------------------------------

export const jsPolicy = {
  transparent: new Set(['expression_statement', 'parenthesized_expression', 'else_clause', 'arguments', 'switch_body']),
  flattenBody: new Set(['statement_block', 'class_body']),
  hiddenTypes: new Set(['optional_chain']),
  leaf: new Set(['identifier', 'property_identifier', 'shorthand_property_identifier', 'private_property_identifier',
    'statement_identifier', 'number', 'string', 'template_string', 'regex', 'comment', 'true', 'false', 'null',
    'undefined', 'this', 'super']),
  hiddenFields: { '*': ['name', 'kind'], call_expression: ['function'], new_expression: ['constructor'] },
  hideIfLeafOnly: new Set(['call_expression', 'new_expression']),
  skipIfEmpty: new Set(['formal_parameters']),
  singleDelegate: new Set(['lexical_declaration', 'variable_declaration']),
  listLike: new Set(['program', 'statement_block', 'class_body', 'formal_parameters', 'arguments', 'object', 'array', 'switch_body']),
  expressionTypes: new Set(['binary_expression', 'unary_expression', 'update_expression', 'member_expression',
    'subscript_expression', 'call_expression', 'ternary_expression', 'assignment_expression',
    'augmented_assignment_expression', 'await_expression', 'new_expression', 'spread_element']),
};

const isComment = (n) => n.type === 'comment';
export const namedChildren = (n) => n.children.filter((c) => c.named || c.missing);

function hiddenField(policy, parent, child) {
  if (!child.field) return false;
  const all = policy.hiddenFields['*'] ?? [];
  const specific = policy.hiddenFields[parent.type] ?? [];
  if (specific.includes(child.field)) {
    // Só esconde o "callee" quando ele é simples (já dito no resumo).
    return policy.leaf.has(child.type) || child.type === 'member_expression';
  }
  return all.includes(child.field) && policy.leaf.has(child.type);
}

/** Lista {cst, role, grouped} dos filhos navegáveis de um nó da CST. */
export function navChildren(policy, cst, inheritedRole = null) {
  if (policy.leaf.has(cst.type)) return [];
  const out = [];
  const named = namedChildren(cst);
  for (const c of named) {
    if (hiddenField(policy, cst, c) || policy.hiddenTypes.has(c.type)) continue;
    const role = c.field ?? inheritedRole;
    if (policy.transparent.has(c.type)) {
      const roleForKids = c.type === 'arguments' ? 'argument' : role;
      const kids = navChildren(policy, c, roleForKids);
      if (c.type === 'parenthesized_expression') kids.forEach((k) => (k.grouped = true));
      out.push(...kids);
    } else if (policy.flattenBody.has(c.type) && c.field === 'body') {
      out.push(...navChildren(policy, c, null));
    } else if (c.type === 'variable_declarator' && policy.singleDelegate.has(cst.type) &&
        named.filter((x) => x.type === 'variable_declarator').length === 1) {
      out.push(...navChildren(policy, c, null));
    } else if (policy.skipIfEmpty.has(c.type) && namedChildren(c).length === 0) {
      continue;
    } else {
      out.push({ cst: c, role: c.field ? c.field : inheritedRole, grouped: false });
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// 3. Motor de regras de fala (estilo Speech Rule Engine)
// ---------------------------------------------------------------------------

/** Divide `s` por `sep` apenas no nível 0 de chaves. */
function splitTop(s, sep) {
  const parts = [];
  let depth = 0, cur = '';
  for (const ch of s) {
    if (ch === '{') depth++;
    if (ch === '}') depth--;
    if (ch === sep && depth === 0) { parts.push(cur); cur = ''; } else cur += ch;
  }
  parts.push(cur);
  return parts;
}

/** Compila um template em segmentos: {text} ou {ph: conteúdo-entre-chaves}. */
export function compileTemplate(t) {
  const segs = [];
  let i = 0, buf = '';
  while (i < t.length) {
    if (t[i] === '{') {
      if (buf) { segs.push({ text: buf }); buf = ''; }
      let depth = 1, j = i + 1;
      while (j < t.length && depth > 0) { if (t[j] === '{') depth++; else if (t[j] === '}') depth--; j++; }
      segs.push({ ph: t.slice(i + 1, j - 1) });
      i = j;
    } else { buf += t[i++]; }
  }
  if (buf) segs.push({ text: buf });
  return segs;
}

export class SpeechRuleEngine {
  constructor(pack, policy = jsPolicy) {
    this.pack = pack;
    this.policy = policy;
    this.rules = pack.rules.map((r, order) => ({ ...r, order, segs: compileTemplate(r.template) }));
  }

  // --- acesso à CST ----------------------------------------------------------
  field(cst, name) {
    if (/^\d+$/.test(name)) {
      return namedChildren(cst).filter((c) => !isComment(c))[Number(name)] ?? null;
    }
    const direct = cst.children.find((c) => c.field === name && (c.named || c.missing));
    if (direct) return direct;
    if (this.policy.singleDelegate.has(cst.type)) {
      const decls = cst.children.filter((c) => c.type === 'variable_declarator');
      if (decls.length === 1) return this.field(decls[0], name);
    }
    return null;
  }
  token(cst, fieldName) {
    const t = cst.children.find((c) => c.field === fieldName);
    return t ? this.text(t) : null;
  }
  text(cst) { return this.source.slice(cst.startOffset, cst.endOffset); }
  count(cst, fieldName) {
    const target = fieldName === '.' ? cst : this.field(cst, fieldName);
    if (!target) return 0;
    if (fieldName !== '.' && !this.policy.listLike.has(target.type)) {
      return cst.children.filter((c) => c.field === fieldName && c.named && !isComment(c)).length;
    }
    return namedChildren(target).filter((c) => !isComment(c)).length;
  }
  listItems(cst, fieldName) {
    const target = fieldName === '.' ? cst : this.field(cst, fieldName);
    if (!target) return [];
    return namedChildren(target).filter((c) => !isComment(c));
  }

  // --- seleção de regra -----------------------------------------------------
  matches(rule, cst, ctx) {
    const w = rule.when;
    if (!w) return true;
    if (w.role !== undefined && ctx.role !== w.role) return false;
    if (w.parentType !== undefined && ctx.parentType !== w.parentType) return false;
    if (w.kind !== undefined && this.token(cst, 'kind') !== w.kind) return false;
    if (w.operator !== undefined && this.token(cst, 'operator') !== w.operator) return false;
    if (w.hasToken !== undefined && !cst.children.some((c) => !c.named && this.text(c) === w.hasToken)) return false;
    if (w.hasChild !== undefined && !cst.children.some((c) => c.named && c.type === w.hasChild)) return false;
    if (w.declarators !== undefined &&
        cst.children.filter((c) => c.type === 'variable_declarator').length !== w.declarators) return false;
    if (w.fieldType !== undefined) {
      for (const [f, t] of Object.entries(w.fieldType)) {
        if (this.field(cst, f)?.type !== t) return false;
      }
    }
    return true;
  }
  findRule(cst, context, ctx) {
    const candidates = this.rules.filter((r) => r.context === context && r.types.includes(cst.type) && this.matches(r, cst, ctx));
    // Mais específica primeiro (mais condições), depois prioridade, depois ordem no pacote.
    candidates.sort((a, b) =>
      (b.priority ?? 0) - (a.priority ?? 0) ||
      Object.keys(b.when ?? {}).length - Object.keys(a.when ?? {}).length ||
      a.order - b.order);
    return candidates[0] ?? null;
  }

  // --- renderização ---------------------------------------------------------
  /** Resumo falado de um nó navegável. */
  summary(cst, ctx) {
    if (cst.missing) return `${this.pack.words.missing} ${this.punct(cst.type)}`;
    const rule = this.findRule(cst, 'summary', ctx);
    if (rule) return SpeechRuleEngine.tidy(this.render(rule.segs, cst, 0, ctx));
    const inline = this.inline(cst, 0, false, ctx);
    const roleName = ctx.role ? this.pack.roles[ctx.role] : null;
    // Expressões sem regra própria de resumo ganham o papel como prefixo.
    if (roleName && (this.policy.expressionTypes.has(cst.type) || this.policy.leaf.has(cst.type))) {
      return `${roleName}: ${inline}`;
    }
    return inline;
  }

  /** Verbalização curta, usada dentro do resumo de outro nó. */
  inline(cst, depth, parentIsExpression, ctx = {}) {
    if (cst.missing) return `${this.pack.words.missing} ${this.punct(cst.type)}`;
    if (cst.type === 'parenthesized_expression' || cst.type === 'expression_statement') {
      const inner = namedChildren(cst).find((c) => !isComment(c));
      if (!inner) return '';
      const s = this.inline(inner, depth, false, ctx);
      if (cst.type === 'parenthesized_expression' && parentIsExpression) {
        return `${this.pack.words.groupOpen} ${s} ${this.pack.words.groupClose}`;
      }
      return s;
    }
    if (cst.type === 'else_clause') {
      const inner = namedChildren(cst)[0];
      return inner ? this.inline(inner, depth, false, ctx) : '';
    }
    if (depth > (this.pack.maxInlineDepth ?? 4)) {
      return this.pack.labels[cst.type] ?? this.pack.labels.expression;
    }
    const rule = this.findRule(cst, 'inline', ctx) ?? this.findRule(cst, 'summary', ctx);
    if (rule) return SpeechRuleEngine.tidy(this.render(rule.segs, cst, depth, ctx));
    return this.pack.labels[cst.type] ?? cst.type.replace(/_/g, ' ');
  }

  render(segs, cst, depth, ctx) {
    let out = '';
    for (const s of segs) out += s.text !== undefined ? s.text : this.placeholder(s.ph, cst, depth, ctx);
    return out;
  }

  /** Normaliza espaços só no fim de uma frase completa (nunca dentro de um trecho condicional). */
  static tidy(s) { return s.replace(/\s+/g, ' ').replace(/ ,/g, ',').trim(); }

  placeholder(ph, cst, depth, ctx) {
    const sub = (t) => this.render(compileTemplate(t), cst, depth, ctx);
    const isExpr = this.policy.expressionTypes.has(cst.type);
    if (ph[0] === '?' || ph[0] === '!') {
      const [field, ...rest] = splitTop(ph.slice(1), ':');
      const present = this.field(cst, field) !== null;
      return present === (ph[0] === '?') ? sub(rest.join(':')) : '';
    }
    if (ph[0] === '@') {
      const child = this.field(cst, ph.slice(1));
      return child ? this.inline(child, depth + 1, isExpr, { role: child.field, parentType: cst.type }) : '';
    }
    const [head, ...restParts] = splitTop(ph, ':');
    const rest = restParts.join(':');
    switch (head) {
      case 'text': return this.text(cst);
      case 'name': { const n = this.field(cst, 'name'); return n ? this.text(n) : ''; }
      case 'num': return this.text(cst).replace('.', this.pack.decimalSeparator ?? '.');
      case 'str': { const t = this.text(cst); return t.length >= 2 ? t.slice(1, -1) || 'vazio' : t; }
      case 'comment': return this.text(cst).replace(/^\/\/\s?|^\/\*+\s?|\s?\*+\/$/g, '').trim();
      case 'op': { const op = this.token(cst, 'operator'); return this.pack.operators[op] ?? op ?? ''; }
      case 'count': {
        const [field, one, many, zero] = splitTop(rest, '|');
        const n = this.count(cst, field);
        if (one === undefined) return String(n);
        const form = n === 0 ? (zero ?? many) : n === 1 ? one : many;
        return sub(form.replace(/#/g, String(n)));
      }
      case 'list':
        return this.listItems(cst, rest)
          .map((c) => this.inline(c, depth + 1, false, { role: null, parentType: cst.type })).join(', ');
      case 'fn': return this.fn(rest, cst, depth, ctx);
      default: return `{${ph}}`;
    }
  }

  fn(name, cst, depth, ctx) {
    const w = this.pack.words;
    switch (name) {
      case 'params': {
        const p = this.field(cst, 'parameters') ?? this.field(cst, 'parameter');
        let items = [];
        if (p) items = p.type === 'formal_parameters' ? namedChildren(p).filter((c) => !isComment(c)) : [p];
        if (cst.type === 'formal_parameters') items = namedChildren(cst).filter((c) => !isComment(c));
        const list = items.map((c) => this.inline(c, depth + 1, false, {})).join(', ');
        if (items.length === 0) return w.paramNone;
        return (items.length === 1 ? w.paramOne : w.paramMany).replace('#', items.length).replace('{list}', list);
      }
      case 'elseKind': {
        const alt = this.field(cst, 'alternative');
        const inner = alt ? namedChildren(alt)[0] : null;
        return inner?.type === 'if_statement' ? w.elseIf : w.else;
      }
      case 'literalHead': {
        const lit = new LiteralVerbalizer(this.pack);
        return lit.verbalize(this.text(cst).split('\n')[0].slice(0, 40));
      }
      default: return '';
    }
  }

  punct(tokenType) { return this.pack.punctuation[tokenType] ?? tokenType; }
}

// ---------------------------------------------------------------------------
// 4. Modo literal
// ---------------------------------------------------------------------------

export class LiteralVerbalizer {
  constructor(pack, { announceSpaces = false } = {}) {
    this.pack = pack;
    this.announceSpaces = announceSpaces;
  }

  indentation(line) {
    const m = /^[ \t]*/.exec(line)[0];
    if (!m) return '';
    const tabs = [...m].filter((c) => c === '\t').length, spaces = m.length - tabs;
    const w = this.pack.words, parts = [];
    if (tabs) parts.push(`${tabs} ${tabs === 1 ? w.tab : w.tabs}`);
    if (spaces) parts.push(`${spaces} ${spaces === 1 ? w.space : w.spaces}`);
    return parts.join(' e ');
  }

  verbalize(code) {
    const words = [];
    const lines = code.split('\n');
    lines.forEach((line, i) => {
      if (i > 0) words.push(this.pack.words.newline);
      const ind = this.indentation(line);
      if (ind) words.push(ind);
      const body = line.trimStart();
      const re = /([A-Za-zÀ-ÿ0-9_$]+)|(\s+)|(.)/gu;
      let m;
      while ((m = re.exec(body))) {
        if (m[1]) words.push(m[1]);
        else if (m[2]) { if (this.announceSpaces) words.push(m[2].length === 1 ? this.pack.words.space : `${m[2].length} ${this.pack.words.spaces}`); }
        else words.push(this.pack.punctuation[m[3]] ?? m[3]);
      }
    });
    return words.join(' ');
  }

  /** Resumo literal de um nó: a primeira linha, mais a contagem de linhas. */
  summary(code, lineText) {
    const lines = code.replace(/\n$/, '').split('\n');
    const first = this.verbalize(lineText ?? lines[0]);
    if (lines.length === 1) return first;
    return `${first}, ${lines.length} ${this.pack.words.lines}`;
  }
}

// ---------------------------------------------------------------------------
// 5. Serializador: CST → JSON semântico
// ---------------------------------------------------------------------------

export function serialize(source, cst, pack, { mode = 'structural', language = 'javascript', policy = jsPolicy } = {}) {
  const engine = new SpeechRuleEngine(pack, policy);
  engine.source = source;
  const literal = new LiteralVerbalizer(pack);
  const sourceLines = source.split('\n');
  let hasErrors = false;

  function build(entry, parentId, keyCounts, parentType) {
    const { cst: c, role, grouped } = entry;
    const keyBase = role ?? c.type;
    const n = keyCounts.get(keyBase) ?? 0;
    keyCounts.set(keyBase, n + 1);
    const id = parentId === null ? c.type : `${parentId}/${keyBase}:${n}`;
    const ctx = { role, parentType };
    const rawCode = source.slice(c.startOffset, c.endOffset);
    // No modo literal, a primeira linha inclui a indentação real do código.
    const firstLine = sourceLines[c.start.line].slice(0, c.start.column).trim() === ''
      ? sourceLines[c.start.line].slice(0, c.start.column) + rawCode.split('\n')[0]
      : rawCode.split('\n')[0];
    const speechSummary = mode === 'literal'
      ? literal.summary(rawCode, firstLine)
      : engine.summary(c, ctx);
    if (c.error || c.missing) hasErrors = true;
    const counts = new Map();
    const children = navChildren(policy, c).map((e) => build(e, id, counts, c.type));
    const node = {
      id,
      type: c.type,
      ...(role ? { role } : {}),
      speechSummary,
      rawCode,
      range: { start: c.start, end: c.end, startOffset: c.startOffset, endOffset: c.endOffset },
      children,
    };
    const flags = {};
    if (c.error) flags.error = true;
    if (c.missing) flags.missing = true;
    if (grouped) flags.grouped = true;
    if (Object.keys(flags).length) node.flags = flags;
    return node;
  }

  const root = build({ cst, role: null, grouped: false }, null, new Map(), null);
  return {
    version: '1.0',
    language,
    parser: { name: 'tree-sitter', grammar: `tree-sitter-${language}` },
    locale: pack.locale,
    mode,
    hasErrors,
    root,
  };
}

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------

if (process.argv[1] && fileURLToPath(import.meta.url) === path.resolve(process.argv[1])) {
  const args = process.argv.slice(2);
  const opt = (k, d) => { const i = args.indexOf(k); return i >= 0 ? args[i + 1] : d; };
  const file = args[0];
  const source = fs.readFileSync(file, 'utf8');
  const wasm = opt('--grammar', path.resolve('node_modules/tree-sitter-javascript/tree-sitter-javascript.wasm'));
  const rules = opt('--rules', path.join(here, '../../assets/code_reader/rules/pt-BR.json'));
  const pack = JSON.parse(fs.readFileSync(rules, 'utf8'));
  const cst = await parseWithTreeSitter(source, wasm);
  if (opt('--cst')) fs.writeFileSync(opt('--cst'), JSON.stringify({ source, language: 'javascript', root: cst }, null, 1));
  const doc = serialize(source, cst, pack, { mode: opt('--mode', 'structural') });
  if (opt('--semantic')) fs.writeFileSync(opt('--semantic'), JSON.stringify(doc, null, 2));
  if (args.includes('--print')) {
    const walk = (n, d) => { console.log(`${'  '.repeat(d)}${n.speechSummary}   [${n.id}]`); n.children.forEach((c) => walk(c, d + 1)); };
    walk(doc.root, 0);
  }
}
