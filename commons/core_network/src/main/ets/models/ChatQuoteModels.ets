import {
  asJsonList, asJsonMap, getList, getMap, getOptionalString, getRaw, getString, JsonList, JsonMap, JsonRaw,
  parseJsonMap, parseJsonRaw, stringifyJson
} from '../transport/JsonCodec';

const QUOTE_SCHEME: string = 'kimi-code-composer://quote/';
const ATTACHMENT_SCHEME: string = 'kimi-code-composer://attachments/';
const PASTED_TEXT_SCHEME: string = 'kimi-code-composer://pasted-text/';
const BROWSER_REFERENCE_SCHEME: string = 'kimi-code-composer://browser-references/';
const SKILL_SCHEME: string = 'kimi-code://skill/';
const SESSION_SCHEME: string = 'kimi-code://session/';
const QUOTE_LABEL_LIMIT: number = 12;

export class QuoteRef {
  readonly fullText: string;
  readonly source: string;
  readonly comment: string;
  readonly label: string;

  constructor(fullText: string, source: string, comment: string, label: string) {
    this.fullText = fullText;
    this.source = source;
    this.comment = comment;
    this.label = label;
  }

  get sourceLabel(): string {
    if (this.source.length === 0) {
      return '';
    }
    const segments: string[] = this.source.split('/');
    return segments.length > 0 ? segments[segments.length - 1] : this.source;
  }

  get isCommentOnly(): boolean {
    return this.fullText.length === 0 && this.comment.length > 0;
  }
}

export function quoteLabelOf(text: string): string {
  const flattened: string = text.replace(/[\r\n]/g, ' ').split('[').join('').split(']').join('')
    .split('(').join('').split(')').join('').split('\\').join('').trim();
  if (flattened.length === 0 && text.length > 0) {
    return '引用';
  }
  return flattened.length <= QUOTE_LABEL_LIMIT ? flattened : `${flattened.substring(0, QUOTE_LABEL_LIMIT)}…`;
}

function encodeDesktopSegment(value: string): string {
  let encoded: string = '';
  for (const char of value) {
    const code: number = char.charCodeAt(0);
    encoded += code > 127 || /[A-Za-z0-9._~-]/.test(char) ? char : `%${code.toString(16).toUpperCase().padStart(2, '0')}`;
  }
  return encoded;
}

export interface SessionMentionRef {
  workspaceId: string;
  sessionId: string;
  title: string;
  workspaceName: string;
}

function escapeDesktopLabel(label: string): string {
  return label.replace(/%/g, '%25').replace(/&/g, '%26').replace(/</g, '%3C').replace(/>/g, '%3E')
    .replace(/([\\\[\]])/g, '\\$1').replace(/\n/g, '%0A').replace(/\r/g, '%0D');
}

export function buildSessionMentionMarkdown(ref: SessionMentionRef): string {
  const label: string = escapeDesktopLabel((ref.title || ref.sessionId).split(/[\r\n]/, 1)[0]);
  return `[${label}](${SESSION_SCHEME}${encodeDesktopSegment(ref.workspaceId)}/${encodeDesktopSegment(ref.sessionId)})`;
}

export function buildQuoteMarkdown(text: string, source: string = '', comment: string = ''): string {
  const label: string = quoteLabelOf(text.length > 0 ? text : comment);
  const encodedText: string = encodeDesktopSegment(text);
  const sourceQuery: string = source.length > 0 ? `?source=${encodeDesktopSegment(source)}` : '';
  const commentQuery: string = comment.length > 0 ? `?comment=${encodeDesktopSegment(comment)}` : '';
  return `[${label}](${QUOTE_SCHEME}${encodedText}${sourceQuery}${commentQuery})`;
}

export function formatAttachmentCommentBlock(name: string, comment: string): string {
  return `${name}\n${comment.trim()}`;
}

export function formatFileChipCommentMarkdown(path: string, name: string, comment: string): string {
  return buildQuoteMarkdown(name || path, path, comment);
}

function decodeComponent(value: string): string {
  try {
    return decodeURIComponent(value);
  } catch (_err) {
    return value;
  }
}

export class ChatMarkdownLink {
  readonly start: number;
  readonly end: number;
  readonly label: string;
  readonly target: string;
  readonly isImage: boolean;

  constructor(start: number, end: number, label: string, target: string, isImage: boolean) {
    this.start = start;
    this.end = end;
    this.label = label;
    this.target = target;
    this.isImage = isImage;
  }
}

export class ChatCodeFence {
  readonly marker: string;
  readonly language: string;
  readonly end: number;

  constructor(marker: string, language: string, end: number) {
    this.marker = marker;
    this.language = language;
    this.end = end;
  }
}

export function readChatFenceAt(text: string, start: number): ChatCodeFence | undefined {
  if (start > 0 && text.charAt(start - 1) !== '\n') {
    return undefined;
  }
  if (!/[ `~]/.test(text.charAt(start))) {
    return undefined;
  }
  const newline: number = text.indexOf('\n', start);
  const end: number = newline < 0 ? text.length : newline + 1;
  const match: RegExpExecArray | null = /^ {0,3}(`{3,}(?!`)([^`\r\n]*)|~{3,}(?!~)([^\r\n]*))\r?\n?$/
    .exec(text.substring(start, end));
  if (match === null) {
    return undefined;
  }
  const marker: RegExpExecArray | null = /^`+|^~+/.exec(match[1]);
  return marker === null ? undefined : new ChatCodeFence(marker[0], (match[2] ?? match[3] ?? '').trim(), end);
}

export function readChatCodeSpanEnd(text: string, start: number): number {
  let openEnd: number = start + 1;
  while (text.charAt(openEnd) === '`') {
    openEnd += 1;
  }
  let close: number = text.indexOf('`', openEnd);
  let nextLine: number = text.indexOf('\n', openEnd) + 1;
  while (close >= 0) {
    while (nextLine > 0 && nextLine <= close) {
      if (readChatFenceAt(text, nextLine) !== undefined || /^[ \t]*\r?\n/.test(text.substring(nextLine))) {
        return -openEnd;
      }
      nextLine = text.indexOf('\n', nextLine) + 1;
    }
    let closeEnd: number = close + 1;
    while (text.charAt(closeEnd) === '`') {
      closeEnd += 1;
    }
    if (closeEnd - close === openEnd - start) {
      return closeEnd;
    }
    close = text.indexOf('`', closeEnd);
  }
  return -openEnd;
}

function quoteCloseContinues(text: string, close: number, wrapped: boolean): boolean {
  const next: string = text.charAt(close + 1);
  if (next.length === 0) {
    return false;
  }
  const tail: string = text.substring(close + 1);
  if (next === ')') {
    return !wrapped || /^\)+[?&](?:source|comment)=/.test(tail);
  }
  if (!/[\s\[\]`.,;:!?。，、；：！？]/.test(next)) {
    return true;
  }
  return /^[^\[\]`(]*[?&](?:source|comment)=/.test(tail) ||
    /^[ \t]+[^\r\n()[\]`]*[^\s()[\]`]\)/.test(tail);
}

export function parseChatMarkdownLinkAt(text: string, start: number): ChatMarkdownLink | undefined {
  const isImage: boolean = text.startsWith('![', start);
  const labelStart: number = start + (isImage ? 2 : 1);
  if (!isImage && text.charAt(start) !== '[') {
    return undefined;
  }
  let depth: number = 1;
  let labelEnd: number = labelStart;
  for (; labelEnd < text.length; labelEnd++) {
    const ch: string = text.charAt(labelEnd);
    if (ch === '\r' || ch === '\n') {
      return undefined;
    }
    if (ch === '\\') {
      labelEnd += 1;
    } else if (ch === '[') {
      depth += 1;
    } else if (ch === ']') {
      depth -= 1;
      if (depth === 0) {
        break;
      }
    }
  }
  if (text.charAt(labelEnd + 1) !== '(') {
    return undefined;
  }
  const targetStart: number = labelEnd + 2;
  const isQuote: boolean = text.startsWith(QUOTE_SCHEME, targetStart);
  const inAngle: boolean = text.charAt(targetStart) === '<';
  let angleOpen: boolean = inAngle;
  let firstClose: number = -1;
  let targetEnd: number = targetStart;
  const wrapped: boolean = text.charAt(start - 1) === '(';
  depth = 1;
  for (; targetEnd < text.length; targetEnd++) {
    const ch: string = text.charAt(targetEnd);
    if ((!isQuote && (ch === '\r' || ch === '\n')) ||
      (isQuote && (ch === '[' && firstClose >= 0 || readChatFenceAt(text, targetEnd) !== undefined))) {
      break;
    }
    if (ch === '\\') {
      targetEnd += 1;
    } else if (angleOpen) {
      angleOpen = ch !== '>';
    } else if (ch === '(') {
      depth += 1;
    } else if (ch === ')') {
      if (depth > 1) {
        depth -= 1;
      } else {
        if (firstClose < 0) {
          firstClose = targetEnd;
        }
        if (!isQuote || !quoteCloseContinues(text, targetEnd, wrapped)) {
          break;
        }
      }
    }
  }
  const close: number = targetEnd < text.length && text.charAt(targetEnd) === ')' ? targetEnd : firstClose;
  if (close < 0 || angleOpen) {
    return undefined;
  }
  const label: string = text.substring(labelStart, labelEnd).replace(/\\([\[\]\\])/g, '$1');
  const target: string = text.substring(targetStart, close);
  return new ChatMarkdownLink(start, close + 1, label, target, isImage);
}

export function scanChatMarkdownLinks(text: string): ChatMarkdownLink[] {
  const links: ChatMarkdownLink[] = [];
  let cursor: number = 0;
  let openFence: ChatCodeFence | undefined = undefined;
  while (cursor < text.length) {
    const fence: ChatCodeFence | undefined = readChatFenceAt(text, cursor);
    if (fence !== undefined) {
      if (openFence === undefined) {
        openFence = fence;
      } else if (fence.marker.startsWith(openFence.marker) && fence.language.length === 0) {
        openFence = undefined;
      }
      cursor = fence.end;
      continue;
    }
    if (openFence !== undefined) {
      const newline: number = text.indexOf('\n', cursor);
      cursor = newline < 0 ? text.length : newline + 1;
      continue;
    }
    const ch: string = text.charAt(cursor);
    if (ch === '\\') {
      cursor += 2;
      continue;
    }
    if (ch === '`') {
      cursor = Math.abs(readChatCodeSpanEnd(text, cursor));
      continue;
    }
    if (ch === '[' || ch === '!') {
      const link: ChatMarkdownLink | undefined = parseChatMarkdownLinkAt(text, cursor);
      if (link !== undefined) {
        links.push(link);
        cursor = link.end;
        continue;
      }
    }
    cursor += 1;
  }
  return links;
}

function scanQuoteAt(link: ChatMarkdownLink): QuoteRef | undefined {
  if (!link.target.startsWith(QUOTE_SCHEME)) {
    return undefined;
  }
  const payload: string = link.target.substring(QUOTE_SCHEME.length);
  const paramPattern: RegExp = /[?&](source|comment)=/g;
  let param: RegExpExecArray | null = paramPattern.exec(payload);
  const bodyEnd: number = param === null ? payload.length : param.index;
  let source: string = '';
  let comment: string = '';
  while (param !== null) {
    const valueStart: number = paramPattern.lastIndex;
    const nextParam: RegExpExecArray | null = paramPattern.exec(payload);
    const value: string = decodeComponent(payload.substring(valueStart, nextParam === null ? payload.length : nextParam.index));
    if (param[1] === 'source') {
      source = value;
    } else {
      comment = value;
    }
    param = nextParam;
  }
  return new QuoteRef(decodeComponent(payload.substring(0, bodyEnd)), source, comment, link.label);
}

export function parseQuoteRefs(text: string): QuoteRef[] {
  const refs: QuoteRef[] = [];
  if (text.indexOf(QUOTE_SCHEME) >= 0) {
    for (const link of scanChatMarkdownLinks(text)) {
      const ref: QuoteRef | undefined = scanQuoteAt(link);
      if (ref !== undefined) {
        refs.push(ref);
      }
    }
  }
  return refs;
}

export function stripQuoteMarkers(text: string): string {
  if (text.indexOf(QUOTE_SCHEME) < 0) {
    return text.trim();
  }
  const chunks: string[] = [];
  let cursor: number = 0;
  for (const link of scanChatMarkdownLinks(text)) {
    if (link.target.startsWith(QUOTE_SCHEME)) {
      chunks.push(text.substring(cursor, link.start));
      cursor = link.end;
    }
  }
  chunks.push(text.substring(cursor));
  return chunks.join('').trim();
}

function readSessionMention(link: ChatMarkdownLink): SessionMentionRef | undefined {
  const target: string = normalizeChatMarkdownTarget(link.target);
  if (link.isImage || !target.startsWith(SESSION_SCHEME)) {
    return undefined;
  }
  const parts: string[] = target.substring(SESSION_SCHEME.length).split('/');
  if (parts.length !== 2 || parts[0].length === 0 || parts[1].length === 0 || /[?#]/.test(parts.join(''))) {
    return undefined;
  }
  const title: string = link.label.replace(/%0A/g, '\n').replace(/%0D/g, '\r').replace(/%26/g, '&')
    .replace(/%3C/g, '<').replace(/%3E/g, '>').replace(/%25/g, '%');
  return { workspaceId: decodeComponent(parts[0]), sessionId: decodeComponent(parts[1]), title: title, workspaceName: '' };
}

export function parseSessionMentionRefs(text: string): SessionMentionRef[] {
  const refs: SessionMentionRef[] = [];
  if (text.includes(SESSION_SCHEME)) {
    for (const link of scanChatMarkdownLinks(text)) {
      const ref: SessionMentionRef | undefined = readSessionMention(link);
      if (ref !== undefined) {
        refs.push(ref);
      }
    }
  }
  return refs;
}

export function stripSessionMentionMarkers(text: string): string {
  if (!text.includes(SESSION_SCHEME)) {
    return text.trim();
  }
  const chunks: string[] = [];
  let cursor: number = 0;
  for (const link of scanChatMarkdownLinks(text)) {
    if (readSessionMention(link) !== undefined) {
      chunks.push(text.substring(cursor, link.start));
      cursor = link.end;
    }
  }
  chunks.push(text.substring(cursor));
  return chunks.join('').trim();
}

export function composerAttachmentId(target: string): string {
  if (!target.startsWith(ATTACHMENT_SCHEME)) {
    return '';
  }
  return decodeComponent(target.substring(ATTACHMENT_SCHEME.length).split(/[?#]/, 1)[0]);
}

export function normalizeChatMarkdownTarget(target: string): string {
  const trimmed: string = target.trim();
  const angleEnd: number = trimmed.indexOf('>');
  const bare: string = trimmed.startsWith('<') && angleEnd > 1
    ? trimmed.substring(1, angleEnd)
    : trimmed.replace(/[ \t]+(?:"[^"\r\n]*"|'[^'\r\n]*'|\([^()\r\n]*\))$/, '');
  return bare.replace(/\\([()<>\\])/g, '$1');
}

export function chatMarkdownFilePath(target: string): string {
  const isFileUrl: boolean = /^file:\/\/\/(?!\/)/i.test(target);
  if (!isFileUrl && (target.startsWith('/') || /^[a-z][a-z\d+.-]*:/i.test(target))) {
    return '';
  }
  const decoded: string = decodeComponent(isFileUrl ? target.substring('file://'.length) : target);
  const path: string = decoded.replace(/^(?:\.\/)+/, '').replace(/:[1-9]\d*(?::[1-9]\d*)?$/, '');
  if (path.length === 0 || /[\\\r\n\u0000]/.test(path) || /(?:^|\/)\.\.(?:\/|$)/.test(path) ||
    (!isFileUrl && (path.startsWith('/') || /^[a-z][a-z\d+.-]*:/i.test(path) ||
      (path.indexOf('/') < 0 && !/[^.\s]\.[A-Za-z][\w-]*$/.test(path))))) {
    return '';
  }
  return path;
}

export function sanitizeComposerProtocolText(text: string): string {
  if (text.indexOf('](') < 0) {
    return text.trim();
  }
  const chunks: string[] = [];
  let cursor: number = 0;
  for (const link of scanChatMarkdownLinks(text)) {
    const target: string = normalizeChatMarkdownTarget(link.target);
    let replacement: string;
    if (target.startsWith(ATTACHMENT_SCHEME) || target.startsWith(QUOTE_SCHEME)) {
      replacement = '';
    } else if (target.startsWith(PASTED_TEXT_SCHEME)) {
      try {
        replacement = decodeURIComponent(target.substring(PASTED_TEXT_SCHEME.length));
      } catch (_err) {
        replacement = link.label;
      }
    } else if (target.startsWith(SKILL_SCHEME)) {
      replacement = link.label.length > 0 && !link.label.startsWith('/') ? `/${link.label}` : link.label;
    } else if (target.startsWith(SESSION_SCHEME) || target.startsWith(BROWSER_REFERENCE_SCHEME) ||
      (!link.isImage && (target.startsWith('file:///') || chatMarkdownFilePath(target).length > 0))) {
      replacement = link.label;
    } else {
      continue;
    }
    chunks.push(text.substring(cursor, link.start), replacement);
    cursor = link.end;
  }
  chunks.push(text.substring(cursor));
  return chunks.join('').trim();
}

function readComposerNode(raw: JsonRaw, depth: number): string {
  if (depth === 0) {
    return '';
  }
  const node: JsonMap | undefined = asJsonMap(raw);
  const type: string = getString(node, 'type');
  const attrs: JsonMap | undefined = getMap(node, 'attrs');
  switch (type) {
    case 'text':
      return getOptionalString(node, 'text') ?? '';
    case 'pasted_text':
      return getOptionalString(attrs, 'text') ?? '';
    case 'browser_reference':
      return getOptionalString(attrs, 'label') ?? '';
    case 'quote':
    case 'attachment':
      return '';
    case 'hard_break':
    case 'hardBreak':
      return '\n';
    default:
      break;
  }
  const children: JsonList = getList(node, 'content');
  const chunks: string[] = [];
  for (const child of children) {
    chunks.push(readComposerNode(child, depth - 1));
  }
  return chunks.join(type === 'doc' ? '\n' : '');
}

function readComposerMetadata(raw: JsonRaw, depth: number): string {
  if (depth === 0) {
    return '';
  }
  if (typeof raw === 'string') {
    return readComposerMetadata(parseJsonRaw(raw), depth - 1);
  }
  const map: JsonMap | undefined = asJsonMap(raw);
  if (map === undefined) {
    for (const entry of asJsonList(raw)) {
      const text: string = readComposerMetadata(entry, depth - 1);
      if (text.length > 0) {
        return text;
      }
    }
    return '';
  }
  const display: string = getOptionalString(map, 'display_text') ?? '';
  if (display.trim().length > 0) {
    const cleaned: string = sanitizeComposerProtocolText(display);
    if (cleaned.length > 0) {
      return cleaned;
    }
  }
  if (getString(map, 'type') === 'doc') {
    return readComposerNode(map, 64).trim();
  }
  const composer: JsonRaw = getRaw(map, 'kimi_code_composer');
  const webSnapshot: JsonRaw = getRaw(getMap(map, 'kimiWeb'), 'composer_snapshot') ?? getRaw(map, 'kimiWeb.composerSnapshot');
  const metadataName: string = getString(map, 'key') || getString(map, 'name') || getString(map, 'type');
  const metadataValue: JsonRaw = getRaw(map, 'value') ?? getRaw(map, 'data');
  if ((metadataName === 'display_text' || metadataName === 'displayText') && typeof metadataValue === 'string') {
    return sanitizeComposerProtocolText(metadataValue);
  }
  const candidates: JsonRaw[] = [composer, webSnapshot, getRaw(map, 'composer_snapshot'), getRaw(map, 'doc'),
    getRaw(map, 'client_metadata'), getRaw(map, 'metadata'), metadataValue];
  for (const candidate of candidates) {
    const text: string = readComposerMetadata(candidate, depth - 1);
    if (text.length > 0) {
      return text;
    }
  }
  return '';
}

export function extractComposerDisplayText(metadataRawJson: string): string {
  return readComposerMetadata(parseJsonRaw(metadataRawJson), 12);
}

export function quoteChipLabel(ref: QuoteRef, limit: number = 28): string {
  const body: string = ref.fullText.length > 0 ? ref.fullText : ref.comment;
  const flattened: string = body.replace(/\s+/g, ' ').trim();
  const trimmed: string = flattened.length > limit ? `${flattened.substring(0, limit)}…` : flattened;
  const source: string = ref.sourceLabel;
  if (trimmed.length === 0) {
    return source.length > 0 ? source : '引用内容';
  }
  return source.length > 0 ? `${source} · ${trimmed}` : trimmed;
}


type InjectedPromptKind = 'user' | 'task' | 'cron' | 'skill' | 'injection';

export interface InjectedPromptOrigin {
  kind: string;
  schedule?: string;
  skillName?: string;
  args?: string;
  notificationType?: string;
}

export interface InjectedChatPrompt {
  kind: InjectedPromptKind;
  text: string;
  schedule?: string;
  skillName?: string;
  args?: string;
  notificationType?: string;
}

const INJECTED_PROMPT_PREFIX: string = '\u001e';

function decodeXmlText(text: string): string {
  return text.replace(/&(?:quot|apos|lt|gt|amp);/g, (entity: string): string => {
    switch (entity) {
      case '&quot;': return '"';
      case '&apos;': return "'";
      case '&lt;': return '<';
      case '&gt;': return '>';
      default: return '&';
    }
  });
}

function promptXmlAttribute(tag: string, name: string): string {
  const attr: RegExp = new RegExp(`(?:^|\\s)${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`, 'i');
  const match: RegExpExecArray | null = attr.exec(tag);
  return match === null ? '' : decodeXmlText(match[1] ?? match[2] ?? '');
}

function taskPrompt(text: string, notificationType: string): InjectedChatPrompt {
  const body: string = text.replace(/<output-file\b[^>]*>[\s\S]*?<\/output-file\s*>/gi, '')
    .replace(/<[^>]+>/g, '');
  let summary: string = '';
  for (const line of body.split(/\r?\n/)) {
    const candidate: string = decodeXmlText(line).trim();
    if (candidate.length === 0 || /^(?:Title\s*:|Severity\s*:|Wall time\s*:|Read the output file\b)/i.test(candidate)) {
      continue;
    }
    summary = candidate.replace(/(?:[A-Za-z]:)?[/\\][^\s<>"']+\.log\b/gi, '')
      .replace(/\s+(?:completed|failed|lost)\.?$/i, '').replace(/\s+/g, ' ').trim();
    if (summary.length > 0) {
      break;
    }
  }
  const result: InjectedChatPrompt = {
    kind: 'task', text: summary.length > 160 ? `${summary.substring(0, 160)}…` : summary,
    notificationType: notificationType || 'task.completed'
  };
  return result;
}

export function injectedTaskTitle(notificationType: string): string {
  switch (notificationType) {
    case 'task.failed': return '后台任务失败';
    case 'task.lost': return '后台任务已丢失';
    default: return '后台任务已完成';
  }
}

export function injectedTaskSeverity(notificationType: string): 'info' | 'warning' | 'error' {
  return notificationType === 'task.failed' ? 'error' : (notificationType === 'task.lost' ? 'warning' : 'info');
}

function readInjectedTurnPrompt(text: string): InjectedChatPrompt | undefined {
  if (!text.startsWith(INJECTED_PROMPT_PREFIX)) {
    return undefined;
  }
  const record: JsonMap | undefined = parseJsonMap(text.substring(INJECTED_PROMPT_PREFIX.length));
  const kind: string = getString(record, 'kind');
  const body: string | undefined = getOptionalString(record, 'text');
  if (body === undefined || (kind !== 'task' && kind !== 'cron' && kind !== 'skill')) {
    return undefined;
  }
  const result: InjectedChatPrompt = {
    kind: kind, text: body, schedule: getOptionalString(record, 'schedule'), skillName: getOptionalString(record, 'skillName'),
    args: getOptionalString(record, 'args'), notificationType: getOptionalString(record, 'notificationType')
  };
  return result;
}

export function unwrapInjectedChatPrompt(text: string, origin?: InjectedPromptOrigin): InjectedChatPrompt | undefined {
  const encoded: InjectedChatPrompt | undefined = readInjectedTurnPrompt(text);
  if (encoded !== undefined) {
    return encoded;
  }
  const originKind: string = origin?.kind ?? '';
  if (originKind === 'injection') {
    const result: InjectedChatPrompt = { kind: 'injection', text: '' };
    return result;
  }
  if (originKind !== 'task' && originKind !== 'cron' && originKind !== 'skill' && text.indexOf('<') < 0) {
    return undefined;
  }
  const cleaned: string = text.replace(/<system-reminder\b[^>]*>[\s\S]*?<\/system-reminder\s*>/gi, '');
  const notification: RegExpExecArray | null = /^\s*<notification\s+([^>]*)>([\s\S]*?)<\/notification\s*>/i.exec(cleaned);
  if (notification !== null || origin?.kind === 'task') {
    const type: string = (notification === null ? '' : promptXmlAttribute(notification[1], 'type')) ||
      (origin?.notificationType ?? '');
    return taskPrompt(notification === null ? cleaned : notification[2], type);
  }
  const cron: RegExpExecArray | null = /<cron-fire\b([^>]*)>([\s\S]*?)<\/cron-fire\s*>/i.exec(cleaned);
  if (cron !== null || origin?.kind === 'cron') {
    const xmlBody: string = cron === null ? cleaned : cron[2];
    const prompt: RegExpExecArray | null = /^\s*<prompt\b[^>]*>([\s\S]*?)<\/prompt\s*>\s*$/i.exec(xmlBody);
    const body: string = prompt === null ? xmlBody : prompt[1];
    const result: InjectedChatPrompt = {
      kind: 'cron', text: (cron !== null || prompt !== null ? decodeXmlText(body) : body).trim(),
      schedule: origin?.schedule || (cron === null ? '' : promptXmlAttribute(cron[1], 'cron'))
    };
    return result;
  }
  const skill: RegExpExecArray | null = /<skill-loaded\b([^>]*)>[\s\S]*?<\/skill-loaded\s*>/i.exec(cleaned);
  if (skill !== null || origin?.kind === 'skill') {
    const name: string = origin?.skillName || (skill === null ? '' : promptXmlAttribute(skill[1], 'name'));
    const args: string = origin?.args || (skill === null ? '' : promptXmlAttribute(skill[1], 'args'));
    const body: string = cleaned.replace(/<skill-loaded\b[^>]*>[\s\S]*?<\/skill-loaded\s*>/gi, '')
      .replace(/\bUser activated the skill "[^"]+"\.\s*Follow the loaded skill instructions\./gi, '')
      .replace(/\bSkill tool loaded instructions for this request\.\s*Follow them\./gi, '')
      .replace(/<plugin-instructions\b[^>]*>[\s\S]*?<\/plugin-instructions\s*>/gi, '').trim();
    const result: InjectedChatPrompt = {
      kind: 'skill', text: body || args || (name.length > 0 ? `/${name}` : ''), skillName: name, args: args
    };
    return result;
  }
  const body: string = cleaned.replace(/<plugin-instructions\b[^>]*>[\s\S]*?<\/plugin-instructions\s*>/gi, '');
  if (body !== text) {
    const trimmed: string = body.trim();
    const result: InjectedChatPrompt = { kind: trimmed.length > 0 ? 'user' : 'injection', text: trimmed };
    return result;
  }
  return undefined;
}

export function encodeInjectedTurnPrompt(prompt: InjectedChatPrompt): string {
  if (prompt.kind === 'injection' || prompt.kind === 'user') {
    return prompt.text;
  }
  // Legacy turn.started delivers its opener to the chat controller through a single string.
  return INJECTED_PROMPT_PREFIX + stringifyJson(prompt);
}
