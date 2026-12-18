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
//   npm i web-tree-sitter@0.25 tree-sitter-javascript@0.25 tree-sitter-python@0.25 tree-sitter-java@0.23
//   node semantic_reference.mjs exemplo.py --language python --cst cst.json --semantic sem.json [--mode literal] [--locale pt-BR]
//
// A linguagem vem de `--language` ou da extensão do arquivo. A política de
// navegação sai de assets/code_reader/languages/<linguagem>.json e as regras de
// assets/code_reader/rules/<locale>.common.json + <locale>.<linguagem>.json.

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

const assets = path.join(here, '../../assets/code_reader');

/** Lê `languages/<id>.json` e converte as listas da política em conjuntos. */
export function loadLanguage(id) {
  const lang = JSON.parse(fs.readFileSync(path.join(assets, 'languages', `${id}.json`), 'utf8'));
  const p = lang.policy;
  const set = (k) => new Set(p[k] ?? []);
  lang.policy = {
    transparent: set('transparent'), flattenBody: set('flattenBody'), flattenParents: set('flattenParents'),
    hiddenTypes: set('hiddenTypes'), leaf: set('leaf'), hiddenFields: p.hiddenFields ?? {},
    alwaysHiddenFields: p.alwaysHiddenFields ?? {}, skipIfEmpty: set('skipIfEmpty'),
    singleDelegate: set('singleDelegate'), listLike: set('listLike'), expressionTypes: set('expressionTypes'),
    argumentLists: set('argumentLists'), paramLists: set('paramLists'), passthrough: set('passthrough'),
    hiddenSimple: set('hiddenSimple'),
  };
  return lang;
}

/** Une `<locale>.common.json` com `<locale>.<linguagem>.json`. */
export function loadPack(locale, language) {
  const read = (f) => JSON.parse(fs.readFileSync(path.join(assets, 'rules', f), 'utf8'));
  const common = read(`${locale}.common.json`);
  const lang = read(`${locale}.${language}.json`);
  const merged = { ...common, language: lang.language, rules: lang.rules };
  for (const k of ['words', 'roles', 'labels', 'operators', 'punctuation']) merged[k] = { ...(common[k] ?? {}), ...(lang[k] ?? {}) };
  return merged;
}

const COMMENT_TYPES = new Set(['comment', 'line_comment', 'block_comment']);
const isComment = (n) => COMMENT_TYPES.has(n.type);

// Programa indicado pela linha `#!` (igual a CodeLanguage.shebangProgram no Dart).
function shebangProgram(source) {
  let text = source.startsWith('\uFEFF') ? source.slice(1) : source;
  if (!text.startsWith('#!')) return null;
  const nl = text.indexOf('\n');
  text = (nl < 0 ? text.slice(2) : text.slice(2, nl)).trim();
  const words = text.split(/\s+/).filter(Boolean);
  if (!words.length) return null;
  const base = (w) => w.split('/').pop();
  let i = 0;
  if (base(words[0]) === 'env') {
    i = 1;
    while (i < words.length && (words[i].startsWith('-') || words[i].includes('='))) i++;
  }
  return i < words.length ? base(words[i]) : null;
}
export const namedChildren = (n) => n.children.filter((c) => c.named || c.missing);

function hiddenField(policy, parent, child) {
  if (!child.field) return false;
  if ((policy.alwaysHiddenFields[parent.type] ?? []).includes(child.field)) return true;
  const all = policy.hiddenFields['*'] ?? [];
  const specific = policy.hiddenFields[parent.type] ?? [];
  if (specific.includes(child.field)) {
    // Só esconde o "callee" quando ele é simples (já dito no resumo).
    return policy.leaf.has(child.type) || policy.hiddenSimple.has(child.type);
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
      const roleForKids = policy.argumentLists.has(c.type) ? 'argument' : role;
      const kids = navChildren(policy, c, roleForKids);
      if (c.type === 'parenthesized_expression') kids.forEach((k) => (k.grouped = true));
      out.push(...kids);
    } else if (policy.flattenBody.has(c.type) && (c.field === 'body' || policy.flattenParents.has(cst.type))) {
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

/** Conteúdo de um literal de texto, sem prefixo (f, r, b...) nem aspas; no máximo 80 caracteres. */
export function strValue(t) {
  if (t.length < 2) return t;
  const m = /^[rRbBuUfF]{0,2}("""|'''|"|')([\s\S]*?)\1$/.exec(t);
  let inner = (m ? m[2] : t.slice(1, -1)).replace(/\s+/g, ' ').trim();
  if (!inner) return 'vazio';
  if (inner.length > 80) inner = `${inner.slice(0, 80).trimEnd()}…`;
  return inner;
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
  constructor(pack, policy) {
    this.pack = pack;
    this.policy = policy;
    this.rules = pack.rules.map((r, order) => ({ ...r, order, segs: compileTemplate(r.template) }));
  }

  // --- acesso à CST ----------------------------------------------------------
  field(cst, name) {
    if (name.startsWith('~')) return cst.children.find((c) => c.named && c.type === name.slice(1)) ?? null;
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
  /** Operador: token do campo `operator` ou, havendo vários, os de `operators` separados por espaço. */
  opText(cst) {
    const single = this.token(cst, 'operator');
    if (single !== null) return single;
    const many = cst.children.filter((c) => c.field === 'operators').map((c) => this.text(c));
    return many.length ? many.join(' ') : null;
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
    if (w.parentType !== undefined &&
        !(Array.isArray(w.parentType) ? w.parentType.includes(ctx.parentType) : ctx.parentType === w.parentType)) return false;
    if (w.kind !== undefined && this.token(cst, 'kind') !== w.kind) return false;
    if (w.operator !== undefined && this.token(cst, 'operator') !== w.operator) return false;
    if (w.hasToken !== undefined && !cst.children.some((c) => !c.named && this.text(c) === w.hasToken)) return false;
    if (w.textStartsWith !== undefined && !this.text(cst).startsWith(w.textStartsWith)) return false;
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
    if (this.policy.passthrough.has(cst.type)) {
      const inner = namedChildren(cst)[0];
      return inner ? this.inline(inner, depth, false, ctx) : '';
    }
    if (depth > (this.pack.maxInlineDepth ?? 4) && !this.policy.leaf.has(cst.type)) {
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
      case 'str': return strValue(this.text(cst));
      case 'comment': return this.text(cst).replace(/^\/\/\s?|^\/\*+\s?|\s?\*+\/$|^#+\s?/g, '')
        .replace(/\n[ \t]*\*(?!\/)[ \t]?/g, '\n').trim();
      case 'comments': {
        const [, one, many, zero] = splitTop(rest, '|');
        const n = cst.children.filter((c) => isComment(c)).length;
        if (one === undefined) return String(n);
        const form = n === 0 ? (zero ?? many ?? one) : n === 1 ? one : (many ?? one);
        return sub(form.replace(/#/g, String(n)));
      }
      case 'op': { const op = this.opText(cst); return this.pack.operators[op] ?? op ?? ''; }
      case 'count': {
        const [field, one, many, zero] = splitTop(rest, '|');
        const n = this.count(cst, field);
        if (one === undefined) return String(n);
        const form = n === 0 ? (zero ?? many) : n === 1 ? one : many;
        return sub(form.replace(/#/g, String(n)));
      }
      case 'ctype': {
        const [type, one, many, zero] = splitTop(rest, '|');
        const n = namedChildren(cst).filter((c) => c.type === type).length;
        if (one === undefined) return String(n);
        const form = n === 0 ? (zero ?? many ?? one) : n === 1 ? one : (many ?? one);
        return sub(form.replace(/#/g, String(n)));
      }
      case 'others': {
        const [type, one, many, zero] = splitTop(rest, '|');
        const n = namedChildren(cst).filter((c) => !isComment(c) && c.type !== type).length;
        if (one === undefined) return String(n);
        const form = n === 0 ? (zero ?? many ?? one) : n === 1 ? one : (many ?? one);
        return sub(form.replace(/#/g, String(n)));
      }
      case 'fields':
        return cst.children.filter((c) => c.field === rest && c.named && !isComment(c))
          .map((c) => this.inline(c, depth + 1, false, { role: null, parentType: cst.type })).join(', ');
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
        if (p) items = this.policy.paramLists.has(p.type) ? namedChildren(p).filter((c) => !isComment(c)) : [p];
        if (this.policy.paramLists.has(cst.type)) items = namedChildren(cst).filter((c) => !isComment(c));
        const list = items.map((c) => this.inline(c, depth + 1, false, {})).join(', ');
        if (items.length === 0) return w.paramNone;
        return (items.length === 1 ? w.paramOne : w.paramMany).replace('#', items.length).replace('{list}', list);
      }
      case 'elseKind': {
        const alt = this.field(cst, 'alternative');
        const inner = alt ? namedChildren(alt)[0] : null;
        return (alt?.type === 'elif_clause' || alt?.type === 'if_statement' || inner?.type === 'if_statement')
          ? w.elseIf : w.else;
      }
      case 'comparison': {
        // Operandos e operadores intercalados: `a < b < c` -> "a menor que b menor que c".
        const parts = [];
        for (const c of cst.children) {
          if (isComment(c)) continue;
          if (c.named) parts.push(this.inline(c, depth + 1, true, { role: null, parentType: cst.type }));
          else if (c.field === 'operators') parts.push(this.pack.operators[this.text(c)] ?? this.text(c));
        }
        return parts.join(' ');
      }
      case 'modifiers':
      case 'modifiersF': {
        const mods = cst.children.find((c) => c.type === 'modifiers');
        if (!mods) return '';
        const words = mods.children.filter((c) => !c.named).map((c) => {
          const kw = this.text(c);
          return (name === 'modifiersF' ? w[`modF.${kw}`] : undefined) ?? w[`mod.${kw}`] ?? kw;
        });
        return words.length ? `${words.join(' ')} ` : '';
      }
      case 'annotations': {
        const mods = cst.children.find((c) => c.type === 'modifiers');
        if (!mods) return '';
        const names = namedChildren(mods)
          .filter((c) => c.type === 'marker_annotation' || c.type === 'annotation')
          .map((c) => this.field(c, 'name')).filter(Boolean).map((c) => this.text(c));
        if (!names.length) return '';
        return `, ${(names.length === 1 ? w.annotationOne : w.annotationMany).replace('{list}', names.join(', '))}`;
      }
      case 'shebang': return shebangProgram(this.text(cst)) ?? '';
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

export function serialize(source, cst, pack, { mode = 'structural', language = 'javascript', policy } = {}) {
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
  const ext = path.extname(file);
  const language = opt('--language', ext === '.py' ? 'python' : ext === '.java' ? 'java' : 'javascript');
  const lang = loadLanguage(language);
  const wasm = opt('--grammar', path.resolve(`node_modules/${lang.grammar}/${lang.grammar}.wasm`));
  const pack = loadPack(opt('--locale', 'pt-BR'), language);
  const cst = await parseWithTreeSitter(source, wasm);
  if (opt('--cst')) fs.writeFileSync(opt('--cst'), JSON.stringify({ source, language, root: cst }, null, 1));
  const doc = serialize(source, cst, pack, { mode: opt('--mode', 'structural'), language, policy: lang.policy });
  if (opt('--semantic')) fs.writeFileSync(opt('--semantic'), JSON.stringify(doc, null, 2));
  if (args.includes('--print')) {
    const walk = (n, d) => { console.log(`${'  '.repeat(d)}${n.speechSummary}   [${n.id}]`); n.children.forEach((c) => walk(c, d + 1)); };
    walk(doc.root, 0);
  }
}
