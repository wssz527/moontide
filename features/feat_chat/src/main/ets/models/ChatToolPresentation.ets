import { JSON as ArkJson } from '@kit.ArkTS';

export type ChatToolFamily = 'notify' | 'diff' | 'file' | 'search' | 'shell' | 'other';

interface ToolTodoRawItem {
  title?: string;
  content?: string;
  status?: string;
}

interface ToolFileFields {
  kind?: string;
  operation?: string;
  detail?: string;
  path?: string;
  file_path?: string;
  filePath?: string;
  notebook_path?: string;
  notebookPath?: string;
  additions?: number;
  deletions?: number;
  diff?: ToolFileFields | string;
}

interface ToolPayload extends ToolFileFields {
  title?: string;
  message?: string;
  body?: string;
  command?: string;
  cmd?: string;
  script?: string;
  cwd?: string;
  description?: string;
  summary?: string;
  text?: string;
  query?: string;
  pattern?: string;
  glob?: string;
  url?: string;
  prompt?: string;
  patch?: string;
  content?: string;
  before?: string;
  after?: string;
  agent_name?: string;
  agentName?: string;
  subagent_type?: string;
  subagentType?: string;
  background?: boolean;
  run_in_background?: boolean;
  skill_name?: string;
  skillName?: string;
  skill?: string;
  args?: string;
  items?: ToolTodoRawItem[];
  todos?: ToolTodoRawItem[];
  files?: ToolFileFields[];
  input?: ToolPayload | string;
}

export type ToolTodoStatus = 'pending' | 'in_progress' | 'done';

export class ToolTodoEntry {
  title: string = '';
  status: ToolTodoStatus = 'pending';

  constructor(title: string, status: ToolTodoStatus) {
    this.title = title;
    this.status = status;
  }
}

export class ToolAgentCallDetail {
  agentName: string = '';
  prompt: string = '';
  background?: boolean;

  constructor(agentName: string, prompt: string, background?: boolean) {
    this.agentName = agentName;
    this.prompt = prompt;
    this.background = background;
  }
}

export class ToolSkillCallDetail {
  skillName: string = '';
  args: string = '';

  constructor(skillName: string, args: string) {
    this.skillName = skillName;
    this.args = args;
  }
}

export class ChatToolPresentation {
  title: string = '';
  message: string = '';
  summary: string = '';
  path: string = '';
  additions?: number;
  deletions?: number;
  hasDiff: boolean = false;
  hasFileCard: boolean = false;
  todoItems: ToolTodoEntry[] = [];
  agentCall?: ToolAgentCallDetail;
  skillCall?: ToolSkillCallDetail;
}

export class ChatProgressContent {
  title: string = '';
  message: string = '';

  get hasContent(): boolean {
    return this.title.length > 0 || this.message.length > 0;
  }
}

const NOTIFY_TOOLS: string[] = ['notifyuser', 'notifyprogress', 'progressupdate'];
const DIFF_TOOLS: string[] = [
  'write', 'writefile', 'createfile', 'newfile',
  'edit', 'editfile', 'multiedit', 'multieditfile',
  'strreplace', 'strreplacefile', 'replace',
  'applypatch', 'patchfile', 'patch', 'notebookedit'
];
const READ_TOOLS: string[] = [
  'read', 'readfile', 'readmediafile', 'view', 'viewfile', 'openfile',
  'deletefile', 'removefile', 'listdir', 'listfiles'
];
// These name a path in their summary, but the target is a directory, a removed entry or a listing
// root: opening it in the file preview answers `40906`, so the card must not offer the tap target.
const PATH_SUMMARY_ONLY_TOOLS: string[] = ['listdir', 'listfiles', 'deletefile', 'removefile'];
const SEARCH_TOOLS: string[] = ['glob', 'grep', 'search', 'searchfiles', 'findfiles', 'find'];
const SHELL_TOOLS: string[] = ['bash', 'shell', 'sh', 'execcommand', 'runcommand', 'terminal', 'powershell', 'cmd'];
const TODO_TOOLS: string[] = ['todolist', 'settodolist', 'todowrite'];
const AGENT_CALL_TOOLS: string[] = ['agent', 'agentcall', 'spawnsubagent', 'subagent', 'task'];
const SKILL_CALL_TOOLS: string[] = ['skill', 'skillcall', 'activateskill'];

// Tool names arrive in mixed case across hosts (`Read`, `StrReplaceFile`, `apply_patch`), so every
// lookup normalizes first and matches against the same lower-case, separator-free table.
export function normalizeToolName(name: string): string {
  return name.trim().toLowerCase().replace(/[\s_-]/g, '');
}

export function toolFamilyOf(name: string): ChatToolFamily {
  const normalized: string = normalizeToolName(name);
  if (NOTIFY_TOOLS.indexOf(normalized) >= 0) {
    return 'notify';
  }
  if (DIFF_TOOLS.indexOf(normalized) >= 0) {
    return 'diff';
  }
  if (READ_TOOLS.indexOf(normalized) >= 0) {
    return 'file';
  }
  if (SEARCH_TOOLS.indexOf(normalized) >= 0) {
    return 'search';
  }
  if (SHELL_TOOLS.indexOf(normalized) >= 0) {
    return 'shell';
  }
  return 'other';
}

export function isNotifyUserTool(name: string): boolean {
  return toolFamilyOf(name) === 'notify';
}

// A tool name is shown exactly as the host reports it (`Read`, `Bash`, `StrReplaceFile`); only a
// missing name falls back to a neutral label so a grouped run never renders an empty slot.
export function toolDisplayName(name: string): string {
  const trimmed: string = name.trim();
  return trimmed.length > 0 ? trimmed : '工具';
}

export function isDiffToolName(name: string): boolean {
  return toolFamilyOf(name) === 'diff';
}

export function isFileToolName(name: string): boolean {
  const family: ChatToolFamily = toolFamilyOf(name);
  return family === 'diff' || family === 'file';
}

function readString(value: string | undefined): string {
  return typeof value === 'string' && value.trim().length > 0 ? value : '';
}

function firstNonSpaceIndex(raw: string): number {
  let start: number = 0;
  while (start < raw.length && isJsonSpace(raw.charAt(start))) {
    start += 1;
  }
  return start;
}

function lastNonSpaceIndex(raw: string, start: number): number {
  let end: number = raw.length - 1;
  while (end >= start && isJsonSpace(raw.charAt(end))) {
    end -= 1;
  }
  return end;
}

function parsePayload(raw: string): ToolPayload | undefined {
  if (raw.length === 0) {
    return undefined;
  }
  const start: number = firstNonSpaceIndex(raw);
  if (start >= raw.length || raw.charAt(start) !== '{') {
    return undefined;
  }
  const end: number = lastNonSpaceIndex(raw, start);
  if (end <= start || raw.charAt(end) !== '}') {
    return undefined;
  }
  try {
    return ArkJson.parse(raw) as ToolPayload;
  } catch (_err) {
    return undefined;
  }
}

function parseText(raw: string): string {
  if (raw.length === 0) {
    return '';
  }
  const start: number = firstNonSpaceIndex(raw);
  if (start >= raw.length) {
    return '';
  }
  const first: string = raw.charAt(start);
  if (first === '{' || first === '[') {
    return '';
  }
  const trimmed: string = raw.trim();
  if (first === '"') {
    if (!trimmed.endsWith('"') || trimmed.length < 2) {
      return '';
    }
    try {
      return readString(ArkJson.parse(trimmed) as string);
    } catch (_err) {
      return '';
    }
  }
  if (trimmed === 'null') {
    return '';
  }
  return trimmed;
}

function appendPayloads(payloads: ToolPayload[], payload: ToolPayload | undefined): void {
  if (payload === undefined) {
    return;
  }
  payloads.push(payload);
  if (typeof payload.input === 'string') {
    const nested: ToolPayload | undefined = parsePayload(payload.input);
    if (nested !== undefined) {
      payloads.push(nested);
    }
  } else if (payload.input !== undefined && payload.input !== null) {
    payloads.push(payload.input);
  }
}

function isJsonSpace(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r';
}

function decodeJsonString(raw: string, start: number): string {
  let out: string = '';
  let i: number = start;
  while (i < raw.length) {
    const ch: string = raw.charAt(i);
    if (ch === '"') {
      return out;
    }
    if (ch !== '\\') {
      out += ch;
      i += 1;
      continue;
    }
    const next: string = raw.charAt(i + 1);
    if (next === '"') {
      out += '"';
      i += 2;
    } else if (next === '\\') {
      out += '\\';
      i += 2;
    } else if (next === '/') {
      out += '/';
      i += 2;
    } else if (next === 'b') {
      out += '\b';
      i += 2;
    } else if (next === 'f') {
      out += '\f';
      i += 2;
    } else if (next === 'n') {
      out += '\n';
      i += 2;
    } else if (next === 'r') {
      out += '\r';
      i += 2;
    } else if (next === 't') {
      out += '\t';
      i += 2;
    } else if (next === 'u') {
      const hex: string = raw.substring(i + 2, i + 6);
      if (hex.length < 4) {
        return out;
      }
      const code: number = Number.parseInt(hex, 16);
      if (!Number.isNaN(code)) {
        out += String.fromCharCode(code);
      }
      i += 6;
    } else {
      i += 1;
    }
  }
  return out;
}

// Streamed tool arguments arrive as a truncated JSON object, so a full parse fails for most of the
// live window. This bounded scanner pulls one string field out of a partial object without
// pretending the rest of the payload is valid JSON.
export function scanJsonStringField(raw: string, field: string): string {
  const key: string = `"${field}"`;
  let cursor: number = 0;
  while (cursor < raw.length) {
    const keyIndex: number = raw.indexOf(key, cursor);
    if (keyIndex < 0) {
      return '';
    }
    cursor = keyIndex + key.length;
    let probe: number = cursor;
    while (probe < raw.length && isJsonSpace(raw.charAt(probe))) {
      probe += 1;
    }
    if (probe >= raw.length || raw.charAt(probe) !== ':') {
      continue;
    }
    probe += 1;
    while (probe < raw.length && isJsonSpace(raw.charAt(probe))) {
      probe += 1;
    }
    if (probe >= raw.length || raw.charAt(probe) !== '"') {
      continue;
    }
    return decodeJsonString(raw, probe + 1);
  }
  return '';
}

function filePath(file: ToolFileFields | undefined): string {
  return readString(file?.path) || readString(file?.file_path) || readString(file?.filePath) ||
    readString(file?.notebook_path) || readString(file?.notebookPath);
}

function count(value: number | undefined): number | undefined {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 ? value : undefined;
}

function readFileFields(result: ChatToolPresentation, fields: ToolFileFields | undefined): void {
  if (fields === undefined || fields === null) {
    return;
  }
  const path: string = filePath(fields);
  if (result.path.length > 0 && path.length > 0 && result.path !== path) {
    return;
  }
  result.path = result.path || path;
  result.additions = result.additions ?? count(fields.additions);
  result.deletions = result.deletions ?? count(fields.deletions);
  result.hasDiff = result.hasDiff || fields.kind === 'file_diff' || fields.kind === 'diff' ||
    result.additions !== undefined || result.deletions !== undefined;
  if (typeof fields.diff === 'string' && fields.diff.trim().length > 0) {
    result.hasDiff = true;
  }
}

// Unified-diff style patches (`ApplyPatch`) and `*** Begin Patch` bodies carry their counters in
// the text itself. The target file is worth showing the moment the patch streams in, but only a
// completed patch can be counted, so a running tool never shows fake +x/-y numbers.
function readPatch(result: ChatToolPresentation, patch: string, includeStats: boolean): void {
  const lines: string[] = patch.split('\n');
  let active: boolean = false;
  let additions: number = 0;
  let deletions: number = 0;
  for (let i: number = 0; i < lines.length; i++) {
    const header: RegExpMatchArray | null = lines[i].match(/^\*\*\* (?:Add|Update|Delete) File: (.+)$/);
    if (header !== null) {
      const path: string = header[1].trim();
      result.path = result.path || path;
      active = result.path === path;
      if (includeStats) {
        result.hasDiff = result.hasDiff || active;
      }
    } else if (includeStats && active && lines[i].startsWith('+') && !lines[i].startsWith('+++')) {
      additions += 1;
    } else if (includeStats && active && lines[i].startsWith('-') && !lines[i].startsWith('---')) {
      deletions += 1;
    }
  }
  if (includeStats && additions + deletions > 0) {
    result.additions = result.additions ?? additions;
    result.deletions = result.deletions ?? deletions;
  }
}

function summaryText(raw: string): string {
  if (raw.length === 0) {
    return '';
  }
  const start: number = firstNonSpaceIndex(raw);
  if (start >= raw.length || raw.charAt(start) === '{') {
    return '';
  }
  const trimmed: string = raw.trim();
  if (trimmed === '{}' || trimmed === '[]' || trimmed === 'null') {
    return '';
  }
  return trimmed;
}

function looksLikePathInput(value: string): boolean {
  if (value.length === 0 || value.length > 512 || /[\r\n]/.test(value)) {
    return false;
  }
  if (value.startsWith('{') || value.startsWith('[')) {
    return false;
  }
  if (value.indexOf('/') >= 0 || value.indexOf('\\') >= 0) {
    return true;
  }
  const dot: number = value.lastIndexOf('.');
  return dot > 0 && value.length - dot > 1 && value.length - dot <= 9;
}

function collectProgress(payloads: ToolPayload[], raws: string[]): ChatProgressContent {
  const result: ChatProgressContent = new ChatProgressContent();
  for (let i: number = 0; i < payloads.length; i++) {
    const payload: ToolPayload = payloads[i];
    result.title = result.title || readString(payload.title);
    result.message = result.message || readString(payload.message) || readString(payload.body) ||
      readString(payload.text);
  }
  for (let i: number = 0; i < raws.length; i++) {
    const raw: string = raws[i];
    if (raw.trim().length === 0) {
      continue;
    }
    // A partially streamed title such as `"title": "   ` scans to whitespace; it must not replace
    // the default progress heading while the real value is still arriving.
    result.title = result.title || readString(scanJsonStringField(raw, 'title'));
    result.message = result.message || readString(scanJsonStringField(raw, 'message')) ||
      readString(scanJsonStringField(raw, 'body')) || readString(scanJsonStringField(raw, 'text'));
  }
  return result;
}

function normalizeTodoStatus(raw: string | undefined): ToolTodoStatus {
  const lowered: string = (raw ?? '').trim().toLowerCase();
  if (lowered === 'done' || lowered === 'completed') {
    return 'done';
  }
  if (lowered === 'in_progress' || lowered === 'running' || lowered === 'active') {
    return 'in_progress';
  }
  return 'pending';
}

function readTodoEntries(payloads: ToolPayload[]): ToolTodoEntry[] {
  for (let i: number = 0; i < payloads.length; i++) {
    const payload: ToolPayload = payloads[i];
    const source: ToolTodoRawItem[] | undefined = Array.isArray(payload.items)
      ? payload.items
      : (Array.isArray(payload.todos) ? payload.todos : undefined);
    if (source === undefined || source.length === 0) {
      continue;
    }
    const entries: ToolTodoEntry[] = [];
    for (let j: number = 0; j < source.length; j++) {
      const item: ToolTodoRawItem = source[j];
      const title: string = readString(item.title) || readString(item.content);
      if (title.length > 0) {
        entries.push(new ToolTodoEntry(title, normalizeTodoStatus(item.status)));
      }
    }
    if (entries.length > 0) {
      return entries;
    }
  }
  return [];
}

function summarizeTodoEntries(entries: ToolTodoEntry[]): string {
  let done: number = 0;
  let activeTitle: string = '';
  for (let i: number = 0; i < entries.length; i++) {
    if (entries[i].status === 'done') {
      done += 1;
    } else if (entries[i].status === 'in_progress' && activeTitle.length === 0) {
      activeTitle = entries[i].title;
    }
  }
  if (activeTitle.length > 0) {
    return `任务清单 ${done}/${entries.length} · ${activeTitle}`;
  }
  if (done === entries.length) {
    return `任务清单 ${done}/${entries.length} 全部完成`;
  }
  return `任务清单 ${done}/${entries.length}`;
}

function readAgentCallDetail(payloads: ToolPayload[]): ToolAgentCallDetail | undefined {
  let agentName: string = '';
  let prompt: string = '';
  let background: boolean | undefined = undefined;
  for (let i: number = 0; i < payloads.length; i++) {
    const payload: ToolPayload = payloads[i];
    agentName = agentName || readString(payload.agent_name) || readString(payload.agentName) ||
      readString(payload.subagent_type) || readString(payload.subagentType);
    prompt = prompt || readString(payload.prompt) || readString(payload.description);
    if (background === undefined) {
      if (typeof payload.background === 'boolean') {
        background = payload.background;
      } else if (typeof payload.run_in_background === 'boolean') {
        background = payload.run_in_background;
      }
    }
  }
  if (agentName.length === 0 && prompt.length === 0) {
    return undefined;
  }
  return new ToolAgentCallDetail(agentName, prompt, background);
}

function readSkillCallDetail(payloads: ToolPayload[]): ToolSkillCallDetail | undefined {
  let skillName: string = '';
  let args: string = '';
  for (let i: number = 0; i < payloads.length; i++) {
    const payload: ToolPayload = payloads[i];
    skillName = skillName || readString(payload.skill_name) || readString(payload.skillName) ||
      readString(payload.skill);
    args = args || readString(payload.args);
  }
  if (skillName.length === 0 && args.length === 0) {
    return undefined;
  }
  return new ToolSkillCallDetail(skillName, args);
}

export function presentChatTool(name: string, inputText: string, inputRaw: string, displayRaw: string,
  completed: boolean): ChatToolPresentation {
  const result: ChatToolPresentation = new ChatToolPresentation();
  const normalizedName: string = normalizeToolName(name);
  const family: ChatToolFamily = toolFamilyOf(name);
  const input: ToolPayload | undefined = parsePayload(inputRaw);
  const display: ToolPayload | undefined = parsePayload(displayRaw);
  const live: ToolPayload | undefined = parsePayload(inputText);
  const payloads: ToolPayload[] = [];
  appendPayloads(payloads, input);
  appendPayloads(payloads, live);
  appendPayloads(payloads, display);

  const displayFirstPayloads: ToolPayload[] = [];
  appendPayloads(displayFirstPayloads, display);
  appendPayloads(displayFirstPayloads, input);
  appendPayloads(displayFirstPayloads, live);

  if (family === 'notify') {
    const progress: ChatProgressContent = collectProgress(payloads, [inputText, inputRaw, displayRaw]);
    result.title = progress.title;
    result.message = progress.message;
    return result;
  }

  const displayKind: string = readString(display?.kind);
  if (displayKind === 'todo_list' || displayKind === 'todo' || TODO_TOOLS.indexOf(normalizedName) >= 0) {
    const entries: ToolTodoEntry[] = readTodoEntries(displayFirstPayloads);
    if (entries.length > 0) {
      result.todoItems = entries;
      result.summary = summarizeTodoEntries(entries);
      return result;
    }
  }

  if (displayKind === 'agent_call' || AGENT_CALL_TOOLS.indexOf(normalizedName) >= 0) {
    const agentDetail: ToolAgentCallDetail | undefined = readAgentCallDetail(displayFirstPayloads);
    if (agentDetail !== undefined) {
      result.agentCall = agentDetail;
      const parts: string[] = [];
      if (agentDetail.agentName.length > 0) {
        parts.push(agentDetail.agentName);
      }
      if (agentDetail.background === true) {
        parts.push('后台');
      }
      if (agentDetail.prompt.length > 0) {
        parts.push(agentDetail.prompt);
      }
      result.summary = parts.join(' · ');
      return result;
    }
  }

  if (displayKind === 'skill_call' || SKILL_CALL_TOOLS.indexOf(normalizedName) >= 0) {
    const skillDetail: ToolSkillCallDetail | undefined = readSkillCallDetail(displayFirstPayloads);
    if (skillDetail !== undefined) {
      result.skillCall = skillDetail;
      result.summary = skillDetail.args.length > 0
        ? `${skillDetail.skillName} · ${skillDetail.args}`
        : skillDetail.skillName;
      return result;
    }
  }

  const plainInput: string = parseText(inputText) || parseText(inputRaw);
  const displayOperation: string = readString(display?.operation);
  const isFileIoDisplay: boolean = displayKind === 'file_io' &&
    (displayOperation === 'read' || displayOperation === 'write' || displayOperation === 'edit');
  const isFileIoDiff: boolean = displayKind === 'file_io' &&
    (displayOperation === 'edit' || (typeof display?.before === 'string' && typeof display?.after === 'string'));
  if (family === 'diff' || family === 'file' || isFileIoDisplay) {
    for (let i: number = 0; i < payloads.length; i++) {
      const source: ToolPayload = payloads[i];
      readFileFields(result, source);
      if (typeof source.diff !== 'string') {
        readFileFields(result, source.diff);
      }
      if (Array.isArray(source.files) && source.files.length === 1) {
        readFileFields(result, source.files[0]);
      }
      const patch: string = readString(source.patch);
      if (patch.length > 0) {
        readPatch(result, patch, completed);
      }
    }
    if (family === 'diff' && plainInput.startsWith('*** Begin Patch')) {
      readPatch(result, plainInput, completed);
    }
    if (result.path.length === 0 && looksLikePathInput(plainInput)) {
      result.path = plainInput;
    }
    result.hasDiff = (family === 'diff' || isFileIoDiff) && result.path.length > 0 &&
      (result.hasDiff || isFileIoDiff || completed);
    result.hasFileCard = result.path.length > 0 && PATH_SUMMARY_ONLY_TOOLS.indexOf(normalizedName) < 0;
    if (result.path.length > 0) {
      const detail: string = readString(display?.detail);
      result.summary = detail.length > 0 ? `${result.path} · ${detail}` : result.path;
      return result;
    }
  }

  if (family === 'search' || (displayKind === 'file_io' && (displayOperation === 'glob' || displayOperation === 'grep'))) {
    let pattern: string = '';
    let scope: string = '';
    for (let i: number = 0; i < payloads.length; i++) {
      const payload: ToolPayload = payloads[i];
      pattern = pattern || readString(payload.pattern) || readString(payload.glob) ||
        readString(payload.query);
      scope = scope || readString(payload.path) || readString(payload.file_path) ||
        readString(payload.filePath);
      result.summary = result.summary || summaryOf(payload);
    }
    const plainSearch: string = plainInput;
    if (pattern.length === 0 && plainSearch.length > 0 && plainSearch.length <= 256 &&
      plainSearch.indexOf('\n') < 0) {
      pattern = plainSearch;
    }
    if (pattern.length > 0) {
      result.summary = scope.length > 0 ? `${pattern} · ${scope}` : pattern;
    } else {
      result.summary = result.summary || scope || summaryText(displayRaw);
    }
    return result;
  }

  let command: string = '';
  let description: string = '';
  for (let i: number = 0; i < payloads.length; i++) {
    const payload: ToolPayload = payloads[i];
    command = command || readString(payload.command) || readString(payload.cmd) || readString(payload.script);
    description = description || readString(payload.description);
    result.summary = result.summary || summaryOf(payload) || filePath(payload);
  }
  if (family === 'shell' || displayKind === 'command') {
    command = command || plainInput;
    if (command.length > 0) {
      result.summary = description.length > 0 && description !== command ? `${command} · ${description}` : command;
      return result;
    }
    result.summary = description || result.summary || parseText(displayRaw) || plainInput;
    return result;
  }
  result.summary = result.summary || command || description || parseText(displayRaw) || plainInput ||
    summaryText(displayRaw) || summaryText(inputRaw) || summaryText(inputText);
  return result;
}

function summaryOf(payload: ToolPayload): string {
  return readString(payload.summary) || readString(payload.description) || readString(payload.title) ||
    readString(payload.text) || readString(payload.query) || readString(payload.pattern) ||
    readString(payload.url) || readString(payload.prompt);
}