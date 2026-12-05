import {
  ChatCodeFence,
  ChatMarkdownLink,
  chatMarkdownFilePath,
  normalizeChatMarkdownTarget,
  parseChatMarkdownLinkAt,
  readChatCodeSpanEnd,
  readChatFenceAt
} from '@kimi/core_network';

export type ChatTextSegmentKind = 'text' | 'code' | 'table' | 'math' | 'image';

export type ChatTableColumnAlign = 'left' | 'center' | 'right';

export class ChatTextSegment {
  readonly kind: ChatTextSegmentKind;
  readonly content: string;
  readonly language: string;
  readonly key: string;
  readonly table?: ChatTableModel;
  readonly mathDisplay: string;
  readonly imageAlt: string;
  readonly imageSrc: string;

  constructor(
    kind: ChatTextSegmentKind,
    content: string,
    language: string,
    key: string,
    table?: ChatTableModel,
    mathDisplay: string = '',
    imageAlt: string = '',
    imageSrc: string = ''
  ) {
    this.kind = kind;
    this.content = content;
    this.language = language;
    this.key = key;
    this.table = table;
    this.mathDisplay = mathDisplay;
    this.imageAlt = imageAlt;
    this.imageSrc = imageSrc;
  }
}

export type ChatInlineKind = 'plain' | 'bold' | 'italic' | 'bold_italic' | 'strikethrough' | 'inline_code' | 'math' | 'link' | 'file' | 'heading' | 'list_item';

// One run of prose on a single line. ArkUI `Span` children are the only way to style part of a
// paragraph, so markdown emphasis is flattened into runs that a `Text` can host directly.
export class ChatInlineRun {
  readonly kind: ChatInlineKind;
  readonly text: string;
  readonly level: number;

  readonly target: string;

  constructor(kind: ChatInlineKind, text: string, level: number = 0, target: string = '') {
    this.kind = kind;
    this.text = text;
    this.level = level;
    this.target = target;
  }

  get effectiveTarget(): string {
    return this.target.length > 0 ? this.target : this.text;
  }

  get isLink(): boolean {
    return this.kind === 'link' || this.kind === 'file';
  }

  get isEmphasis(): boolean {
    return this.kind === 'inline_code' || this.kind === 'bold' || this.kind === 'italic' ||
      this.kind === 'bold_italic' || this.kind === 'strikethrough' || this.kind === 'math';
  }
}

export class ChatTableCell {
  readonly key: string;
  readonly rawText: string;
  readonly runs: ChatInlineRun[];

  constructor(key: string, rawText: string, runs: ChatInlineRun[]) {
    this.key = key;
    this.rawText = rawText;
    this.runs = runs;
  }
}

export class ChatTableRow {
  readonly key: string;
  readonly cells: ChatTableCell[];

  constructor(key: string, cells: ChatTableCell[]) {
    this.key = key;
    this.cells = cells;
  }
}

export class ChatTableModel {
  readonly headers: ChatTableCell[];
  readonly alignments: ChatTableColumnAlign[];
  readonly rows: ChatTableRow[];
  readonly columnWidthsVp: number[];
  readonly totalWidthVp: number;

  constructor(
    headers: ChatTableCell[],
    alignments: ChatTableColumnAlign[],
    rows: ChatTableRow[],
    columnWidthsVp: number[],
    totalWidthVp: number
  ) {
    this.headers = headers;
    this.alignments = alignments;
    this.rows = rows;
    this.columnWidthsVp = columnWidthsVp;
    this.totalWidthVp = totalWidthVp;
  }
}

export class ChatTextLine {
  readonly key: string;
  readonly runs: ChatInlineRun[];
  readonly listMarker: string;
  readonly isBlockGap: boolean;
  readonly quoteDepth: number;
  readonly explicitHeadingLevel: number;

  constructor(key: string, runs: ChatInlineRun[], listMarker: string, isBlockGap: boolean,
    quoteDepth: number = 0, explicitHeadingLevel: number = 0) {
    this.key = key;
    this.runs = runs;
    this.listMarker = listMarker;
    this.isBlockGap = isBlockGap;
    this.quoteDepth = quoteDepth;
    this.explicitHeadingLevel = explicitHeadingLevel;
  }

  get headingLevel(): number {
    if (this.explicitHeadingLevel > 0) {
      return this.explicitHeadingLevel;
    }
    for (let i = 0; i < this.runs.length; i++) {
      if (this.runs[i].kind === 'heading') {
        return this.runs[i].level;
      }
    }
    return 0;
  }

  get plainText(): string {
    const chunks: string[] = [];
    for (let i = 0; i < this.runs.length; i++) {
      chunks.push(this.runs[i].text);
    }
    return chunks.join('');
  }

  get renderedText(): string {
    return (this.listMarker.length > 0 ? `${this.listMarker} ` : '') + this.plainText;
  }
}

export function stripAnsiCodes(raw: string): string {
  return raw.replace(/(?:\u001b\]|\u009d)[\s\S]*?(?:\u0007|\u001b\\|\u009c)|(?:\u001b\[|\u009b)[0-?]*[ -/]*[@-~]|\u001b[ -/]*[0-~]/g, '');
}

const URL_PREFIX_HTTP: string = 'http://';
const URL_PREFIX_HTTPS: string = 'https://';
const URL_TRAILING: string = '.,;:!?)]}>\'"、。，；：！？）》」』';

const FILE_PATH_START: RegExp = /^(?:\.\/)?(?:\.?[A-Za-z0-9_@+\u4e00-\u9fff][A-Za-z0-9_.@+\-\u4e00-\u9fff]*\/)+[A-Za-z0-9_.@+\-\u4e00-\u9fff]+\.[A-Za-z0-9][A-Za-z0-9_-]*(?::[1-9]\d*(?::[1-9]\d*)?)?/;
const FILE_PATH_START_Y: RegExp = /(?:\.\/)?(?:\.?[A-Za-z0-9_@+\u4e00-\u9fff][A-Za-z0-9_.@+\-\u4e00-\u9fff]*\/)+[A-Za-z0-9_.@+\-\u4e00-\u9fff]+\.[A-Za-z0-9][A-Za-z0-9_-]*(?::[1-9]\d*(?::[1-9]\d*)?)?/y;
const FILE_LINK_BOUNDARY: string = " \t\r\n([{<「『（，、：；。！？）》」』.,;:!?)]}>'\"";

function execStickyAt(rx: RegExp, source: string, index: number): RegExpExecArray | null {
  rx.lastIndex = index;
  return rx.exec(source);
}

function isFilePathLeadChar(code: number): boolean {
  return (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || (code >= 48 && code <= 57) ||
    code === 95 || code === 46 || code === 64 || code === 43 || (code >= 0x4e00 && code <= 0x9fff);
}

function isAsciiAlphaNum(code: number): boolean {
  return (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || (code >= 48 && code <= 57);
}

export function chatWorkspaceFilePath(value: string): string {
  const match: RegExpExecArray | null = FILE_PATH_START.exec(value);
  if (match === null || match[0] !== value) {
    return '';
  }
  const path: string = value.split(':', 1)[0];
  return path.startsWith('./') ? path.substring(2) : path;
}

function isFileLinkBoundary(value: string): boolean {
  return value.length === 0 || FILE_LINK_BOUNDARY.indexOf(value) >= 0;
}

const TABLE_COL_MIN_VP: number = 76;
const TABLE_COL_MAX_VP: number = 256;
const TABLE_CHAR_VP: number = 8.2;
const TABLE_CELL_HPAD_VP: number = 22;

const LATEX_SYMBOLS: Map<string, string> = new Map<string, string>([
  ['alpha', '\u03b1'], ['beta', '\u03b2'], ['gamma', '\u03b3'], ['delta', '\u03b4'],
  ['epsilon', '\u03f5'], ['varepsilon', '\u03b5'], ['zeta', '\u03b6'], ['eta', '\u03b7'],
  ['theta', '\u03b8'], ['vartheta', '\u03d1'], ['iota', '\u03b9'], ['kappa', '\u03ba'],
  ['lambda', '\u03bb'], ['mu', '\u03bc'], ['nu', '\u03bd'], ['xi', '\u03be'],
  ['pi', '\u03c0'], ['varpi', '\u03d6'], ['rho', '\u03c1'], ['varrho', '\u03f1'],
  ['sigma', '\u03c3'], ['varsigma', '\u03c2'], ['tau', '\u03c4'], ['upsilon', '\u03c5'],
  ['phi', '\u03d5'], ['varphi', '\u03c6'], ['chi', '\u03c7'], ['psi', '\u03c8'], ['omega', '\u03c9'],
  ['Gamma', '\u0393'], ['Delta', '\u0394'], ['Theta', '\u0398'], ['Lambda', '\u039b'],
  ['Xi', '\u039e'], ['Pi', '\u03a0'], ['Sigma', '\u03a3'], ['Upsilon', '\u03a5'],
  ['Phi', '\u03a6'], ['Psi', '\u03a8'], ['Omega', '\u03a9'],
  ['times', '\u00d7'], ['cdot', '\u00b7'], ['div', '\u00f7'], ['pm', '\u00b1'], ['mp', '\u2213'],
  ['leq', '\u2264'], ['le', '\u2264'], ['geq', '\u2265'], ['ge', '\u2265'],
  ['neq', '\u2260'], ['ne', '\u2260'], ['approx', '\u2248'], ['equiv', '\u2261'],
  ['sim', '\u223c'], ['simeq', '\u2243'], ['cong', '\u2245'], ['propto', '\u221d'],
  ['infty', '\u221e'], ['partial', '\u2202'], ['nabla', '\u2207'], ['ell', '\u2113'],
  ['hbar', '\u210f'], ['Re', '\u211c'], ['Im', '\u2111'], ['aleph', '\u2135'],
  ['in', '\u2208'], ['notin', '\u2209'], ['ni', '\u220b'],
  ['subset', '\u2282'], ['supset', '\u2283'], ['subseteq', '\u2286'], ['supseteq', '\u2287'],
  ['cup', '\u222a'], ['cap', '\u2229'], ['setminus', '\u2216'],
  ['emptyset', '\u2205'], ['varnothing', '\u2205'],
  ['forall', '\u2200'], ['exists', '\u2203'], ['nexists', '\u2204'],
  ['neg', '\u00ac'], ['lnot', '\u00ac'], ['land', '\u2227'], ['lor', '\u2228'],
  ['oplus', '\u2295'], ['otimes', '\u2297'], ['odot', '\u2299'],
  ['perp', '\u22a5'], ['parallel', '\u2225'], ['angle', '\u2220'], ['triangle', '\u25b3'],
  ['sum', '\u2211'], ['prod', '\u220f'], ['coprod', '\u2210'],
  ['int', '\u222b'], ['iint', '\u222c'], ['iiint', '\u222d'], ['oint', '\u222e'],
  ['to', '\u2192'], ['rightarrow', '\u2192'], ['leftarrow', '\u2190'], ['leftrightarrow', '\u2194'],
  ['Rightarrow', '\u21d2'], ['Leftarrow', '\u21d0'], ['Leftrightarrow', '\u21d4'],
  ['implies', '\u21d2'], ['iff', '\u21d4'], ['mapsto', '\u21a6'],
  ['uparrow', '\u2191'], ['downarrow', '\u2193'],
  ['cdots', '\u22ef'], ['ldots', '\u2026'], ['dots', '\u2026'], ['vdots', '\u22ee'], ['ddots', '\u22f1'],
  ['degree', '\u00b0'], ['circ', '\u2218'], ['bullet', '\u2022'], ['star', '\u22c6'], ['ast', '\u2217'],
  ['lceil', '\u2308'], ['rceil', '\u2309'], ['lfloor', '\u230a'], ['rfloor', '\u230b'],
  ['langle', '\u27e8'], ['rangle', '\u27e9'], ['mid', '|'], ['Vert', '\u2016'], ['vert', '|']
]);

const SUPERSCRIPT_MAP: Map<string, string> = new Map<string, string>([
  ['0', '\u2070'], ['1', '\u00b9'], ['2', '\u00b2'], ['3', '\u00b3'], ['4', '\u2074'],
  ['5', '\u2075'], ['6', '\u2076'], ['7', '\u2077'], ['8', '\u2078'], ['9', '\u2079'],
  ['+', '\u207a'], ['-', '\u207b'], ['=', '\u207c'], ['(', '\u207d'], [')', '\u207e'],
  ['a', '\u1d43'], ['b', '\u1d47'], ['c', '\u1d9c'], ['d', '\u1d48'], ['e', '\u1d49'],
  ['f', '\u1da0'], ['g', '\u1d4d'], ['h', '\u02b0'], ['i', '\u2071'], ['j', '\u02b2'],
  ['k', '\u1d4f'], ['l', '\u02e1'], ['m', '\u1d50'], ['n', '\u207f'], ['o', '\u1d52'],
  ['p', '\u1d56'], ['r', '\u02b3'], ['s', '\u02e2'], ['t', '\u1d57'], ['u', '\u1d58'],
  ['v', '\u1d5b'], ['w', '\u02b7'], ['x', '\u02e3'], ['y', '\u02b8'], ['z', '\u1dbb'],
  ['T', '\u1d40']
]);

const SUBSCRIPT_MAP: Map<string, string> = new Map<string, string>([
  ['0', '\u2080'], ['1', '\u2081'], ['2', '\u2082'], ['3', '\u2083'], ['4', '\u2084'],
  ['5', '\u2085'], ['6', '\u2086'], ['7', '\u2087'], ['8', '\u2088'], ['9', '\u2089'],
  ['+', '\u208a'], ['-', '\u208b'], ['=', '\u208c'], ['(', '\u208d'], [')', '\u208e'],
  ['a', '\u2090'], ['e', '\u2091'], ['h', '\u2095'], ['i', '\u1d62'], ['j', '\u2c7c'],
  ['k', '\u2096'], ['l', '\u2097'], ['m', '\u2098'], ['n', '\u2099'], ['o', '\u2092'],
  ['p', '\u209a'], ['r', '\u1d63'], ['s', '\u209b'], ['t', '\u209c'], ['u', '\u1d64'],
  ['v', '\u1d65'], ['x', '\u2093']
]);

const BLACKBOARD_MAP: Map<string, string> = new Map<string, string>([
  ['C', '\u2102'], ['H', '\u210d'], ['N', '\u2115'], ['P', '\u2119'],
  ['Q', '\u211a'], ['R', '\u211d'], ['Z', '\u2124'], ['E', '\ud835\udd3c']
]);

interface BraceReadResult {
  content: string;
  nextIndex: number;
}

function readBracedArg(src: string, openIndex: number): BraceReadResult | undefined {
  if (openIndex >= src.length || src.charAt(openIndex) !== '{') {
    return undefined;
  }
  let depth: number = 1;
  let pos: number = openIndex + 1;
  while (pos < src.length && depth > 0) {
    const c: string = src.charAt(pos);
    if (c === '\\' && pos + 1 < src.length) {
      pos += 2;
      continue;
    }
    if (c === '{') {
      depth += 1;
    } else if (c === '}') {
      depth -= 1;
      if (depth === 0) {
        return { content: src.substring(openIndex + 1, pos), nextIndex: pos + 1 };
      }
    }
    pos += 1;
  }
  return undefined;
}

function mapScriptText(text: string, table: Map<string, string>, fallbackPrefix: string): string {
  const cleaned: string = text.trim();
  if (cleaned.length === 0) {
    return '';
  }
  let mapped: string = '';
  for (let i = 0; i < cleaned.length; i++) {
    const ch: string = cleaned.charAt(i);
    if (ch === ' ') {
      continue;
    }
    const sub: string | undefined = table.get(ch);
    if (sub === undefined) {
      return cleaned.length === 1 ? `${fallbackPrefix}${cleaned}` : `${fallbackPrefix}(${cleaned})`;
    }
    mapped += sub;
  }
  return mapped;
}

function mathTokenStart(src: string, start: number): number {
  let cursor: number = start;
  while (/\s/.test(src.charAt(cursor))) {
    cursor += 1;
  }
  return cursor;
}

const LATEX_FUNCTION: RegExp = /^(?:sin|cos|tan|log|ln|exp|lim|max|min|sup|inf|det|dim|ker|arg|mod)$/;
const LATEX_STYLE: RegExp = /^(?:displaystyle|textstyle|scriptstyle|scriptscriptstyle|limits|nolimits|nonumber|notag|[bB]ig{1,2}[lr]?|middle|allowbreak)$/;
const LATEX_HIDDEN_ARGUMENT: RegExp = /^(?:label|phantom|hspace|vspace|begin|end)$/;

function joinMathTerm(out: string, term: string): string {
  return /[\w\u0370-\u03ff]$/.test(out) && /^[\w\u0370-\u03ff]/.test(term) ? `${out} ${term}` : out + term;
}

function wrapCompoundTerm(term: string): string {
  const t: string = term.trim();
  if (t.length <= 1) {
    return t;
  }
  if (/^[A-Za-z0-9\u0370-\u03ff\u2070-\u209f\u00b2\u00b3\u00b9.]+$/.test(t)) {
    return t;
  }
  if (t.startsWith('(') && t.endsWith(')')) {
    return t;
  }
  return `(${t})`;
}

function formatMathEnvironments(input: string, blockMode: boolean): string {
  let src: string = input;
  const envPattern: RegExp = /\\begin\{(pmatrix|bmatrix|Bmatrix|vmatrix|Vmatrix|matrix|cases|array|aligned|align\*?|equation\*?|gather\*?)\}([\s\S]*?)\\end\{\1\}/g;
  src = src.replace(envPattern, (_all: string, env: string, body: string): string => {
    const environmentBody: string = body.trimStart();
    const alignment: BraceReadResult | undefined = env === 'array' ? readBracedArg(environmentBody, 0) : undefined;
    const contents: string = alignment === undefined ? environmentBody : environmentBody.substring(alignment.nextIndex);
    const rawRows: string[] = contents.split('\\\\');
    const aligned: boolean = /^(?:align|aligned|equation|gather)\*?$/.test(env);
    const formattedRows: string[] = [];
    for (let i = 0; i < rawRows.length; i++) {
      const rowText: string = rawRows[i].trim();
      if (rowText.length === 0) {
        continue;
      }
      if (aligned) {
        formattedRows.push(rowText.split('&').map((part: string) => part.trim()).join(' '));
      } else if (env === 'cases') {
        const cols: string[] = rowText.split('&').map((part: string) => part.trim());
        formattedRows.push(`\u23a8 ${cols.join(' , ')}`);
      } else {
        const cols: string[] = rowText.split('&').map((part: string) => part.trim());
        const openB: string = env === 'pmatrix' ? '(' : (env === 'Bmatrix' ? '{' : (env === 'vmatrix' ? '|' : (env === 'Vmatrix' ? '\u2016' : '[')));
        const closeB: string = env === 'pmatrix' ? ')' : (env === 'Bmatrix' ? '}' : (env === 'vmatrix' ? '|' : (env === 'Vmatrix' ? '\u2016' : ']')));
        formattedRows.push(`${openB} ${cols.join(', ')} ${closeB}`);
      }
    }
    return formattedRows.join(blockMode ? '\n' : ' ; ');
  });
  return src;
}

export function formatLatexMath(rawLatex: string, blockMode: boolean = false): string {
  let src: string = formatMathEnvironments(rawLatex.trim(), blockMode);
  src = src
    .replace(/\\(?:left|right|middle)\b\s*([()[\]|.])?/g,
      (_m: string, d?: string) => (d === undefined || d === '.' ? '' : d))
    .replace(/\\,/g, '\u2009')
    .replace(/\\:|\\;/g, ' ')
    .replace(/\\quad/g, '  ')
    .replace(/\\qquad/g, '    ')
    .replace(/\\!/g, '');

  if (blockMode) {
    src = src.replace(/\\\\\s*/g, '\n');
  } else {
    src = src.replace(/\\\\\s*/g, '; ');
  }

  let out: string = '';
  let i: number = 0;
  while (i < src.length) {
    const ch: string = src.charAt(i);
    if (ch === '\\') {
      let cmdEnd: number = i + 1;
      while (cmdEnd < src.length && /[A-Za-z]/.test(src.charAt(cmdEnd))) {
        cmdEnd += 1;
      }
      if (cmdEnd === i + 1) {
        if (i + 1 < src.length) {
          out += src.charAt(i + 1);
          i += 2;
        } else {
          i += 1;
        }
        continue;
      }
      const cmd: string = src.substring(i + 1, cmdEnd);
      let next: number = mathTokenStart(src, cmdEnd);
      if (LATEX_STYLE.test(cmd)) {
        i = cmdEnd;
        continue;
      }
      if (LATEX_HIDDEN_ARGUMENT.test(cmd)) {
        const arg: BraceReadResult | undefined = readBracedArg(src, next);
        i = arg?.nextIndex ?? cmdEnd;
        continue;
      }
      if (LATEX_FUNCTION.test(cmd)) {
        out = joinMathTerm(out, cmd);
        if (/[\w{\\]/.test(src.charAt(next)) && src.charAt(next) !== '^' && src.charAt(next) !== '_') {
          out += ' ';
          i = next;
        } else {
          i = cmdEnd;
        }
        continue;
      }

      const arg: BraceReadResult | undefined = readBracedArg(src, next);
      if (arg !== undefined) {
        if (cmd === 'tag' || cmd === 'boxed') {
          const text: string = formatLatexMath(arg.content, false);
          out += cmd === 'tag' ? `  (${text})` : `[${text}]`;
          i = arg.nextIndex;
          continue;
        }
        if (cmd === 'color' || cmd === 'textcolor' || cmd === 'binom' ||
          cmd === 'stackrel' || cmd === 'overset' || cmd === 'underset') {
          const second: BraceReadResult | undefined = readBracedArg(src, mathTokenStart(src, arg.nextIndex));
          if (cmd === 'color' || cmd === 'textcolor') {
            out += second === undefined ? '' : formatLatexMath(second.content, false);
            i = second?.nextIndex ?? arg.nextIndex;
            continue;
          }
          if (second !== undefined) {
            const top: string = formatLatexMath(arg.content, false);
            const bottom: string = formatLatexMath(second.content, false);
            out += cmd === 'binom' ? `C(${top}, ${bottom})` : `${bottom}${cmd === 'underset' ? '_' : '^'}(${top})`;
            i = second.nextIndex;
            continue;
          }
        }
        if (cmd === 'underbrace' || cmd === 'overbrace') {
          out += formatLatexMath(arg.content, false);
          i = arg.nextIndex;
          const scriptStart: number = mathTokenStart(src, i);
          const marker: string = cmd === 'underbrace' ? '_' : '^';
          if (src.charAt(scriptStart) === marker) {
            const script: BraceReadResult | undefined = readBracedArg(src, mathTokenStart(src, scriptStart + 1));
            if (script !== undefined) {
              out += `${marker}(${formatLatexMath(script.content, false)})`;
              i = script.nextIndex;
            }
          }
          continue;
        }
      }

      if (cmd === 'frac' || cmd === 'dfrac' || cmd === 'tfrac') {
        const numArg: BraceReadResult | undefined = arg;
        if (numArg !== undefined) {
          const denArg: BraceReadResult | undefined = readBracedArg(src, mathTokenStart(src, numArg.nextIndex));
          if (denArg !== undefined) {
            const numFmt: string = wrapCompoundTerm(formatLatexMath(numArg.content, false));
            const denFmt: string = wrapCompoundTerm(formatLatexMath(denArg.content, false));
            out += `${numFmt}/${denFmt}`;
            i = denArg.nextIndex;
            continue;
          }
        }
      }

      if (cmd === 'sqrt') {
        let rootPrefix: string = '\u221a';
        if (next < src.length && src.charAt(next) === '[') {
          const closeBracket: number = src.indexOf(']', next + 1);
          if (closeBracket > next + 1) {
            const deg: string = formatLatexMath(src.substring(next + 1, closeBracket), false);
            rootPrefix = `${mapScriptText(deg, SUPERSCRIPT_MAP, '^')}\u221a`;
            next = mathTokenStart(src, closeBracket + 1);
          }
        }
        const radArg: BraceReadResult | undefined = readBracedArg(src, next);
        if (radArg !== undefined) {
          const inner: string = formatLatexMath(radArg.content, false);
          out += `${rootPrefix}${wrapCompoundTerm(inner)}`;
          i = radArg.nextIndex;
          continue;
        }
      }

      if (cmd === 'text' || cmd === 'textbf' || cmd === 'textit' || cmd === 'textrm' ||
        cmd === 'mathrm' || cmd === 'mathbf' || cmd === 'mathit' || cmd === 'mathsf' ||
        cmd === 'mathtt' || cmd === 'mathcal' || cmd === 'operatorname') {
        const textArg: BraceReadResult | undefined = arg;
        if (textArg !== undefined) {
          out += cmd === 'text' || cmd === 'textrm' ? textArg.content : formatLatexMath(textArg.content, false);
          i = textArg.nextIndex;
          continue;
        }
      }

      if (cmd === 'mathbb') {
        const bbArg: BraceReadResult | undefined = arg;
        if (bbArg !== undefined) {
          const key: string = bbArg.content.trim();
          out += BLACKBOARD_MAP.get(key) ?? key;
          i = bbArg.nextIndex;
          continue;
        }
      }

      if (cmd === 'hat' || cmd === 'bar' || cmd === 'overline' || cmd === 'vec' || cmd === 'tilde' || cmd === 'dot') {
        const accArg: BraceReadResult | undefined = arg;
        if (accArg !== undefined) {
          const base: string = formatLatexMath(accArg.content, false);
          const combining: string = cmd === 'hat' ? '\u0302'
            : (cmd === 'bar' || cmd === 'overline' ? '\u0304'
              : (cmd === 'vec' ? '\u20d7' : (cmd === 'tilde' ? '\u0303' : '\u0307')));
          out += `${base}${combining}`;
          i = accArg.nextIndex;
          continue;
        }
      }

      const sym: string | undefined = LATEX_SYMBOLS.get(cmd);
      if (sym !== undefined) {
        out += sym;
        i = cmdEnd;
        if (i < src.length && src.charAt(i) === ' ' && i + 1 < src.length && /[A-Za-z0-9]/.test(src.charAt(i + 1))) {
          i += 1;
        }
        continue;
      }

      i = arg?.nextIndex ?? cmdEnd;
      if (arg !== undefined) {
        const term: string = formatLatexMath(arg.content, false);
        out = joinMathTerm(out, term);
        if (/[\w\u0370-\u03ff]$/.test(term) && /^[\w\u0370-\u03ff]/.test(src.charAt(i))) {
          out += ' ';
        }
      }
      continue;
    }

    if (ch === '^' || ch === '_') {
      const table: Map<string, string> = ch === '^' ? SUPERSCRIPT_MAP : SUBSCRIPT_MAP;
      if (i + 1 < src.length && src.charAt(i + 1) === '{') {
        const scriptArg: BraceReadResult | undefined = readBracedArg(src, i + 1);
        if (scriptArg !== undefined) {
          const formattedInner: string = formatLatexMath(scriptArg.content, false);
          out += mapScriptText(formattedInner, table, ch);
          i = scriptArg.nextIndex;
          continue;
        }
      } else if (i + 1 < src.length && src.charAt(i + 1) === '\\') {
        let cmdEnd: number = i + 2;
        while (cmdEnd < src.length && /[A-Za-z]/.test(src.charAt(cmdEnd))) {
          cmdEnd += 1;
        }
        const arg: BraceReadResult | undefined = readBracedArg(src, mathTokenStart(src, cmdEnd));
        const end: number = arg?.nextIndex ?? cmdEnd;
        const formatted: string = formatLatexMath(src.substring(i + 1, end), false);
        out += mapScriptText(formatted, table, ch);
        i = end;
        continue;
      } else if (i + 1 < src.length && src.charAt(i + 1) !== ' ' && src.charAt(i + 1) !== '\n') {
        const single: string = src.charAt(i + 1);
        out += mapScriptText(single, table, ch);
        i += 2;
        continue;
      }
    }

    if (ch === '{' || ch === '}') {
      i += 1;
      continue;
    }

    out += ch;
    i += 1;
  }
  return out.replace(/[ \t]+\n/g, '\n').trim();
}

function splitTableRowCells(line: string): string[] {
  let trimmed: string = line.trim();
  if (trimmed.startsWith('|')) {
    trimmed = trimmed.substring(1);
  }
  if (trimmed.endsWith('|') && !trimmed.endsWith('\\|')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  const cells: string[] = [];
  let current: string = '';
  let inMath: boolean = false;
  let i: number = 0;
  while (i < trimmed.length) {
    const ch: string = trimmed.charAt(i);
    if (ch === '\\' && i + 1 < trimmed.length && trimmed.charAt(i + 1) === '|') {
      current += '|';
      i += 2;
      continue;
    }
    if (ch === '`') {
      const end: number = Math.abs(readChatCodeSpanEnd(trimmed, i));
      current += trimmed.substring(i, end).replace(/\\\|/g, '|');
      i = end;
      continue;
    }
    if (ch === '[' || ch === '!') {
      const link: ChatMarkdownLink | undefined = parseChatMarkdownLinkAt(trimmed, i);
      if (link !== undefined) {
        current += trimmed.substring(i, link.end);
        i = link.end;
        continue;
      }
    }
    if (ch === '$') {
      inMath = !inMath;
    }
    if (!inMath && ch === '|') {
      cells.push(current.trim());
      current = '';
      i += 1;
      continue;
    }
    current += ch;
    i += 1;
  }
  cells.push(current.trim());
  return cells;
}

function parseTableDelimiterAlignments(line: string): ChatTableColumnAlign[] | undefined {
  const trimmed: string = line.trim();
  if (trimmed.indexOf('|') < 0 || trimmed.indexOf('-') < 0) {
    return undefined;
  }
  const cells: string[] = splitTableRowCells(trimmed);
  if (cells.length === 0) {
    return undefined;
  }
  const aligns: ChatTableColumnAlign[] = [];
  for (let i = 0; i < cells.length; i++) {
    const cell: string = cells[i].trim();
    if (!/^:?-+:?$/.test(cell)) {
      return undefined;
    }
    const left: boolean = cell.startsWith(':');
    const right: boolean = cell.endsWith(':');
    if (left && right) {
      aligns.push('center');
    } else if (right) {
      aligns.push('right');
    } else {
      aligns.push('left');
    }
  }
  return aligns;
}

function visualTextUnits(runs: ChatInlineRun[]): number {
  let units: number = 0;
  for (let r = 0; r < runs.length; r++) {
    const text: string = runs[r].text;
    for (let i = 0; i < text.length; i++) {
      const code: number = text.charCodeAt(i);
      units += code > 0x02ff ? 1.85 : 1.0;
    }
  }
  return units;
}

function buildTableModel(lines: string[], keyPrefix: string): ChatTableModel | undefined {
  if (lines.length < 2) {
    return undefined;
  }
  const rawHeaders: string[] = splitTableRowCells(lines[0]);
  const rawAligns: ChatTableColumnAlign[] | undefined = parseTableDelimiterAlignments(lines[1]);
  if (rawAligns === undefined || rawHeaders.length === 0) {
    return undefined;
  }
  const colCount: number = Math.max(rawHeaders.length, rawAligns.length);
  const alignments: ChatTableColumnAlign[] = [];
  const headers: ChatTableCell[] = [];
  const maxUnits: number[] = [];

  for (let c = 0; c < colCount; c++) {
    alignments.push(c < rawAligns.length ? rawAligns[c] : 'left');
    const cellRaw: string = c < rawHeaders.length ? rawHeaders[c] : '';
    const runs: ChatInlineRun[] = parseInlineRuns(cellRaw);
    headers.push(new ChatTableCell(`${keyPrefix}-th-${c}`, cellRaw, runs));
    maxUnits.push(visualTextUnits(runs));
  }

  const rows: ChatTableRow[] = [];
  for (let r = 2; r < lines.length; r++) {
    const rawCells: string[] = splitTableRowCells(lines[r]);
    const cells: ChatTableCell[] = [];
    for (let c = 0; c < colCount; c++) {
      const cellRaw: string = c < rawCells.length ? rawCells[c] : '';
      const runs: ChatInlineRun[] = parseInlineRuns(cellRaw);
      cells.push(new ChatTableCell(`${keyPrefix}-tr-${r - 2}-td-${c}`, cellRaw, runs));
      const u: number = visualTextUnits(runs);
      if (u > maxUnits[c]) {
        maxUnits[c] = u;
      }
    }
    rows.push(new ChatTableRow(`${keyPrefix}-tr-${r - 2}`, cells));
  }

  const widths: number[] = [];
  let totalWidth: number = 0;
  for (let c = 0; c < colCount; c++) {
    const rawVp: number = Math.ceil(maxUnits[c] * TABLE_CHAR_VP) + TABLE_CELL_HPAD_VP;
    const clamped: number = Math.max(TABLE_COL_MIN_VP, Math.min(TABLE_COL_MAX_VP, rawVp));
    widths.push(clamped);
    totalWidth += clamped;
  }
  return new ChatTableModel(headers, alignments, rows, widths, totalWidth);
}

function splitProseImages(text: string, startIndex: number): ChatTextSegment[] {
  const out: ChatTextSegment[] = [];
  if (text.trim().length === 0) {
    return out;
  }
  if (text.indexOf('![') < 0) {
    out.push(new ChatTextSegment('text', text, '', `seg-${startIndex}`));
    return out;
  }
  let idx: number = startIndex;
  let chunkStart: number = 0;
  let cursor: number = 0;

  const pushTextRange = (from: number, to: number): void => {
    if (to <= from) {
      return;
    }
    const piece: string = text.substring(from, to).trim();
    if (piece.length > 0) {
      out.push(new ChatTextSegment('text', piece, '', `seg-${idx}`));
      idx += 1;
    }
  };

  while (cursor < text.length) {
    const ch: string = text.charAt(cursor);
    if (ch === '\\' && cursor + 1 < text.length) {
      cursor += 2;
      continue;
    }
    if (ch === '`') {
      cursor = Math.abs(readChatCodeSpanEnd(text, cursor));
      continue;
    }
    if (text.startsWith('![', cursor)) {
      const parsed: ChatMarkdownLink | undefined = parseChatMarkdownLinkAt(text, cursor);
      if (parsed !== undefined) {
        const target: string = normalizeChatMarkdownTarget(parsed.target);
        if (target.length > 0) {
          pushTextRange(chunkStart, cursor);
          out.push(new ChatTextSegment('image', text.substring(cursor, parsed.end), '', `img-${idx}`,
            undefined, '', parsed.label.trim(), target));
          idx += 1;
          cursor = parsed.end;
          chunkStart = parsed.end;
          continue;
        }
      }
    }
    cursor += 1;
  }
  pushTextRange(chunkStart, text.length);
  return out;
}

function splitProseTables(text: string, startIndex: number): ChatTextSegment[] {
  const out: ChatTextSegment[] = [];
  if (text.length === 0) {
    return out;
  }
  if (text.indexOf('|') < 0) {
    return splitProseImages(text, startIndex);
  }
  const rawLines: string[] = text.split('\n');
  let proseBuffer: string[] = [];
  let idx: number = startIndex;

  const flushProse = (): void => {
    if (proseBuffer.length === 0) {
      return;
    }
    const joined: string = proseBuffer.join('\n');
    proseBuffer = [];
    if (joined.trim().length > 0) {
      const proseSegments: ChatTextSegment[] = splitProseImages(joined, idx);
      for (let p = 0; p < proseSegments.length; p++) {
        out.push(proseSegments[p]);
      }
      idx += proseSegments.length;
    }
  };

  let lineIdx: number = 0;
  while (lineIdx < rawLines.length) {
    const headerCand: string = rawLines[lineIdx];
    const headerTrim: string = headerCand.trim();
    if (lineIdx + 1 < rawLines.length && headerTrim.length > 0 && headerTrim.indexOf('|') >= 0 &&
      headingLevelOf(headerTrim) === 0) {
      const aligns: ChatTableColumnAlign[] | undefined = parseTableDelimiterAlignments(rawLines[lineIdx + 1]);
      const headerCells: string[] = splitTableRowCells(headerCand);
      if (aligns !== undefined && headerCells.length > 0 &&
        (headerCells.length === aligns.length || headerTrim.startsWith('|'))) {
        flushProse();
        const tableLines: string[] = [headerCand, rawLines[lineIdx + 1]];
        let endIdx: number = lineIdx + 2;
        while (endIdx < rawLines.length) {
          const rowTrim: string = rawLines[endIdx].trim();
          if (rowTrim.length === 0 || rowTrim.indexOf('|') < 0 || headingLevelOf(rowTrim) > 0) {
            break;
          }
          tableLines.push(rawLines[endIdx]);
          endIdx += 1;
        }
        const segKey: string = `table-${idx}`;
        const model: ChatTableModel | undefined = buildTableModel(tableLines, segKey);
        if (model !== undefined) {
          out.push(new ChatTextSegment('table', tableLines.join('\n'), '', segKey, model));
          idx += 1;
          lineIdx = endIdx;
          continue;
        }
      }
    }
    proseBuffer.push(headerCand);
    lineIdx += 1;
  }
  flushProse();
  return out;
}

function findDisplayMathDelimiter(text: string, start: number, token: string = ''): number {
  let cursor: number = start;
  while (cursor < text.length) {
    const ch: string = text.charAt(cursor);
    if (ch === '`') {
      cursor = Math.abs(readChatCodeSpanEnd(text, cursor));
      continue;
    }
    if (token.length === 0 && (ch === '[' || ch === '!')) {
      const link: ChatMarkdownLink | undefined = parseChatMarkdownLinkAt(text, cursor);
      if (link !== undefined) {
        cursor = link.end;
        continue;
      }
    }
    if ((token.length === 0 || token === '$$') && text.startsWith('$$', cursor) &&
      text.charAt(cursor - 1) !== '$' && text.charAt(cursor + 2) !== '$') {
      return cursor;
    }
    if (ch === '\\') {
      if ((token.length === 0 && text.startsWith('\\[', cursor)) ||
        (token === '\\]' && text.startsWith(token, cursor))) {
        return cursor;
      }
      cursor += 2;
    } else {
      cursor += 1;
    }
  }
  return -1;
}

function splitDisplayMathAndTables(text: string, startIndex: number): ChatTextSegment[] {
  if (text.indexOf('$$') < 0 && text.indexOf('\\[') < 0) {
    return splitProseTables(text, startIndex);
  }
  const results: ChatTextSegment[] = [];
  let proseStart: number = 0;
  let cursor: number = 0;
  while (cursor < text.length) {
    const open: number = findDisplayMathDelimiter(text, cursor);
    if (open < 0) {
      break;
    }
    const closeToken: string = text.startsWith('$$', open) ? '$$' : '\\]';
    const close: number = findDisplayMathDelimiter(text, open + 2, closeToken);
    if (close < 0) {
      cursor = open + 2;
      continue;
    }
    const formatted: string = formatLatexMath(text.substring(open + 2, close), true);
    if (formatted.length === 0) {
      cursor = close + 2;
      continue;
    }
    const before: ChatTextSegment[] = splitProseTables(text.substring(proseStart, open), startIndex + results.length);
    for (const segment of before) {
      results.push(segment);
    }
    const end: number = close + 2;
    results.push(new ChatTextSegment('math', text.substring(open, end), 'latex',
      `math-${startIndex + results.length}`, undefined, formatted));
    proseStart = end;
    while (text.charAt(proseStart) === '\n' || text.charAt(proseStart) === '\r') {
      proseStart += 1;
    }
    cursor = proseStart;
  }
  const tail: ChatTextSegment[] = splitProseTables(text.substring(proseStart), startIndex + results.length);
  for (const segment of tail) {
    results.push(segment);
  }
  return results;
}

export function splitChatText(text: string): ChatTextSegment[] {
  if (text.length === 0) {
    return [];
  }
  if (text.indexOf('```') < 0 && text.indexOf('~~~') < 0) {
    return splitDisplayMathAndTables(text, 0);
  }
  const segments: ChatTextSegment[] = [];
  let cursor: number = 0;
  let proseStart: number = 0;
  let openingFence: ChatCodeFence | undefined = undefined;
  while (cursor < text.length) {
    const fence: ChatCodeFence | undefined = readChatFenceAt(text, cursor);
    if (fence !== undefined) {
      if (openingFence === undefined) {
        const before: ChatTextSegment[] = splitDisplayMathAndTables(text.substring(proseStart, cursor), segments.length);
        for (const segment of before) {
          segments.push(segment);
        }
        openingFence = fence;
      } else if (fence.marker.startsWith(openingFence.marker) && fence.language.length === 0) {
        segments.push(new ChatTextSegment('code', text.substring(openingFence.end, cursor), openingFence.language,
          `code-${segments.length}`));
        openingFence = undefined;
        proseStart = fence.end;
      }
      cursor = fence.end;
      continue;
    }
    const newline: number = text.indexOf('\n', cursor);
    cursor = newline < 0 ? text.length : newline + 1;
  }
  if (openingFence !== undefined) {
    segments.push(new ChatTextSegment('code', text.substring(openingFence.end), openingFence.language,
      `code-${segments.length}`));
  } else {
    const tail: ChatTextSegment[] = splitDisplayMathAndTables(text.substring(proseStart), segments.length);
    for (const segment of tail) {
      segments.push(segment);
    }
  }
  return segments;
}

function trimUrlTail(value: string): string {
  let end: number = value.length;
  while (end > 0 && URL_TRAILING.indexOf(value.charAt(end - 1)) >= 0) {
    end -= 1;
  }
  return value.substring(0, end);
}

function headingLevelOf(trimmed: string): number {
  const match: RegExpExecArray | null = /^(#{1,6})(?!#)/.exec(trimmed);
  return match !== null && trimmed.substring(match[1].length).trim().length > 0 ? match[1].length : 0;
}

function listMarkerOf(trimmed: string): string {
  if (trimmed.length > 2 && (trimmed.charAt(0) === '-' || trimmed.charAt(0) === '*' ||
    trimmed.charAt(0) === '+') && trimmed.charAt(1) === ' ') {
    return '•';
  }
  const dot: number = trimmed.indexOf('. ');
  if (dot > 0 && dot <= 3) {
    let allDigits: boolean = true;
    for (let i = 0; i < dot; i++) {
      const ch: string = trimmed.charAt(i);
      if (ch < '0' || ch > '9') {
        allDigits = false;
        break;
      }
    }
    if (allDigits) {
      return trimmed.substring(0, dot + 1);
    }
  }
  return '';
}

const BREAK_TAG_Y: RegExp = /<br\s*\/?>/iy;
const INLINE_HTML_TAG_Y: RegExp = /<\/?(?:div|span|p|b|i|u|strong|em|mark|small|ins|del|s|kbd|details|summary|sup|sub|font|center|section|article|header|footer|blockquote)(?:\s+[^<>]*?)?\s*\/?>/iy;
const HTML_ANCHOR_Y: RegExp = /<a(?=\s)[^>]*?\s+href\s*=\s*(?:"([^"]+)"|'([^']+)')[^>]*>([\s\S]*?)<\/a\s*>/iy;
const ENTITY_Y: RegExp = /&(?:#[0-9]+|#x[0-9a-f]+|[a-z]+);/iy;
const FOOTNOTE_Y: RegExp = /\[\^([^\]\s]+)\]/y;
const NAMED_ENTITY: Map<string, string> = new Map<string, string>([
  ['nbsp', '\u00a0'], ['amp', '&'], ['lt', '<'], ['gt', '>'], ['quot', '"'], ['apos', "'"],
  ['mdash', '\u2014'], ['ndash', '\u2013'], ['hellip', '\u2026'], ['rarr', '\u2192'], ['larr', '\u2190'],
  ['times', '\u00d7'], ['divide', '\u00f7'], ['le', '\u2264'], ['ge', '\u2265'], ['ne', '\u2260']
]);
const MARKDOWN_ESCAPE: RegExp = /^[!"#$%&'()*+,\-./:;<=>?@[\\\]^_`{|}~]$/;
const WEB_LINK: RegExp = /^(?:https?:\/\/|mailto:)/i;
const AUTOLINK_Y: RegExp = /<((?:https?:\/\/|mailto:)[^<>\s]+)>/iy;
const WORD_CHAR: RegExp = /^[\p{L}\p{N}_]$/u;

function decodeHtmlEntity(entity: string): string {
  const body: string = entity.substring(1, entity.length - 1);
  if (!body.startsWith('#')) {
    return NAMED_ENTITY.get(body) ?? entity;
  }
  const hex: boolean = body.charAt(1).toLowerCase() === 'x';
  const point: number = Number.parseInt(body.substring(hex ? 2 : 1), hex ? 16 : 10);
  if (point === 0 || point > 0x10ffff || (point >= 0xd800 && point <= 0xdfff)) {
    return '\ufffd';
  }
  return String.fromCodePoint(point);
}

function emphasisMarkerAt(source: string, start: number): string {
  const ch: string = source.charAt(start);
  if (ch === '*') {
    return source.startsWith('***', start) ? '***' : (source.startsWith('**', start) ? '**' : '*');
  }
  if ((ch === '~' || ch === '=') && source.charAt(start + 1) === ch) {
    return ch + ch;
  }
  if (ch === '_' && !WORD_CHAR.test(source.charAt(start - 1))) {
    return source.startsWith('__', start) ? '__' : '_';
  }
  return '';
}

function findEmphasisEnd(source: string, start: number, marker: string): number {
  if (!source.charAt(start) || /\s/.test(source.charAt(start))) {
    return -1;
  }
  let cursor: number = start;
  while (cursor < source.length) {
    const ch: string = source.charAt(cursor);
    if (ch === '\\') {
      cursor += 2;
      continue;
    }
    if (ch === '`') {
      cursor = Math.abs(readChatCodeSpanEnd(source, cursor));
      continue;
    }
    if (ch === '[' || ch === '!') {
      const link: ChatMarkdownLink | undefined = parseChatMarkdownLinkAt(source, cursor);
      if (link !== undefined) {
        cursor = link.end;
        continue;
      }
    }
    if (ch === '<') {
      const tag: RegExpExecArray | null = execStickyAt(HTML_ANCHOR_Y, source, cursor);
      if (tag !== null) {
        cursor += tag[0].length;
        continue;
      }
    }
    if (ch === marker.charAt(0)) {
      let end: number = cursor + 1;
      while (source.charAt(end) === ch) {
        end += 1;
      }
      if (end - cursor === marker.length && cursor > start && !/\s/.test(source.charAt(cursor - 1)) &&
        (ch !== '_' || !WORD_CHAR.test(source.charAt(end)))) {
        return cursor;
      }
      cursor = end;
    } else {
      cursor += 1;
    }
  }
  return -1;
}

function inlineLink(rawLabel: string, rawTarget: string, depth: number): ChatInlineRun {
  const labelRuns: ChatInlineRun[] = parseInlineRuns(rawLabel, depth - 1);
  const label: string = labelRuns.map((run: ChatInlineRun): string => run.text).join('');
  const target: string = normalizeChatMarkdownTarget(rawTarget);
  if (WEB_LINK.test(target)) {
    const readableTarget: string = target.replace(/&amp;/g, '&');
    return new ChatInlineRun('link', label || readableTarget, 0, readableTarget);
  }
  const filePath: string = chatMarkdownFilePath(target);
  if (filePath.length > 0) {
    return new ChatInlineRun('file', label || filePath, 0, filePath);
  }
  return new ChatInlineRun('plain', label);
}

function parseInlineRuns(source: string, depth: number = 16): ChatInlineRun[] {
  if (depth === 0 || source.length === 0) {
    return source.length === 0 ? [] : [new ChatInlineRun('plain', source)];
  }
  const hasSlash: boolean = source.indexOf('/') >= 0;
  const hasColonSlash: boolean = hasSlash && source.indexOf('://') >= 0;
  const runs: ChatInlineRun[] = [];
  let plainParts: string[] = [];
  let plainStart: number = 0;

  const commitPlainRange = (end: number): void => {
    if (end > plainStart) {
      plainParts.push(source.substring(plainStart, end));
    }
  };

  const flushPlain = (end: number): void => {
    commitPlainRange(end);
    if (plainParts.length > 0) {
      const text: string = plainParts.length === 1 ? plainParts[0] : plainParts.join('');
      runs.push(new ChatInlineRun('plain', text));
      plainParts = [];
    }
  };

  let cursor: number = 0;
  const len: number = source.length;
  while (cursor < len) {
    const ch: string = source.charAt(cursor);

    if (ch === '`') {
      const closeEnd: number = readChatCodeSpanEnd(source, cursor);
      if (closeEnd > 0) {
        let openEnd: number = cursor + 1;
        while (source.charAt(openEnd) === '`') {
          openEnd += 1;
        }
        let code: string = source.substring(openEnd, closeEnd - (openEnd - cursor)).replace(/\r?\n/g, ' ');
        if (code.startsWith(' ') && code.endsWith(' ') && code.trim().length > 0) {
          code = code.substring(1, code.length - 1);
        }
        const path: string = code.indexOf('/') >= 0 ? chatWorkspaceFilePath(code) : '';
        flushPlain(cursor);
        runs.push(new ChatInlineRun(path.length > 0 ? 'file' : 'inline_code', code, 0, path));
        cursor = closeEnd;
        plainStart = cursor;
      } else {
        cursor = -closeEnd;
      }
      continue;
    }

    if (ch === '[') {
      const link: ChatMarkdownLink | undefined = parseChatMarkdownLinkAt(source, cursor);
      if (link !== undefined) {
        flushPlain(cursor);
        runs.push(inlineLink(link.label, link.target, depth));
        cursor = link.end;
        plainStart = cursor;
        continue;
      }
      const footnote: RegExpExecArray | null = execStickyAt(FOOTNOTE_Y, source, cursor);
      if (footnote !== null) {
        commitPlainRange(cursor);
        plainParts.push(`[${footnote[1]}]`);
        cursor += footnote[0].length;
        plainStart = cursor;
        continue;
      }
    }

    if (ch === '<') {
      const anchor: RegExpExecArray | null = execStickyAt(HTML_ANCHOR_Y, source, cursor);
      if (anchor !== null) {
        flushPlain(cursor);
        runs.push(inlineLink(anchor[3], anchor[1] ?? anchor[2] ?? '', depth));
        cursor += anchor[0].length;
        plainStart = cursor;
        continue;
      }
      const link: RegExpExecArray | null = execStickyAt(AUTOLINK_Y, source, cursor);
      if (link !== null) {
        flushPlain(cursor);
        runs.push(new ChatInlineRun('link', link[1], 0, link[1]));
        cursor += link[0].length;
        plainStart = cursor;
        continue;
      }
      const br: RegExpExecArray | null = execStickyAt(BREAK_TAG_Y, source, cursor);
      if (br !== null) {
        commitPlainRange(cursor);
        plainParts.push('\n');
        cursor += br[0].length;
        plainStart = cursor;
        continue;
      }
      const tag: RegExpExecArray | null = execStickyAt(INLINE_HTML_TAG_Y, source, cursor);
      if (tag !== null) {
        commitPlainRange(cursor);
        cursor += tag[0].length;
        plainStart = cursor;
        continue;
      }
    }

    if (ch === '&') {
      const entity: RegExpExecArray | null = execStickyAt(ENTITY_Y, source, cursor);
      if (entity !== null) {
        commitPlainRange(cursor);
        plainParts.push(decodeHtmlEntity(entity[0]));
        cursor += entity[0].length;
        plainStart = cursor;
        continue;
      }
    }

    if (ch === '*' || ch === '_' || ch === '~' || ch === '=') {
      const marker: string = emphasisMarkerAt(source, cursor);
      if (marker.length > 0) {
        const innerStart: number = cursor + marker.length;
        const close: number = findEmphasisEnd(source, innerStart, marker);
        if (close >= 0) {
          const body: string = source.substring(innerStart, close);
          const path: string = marker === '**' && body.indexOf('/') >= 0 ? chatWorkspaceFilePath(body) : '';
          const kind: ChatInlineKind = marker === '~~' ? 'strikethrough'
            : (marker === '***' ? 'bold_italic' : (marker.length === 1 ? 'italic' : 'bold'));
          flushPlain(cursor);
          if (path.length > 0) {
            runs.push(new ChatInlineRun('file', body, 0, path));
          } else {
            for (const run of parseInlineRuns(body, depth - 1)) {
              runs.push(run.kind === 'plain' ? new ChatInlineRun(kind, run.text) : run);
            }
          }
          cursor = close + marker.length;
          plainStart = cursor;
          continue;
        }
        cursor = innerStart;
        continue;
      }
    }

    if (ch === '\\') {
      if (cursor + 1 < len && source.charAt(cursor + 1) === '(') {
        const closeParen: number = source.indexOf('\\)', cursor + 2);
        if (closeParen > cursor + 2) {
          const formattedMath: string = formatLatexMath(source.substring(cursor + 2, closeParen), false);
          if (formattedMath.length > 0) {
            flushPlain(cursor);
            runs.push(new ChatInlineRun('math', formattedMath));
            cursor = closeParen + 2;
            plainStart = cursor;
            continue;
          }
        }
      }
      if (cursor + 1 < len && MARKDOWN_ESCAPE.test(source.charAt(cursor + 1))) {
        commitPlainRange(cursor);
        plainParts.push(source.charAt(cursor + 1));
        cursor += 2;
        plainStart = cursor;
        continue;
      }
    }

    if (ch === '$') {
      const prevCode: number = cursor > 0 ? source.charCodeAt(cursor - 1) : 0;
      const nextChar: string = cursor + 1 < len ? source.charAt(cursor + 1) : '';
      const validOpen: boolean = prevCode !== 92 && prevCode !== 36 && !isAsciiAlphaNum(prevCode) &&
        nextChar.length > 0 && nextChar !== '$' && nextChar !== ' ' && nextChar !== '\t';
      if (validOpen) {
        let closeDollar: number = source.indexOf('$', cursor + 1);
        while (closeDollar >= 0 && source.charAt(closeDollar - 1) === '\\') {
          closeDollar = source.indexOf('$', closeDollar + 1);
        }
        if (closeDollar > cursor + 1) {
          const beforeClose: string = source.charAt(closeDollar - 1);
          const afterCode: number = closeDollar + 1 < len ? source.charCodeAt(closeDollar + 1) : 0;
          const innerMath: string = source.substring(cursor + 1, closeDollar);
          const looksLikeCurrencyRange: boolean = /^[0-9][0-9,.]*$/.test(innerMath.trim());
          if (beforeClose !== ' ' && beforeClose !== '\t' && afterCode !== 36 && !isAsciiAlphaNum(afterCode) &&
            !looksLikeCurrencyRange) {
            const formattedMath: string = formatLatexMath(innerMath, false);
            if (formattedMath.length > 0) {
              flushPlain(cursor);
              runs.push(new ChatInlineRun('math', formattedMath));
              cursor = closeDollar + 1;
              plainStart = cursor;
              continue;
            }
          }
        }
      }
    }

    if (hasColonSlash && (ch === 'h' || ch === 'H')) {
      const isUrlStart: boolean =
        source.substring(cursor, cursor + URL_PREFIX_HTTPS.length).toLowerCase() === URL_PREFIX_HTTPS ||
        source.substring(cursor, cursor + URL_PREFIX_HTTP.length).toLowerCase() === URL_PREFIX_HTTP;
      if (isUrlStart) {
        let end: number = cursor;
        while (end < len) {
          const next: string = source.charAt(end);
          if (next === ' ' || next === '\t' || next === '\n' || next === '<' || next === '>') {
            break;
          }
          end += 1;
        }
        const raw: string = source.substring(cursor, end);
        const trimmed: string = trimUrlTail(raw);
        if (trimmed.length > URL_PREFIX_HTTP.length) {
          flushPlain(cursor);
          runs.push(new ChatInlineRun('link', trimmed, 0, trimmed));
          if (trimmed.length < raw.length) {
            plainParts.push(raw.substring(trimmed.length));
          }
          cursor = end;
          plainStart = cursor;
          continue;
        }
      }
    }

    if (hasSlash) {
      const previous: string = cursor > 0 ? source.charAt(cursor - 1) : '';
      if (previous !== '.' && isFileLinkBoundary(previous) && isFilePathLeadChar(source.charCodeAt(cursor))) {
        const match: RegExpExecArray | null = execStickyAt(FILE_PATH_START_Y, source, cursor);
        if (match !== null && isFileLinkBoundary(source.charAt(cursor + match[0].length))) {
          flushPlain(cursor);
          runs.push(new ChatInlineRun('file', match[0], 0, chatWorkspaceFilePath(match[0])));
          cursor += match[0].length;
          plainStart = cursor;
          continue;
        }
      }
    }
    cursor += 1;
  }
  flushPlain(len);
  return runs;
}

function expandProseLineBreaks(text: string): string {
  if (text.indexOf('<') < 0 && text.indexOf('`') < 0) {
    return text;
  }
  const chunks: string[] = [];
  let cursor: number = 0;
  let pending: number = 0;
  while (cursor < text.length) {
    const ch: string = text.charAt(cursor);
    if (ch === '`') {
      const end: number = readChatCodeSpanEnd(text, cursor);
      if (end > 0) {
        chunks.push(text.substring(pending, cursor), text.substring(cursor, end).replace(/\r?\n/g, ' '));
        pending = end;
      }
      cursor = Math.abs(end);
      continue;
    }
    if (ch === '\\') {
      cursor += 2;
      continue;
    }
    if (ch === '[' || ch === '!') {
      const link: ChatMarkdownLink | undefined = parseChatMarkdownLinkAt(text, cursor);
      if (link !== undefined) {
        cursor = link.end;
        continue;
      }
    }
    if (ch === '<') {
      const anchor: RegExpExecArray | null = execStickyAt(HTML_ANCHOR_Y, text, cursor);
      if (anchor !== null) {
        chunks.push(text.substring(pending, cursor), anchor[0].replace(/\r?\n/g, ' '));
        cursor += anchor[0].length;
        pending = cursor;
        continue;
      }
      const br: RegExpExecArray | null = execStickyAt(BREAK_TAG_Y, text, cursor);
      if (br !== null) {
        chunks.push(text.substring(pending, cursor), '\n');
        cursor += br[0].length;
        pending = cursor;
        continue;
      }
    }
    cursor += 1;
  }
  chunks.push(text.substring(pending));
  return chunks.join('');
}

class ChatProseLine {
  readonly text: string;
  readonly quoteDepth: number;

  constructor(text: string, quoteDepth: number) {
    this.text = text;
    this.quoteDepth = quoteDepth;
  }
}

function readProseLine(raw: string): ChatProseLine {
  let body: string = raw.trim();
  let quoteDepth: number = 0;
  while (body.startsWith('>')) {
    quoteDepth += 1;
    body = body.substring(1).trimStart();
  }
  return new ChatProseLine(body, quoteDepth);
}

export function buildChatTextLines(text: string, keyPrefix: string): ChatTextLine[] {
  const lines: ChatTextLine[] = [];
  if (text.length === 0) {
    return lines;
  }
  const rawLines: string[] = expandProseLineBreaks(text).split('\n');
  parseRawLinesRange(rawLines, 0, keyPrefix, lines);
  return lines;
}

function parseRawLinesRange(
  rawLines: string[],
  startRawIdx: number,
  keyPrefix: string,
  outLines: ChatTextLine[],
  rawEnds?: number[]
): void {
  for (let i = startRawIdx; i < rawLines.length; i++) {
    const line: ChatProseLine = readProseLine(rawLines[i]);
    const trimmed: string = line.text;
    const lineKey: string = `${keyPrefix}-ln-${i}`;
    if (trimmed.length === 0) {
      outLines.push(new ChatTextLine(lineKey, [], '', true, line.quoteDepth));
      if (rawEnds !== undefined) {
        rawEnds.push(i + 1);
      }
      continue;
    }
    const level: number = headingLevelOf(trimmed);
    if (level > 0) {
      const heading: string = trimmed.substring(level).trim().replace(/[ \t]+#+$/, '');
      outLines.push(new ChatTextLine(lineKey, parseInlineRuns(heading), '', false, line.quoteDepth, level));
      if (rawEnds !== undefined) {
        rawEnds.push(i + 1);
      }
      continue;
    }
    let marker: string = listMarkerOf(trimmed);
    if (marker.length === 0 && i + 1 < rawLines.length && !/^(?:[-=*#]\s*){3,}$/.test(trimmed) &&
      !trimmed.startsWith('|')) {
      const next: ChatProseLine = readProseLine(rawLines[i + 1]);
      if (next.quoteDepth === line.quoteDepth && /^(?:={3,}|-{3,})$/.test(next.text)) {
        const setextLevel: number = next.text.startsWith('=') ? 1 : 2;
        outLines.push(new ChatTextLine(lineKey, parseInlineRuns(trimmed), '', false, line.quoteDepth, setextLevel));
        if (rawEnds !== undefined) {
          rawEnds.push(i + 2);
        }
        i += 1;
        continue;
      }
    }
    let body: string = marker.length > 0 ? trimmed.substring(trimmed.indexOf(' ') + 1).trimStart() : trimmed;
    const task: RegExpExecArray | null = marker === '\u2022' ? /^\[([ xX])\](?:[ \t]+|$)/.exec(body) : null;
    if (task !== null) {
      marker = task[1] === ' ' ? '\u2610' : '\u2611';
      body = body.substring(task[0].length);
    }
    outLines.push(new ChatTextLine(lineKey, parseInlineRuns(body), marker, false, line.quoteDepth));
    if (rawEnds !== undefined) {
      rawEnds.push(i + 1);
    }
  }
}

export class ChatSegmentLineCache {
  readonly content: string;
  readonly rawLines: string[];
  readonly rawEnds: number[];
  readonly lines: ChatTextLine[];

  constructor(content: string, rawLines: string[], rawEnds: number[], lines: ChatTextLine[]) {
    this.content = content;
    this.rawLines = rawLines;
    this.rawEnds = rawEnds;
    this.lines = lines;
  }
}

function buildSegmentLineCache(
  content: string,
  linePrefix: string,
  previous?: ChatSegmentLineCache
): ChatSegmentLineCache {
  if (content.length === 0) {
    return new ChatSegmentLineCache('', [], [], []);
  }
  if (previous !== undefined && previous.content === content) {
    return previous;
  }
  const rawLines: string[] = expandProseLineBreaks(content).split('\n');
  const outLines: ChatTextLine[] = [];
  const rawEnds: number[] = [];
  let startRawIdx: number = 0;
  if (previous !== undefined && previous.rawLines.length > 0) {
    const maxCheck: number = Math.min(previous.rawLines.length, rawLines.length);
    let commonRaw: number = 0;
    while (commonRaw < maxCheck && previous.rawLines[commonRaw] === rawLines[commonRaw]) {
      commonRaw += 1;
    }
    // Keep at least one trailing raw line un-frozen so Setext heading lookahead on line i+1 stays exact.
    const safeRawBound: number = commonRaw - 1;
    for (let k = 0; k < previous.lines.length; k++) {
      const endIdx: number = previous.rawEnds[k];
      if (endIdx <= safeRawBound) {
        outLines.push(previous.lines[k]);
        rawEnds.push(endIdx);
        startRawIdx = endIdx;
      } else {
        break;
      }
    }
  }
  parseRawLinesRange(rawLines, startRawIdx, linePrefix, outLines, rawEnds);
  return new ChatSegmentLineCache(content, rawLines, rawEnds, outLines);
}

export class ChatMarkdownDocument {
  readonly text: string;
  readonly keyPrefix: string;
  readonly segments: ChatTextSegment[];
  readonly segmentLines: ChatTextLine[][];
  readonly lineCaches: (ChatSegmentLineCache | undefined)[];
  readonly closedPrefixEnd: number;
  readonly closedSegmentCount: number;
  readonly openFence?: ChatCodeFence;
  readonly openFenceScanCursor: number;

  constructor(
    text: string,
    keyPrefix: string,
    segments: ChatTextSegment[],
    segmentLines: ChatTextLine[][],
    lineCaches: (ChatSegmentLineCache | undefined)[],
    closedPrefixEnd: number,
    closedSegmentCount: number,
    openFence: ChatCodeFence | undefined = undefined,
    openFenceScanCursor: number = 0
  ) {
    this.text = text;
    this.keyPrefix = keyPrefix;
    this.segments = segments;
    this.segmentLines = segmentLines;
    this.lineCaches = lineCaches;
    this.closedPrefixEnd = closedPrefixEnd;
    this.closedSegmentCount = closedSegmentCount;
    this.openFence = openFence;
    this.openFenceScanCursor = openFenceScanCursor;
  }
}

export function parseChatMarkdownIncremental(
  text: string,
  keyPrefix: string,
  previous?: ChatMarkdownDocument
): ChatMarkdownDocument {
  if (previous !== undefined && previous.text === text && previous.keyPrefix === keyPrefix) {
    return previous;
  }
  if (text.length === 0) {
    return new ChatMarkdownDocument('', keyPrefix, [], [], [], 0, 0, undefined, 0);
  }

  const isAppend: boolean = previous !== undefined &&
    previous.keyPrefix === keyPrefix &&
    text.length > previous.text.length &&
    text.startsWith(previous.text);

  const segments: ChatTextSegment[] = [];
  const segmentLines: ChatTextLine[][] = [];
  const lineCaches: (ChatSegmentLineCache | undefined)[] = [];
  let closedPrefixEnd: number = 0;
  let closedSegmentCount: number = 0;
  let cursor: number = 0;
  let proseStart: number = 0;
  let openingFence: ChatCodeFence | undefined = undefined;

  if (isAppend && previous !== undefined) {
    for (let i = 0; i < previous.closedSegmentCount; i++) {
      segments.push(previous.segments[i]);
      segmentLines.push(previous.segmentLines[i]);
      lineCaches.push(previous.lineCaches[i]);
    }
    closedPrefixEnd = previous.closedPrefixEnd;
    closedSegmentCount = previous.closedSegmentCount;
    proseStart = closedPrefixEnd;
    if (previous.openFence !== undefined) {
      openingFence = previous.openFence;
      cursor = previous.openFenceScanCursor;
    } else {
      cursor = closedPrefixEnd;
    }
  }

  const pushProseSegments = (prose: string): void => {
    const startIdx: number = segments.length;
    const parsed: ChatTextSegment[] = splitDisplayMathAndTables(prose, startIdx);
    for (let i = 0; i < parsed.length; i++) {
      const seg: ChatTextSegment = parsed[i];
      const segIdx: number = segments.length;
      segments.push(seg);
      if (seg.kind === 'text') {
        const linePrefix: string = keyPrefix.length > 0 ? `${keyPrefix}-${seg.key}` : seg.key;
        const prevCache: ChatSegmentLineCache | undefined =
          isAppend && previous !== undefined && segIdx < previous.lineCaches.length &&
          previous.segments[segIdx]?.kind === 'text' && previous.segments[segIdx]?.key === seg.key
            ? previous.lineCaches[segIdx]
            : undefined;
        const nextCache: ChatSegmentLineCache = buildSegmentLineCache(seg.content, linePrefix, prevCache);
        lineCaches.push(nextCache);
        segmentLines.push(nextCache.lines);
      } else {
        lineCaches.push(undefined);
        segmentLines.push([]);
      }
    }
  };

  let openFenceScanCursor: number = 0;
  const hasFenceAhead: boolean = openingFence !== undefined ||
    text.indexOf('```', cursor) >= 0 || text.indexOf('~~~', cursor) >= 0;

  if (hasFenceAhead) {
    while (cursor < text.length) {
      const fence: ChatCodeFence | undefined = readChatFenceAt(text, cursor);
      if (fence !== undefined) {
        if (openingFence === undefined) {
          pushProseSegments(text.substring(proseStart, cursor));
          if (fence.end > 0 && text.charAt(fence.end - 1) === '\n') {
            // Only freeze before an opening fence once its header line has terminated with '\n',
            // otherwise a subsequent chunk may still append characters to the language identifier.
            closedPrefixEnd = cursor;
            closedSegmentCount = segments.length;
          }
          openingFence = fence;
        } else if (fence.marker.startsWith(openingFence.marker) && fence.language.length === 0) {
          segments.push(new ChatTextSegment('code', text.substring(openingFence.end, cursor), openingFence.language,
            `code-${segments.length}`));
          lineCaches.push(undefined);
          segmentLines.push([]);
          openingFence = undefined;
          proseStart = fence.end;
          if (fence.end > 0 && text.charAt(fence.end - 1) === '\n') {
            closedPrefixEnd = fence.end;
            closedSegmentCount = segments.length;
          }
        }
        cursor = fence.end;
        continue;
      }
      const newline: number = text.indexOf('\n', cursor);
      if (newline < 0) {
        if (openingFence !== undefined) {
          // Next append may complete this partial line into a closing fence, so resume scanning at this line's start.
          openFenceScanCursor = cursor;
        }
        cursor = text.length;
        break;
      }
      cursor = newline + 1;
      if (openingFence !== undefined) {
        openFenceScanCursor = cursor;
      }
    }
  }

  if (openingFence !== undefined) {
    if (openFenceScanCursor < openingFence.end) {
      openFenceScanCursor = openingFence.end;
    }
    const headerClosed: boolean = openingFence.end > 0 && text.charAt(openingFence.end - 1) === '\n';
    segments.push(new ChatTextSegment('code', text.substring(openingFence.end), openingFence.language,
      `code-${segments.length}`));
    lineCaches.push(undefined);
    segmentLines.push([]);
    return new ChatMarkdownDocument(
      text,
      keyPrefix,
      segments,
      segmentLines,
      lineCaches,
      closedPrefixEnd,
      closedSegmentCount,
      headerClosed ? openingFence : undefined,
      headerClosed ? openFenceScanCursor : closedPrefixEnd
    );
  }
  pushProseSegments(text.substring(proseStart));
  return new ChatMarkdownDocument(
    text,
    keyPrefix,
    segments,
    segmentLines,
    lineCaches,
    closedPrefixEnd,
    closedSegmentCount,
    undefined,
    closedPrefixEnd
  );
}

export function firstMeaningfulLine(text: string, limit: number): string {
  const lines: string[] = text.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const trimmed: string = lines[i].trim();
    if (trimmed.length === 0 || /^(?:`{3,}|~{3,})$/.test(trimmed)) {
      continue;
    }
    const cleaned: string = trimmed.replace(/`{3,}|~{3,}/g, '');
    if (cleaned.length === 0) {
      continue;
    }
    return cleaned.length > limit ? `${cleaned.substring(0, limit)}…` : cleaned;
  }
  return '';
}

export function headingFontSize(level: number): number {
  if (level <= 1) {
    return 19;
  }
  if (level === 2) {
    return 17;
  }
  return 15;
}

export function codeColumnCount(content: string): number {
  const lines: string[] = content.split('\n');
  let widest: number = 0;
  for (let i = 0; i < lines.length; i++) {
    if (lines[i].length > widest) {
      widest = lines[i].length;
    }
  }
  return widest;
}

export function effectiveTableColumnWidth(
  table: ChatTableModel,
  colIndex: number,
  minTotalVp: number
): number {
  const base: number = colIndex < table.columnWidthsVp.length ? table.columnWidthsVp[colIndex] : TABLE_COL_MIN_VP;
  if (table.totalWidthVp <= 0 || minTotalVp <= table.totalWidthVp) {
    return base;
  }
  return Math.round((base * minTotalVp) / table.totalWidthVp);
}
