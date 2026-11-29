import {
  ConnectionHealthListener,
  ConnectionHealthState,
  FsEntry,
  FsListResponse,
  GitFileStatus,
  GitPullRequestInfo,
  GitPullRequestState,
  GitStatusResponse,
  RealtimeChannelReadiness,
  RemoteAccessState,
  RemoteApiError,
  RemoteErrorCode,
  TaskOutcome,
  TaskState,
  TodoItemState,
  TodoItemStatus,
  TurnFileHistoryChange,
  TurnItemState,
  WsEventListener,
  WsServerFrame,
  WsTaskListFrame,
  WsTaskOutputFrame,
  WsTodoFrame
} from '@kimi/core_network';
import { KimiColorPalette } from '@kimi/core_design';

export type WorkspaceFileFormat =
  | 'code'
  | 'markdown'
  | 'json'
  | 'html'
  | 'csv'
  | 'pdf'
  | 'image'
  | 'binary'
  | 'text';

export type WorkspaceTone = 'neutral' | 'blue' | 'green' | 'amber' | 'red';

export type WorkspaceSearchMode = 'tree' | 'search';

export type DiffSourceMode = 'git' | 'turn';

export type WorkspaceErrorKind =
  | 'none'
  | 'sleeping'
  | 'git_unavailable'
  | 'auth_expired'
  | 'rate_limited'
  | 'not_found'
  | 'network'
  | 'other';

export class WorkspaceFormatInfo {
  format: WorkspaceFileFormat = 'text';
  label: string = '纯文本';
  extension: string = '';
}

export class GitBadgeInfo {
  letter: string = '';
  label: string = '';
  tone: WorkspaceTone = 'neutral';
}

export class CodeToken {
  text: string = '';
  tone: string = 'plain';

  constructor(text: string, tone: string) {
    this.text = text;
    this.tone = tone;
  }
}

export class CodeLine {
  lineNumber: number = 0;
  raw: string = '';
  tokens: CodeToken[] = [];
}

export type MarkdownBlockKind =
  | 'h1'
  | 'h2'
  | 'h3'
  | 'bullet'
  | 'numbered'
  | 'code'
  | 'quote'
  | 'divider'
  | 'table'
  | 'paragraph';

export class MarkdownBlock {
  kind: MarkdownBlockKind = 'paragraph';
  text: string = '';
  level: number = 0;
}

export class InlineSegment {
  text: string = '';
  code: boolean = false;
}

export class HtmlSummary {
  title: string = '';
  headings: string[] = [];
  buttons: string[] = [];
  paragraphs: string[] = [];
  linkCount: number = 0;
  imageCount: number = 0;
  tagCount: number = 0;
}

export class PdfPageSummary {
  index: number = 0;
  title: string = '';
  lines: string[] = [];
}

export class CsvTable {
  header: string[] = [];
  rows: string[][] = [];
}

function appendUnique(list: string[], value: string): string[] {
  if (list.indexOf(value) >= 0) {
    return list;
  }
  const next: string[] = list.slice();
  next.push(value);
  return next;
}

function removeValue(list: string[], value: string): string[] {
  const index: number = list.indexOf(value);
  if (index < 0) {
    return list;
  }
  const next: string[] = list.slice();
  next.splice(index, 1);
  return next;
}

export class FileTreeRow {
  path: string = '';
  name: string = '';
  depth: number = 0;
  isDirectory: boolean = false;
  childCount: number = 0;
  gitStatus: GitFileStatus = 'clean';
  size: number = 0;
  mime: string = '';
  isBinary: boolean = false;
  isExpanded: boolean = false;
  childrenLoaded: boolean = false;
  childrenLoading: boolean = false;
  childrenFailed: boolean = false;
  childrenEmpty: boolean = false;
}

// 目录按需加载：根目录的键是空串，子目录用其工作区相对路径。
export class FileTreeLoadState {
  loadedDirs: string[] = [];
  loadingDirs: string[] = [];
  failedDirs: string[] = [];
  emptyDirs: string[] = [];

  isLoaded(dir: string): boolean {
    return this.loadedDirs.indexOf(dir) >= 0;
  }

  isLoading(dir: string): boolean {
    return this.loadingDirs.indexOf(dir) >= 0;
  }

  isFailed(dir: string): boolean {
    return this.failedDirs.indexOf(dir) >= 0;
  }

  isEmpty(dir: string): boolean {
    return this.emptyDirs.indexOf(dir) >= 0;
  }

  markLoading(dir: string, allowRetry: boolean = false): void {
    this.loadingDirs = appendUnique(this.loadingDirs, dir);
    if (allowRetry) {
      this.failedDirs = removeValue(this.failedDirs, dir);
    }
  }

  markLoaded(dir: string, childCount: number): void {
    this.loadingDirs = removeValue(this.loadingDirs, dir);
    this.failedDirs = removeValue(this.failedDirs, dir);
    this.loadedDirs = appendUnique(this.loadedDirs, dir);
    this.emptyDirs = childCount > 0 ? removeValue(this.emptyDirs, dir) : appendUnique(this.emptyDirs, dir);
  }

  markFailed(dir: string): void {
    this.loadingDirs = removeValue(this.loadingDirs, dir);
    this.failedDirs = appendUnique(this.failedDirs, dir);
  }

  reset(): void {
    this.loadedDirs = [];
    this.loadingDirs = [];
    this.failedDirs = [];
    this.emptyDirs = [];
  }

  isReady(): boolean {
    return this.loadedDirs.length > 0;
  }
}

export class WorkspaceErrorInfo {
  kind: WorkspaceErrorKind = 'other';
  title: string = '';
  description: string = '';
  diagnosticCode: string = '';
  retryable: boolean = true;
}

export class TodoProgress {
  total: number = 0;
  done: number = 0;
  inProgress: number = 0;
  pending: number = 0;
  percent: number = 0;
  currentTitle: string = '';
  summary: string = '';
}

export class PreviewDocument {
  path: string = '';
  name: string = '';
  mime: string = '';
  format: WorkspaceFileFormat = 'text';
  formatLabel: string = '';
  languageId: string = '';
  content: string = '';
  sizeBytes: number = 0;
  lineCount: number = 0;
  truncated: boolean = false;
  isBinary: boolean = false;
  etag: string = '';
  gitStatus: GitFileStatus = 'clean';
  codeLines: CodeLine[] = [];
  markdownBlocks: MarkdownBlock[] = [];
  csv: CsvTable = new CsvTable();
  htmlSummary: HtmlSummary = new HtmlSummary();
  pdfPages: PdfPageSummary[] = [];
  imageDimensions: string = '';
}

export class GitChangedFile {
  path: string = '';
  name: string = '';
  status: GitFileStatus = 'modified';
}

export class GitOverview {
  branch: string = '—';
  ahead: number = 0;
  behind: number = 0;
  additions: number = 0;
  deletions: number = 0;
  hasPullRequest: boolean = false;
  prNumber: number = 0;
  prState: GitPullRequestState = 'open';
  prUrl: string = '';
  changedFiles: GitChangedFile[] = [];
  turnNumber: number = 0;
  turnRecorded: boolean = false;
  turnChanges: TurnFileHistoryChange[] = [];
  turnAdditions: number = 0;
  turnDeletions: number = 0;
}

export type DiffLineKind = 'add' | 'remove' | 'context' | 'meta';

export class DiffLine {
  kind: DiffLineKind = 'context';
  oldLineNumber: string = '';
  newLineNumber: string = '';
  text: string = '';
}

export class DiffHunk {
  key: string = '';
  header: string = '';
  oldStart: number = 0;
  newStart: number = 0;
  additions: number = 0;
  deletions: number = 0;
  lines: DiffLine[] = [];
}

export class ParsedDiff {
  path: string = '';
  fileHeader: string = '';
  hunks: DiffHunk[] = [];
  additions: number = 0;
  deletions: number = 0;
  isBinaryNotice: boolean = false;
  isEmpty: boolean = true;
}

export type DiffRenderRowKind = 'hunk' | 'line';

// 扁平化的 Diff 渲染行：Hunk 头与正文行共用一条 List/Repeat 数据源，
// 折叠的 Hunk 不生成正文行，长 Diff 只构建可视范围。
export class DiffRenderRow {
  kind: DiffRenderRowKind = 'line';
  key: string = '';
  hunkKey: string = '';
  hunkIndex: number = 0;
  header: string = '';
  additions: number = 0;
  deletions: number = 0;
  expanded: boolean = false;
  lineKind: DiffLineKind = 'context';
  lineNumberLabel: string = '';
  marker: string = '';
  text: string = '';
}

const LINE_NUMBER_SLOT: number = 4;

function padLineNumber(raw: string): string {
  if (raw.length === 0) {
    return '    ';
  }
  if (raw.length >= LINE_NUMBER_SLOT) {
    return raw;
  }
  let padded: string = raw;
  while (padded.length < LINE_NUMBER_SLOT) {
    padded = ` ${padded}`;
  }
  return padded;
}

function diffLineMarker(kind: DiffLineKind): string {
  if (kind === 'add') {
    return '+';
  }
  if (kind === 'remove') {
    return '-';
  }
  if (kind === 'meta') {
    return '\\';
  }
  return ' ';
}

export function buildDiffRenderRows(diff: ParsedDiff, collapsedHunks: string[]): DiffRenderRow[] {
  const rows: DiffRenderRow[] = [];
  for (let i = 0; i < diff.hunks.length; i++) {
    const hunk: DiffHunk = diff.hunks[i];
    const expanded: boolean = collapsedHunks.indexOf(hunk.key) < 0;
    const headerRow: DiffRenderRow = new DiffRenderRow();
    headerRow.kind = 'hunk';
    headerRow.key = `${hunk.key}#h`;
    headerRow.hunkKey = hunk.key;
    headerRow.hunkIndex = i;
    headerRow.header = hunk.header.length > 0 ? hunk.header : `@@ -${hunk.oldStart} +${hunk.newStart} @@`;
    headerRow.additions = hunk.additions;
    headerRow.deletions = hunk.deletions;
    headerRow.expanded = expanded;
    rows.push(headerRow);
    if (!expanded) {
      continue;
    }
    for (let j = 0; j < hunk.lines.length; j++) {
      const line: DiffLine = hunk.lines[j];
      const row: DiffRenderRow = new DiffRenderRow();
      row.kind = 'line';
      row.key = `${hunk.key}#l${j}`;
      row.hunkKey = hunk.key;
      row.hunkIndex = i;
      row.lineKind = line.kind;
      row.lineNumberLabel = `${padLineNumber(line.oldLineNumber)} ${padLineNumber(line.newLineNumber)}`;
      row.marker = diffLineMarker(line.kind);
      row.text = line.text;
      rows.push(row);
    }
  }
  return rows;
}

// 运行中任务的时长与状态会持续变化：以 @ObservedV2 + @Trace 承载，
// 页面原地更新同一批节点即可刷新，无需借助 ForEach 键值重建整行。
@ObservedV2
export class TaskNode {
  @Trace taskId: string = '';
  @Trace kindLabel: string = '';
  @Trace description: string = '';
  @Trace command: string = '';
  @Trace model: string = '';
  @Trace thinking: string = '';
  @Trace agentId: string = '';
  @Trace childAgentId: string = '';
  @Trace statusLabel: string = '';
  @Trace statusTone: WorkspaceTone = 'neutral';
  @Trace resultSummary: string = '';
  @Trace error: string = '';
  @Trace outputText: string = '';
  @Trace durationLabel: string = '';
  @Trace detached: boolean = false;
  @Trace isRunning: boolean = false;
  @Trace isSubagent: boolean = false;
}

@ObservedV2
export class WorkspaceLiveSignals {
  @Trace connectionReadySeq: number = 0;
  @Trace taskOutputSeq: number = 0;
  @Trace outputTaskId: string = '';
  @Trace outputAgentId: string = '';
  @Trace taskListSeq: number = 0;
  @Trace taskSeq: number = 0;
  @Trace changedTaskId: string = '';
  @Trace changedTaskStatus: string = '';
  @Trace todoSeq: number = 0;
  @Trace todoItems: TodoItemState[] = [];
}

export function matchesWsSourceHost(sourceHostId: string | undefined, expectedHostId: string): boolean {
  return sourceHostId === undefined || sourceHostId === expectedHostId;
}

export function isSideChatVisibleItem(item: TurnItemState): boolean {
  return item.type !== 'system' || item.systemKind !== 'fork_boundary';
}

export function describeChannelReadinessReason(readiness: RealtimeChannelReadiness): string {
  if (readiness.canWrite) {
    return '';
  }
  const reason: string = readiness.reason !== undefined ? readiness.reason.trim() : '';
  if (reason.length > 0 && !/^[A-Z0-9_.:/\-\s]+$/.test(reason)) {
    return reason;
  }
  if (readiness.state === 'connecting') {
    return '当前主机实时通道正在连接，请稍候再操作。';
  }
  if (readiness.state === 'unsupported') {
    return '当前电脑版本暂不支持此实时操作。';
  }
  return '当前主机实时通道未就绪，恢复连接后可继续操作。';
}

export class WorkspaceWsBridge implements WsEventListener {
  private readonly handler: (frame: WsServerFrame, sourceHostId?: string) => void;
  private readonly readyHandler?: (sourceHostId?: string) => void;

  constructor(
    handler: (frame: WsServerFrame, sourceHostId?: string) => void,
    readyHandler?: (sourceHostId?: string) => void
  ) {
    this.handler = handler;
    this.readyHandler = readyHandler;
  }

  onFrame(frame: WsServerFrame, sourceHostId?: string): void {
    this.handler(frame, sourceHostId);
  }

  onConnectionReady(_generation: number, reconnected: boolean, sourceHostId?: string): void {
    if (reconnected) {
      this.readyHandler?.(sourceHostId);
    }
  }
}

export class WorkspaceHealthBridge implements ConnectionHealthListener {
  private readonly handler: (state: ConnectionHealthState, reason: string) => void;

  constructor(handler: (state: ConnectionHealthState, reason: string) => void) {
    this.handler = handler;
  }

  onHealthChanged(state: ConnectionHealthState, reason?: string): void {
    this.handler(state, reason === undefined ? '' : reason);
  }
}

const CODE_EXTENSIONS: string[] = [
  'ets', 'ts', 'tsx', 'js', 'jsx', 'mjs', 'cjs', 'java', 'kt', 'kts', 'py', 'go', 'rs',
  'c', 'h', 'cc', 'cpp', 'hpp', 'cs', 'rb', 'php', 'swift', 'm', 'mm', 'sh', 'bash', 'zsh',
  'yaml', 'yml', 'toml', 'ini', 'conf', 'css', 'scss', 'less', 'xml', 'sql', 'gradle', 'properties'
];

const IMAGE_EXTENSIONS: string[] = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'heif', 'ico'];

const CODE_KEYWORDS: string[] = [
  'import', 'from', 'export', 'const', 'let', 'var', 'function', 'return', 'if', 'else', 'for',
  'while', 'switch', 'case', 'break', 'continue', 'class', 'extends', 'implements', 'interface',
  'type', 'enum', 'new', 'this', 'super', 'async', 'await', 'try', 'catch', 'finally', 'throw',
  'typeof', 'instanceof', 'in', 'of', 'void', 'null', 'undefined', 'true', 'false', 'public',
  'private', 'protected', 'readonly', 'static', 'default', 'as', 'declare', 'namespace',
  'abstract', 'struct', 'builder', 'with', 'get', 'set'
];

export function extensionOf(path: string): string {
  const slash: number = path.lastIndexOf('/');
  const dot: number = path.lastIndexOf('.');
  if (dot <= slash || dot === path.length - 1) {
    return '';
  }
  return path.substring(dot + 1).toLowerCase();
}

export function nameOfPath(path: string): string {
  const slash: number = path.lastIndexOf('/');
  return slash < 0 ? path : path.substring(slash + 1);
}

export function resolveWorkspaceFileFormat(path: string, mime: string, isBinary: boolean): WorkspaceFormatInfo {
  const info: WorkspaceFormatInfo = new WorkspaceFormatInfo();
  const ext: string = extensionOf(path);
  info.extension = ext;
  const lowerMime: string = mime.toLowerCase();

  if (IMAGE_EXTENSIONS.indexOf(ext) >= 0 || lowerMime.startsWith('image/')) {
    info.format = 'image';
    info.label = '图片预览';
    return info;
  }
  if (ext === 'pdf' || lowerMime === 'application/pdf') {
    info.format = 'pdf';
    info.label = 'PDF 文档';
    return info;
  }
  if (ext === 'md' || ext === 'markdown' || ext === 'mdx') {
    info.format = 'markdown';
    info.label = 'Markdown';
    return info;
  }
  if (ext === 'json' || ext === 'json5' || ext === 'jsonc') {
    info.format = 'json';
    info.label = 'JSON';
    return info;
  }
  if (ext === 'html' || ext === 'htm' || lowerMime === 'text/html') {
    info.format = 'html';
    info.label = 'HTML';
    return info;
  }
  if (ext === 'csv' || ext === 'tsv') {
    info.format = 'csv';
    info.label = 'CSV 表格';
    return info;
  }
  if (isBinary) {
    info.format = 'binary';
    info.label = '二进制文件';
    return info;
  }
  if (CODE_EXTENSIONS.indexOf(ext) >= 0) {
    info.format = 'code';
    info.label = '代码';
    return info;
  }
  info.format = 'text';
  info.label = '纯文本';
  return info;
}

export function resolveGitBadge(status: GitFileStatus): GitBadgeInfo {
  const badge: GitBadgeInfo = new GitBadgeInfo();
  if (status === 'added') {
    badge.letter = 'A';
    badge.label = '新增';
    badge.tone = 'green';
  } else if (status === 'modified') {
    badge.letter = 'M';
    badge.label = '修改';
    badge.tone = 'blue';
  } else if (status === 'deleted') {
    badge.letter = 'D';
    badge.label = '删除';
    badge.tone = 'red';
  } else if (status === 'renamed') {
    badge.letter = 'R';
    badge.label = '重命名';
    badge.tone = 'amber';
  } else if (status === 'untracked') {
    badge.letter = '?';
    badge.label = '未跟踪';
    badge.tone = 'neutral';
  } else if (status === 'conflicted') {
    badge.letter = 'C';
    badge.label = '冲突';
    badge.tone = 'red';
  } else if (status === 'ignored') {
    badge.letter = 'I';
    badge.label = '忽略';
    badge.tone = 'neutral';
  }
  return badge;
}

export function formatByteSize(bytes: number): string {
  if (bytes <= 0) {
    return '0 B';
  }
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  if (bytes < 1024 * 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

// 三页签共用的目标可用性判定：无会话、未登录或未选电脑时一律不发业务请求。
export function resolveWorkspaceBlockReason(
  accessState: RemoteAccessState,
  focusAccessState: RemoteAccessState,
  sessionId: string
): string {
  const signedOut: boolean = accessState === 'signed_out' ||
    (accessState !== 'demo' && accessState !== 'target_selected' && focusAccessState === 'signed_out');
  const hasTarget: boolean = accessState === 'demo' || accessState === 'target_selected' ||
    focusAccessState === 'target_selected';
  if (sessionId.trim().length === 0) {
    return signedOut
      ? '登录并选择电脑与会话后，这里会显示该会话的电脑工作区。'
      : '先选择一个会话，这里会显示该会话的电脑文件、改动与任务。';
  }
  if (signedOut) {
    return '当前未登录，登录并配对电脑后可查看真实工作区。';
  }
  if (!hasTarget) {
    return '尚未选择受控电脑，请先在设备大厅选择一台在线电脑。';
  }
  return '';
}

export function createEmptyGitStatus(): GitStatusResponse {
  const entries: Record<string, GitFileStatus> = {};
  return {
    branch: '',
    ahead: 0,
    behind: 0,
    entries: entries,
    additions: 0,
    deletions: 0
  };
}

// 区分休眠、非 Git 仓库、登录过期与真实故障，避免所有异常都退化成「连接异常」。
export function describeWorkspaceError(
  err: Error,
  fallbackTitle: string,
  fallbackDescription: string
): WorkspaceErrorInfo {
  const info: WorkspaceErrorInfo = new WorkspaceErrorInfo();
  info.title = fallbackTitle;
  info.description = fallbackDescription;
  if (!(err instanceof RemoteApiError)) {
    return info;
  }
  const apiError: RemoteApiError = err;
  info.diagnosticCode = apiError.bizCode > 0 ? `${apiError.bizCode}` : '';
  if (apiError.isHostSleeping()) {
    info.kind = 'sleeping';
    info.title = '电脑休眠，暂时不可用';
    info.description = '远端宿主返回 HTTP 504。唤醒电脑后重试即可恢复。';
    info.diagnosticCode = 'HTTP_504 / HOST_SLEEPING';
    return info;
  }
  if (apiError.bizCode === RemoteErrorCode.GIT_UNAVAILABLE) {
    info.kind = 'git_unavailable';
    info.title = '当前目录未初始化 Git 仓库';
    info.description = '该会话的工作目录不是 Git 仓库，因此没有可审阅的提交改动。';
    info.diagnosticCode = '40908 / GIT_UNAVAILABLE';
    info.retryable = false;
    return info;
  }
  if (apiError.isAuthExpired()) {
    info.kind = 'auth_expired';
    info.title = '登录状态已过期';
    info.description = '请在账号页重新登录后重试。';
    info.diagnosticCode = 'HTTP_401 / UNAUTHORIZED';
    return info;
  }
  if (apiError.isRateLimited()) {
    info.kind = 'rate_limited';
    info.title = '请求过于频繁';
    info.description = '服务端已限流，稍等片刻后重试即可。';
    info.diagnosticCode = 'HTTP_429 / RATE_LIMITED';
    return info;
  }
  if (apiError.bizCode === RemoteErrorCode.SESSION_NOT_FOUND ||
    apiError.bizCode === RemoteErrorCode.PATH_NOT_FOUND ||
    apiError.bizCode === RemoteErrorCode.WORKSPACE_NOT_FOUND) {
    info.kind = 'not_found';
    info.title = '目标已不存在';
    info.description = '会话或文件可能已在电脑上被移动、删除，重新选择后即可继续。';
    return info;
  }
  if (apiError.bizCode === RemoteErrorCode.NETWORK_UNAVAILABLE) {
    info.kind = 'network';
    info.title = '无法连接电脑';
    info.description = '请检查手机网络与电脑的远程控制状态后重试。';
    return info;
  }
  return info;
}

export function todoStatusLabel(status: TodoItemStatus): string {
  if (status === 'done') {
    return '已完成';
  }
  if (status === 'in_progress') {
    return '进行中';
  }
  return '待处理';
}

export function todoStatusGlyph(status: TodoItemStatus): string {
  if (status === 'done') {
    return '✓';
  }
  if (status === 'in_progress') {
    return '◐';
  }
  return '○';
}

export function buildTodoProgress(todos: TodoItemState[]): TodoProgress {
  const progress: TodoProgress = new TodoProgress();
  progress.total = todos.length;
  for (let i = 0; i < todos.length; i++) {
    const item: TodoItemState = todos[i];
    if (item.status === 'done') {
      progress.done += 1;
    } else if (item.status === 'in_progress') {
      progress.inProgress += 1;
      if (progress.currentTitle.length === 0) {
        progress.currentTitle = item.title;
      }
    } else {
      progress.pending += 1;
    }
  }
  if (progress.currentTitle.length === 0) {
    for (let i = 0; i < todos.length; i++) {
      if (todos[i].status !== 'done') {
        progress.currentTitle = todos[i].title;
        break;
      }
    }
  }
  progress.percent = progress.total === 0 ? 0 : Math.round((progress.done / progress.total) * 100);
  if (progress.total === 0) {
    progress.summary = '暂无任务清单';
  } else if (progress.done === progress.total) {
    progress.summary = `${progress.total} 项全部完成`;
  } else {
    progress.summary = `${progress.done}/${progress.total} 项已完成 · ${progress.percent}%`;
  }
  return progress;
}

export function applyTodoFrame(signals: WorkspaceLiveSignals, frame: WsTodoFrame): void {
  const items: TodoItemState[] = [];
  for (let i = 0; i < frame.items.length; i++) {
    const source: TodoItemState = frame.items[i];
    const copy: TodoItemState = new TodoItemState();
    copy.title = source.title;
    copy.status = source.status;
    items.push(copy);
  }
  signals.todoItems = items;
  signals.todoSeq += 1;
}

export function formatDurationLabel(startIso: string, endIso: string, nowMs: number): string {
  const start: number = Date.parse(startIso);
  if (isNaN(start)) {
    return '';
  }
  const end: number = endIso.length > 0 ? Date.parse(endIso) : nowMs;
  const resolvedEnd: number = isNaN(end) ? nowMs : end;
  const totalSeconds: number = Math.max(0, Math.round((resolvedEnd - start) / 1000));
  if (totalSeconds < 60) {
    return `${totalSeconds} 秒`;
  }
  const minutes: number = Math.floor(totalSeconds / 60);
  const seconds: number = totalSeconds % 60;
  if (minutes < 60) {
    return `${minutes}m ${seconds}s`;
  }
  const hours: number = Math.floor(minutes / 60);
  return `${hours}h ${minutes % 60}m`;
}

export function truncateMiddle(path: string, maxChars: number): string {
  if (path.length <= maxChars || maxChars <= 3) {
    return path;
  }
  const head: number = Math.floor((maxChars - 1) / 2);
  const tail: number = maxChars - 1 - head;
  return `${path.substring(0, head)}…${path.substring(path.length - tail)}`;
}

// `fs:list` 的根目录默认值是 `'.'`，空串会被服务端判为非法入参。
export const FS_ROOT_PATH: string = '.';

export function normalizeFsEntryPath(path: string, parentDir: string): string {
  let normalized: string = path.trim();
  while (normalized.startsWith('./')) {
    normalized = normalized.substring(2);
  }
  if (normalized === '.') {
    return '';
  }
  const dir: string = parentDir === FS_ROOT_PATH ? '' : parentDir.trim();
  if (dir.length === 0 || normalized.length === 0) {
    return normalized;
  }
  if (normalized === dir || normalized.startsWith(`${dir}/`)) {
    return normalized;
  }
  return `${dir}/${normalized}`;
}

// 服务端在 depth > 1 时把子树放在 `children_by_path`，只读 `items` 会让子目录展开后空白。
export function flattenFsListEntries(resp: FsListResponse, parentDir: string): FsEntry[] {
  const collected: FsEntry[] = [];
  for (let i = 0; i < resp.items.length; i++) {
    collected.push(resp.items[i]);
  }
  const childrenByPath: Record<string, FsEntry[]> | undefined = resp.childrenByPath;
  if (childrenByPath !== undefined) {
    const keys: string[] = Object.keys(childrenByPath);
    for (let k = 0; k < keys.length; k++) {
      const group: FsEntry[] = childrenByPath[keys[k]];
      for (let i = 0; i < group.length; i++) {
        collected.push(group[i]);
      }
    }
  }
  const result: FsEntry[] = [];
  for (let i = 0; i < collected.length; i++) {
    const entry: FsEntry = collected[i];
    if (entry.path.length === 0) {
      continue;
    }
    const normalized: string = normalizeFsEntryPath(entry.path, parentDir);
    if (normalized.length === 0) {
      continue;
    }
    entry.path = normalized;
    if (entry.name.length === 0) {
      entry.name = nameOfPath(normalized);
    }
    result.push(entry);
  }
  return result;
}

// 分目录懒加载会把同一路径多次返回；按 path 去重并补齐后续响应带来的元信息。
export function mergeFsEntries(existing: FsEntry[], incoming: FsEntry[]): FsEntry[] {
  const byPath: Map<string, FsEntry> = new Map<string, FsEntry>();
  const order: string[] = [];
  for (let i = 0; i < existing.length; i++) {
    const entry: FsEntry = existing[i];
    if (byPath.has(entry.path)) {
      continue;
    }
    byPath.set(entry.path, entry);
    order.push(entry.path);
  }
  for (let i = 0; i < incoming.length; i++) {
    const entry: FsEntry = incoming[i];
    const known: FsEntry | undefined = byPath.get(entry.path);
    if (known === undefined) {
      byPath.set(entry.path, entry);
      order.push(entry.path);
      continue;
    }
    if (entry.gitStatus !== undefined) {
      known.gitStatus = entry.gitStatus;
    }
    if (known.size === undefined && entry.size !== undefined) {
      known.size = entry.size;
    }
    if (known.childCount === undefined && entry.childCount !== undefined) {
      known.childCount = entry.childCount;
    }
    if (known.mime === undefined && entry.mime !== undefined) {
      known.mime = entry.mime;
    }
    if (known.isBinary === undefined && entry.isBinary !== undefined) {
      known.isBinary = entry.isBinary;
    }
    if (entry.kind === 'directory' || entry.isDirectory === true) {
      known.kind = 'directory';
      known.isDirectory = true;
    }
  }
  const merged: FsEntry[] = [];
  for (let i = 0; i < order.length; i++) {
    const entry: FsEntry | undefined = byPath.get(order[i]);
    if (entry !== undefined) {
      merged.push(entry);
    }
  }
  return merged;
}

function ensureChildList(map: Map<string, string[]>, parent: string): string[] {
  const existing: string[] | undefined = map.get(parent);
  if (existing !== undefined) {
    return existing;
  }
  const created: string[] = [];
  map.set(parent, created);
  return created;
}

function registerSegments(map: Map<string, string[]>, dirs: Map<string, boolean>, fullPath: string): void {
  const segments: string[] = fullPath.split('/');
  let parent: string = '';
  for (let i = 0; i < segments.length; i++) {
    const segment: string = segments[i];
    if (segment.length === 0) {
      continue;
    }
    const current: string = parent.length === 0 ? segment : `${parent}/${segment}`;
    const siblings: string[] = ensureChildList(map, parent);
    if (siblings.indexOf(current) < 0) {
      siblings.push(current);
    }
    if (i < segments.length - 1) {
      dirs.set(current, true);
    }
    parent = current;
  }
}

function sortChildPaths(paths: string[], dirs: Map<string, boolean>): string[] {
  const sorted: string[] = paths.slice();
  sorted.sort((left: string, right: string) => {
    const leftDir: boolean = dirs.has(left);
    const rightDir: boolean = dirs.has(right);
    if (leftDir !== rightDir) {
      return leftDir ? -1 : 1;
    }
    return nameOfPath(left).toLowerCase() < nameOfPath(right).toLowerCase() ? -1 : 1;
  });
  return sorted;
}

export function buildFileTreeRows(
  entries: FsEntry[],
  expandedPaths: string[],
  scopePath: string = '',
  gitOverrides: Map<string, GitFileStatus> = new Map<string, GitFileStatus>(),
  loadState: FileTreeLoadState = new FileTreeLoadState()
): FileTreeRow[] {
  const byPath: Map<string, FsEntry> = new Map<string, FsEntry>();
  const dirs: Map<string, boolean> = new Map<string, boolean>();
  const children: Map<string, string[]> = new Map<string, string[]>();
  const expanded: Set<string> = new Set<string>();
  for (let i = 0; i < expandedPaths.length; i++) {
    expanded.add(expandedPaths[i]);
  }

  for (let i = 0; i < entries.length; i++) {
    const entry: FsEntry = entries[i];
    byPath.set(entry.path, entry);
    registerSegments(children, dirs, entry.path);
    if (entry.kind === 'directory' || entry.isDirectory === true) {
      dirs.set(entry.path, true);
    }
  }

  const rows: FileTreeRow[] = [];
  const pending: FileTreeRow[] = [];
  const rootKey: string = scopePath.length > 0 ? scopePath : '';
  const rootChildren: string[] = sortChildPaths(children.get(rootKey) ?? [], dirs);
  for (let i = rootChildren.length - 1; i >= 0; i--) {
    const row: FileTreeRow = new FileTreeRow();
    row.path = rootChildren[i];
    row.name = nameOfPath(rootChildren[i]);
    row.depth = 0;
    pending.push(row);
  }

  while (pending.length > 0) {
    const item: FileTreeRow | undefined = pending.pop();
    if (item === undefined) {
      continue;
    }
    const known: FsEntry | undefined = byPath.get(item.path);
    const isDir: boolean = dirs.has(item.path);
    const built: FileTreeRow = new FileTreeRow();
    built.path = item.path;
    built.name = item.name;
    built.depth = item.depth;
    built.isDirectory = isDir;
    if (known !== undefined) {
      built.gitStatus = known.gitStatus === undefined ? 'clean' : known.gitStatus;
      built.size = known.size === undefined ? 0 : known.size;
      built.mime = known.mime === undefined ? '' : known.mime;
      built.isBinary = known.isBinary === true;
      built.childCount = known.childCount === undefined ? 0 : known.childCount;
    }
    const override: GitFileStatus | undefined = gitOverrides.get(built.path);
    if (override !== undefined) {
      built.gitStatus = override;
    }
    built.isExpanded = expanded.has(built.path);
    if (isDir) {
      built.childrenLoaded = loadState.isLoaded(built.path);
      built.childrenLoading = loadState.isLoading(built.path);
      built.childrenFailed = loadState.isFailed(built.path);
      built.childrenEmpty = loadState.isEmpty(built.path);
    }
    rows.push(built);

    if (isDir && built.isExpanded) {
      const kids: string[] = sortChildPaths(children.get(built.path) ?? [], dirs);
      for (let i = kids.length - 1; i >= 0; i--) {
        const childRow: FileTreeRow = new FileTreeRow();
        childRow.path = kids[i];
        childRow.name = nameOfPath(kids[i]);
        childRow.depth = built.depth + 1;
        pending.push(childRow);
      }
    }
  }
  return rows;
}

// `GitStatusResponse.entries` 是服务端权威改动集合，按路径索引取值；
// 键枚举沿用仓库既有写法（MockRemoteDataSource / SettingsAboutRoutePage），键值类型仍是 string。
export function collectGitChangedFiles(status: GitStatusResponse, entries: FsEntry[]): GitChangedFile[] {
  const byPath: Map<string, FsEntry> = new Map<string, FsEntry>();
  for (let i = 0; i < entries.length; i++) {
    byPath.set(entries[i].path, entries[i]);
  }
  const result: GitChangedFile[] = [];
  const paths: string[] = Object.keys(status.entries);
  for (let i = 0; i < paths.length; i++) {
    const path: string = paths[i];
    const resolved: GitFileStatus = status.entries[path];
    if (resolved === 'ignored') {
      continue;
    }
    const file: GitChangedFile = new GitChangedFile();
    file.path = path;
    file.name = nameOfPath(path);
    file.status = resolved;
    const known: FsEntry | undefined = byPath.get(path);
    if (known !== undefined && known.name.length > 0) {
      file.name = known.name;
    }
    result.push(file);
  }
  if (result.length > 0) {
    return result;
  }
  // 服务端未给出 entries（部分旧宿主）时退回目录树自带的 gitStatus。
  for (let i = 0; i < entries.length; i++) {
    const entry: FsEntry = entries[i];
    if (entry.kind === 'directory' || entry.isDirectory === true) {
      continue;
    }
    const entryStatus: GitFileStatus | undefined = entry.gitStatus;
    if (entryStatus === undefined || entryStatus === 'clean' || entryStatus === 'ignored') {
      continue;
    }
    const file: GitChangedFile = new GitChangedFile();
    file.path = entry.path;
    file.name = entry.name.length > 0 ? entry.name : nameOfPath(entry.path);
    file.status = entryStatus;
    result.push(file);
  }
  return result;
}

export function countGitChangedFiles(status: GitStatusResponse, entries: FsEntry[]): number {
  return collectGitChangedFiles(status, entries).length;
}

export function toGitOverview(
  status: GitStatusResponse,
  entries: FsEntry[],
  pullRequest: GitPullRequestInfo | undefined,
  turnNumber: number,
  turnChanges: TurnFileHistoryChange[],
  turnRecorded: boolean
): GitOverview {
  const overview: GitOverview = new GitOverview();
  overview.branch = status.branch.length > 0 ? status.branch : '—';
  overview.ahead = status.ahead;
  overview.behind = status.behind;
  overview.additions = status.additions;
  overview.deletions = status.deletions;
  overview.changedFiles = collectGitChangedFiles(status, entries);
  if (pullRequest !== undefined) {
    overview.hasPullRequest = true;
    overview.prNumber = pullRequest.number;
    overview.prState = pullRequest.state;
    overview.prUrl = pullRequest.url;
  }
  overview.turnNumber = turnNumber;
  overview.turnRecorded = turnRecorded;
  overview.turnChanges = turnChanges;
  let turnAdds: number = 0;
  let turnDels: number = 0;
  for (let i = 0; i < turnChanges.length; i++) {
    turnAdds += turnChanges[i].additions;
    turnDels += turnChanges[i].deletions;
  }
  overview.turnAdditions = turnAdds;
  overview.turnDeletions = turnDels;
  return overview;
}

function isAsciiDigit(ch: string): boolean {
  return ch >= '0' && ch <= '9';
}

function isIdentStart(ch: string): boolean {
  return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch === '_' || ch === '$';
}

function isIdentPart(ch: string): boolean {
  return isIdentStart(ch) || isAsciiDigit(ch);
}

function isUpperLetter(ch: string): boolean {
  return ch >= 'A' && ch <= 'Z';
}

function isHexLetter(ch: string): boolean {
  return (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F');
}

function isCodeKeyword(word: string): boolean {
  return CODE_KEYWORDS.indexOf(word) >= 0;
}

export function tokenizeCodeLine(raw: string, languageId: string): CodeLine {
  const line: CodeLine = new CodeLine();
  line.raw = raw;
  const supportsLineComment: boolean = languageId !== 'json' && languageId !== 'json5';
  let plain: string = '';
  let i: number = 0;
  const len: number = raw.length;

  while (i < len) {
    const ch: string = raw.charAt(i);
    if (supportsLineComment && ch === '/' && i + 1 < len && raw.charAt(i + 1) === '/') {
      if (plain.length > 0) {
        line.tokens.push(new CodeToken(plain, 'plain'));
        plain = '';
      }
      line.tokens.push(new CodeToken(raw.substring(i), 'comment'));
      i = len;
      break;
    }
    if (ch === '"' || ch === '\'' || ch === '`') {
      if (plain.length > 0) {
        line.tokens.push(new CodeToken(plain, 'plain'));
        plain = '';
      }
      const quote: string = ch;
      let j: number = i + 1;
      let closed: boolean = false;
      while (j < len) {
        const inner: string = raw.charAt(j);
        if (inner === '\\' && j + 1 < len) {
          j += 2;
          continue;
        }
        if (inner === quote) {
          j += 1;
          closed = true;
          break;
        }
        j += 1;
      }
      line.tokens.push(new CodeToken(raw.substring(i, closed ? j : len), 'string'));
      i = closed ? j : len;
      continue;
    }
    if (isAsciiDigit(ch) && (i === 0 || !isIdentPart(raw.charAt(i - 1)))) {
      if (plain.length > 0) {
        line.tokens.push(new CodeToken(plain, 'plain'));
        plain = '';
      }
      let j: number = i;
      while (j < len) {
        const inner: string = raw.charAt(j);
        if (isAsciiDigit(inner) || inner === '.' || inner === '_' || inner === 'x' || inner === 'X' ||
          isHexLetter(inner)) {
          j += 1;
          continue;
        }
        break;
      }
      line.tokens.push(new CodeToken(raw.substring(i, j), 'number'));
      i = j;
      continue;
    }
    if (ch === '@' && i + 1 < len && isIdentStart(raw.charAt(i + 1))) {
      if (plain.length > 0) {
        line.tokens.push(new CodeToken(plain, 'plain'));
        plain = '';
      }
      let j: number = i + 1;
      while (j < len && isIdentPart(raw.charAt(j))) {
        j += 1;
      }
      line.tokens.push(new CodeToken(raw.substring(i, j), 'annotation'));
      i = j;
      continue;
    }
    if (isIdentStart(ch)) {
      let j: number = i;
      while (j < len && isIdentPart(raw.charAt(j))) {
        j += 1;
      }
      const word: string = raw.substring(i, j);
      if (plain.length > 0) {
        line.tokens.push(new CodeToken(plain, 'plain'));
        plain = '';
      }
      if (isCodeKeyword(word)) {
        line.tokens.push(new CodeToken(word, 'keyword'));
      } else if (isUpperLetter(word.charAt(0))) {
        line.tokens.push(new CodeToken(word, 'type'));
      } else {
        line.tokens.push(new CodeToken(word, 'plain'));
      }
      i = j;
      continue;
    }
    plain += ch;
    i += 1;
  }
  if (plain.length > 0) {
    line.tokens.push(new CodeToken(plain, 'plain'));
  }
  if (line.tokens.length === 0) {
    line.tokens.push(new CodeToken('', 'plain'));
  }
  return line;
}

export function buildCodeLines(raw: string, languageId: string, maxLines: number): CodeLine[] {
  const lines: string[] = raw.split('\n');
  const limit: number = maxLines > 0 && lines.length > maxLines ? maxLines : lines.length;
  const result: CodeLine[] = [];
  for (let i = 0; i < limit; i++) {
    const line: CodeLine = tokenizeCodeLine(lines[i], languageId);
    line.lineNumber = i + 1;
    result.push(line);
  }
  return result;
}

export function buildJsonLines(raw: string, maxLines: number): CodeLine[] {
  const lines: string[] = raw.split('\n');
  const limit: number = maxLines > 0 && lines.length > maxLines ? maxLines : lines.length;
  const result: CodeLine[] = [];
  for (let i = 0; i < limit; i++) {
    const text: string = lines[i];
    const line: CodeLine = new CodeLine();
    line.lineNumber = i + 1;
    line.raw = text;
    const colon: number = text.indexOf(':');
    const quoteOpen: number = text.indexOf('"');
    let highlighted: boolean = false;
    if (colon > 0 && quoteOpen >= 0 && quoteOpen < colon) {
      const quoteClose: number = text.indexOf('"', quoteOpen + 1);
      if (quoteClose > quoteOpen && quoteClose < colon) {
        if (quoteOpen > 0) {
          line.tokens.push(new CodeToken(text.substring(0, quoteOpen), 'plain'));
        }
        line.tokens.push(new CodeToken(text.substring(quoteOpen, quoteClose + 1), 'key'));
        const rest: string = text.substring(quoteClose + 1);
        if (rest.length > 0) {
          line.tokens.push(new CodeToken(rest, 'plain'));
        }
        highlighted = true;
      }
    }
    if (!highlighted) {
      line.tokens.push(new CodeToken(text, 'plain'));
    }
    result.push(line);
  }
  return result;
}

export function splitInlineSegments(text: string): InlineSegment[] {
  const parts: string[] = text.split('`');
  const result: InlineSegment[] = [];
  for (let i = 0; i < parts.length; i++) {
    const segment: InlineSegment = new InlineSegment();
    segment.text = parts[i];
    segment.code = i % 2 === 1;
    result.push(segment);
  }
  return result;
}

function makeMarkdownBlock(kind: MarkdownBlockKind, text: string, level: number): MarkdownBlock {
  const block: MarkdownBlock = new MarkdownBlock();
  block.kind = kind;
  block.text = text;
  block.level = level;
  return block;
}

function numberedListPrefixLength(line: string): number {
  let i: number = 0;
  while (i < line.length && isAsciiDigit(line.charAt(i))) {
    i += 1;
  }
  if (i === 0 || i + 1 >= line.length) {
    return 0;
  }
  if (line.charAt(i) === '.' && line.charAt(i + 1) === ' ') {
    return i + 2;
  }
  return 0;
}

export function parseMarkdownBlocks(raw: string): MarkdownBlock[] {
  const lines: string[] = raw.split('\n');
  const blocks: MarkdownBlock[] = [];
  let inCode: boolean = false;
  let codeBuffer: string = '';
  for (let i = 0; i < lines.length; i++) {
    const line: string = trimTrailingSpace(lines[i]);
    if (line.startsWith('```')) {
      if (inCode) {
        blocks.push(makeMarkdownBlock('code', codeBuffer, 0));
        codeBuffer = '';
        inCode = false;
      } else {
        inCode = true;
      }
      continue;
    }
    if (inCode) {
      codeBuffer = codeBuffer.length > 0 ? `${codeBuffer}\n${line}` : line;
      continue;
    }
    if (line.length === 0) {
      continue;
    }
    if (line === '---' || line === '***' || line === '___') {
      blocks.push(makeMarkdownBlock('divider', '', 0));
      continue;
    }
    if (line.startsWith('# ')) {
      blocks.push(makeMarkdownBlock('h1', line.substring(2).trim(), 1));
      continue;
    }
    if (line.startsWith('## ')) {
      blocks.push(makeMarkdownBlock('h2', line.substring(3).trim(), 2));
      continue;
    }
    if (line.startsWith('### ')) {
      blocks.push(makeMarkdownBlock('h3', line.substring(4).trim(), 3));
      continue;
    }
    if (line.startsWith('#### ')) {
      blocks.push(makeMarkdownBlock('h3', line.substring(5).trim(), 3));
      continue;
    }
    if (line.startsWith('> ')) {
      blocks.push(makeMarkdownBlock('quote', line.substring(2).trim(), 0));
      continue;
    }
    if (line.startsWith('- ') || line.startsWith('* ') || line.startsWith('+ ')) {
      blocks.push(makeMarkdownBlock('bullet', line.substring(2).trim(), 0));
      continue;
    }
    const numbered: number = numberedListPrefixLength(line);
    if (numbered > 0) {
      blocks.push(makeMarkdownBlock('numbered', line.substring(numbered).trim(), 0));
      continue;
    }
    if (line.startsWith('|')) {
      blocks.push(makeMarkdownBlock('table', line, 0));
      continue;
    }
    blocks.push(makeMarkdownBlock('paragraph', line.trim(), 0));
  }
  if (inCode && codeBuffer.length > 0) {
    blocks.push(makeMarkdownBlock('code', codeBuffer, 0));
  }
  return blocks;
}

export function parseCsv(raw: string): CsvTable {
  const table: CsvTable = new CsvTable();
  const rows: string[][] = [];
  let field: string = '';
  let row: string[] = [];
  let inQuotes: boolean = false;
  let i: number = 0;
  while (i < raw.length) {
    const ch: string = raw.charAt(i);
    if (inQuotes) {
      if (ch === '"') {
        if (i + 1 < raw.length && raw.charAt(i + 1) === '"') {
          field += '"';
          i += 2;
          continue;
        }
        inQuotes = false;
        i += 1;
        continue;
      }
      field += ch;
      i += 1;
      continue;
    }
    if (ch === '"') {
      inQuotes = true;
      i += 1;
      continue;
    }
    if (ch === ',') {
      row.push(field);
      field = '';
      i += 1;
      continue;
    }
    if (ch === '\r') {
      i += 1;
      continue;
    }
    if (ch === '\n') {
      row.push(field);
      rows.push(row);
      row = [];
      field = '';
      i += 1;
      continue;
    }
    field += ch;
    i += 1;
  }
  if (field.length > 0 || row.length > 0) {
    row.push(field);
    rows.push(row);
  }
  if (rows.length > 0) {
    table.header = rows[0];
    for (let r = 1; r < rows.length; r++) {
      table.rows.push(rows[r]);
    }
  }
  return table;
}

function stripTags(text: string): string {
  let out: string = '';
  let inTag: boolean = false;
  for (let i = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (ch === '<') {
      inTag = true;
      continue;
    }
    if (ch === '>') {
      inTag = false;
      continue;
    }
    if (!inTag) {
      out += ch;
    }
  }
  return out.split('\n').join(' ').trim();
}

function extractTagText(raw: string, tag: string): string[] {
  const results: string[] = [];
  const lower: string = raw.toLowerCase();
  const openToken: string = `<${tag}`;
  const closeToken: string = `</${tag}`;
  let from: number = 0;
  while (from < lower.length) {
    const start: number = lower.indexOf(openToken, from);
    if (start < 0) {
      break;
    }
    const gt: number = lower.indexOf('>', start);
    if (gt < 0) {
      break;
    }
    const end: number = lower.indexOf(closeToken, gt);
    if (end < 0) {
      break;
    }
    const text: string = stripTags(raw.substring(gt + 1, end));
    if (text.length > 0) {
      results.push(text);
    }
    from = end + closeToken.length;
  }
  return results;
}

function countTagOccurrences(raw: string, tag: string): number {
  const lower: string = raw.toLowerCase();
  const token: string = `<${tag}`;
  let count: number = 0;
  let from: number = 0;
  while (from < lower.length) {
    const found: number = lower.indexOf(token, from);
    if (found < 0) {
      break;
    }
    count += 1;
    from = found + token.length;
  }
  return count;
}

export function summarizeHtml(raw: string): HtmlSummary {
  const summary: HtmlSummary = new HtmlSummary();
  const titles: string[] = extractTagText(raw, 'title');
  summary.title = titles.length > 0 ? titles[0] : '';
  summary.headings = extractTagText(raw, 'h1');
  const level2: string[] = extractTagText(raw, 'h2');
  const level3: string[] = extractTagText(raw, 'h3');
  for (let i = 0; i < level2.length; i++) {
    summary.headings.push(level2[i]);
  }
  for (let i = 0; i < level3.length; i++) {
    summary.headings.push(level3[i]);
  }
  summary.buttons = extractTagText(raw, 'button');
  summary.paragraphs = extractTagText(raw, 'p');
  summary.linkCount = countTagOccurrences(raw, 'a ');
  summary.imageCount = countTagOccurrences(raw, 'img');
  let tags: number = 0;
  for (let i = 0; i < raw.length; i++) {
    if (raw.charAt(i) === '<') {
      tags += 1;
    }
  }
  summary.tagCount = tags;
  return summary;
}

function trimTrailingSpace(raw: string): string {
  let end: number = raw.length;
  while (end > 0) {
    const ch: string = raw.charAt(end - 1);
    if (ch === ' ' || ch === '\t' || ch === '\r') {
      end -= 1;
      continue;
    }
    break;
  }
  return raw.substring(0, end);
}

function isBlankChar(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\u3000';
}

function isPageMarker(line: string): boolean {
  const trimmed: string = line.trim();
  if (trimmed.length === 0) {
    return false;
  }
  if (trimmed.startsWith('第')) {
    let i: number = 1;
    while (i < trimmed.length && isBlankChar(trimmed.charAt(i))) {
      i += 1;
    }
    const digitsStart: number = i;
    while (i < trimmed.length && isAsciiDigit(trimmed.charAt(i))) {
      i += 1;
    }
    if (i > digitsStart) {
      while (i < trimmed.length && isBlankChar(trimmed.charAt(i))) {
        i += 1;
      }
      if (i < trimmed.length && trimmed.charAt(i) === '页') {
        return true;
      }
    }
  }
  const lower: string = trimmed.toLowerCase();
  return lower.startsWith('page ');
}

function firstColonIndex(text: string): number {
  for (let i = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (ch === '：' || ch === ':') {
      return i;
    }
  }
  return -1;
}

function splitPageMarkerBody(marker: string): string[] {
  let splitAt: number = -1;
  for (let i = 0; i < marker.length; i++) {
    const ch: string = marker.charAt(i);
    if (ch === '：' || ch === ':') {
      splitAt = i;
      break;
    }
  }
  if (splitAt < 0) {
    return [];
  }
  const body: string = marker.substring(splitAt + 1).trim();
  return body.length > 0 ? [body] : [];
}

export function parsePdfSummary(raw: string): PdfPageSummary[] {
  const lines: string[] = raw.split('\n');
  const pages: PdfPageSummary[] = [];
  let current: PdfPageSummary | undefined = undefined;
  for (let i = 0; i < lines.length; i++) {
    const line: string = lines[i].trim();
    if (line.length === 0) {
      continue;
    }
    if (isPageMarker(line)) {
      const page: PdfPageSummary = new PdfPageSummary();
      page.index = pages.length + 1;
      const bodyLines: string[] = splitPageMarkerBody(line);
      if (bodyLines.length > 0) {
        const colonAt: number = firstColonIndex(line);
        page.title = colonAt > 0 ? line.substring(0, colonAt).trim() : line;
        for (let b = 0; b < bodyLines.length; b++) {
          page.lines.push(bodyLines[b]);
        }
      } else {
        page.title = line;
      }
      pages.push(page);
      current = page;
      continue;
    }
    if (current === undefined) {
      const page: PdfPageSummary = new PdfPageSummary();
      page.index = 1;
      page.title = '文档摘要';
      pages.push(page);
      current = page;
    }
    current.lines.push(line);
  }
  return pages;
}

function extractImageDimensions(raw: string): string {
  const normalized: string = raw.toLowerCase().split('×').join('x');
  let digitsStart: number = -1;
  for (let i = 0; i < normalized.length; i++) {
    const ch: string = normalized.charAt(i);
    if (isAsciiDigit(ch)) {
      if (digitsStart < 0) {
        digitsStart = i;
      }
      continue;
    }
    if (digitsStart >= 0 && ch === 'x') {
      let end: number = i + 1;
      while (end < normalized.length && isAsciiDigit(normalized.charAt(end))) {
        end += 1;
      }
      if (end > i + 1 && i - digitsStart >= 2) {
        return `${normalized.substring(digitsStart, i)} × ${normalized.substring(i + 1, end)}`;
      }
    }
    digitsStart = -1;
  }
  return '';
}

export function buildPreviewDocument(
  path: string,
  content: string,
  mime: string,
  languageId: string,
  sizeBytes: number,
  truncated: boolean,
  isBinary: boolean,
  etag: string
): PreviewDocument {
  const doc: PreviewDocument = new PreviewDocument();
  doc.path = path;
  doc.name = nameOfPath(path);
  doc.mime = mime;
  doc.languageId = languageId;
  doc.content = content;
  doc.sizeBytes = sizeBytes > 0 ? sizeBytes : content.length;
  doc.truncated = truncated;
  doc.isBinary = isBinary;
  doc.etag = etag;
  doc.lineCount = content.length === 0 ? 0 : content.split('\n').length;
  const info: WorkspaceFormatInfo = resolveWorkspaceFileFormat(path, mime, isBinary);
  doc.format = info.format;
  doc.formatLabel = info.label;

  if (doc.format === 'code') {
    doc.codeLines = buildCodeLines(content, languageId, 600);
  } else if (doc.format === 'json') {
    doc.codeLines = buildJsonLines(content, 600);
  } else if (doc.format === 'html') {
    doc.htmlSummary = summarizeHtml(content);
    doc.codeLines = buildCodeLines(content, 'html', 600);
  } else if (doc.format === 'markdown') {
    doc.markdownBlocks = parseMarkdownBlocks(content);
  } else if (doc.format === 'csv') {
    doc.csv = parseCsv(content);
  } else if (doc.format === 'pdf') {
    doc.pdfPages = parsePdfSummary(content);
    doc.codeLines = buildCodeLines(content, 'text', 600);
  } else if (doc.format === 'image') {
    doc.imageDimensions = extractImageDimensions(content);
  } else if (doc.format === 'text') {
    doc.codeLines = buildCodeLines(content, 'text', 600);
  }
  return doc;
}

function isDiffSectionBoundary(line: string): boolean {
  if (line.startsWith('diff --git ')) {
    return true;
  }
  if (line.startsWith('--- a/') || line.startsWith('--- /dev/null')) {
    return true;
  }
  if (line.startsWith('+++ b/') || line.startsWith('+++ /dev/null')) {
    return true;
  }
  return false;
}

function splitDiffContentLines(content: string): string[] {
  if (content.length === 0) {
    return [];
  }
  const lines: string[] = content.split('\n');
  if (lines[lines.length - 1].length === 0) {
    lines.pop();
  }
  return lines;
}

export function parseUnifiedDiff(raw: string, path: string): ParsedDiff {
  const parsed: ParsedDiff = new ParsedDiff();
  parsed.path = path;
  const lines: string[] = splitDiffContentLines(raw);
  const header: string[] = [];
  let current: DiffHunk | undefined = undefined;
  let oldLine: number = 0;
  let newLine: number = 0;

  for (let i = 0; i < lines.length; i++) {
    const line: string = lines[i];
    if (line.startsWith('@@')) {
      const hunk: DiffHunk = new DiffHunk();
      hunk.key = `${path}#${parsed.hunks.length}`;
      hunk.header = line;
      const oldRange: number = parseHunkRange(line, '-');
      const newRange: number = parseHunkRange(line, '+');
      hunk.oldStart = oldRange;
      hunk.newStart = newRange;
      oldLine = oldRange;
      newLine = newRange;
      parsed.hunks.push(hunk);
      current = hunk;
      continue;
    }
    if (current === undefined) {
      if (line.trim().length > 0) {
        header.push(line);
      }
      continue;
    }
    if (isDiffSectionBoundary(line)) {
      current = undefined;
      if (line.trim().length > 0) {
        header.push(line);
      }
      continue;
    }
    const diffLine: DiffLine = new DiffLine();
    if (line.startsWith('+')) {
      diffLine.kind = 'add';
      diffLine.newLineNumber = `${newLine}`;
      diffLine.text = line.substring(1);
      newLine += 1;
      current.additions += 1;
      parsed.additions += 1;
    } else if (line.startsWith('-')) {
      diffLine.kind = 'remove';
      diffLine.oldLineNumber = `${oldLine}`;
      diffLine.text = line.substring(1);
      oldLine += 1;
      current.deletions += 1;
      parsed.deletions += 1;
    } else if (line.startsWith('\\')) {
      diffLine.kind = 'meta';
      diffLine.text = line;
    } else {
      diffLine.kind = 'context';
      diffLine.oldLineNumber = `${oldLine}`;
      diffLine.newLineNumber = `${newLine}`;
      diffLine.text = line.startsWith(' ') ? line.substring(1) : line;
      oldLine += 1;
      newLine += 1;
    }
    current.lines.push(diffLine);
  }
  parsed.fileHeader = header.join('\n');
  parsed.isBinaryNotice = raw.indexOf('Binary files') >= 0;
  parsed.isEmpty = parsed.hunks.length === 0;
  return parsed;
}

function parseHunkRange(header: string, marker: string): number {
  const index: number = header.indexOf(marker);
  if (index < 0) {
    return 0;
  }
  const start: number = index + 1;
  let end: number = start;
  while (end < header.length && isAsciiDigit(header.charAt(end))) {
    end += 1;
  }
  if (end === start) {
    return 0;
  }
  let value: number = 0;
  for (let i = start; i < end; i++) {
    value = value * 10 + (header.charCodeAt(i) - 48);
  }
  return value;
}

const TURN_DIFF_MAX_LINES: number = 600;

export class TurnDiffResult {
  diff: string = '';
  notice: string = '';
  isEmpty: boolean = true;
}

// 本轮 Turn Diff 没有服务端 diff 文本，只提供 before/after 内容，
// 这里用 LCS 在客户端合成标准 unified diff，直接复用 Hunk 解析器。
// 二进制、超大文件与前后一致三种情况返回明确说明，不再静默给出空 diff。
export function buildTurnDiffResult(
  path: string,
  before: string,
  after: string,
  beforeBinary: boolean,
  afterBinary: boolean,
  oversize: boolean
): TurnDiffResult {
  const result: TurnDiffResult = new TurnDiffResult();
  if (beforeBinary || afterBinary) {
    result.notice = '该文件在本轮为二进制改动，无法按文本 Hunk 展开。';
    return result;
  }
  if (oversize) {
    result.notice = '该文件本轮改动体积过大，服务端已标记 oversize，逐行对比已跳过。';
    return result;
  }

  const beforeLines: string[] = splitDiffContentLines(before);
  const afterLines: string[] = splitDiffContentLines(after);
  const rowCount: number = beforeLines.length;
  const colCount: number = afterLines.length;

  if (before === after && before.length > 0) {
    result.notice = '该文件本轮前后内容一致，仅可能发生元数据或权限变化。';
    return result;
  }
  if (rowCount > TURN_DIFF_MAX_LINES || colCount > TURN_DIFF_MAX_LINES) {
    result.notice = `该文件超过 ${TURN_DIFF_MAX_LINES} 行（前 ${rowCount} 行 / 后 ${colCount} 行），已跳过逐行对比。`;
    return result;
  }
  if (rowCount === 0 && colCount === 0) {
    result.notice = '该文件本轮内容为空，没有可展示的文本差异。';
    return result;
  }

  const dp: number[][] = [];
  for (let i = 0; i <= rowCount; i++) {
    const row: number[] = [];
    for (let j = 0; j <= colCount; j++) {
      row.push(0);
    }
    dp.push(row);
  }
  for (let i = rowCount - 1; i >= 0; i--) {
    for (let j = colCount - 1; j >= 0; j--) {
      if (beforeLines[i] === afterLines[j]) {
        dp[i][j] = dp[i + 1][j + 1] + 1;
      } else {
        dp[i][j] = Math.max(dp[i + 1][j], dp[i][j + 1]);
      }
    }
  }

  const body: string[] = [];
  let i: number = 0;
  let j: number = 0;
  while (i < rowCount && j < colCount) {
    if (beforeLines[i] === afterLines[j]) {
      body.push(` ${beforeLines[i]}`);
      i += 1;
      j += 1;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      body.push(`-${beforeLines[i]}`);
      i += 1;
    } else {
      body.push(`+${afterLines[j]}`);
      j += 1;
    }
  }
  while (i < rowCount) {
    body.push(`-${beforeLines[i]}`);
    i += 1;
  }
  while (j < colCount) {
    body.push(`+${afterLines[j]}`);
    j += 1;
  }
  if (body.length === 0) {
    result.notice = '该文件本轮前后内容一致，没有可展示的文本差异。';
    return result;
  }

  const header: string[] = [
    `diff --git a/${path} b/${path}`,
    `--- a/${path}`,
    `+++ b/${path}`,
    `@@ -1,${rowCount} +1,${colCount} @@`
  ];
  result.diff = `${header.join('\n')}\n${body.join('\n')}\n`;
  result.isEmpty = false;
  return result;
}

export function applyTaskNode(node: TaskNode, task: TaskState, nowMs: number): void {
  node.taskId = task.taskId;
  node.description = task.description.length > 0 ? task.description : `任务 ${task.taskId}`;
  node.command = task.command;
  node.agentId = task.agentId;
  node.childAgentId = task.childAgentId;
  node.model = task.model;
  node.thinking = task.thinking;
  node.resultSummary = task.resultSummary;
  node.error = task.error;
  node.outputText = task.outputText;
  node.detached = task.detached;
  node.isRunning = task.status === 'running';
  node.isSubagent = task.kind === 'subagent';
  node.kindLabel = task.kind === 'subagent' ? '子代理' : (task.kind === 'shell' ? '命令' : '任务');
  node.durationLabel = formatDurationLabel(task.startedAt, task.endedAt, nowMs);

  node.statusLabel = task.status === 'running'
    ? (task.kind === 'subagent' && task.phase === 'suspended' ? '挂起' : '运行中')
    : taskOutcomeLabel(task.outcome);
  node.statusTone = task.status === 'running' ? 'amber' : taskOutcomeTone(task.outcome);
}

export function taskOutcomeLabel(outcome?: TaskOutcome | 'interrupted'): string {
  switch (outcome) {
    case 'completed': return '已完成';
    case 'failed': return '失败';
    case 'timed_out': return '已超时';
    case 'killed': return '已停止';
    case 'lost': return '已失联';
    case 'interrupted': return '已中断';
    default: return '已结束';
  }
}

export function taskOutcomeTone(outcome?: TaskOutcome | 'interrupted'): WorkspaceTone {
  switch (outcome) {
    case 'completed': return 'green';
    case 'timed_out': return 'amber';
    case 'failed':
    case 'lost': return 'red';
    default: return 'neutral';
  }
}

// 复用既有 TaskNode 实例并原地写回字段，配合 @ObservedV2 让状态/时长/转后台即时反映。
export function syncTaskNodes(existing: TaskNode[], tasks: TaskState[], nowMs: number): TaskNode[] {
  const byId: Map<string, TaskNode> = new Map<string, TaskNode>();
  for (let i = 0; i < existing.length; i++) {
    byId.set(existing[i].taskId, existing[i]);
  }
  const merged: TaskNode[] = [];
  for (let i = 0; i < tasks.length; i++) {
    const task: TaskState = tasks[i];
    const known: TaskNode | undefined = byId.get(task.taskId);
    const node: TaskNode = known === undefined ? new TaskNode() : known;
    applyTaskNode(node, task, nowMs);
    merged.push(node);
  }
  return merged;
}

export function buildTaskNodes(tasks: TaskState[], nowMs: number): TaskNode[] {
  return syncTaskNodes([], tasks, nowMs);
}

export function runningTaskCount(nodes: TaskNode[]): number {
  let count: number = 0;
  for (let i = 0; i < nodes.length; i++) {
    if (nodes[i].isRunning) {
      count += 1;
    }
  }
  return count;
}

export function applyTaskOutputFrame(signals: WorkspaceLiveSignals, frame: WsTaskOutputFrame): void {
  signals.outputTaskId = frame.taskId;
  signals.outputAgentId = frame.agentId;
  signals.taskOutputSeq += 1;
}

export function applyTaskListFrame(signals: WorkspaceLiveSignals, _frame: WsTaskListFrame): void {
  signals.taskListSeq += 1;
}

export function resolveToneColor(tone: WorkspaceTone, palette: KimiColorPalette): string {
  switch (tone) {
    case 'blue':
      return palette.accentBlue;
    case 'green':
      return palette.successGreen;
    case 'amber':
      return palette.warningAmber;
    case 'red':
      return palette.dangerRed;
    default:
      return palette.textSecondary;
  }
}

export function resolveToneSoftColor(tone: WorkspaceTone, palette: KimiColorPalette): string {
  switch (tone) {
    case 'blue':
      return palette.accentBlueSoft;
    case 'green':
      return palette.successGreenSoft;
    case 'amber':
      return palette.warningAmberSoft;
    case 'red':
      return palette.dangerRedSoft;
    default:
      return palette.surfaceSubtle;
  }
}
