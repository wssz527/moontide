import { GitFileStatus } from './ProtocolEnvelope';

export type FsEntryKind = 'file' | 'directory' | 'symlink';

export type FsSortOrder = 'type_first' | 'name_asc' | 'name_desc' | 'mtime_desc' | 'size_desc';

export type FsReadEncoding = 'auto' | 'utf-8' | 'base64';

export type GitPullRequestState = 'open' | 'merged' | 'closed' | 'draft';

export type TurnFileChangeStatus = 'added' | 'modified' | 'deleted';

export type TurnFileHistoryPhase = 'before' | 'after';

export type TerminalMode = 'task_stream' | 'interactive_pty';

export type BrowserViewportPreset = 'mobile' | 'desktop';

export interface FsEntry {
  path: string;
  name: string;
  kind: FsEntryKind;
  size?: number;
  modifiedAt: string;
  etag?: string;
  mime?: string;
  languageId?: string;
  isBinary?: boolean;
  isDirectory?: boolean;
  isSymlinkTo?: string;
  gitStatus?: GitFileStatus;
  childCount?: number;
}

export interface FsListRequest {
  path?: string;
  depth?: number;
  limit?: number;
  showHidden?: boolean;
  followGitignore?: boolean;
  excludeGlobs?: string[];
  allowIgnoredGlobs?: string[];
  allowExternalSymlinks?: boolean;
  sort?: FsSortOrder;
  includeGitStatus?: boolean;
}

export interface FsListResponse {
  items: FsEntry[];
  childrenByPath?: Record<string, FsEntry[]>;
  truncated: boolean;
}

export interface FsReadRequest {
  path: string;
  offset?: number;
  length?: number;
  encoding?: FsReadEncoding;
  allowExternalSymlinks?: boolean;
}

export interface FsReadResponse {
  path: string;
  content: string;
  encoding: 'utf-8' | 'base64';
  size: number;
  truncated: boolean;
  etag: string;
  mime: string;
  languageId?: string;
  lineCount?: number;
  isBinary: boolean;
}

export interface FsSearchRequest {
  query: string;
  limit?: number;
  includeGlobs?: string[];
  excludeGlobs?: string[];
  followGitignore?: boolean;
}

export interface FsSuggestRequest extends FsSearchRequest {
  showHidden?: boolean;
}

export interface FsSearchHit {
  path: string;
  name: string;
  kind: FsEntryKind;
  score: number;
  matchPositions: number[];
}

export interface FsSearchResponse {
  items: FsSearchHit[];
  truncated: boolean;
}

export interface FsGrepRequest {
  pattern: string;
  regex?: boolean;
  caseSensitive?: boolean;
  includeGlobs?: string[];
  excludeGlobs?: string[];
  followGitignore?: boolean;
  maxFiles?: number;
  maxMatchesPerFile?: number;
  maxTotalMatches?: number;
  contextLines?: number;
}

export interface FsGrepLineMatch {
  line: number;
  col: number;
  text: string;
  before: string[];
  after: string[];
}

export interface FsGrepFileResult {
  path: string;
  matches: FsGrepLineMatch[];
}

export interface FsGrepResponse {
  files: FsGrepFileResult[];
  filesScanned: number;
  truncated: boolean;
  elapsedMs: number;
}

export interface HostBrowseEntry {
  name: string;
  path: string;
  isDir: boolean;
}

export interface HostBrowseResult {
  path: string;
  parent: string;
  entries: HostBrowseEntry[];
}

export interface HostHomeResult {
  home: string;
  recentRoots: string[];
}

export interface UploadedFileMeta {
  id: string;
  name: string;
  mediaType: string;
  size: number;
  createdAt: string;
  expiresAt?: string;
}

export interface GitPullRequestInfo {
  number: number;
  state: GitPullRequestState;
  url: string;
}

export interface GitStatusRequest {
  root?: string;
  paths?: string[];
  includePullRequest?: boolean;
}

export interface GitStatusResponse {
  branch: string;
  ahead: number;
  behind: number;
  entries: Record<string, GitFileStatus>;
  additions: number;
  deletions: number;
  pullRequest?: GitPullRequestInfo;
}

export interface FileDiffRequest {
  path: string;
  root?: string;
}

export interface FileDiffResponse {
  path: string;
  diff: string;
  truncated: boolean;
}

export interface TurnFileHistoryChange {
  path: string;
  status: TurnFileChangeStatus;
  additions: number;
  deletions: number;
  binary?: boolean;
  oversize?: boolean;
}

export interface TurnFileHistoryChangesResponse {
  changes: TurnFileHistoryChange[];
  recorded: boolean;
}

export interface TurnFileHistoryContent {
  version: number;
  content?: string;
  binary?: boolean;
}

export interface TerminalSessionSnapshot {
  mode: TerminalMode;
  activeTaskId: string;
  activeCommand: string;
  isRunning: boolean;
  outputText: string;
  outputOffset: number;
}

export interface BrowserElementAnnotation {
  id: string;
  selector: string;
  tagName: string;
  label: string;
  note: string;
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface BrowserHistoryItem {
  url: string;
  title: string;
  visitedAt: string;
}

export interface BrowserDownloadItem {
  id: string;
  fileName: string;
  url: string;
  sizeBytes: number;
  status: 'in_progress' | 'completed' | 'failed';
  completedAt?: string;
}

@ObservedV2
export class BrowserTabState {
  @Trace url: string = '';
  @Trace title: string = '';
  @Trace isLoading: boolean = false;
  @Trace canGoBack: boolean = false;
  @Trace canGoForward: boolean = false;
  @Trace viewport: BrowserViewportPreset = 'desktop';
  @Trace manualTakeover: boolean = false;
  @Trace annotations: BrowserElementAnnotation[] = [];
  @Trace history: BrowserHistoryItem[] = [];
  @Trace downloads: BrowserDownloadItem[] = [];
}
