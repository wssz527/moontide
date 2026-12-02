import { GoalControlAction, PermissionMode, TurnOutcome } from './ProtocolEnvelope';

export type WorkspaceKind = 'managed' | 'implicit';

export type SessionActivity = 'idle' | 'turn' | 'background';

export type PendingInteractionKind = 'none' | 'approval' | 'question';

export type SessionPullRequestState = 'open' | 'closed' | 'merged' | 'draft';

export type SessionListSort = 'updated_at_desc' | 'updated_at_asc' | 'created_at_desc';

export type SessionListView = 'flat' | 'by_workspace';

export type SessionArchivedFilter = 'false' | 'true' | 'all';

export type SessionEnvironmentType = 'local' | 'ssh' | 'docker' | 'command';

export type SessionEnvironmentStatus = 'pending' | 'connecting' | 'ready' | 'disconnected' | 'disposed';

export type SessionWarningSeverity = 'info' | 'warning' | 'error';

export type SshHostStatus = 'pending' | 'connecting' | 'ready' | 'disconnected';

@ObservedV2
export class WorkspaceItem {
  @Trace id: string = '';
  @Trace root: string = '';
  @Trace name: string = '';
  @Trace kind: WorkspaceKind = 'managed';
  @Trace additionalDirs: string[] = [];
  @Trace createdAt: string = '';
  @Trace lastOpenedAt: string = '';
  @Trace sessionCount: number = 0;
  @Trace hostId: string = '';
  @Trace trusted: boolean = false;
}

export interface RegisterWorkspaceRequest {
  root: string;
  name?: string;
  additionalDirs?: string[];
  idempotencyKey?: string;
}

export interface UpdateWorkspaceRequest {
  name?: string;
  additionalDirs?: string[];
}

export interface SessionPullRequestSummary {
  number: number;
  state: SessionPullRequestState;
  url: string;
}

export interface SessionGitSummary {
  branch?: string;
  pullRequest?: SessionPullRequestSummary;
}

@ObservedV2
export class SessionSummary {
  @Trace id: string = '';
  @Trace workspaceId: string = '';
  @Trace cwd: string = '';
  @Trace title: string = '';
  @Trace createdAt: string = '';
  @Trace updatedAt: string = '';
  @Trace activity: SessionActivity = 'idle';
  @Trace pendingInteraction: PendingInteractionKind = 'none';
  activityReported?: boolean;
  pendingInteractionReported?: boolean;
  @Trace lastTurnOutcome?: TurnOutcome;
  @Trace archived: boolean = false;
  @Trace archivedAt: string = '';
  @Trace lastPrompt: string = '';
  @Trace metadataRawJson: string = '';
  @Trace git?: SessionGitSummary;
  @Trace hostId: string = '';
}

export interface SessionWorkspaceGroup {
  workspaceId: string;
  sessions: SessionSummary[];
  total: number;
}

export interface UnavailableHostEntry {
  hostId: string;
  name?: string;
  error?: string;
}

export interface SessionListQuery {
  workspaceId?: string;
  workspaceIds?: string[];
  archived?: SessionArchivedFilter;
  hasPrompt?: boolean;
  busy?: boolean;
  activity?: SessionActivity[];
  updatedAfter?: string;
  updatedBefore?: string;
  sort?: SessionListSort;
  view?: SessionListView;
  groupPageSize?: number;
  includeGit?: boolean;
  pageSize?: number;
  pageToken?: string;
  page?: number;
  beforeId?: string;
  afterId?: string;
  includeArchive?: boolean;
  excludeEmpty?: boolean;
  archivedOnly?: boolean;
  includeHosts?: boolean;
}

export function withSessionListPageToken(query: SessionListQuery, pageToken: string): SessionListQuery {
  return {
    workspaceId: query.workspaceId,
    workspaceIds: query.workspaceIds,
    archived: query.archived,
    hasPrompt: query.hasPrompt,
    busy: query.busy,
    activity: query.activity,
    updatedAfter: query.updatedAfter,
    updatedBefore: query.updatedBefore,
    sort: query.sort,
    view: query.view,
    groupPageSize: query.groupPageSize,
    includeGit: query.includeGit,
    pageSize: query.pageSize,
    pageToken: pageToken,
    page: query.page,
    beforeId: query.beforeId,
    afterId: query.afterId,
    includeArchive: query.includeArchive,
    excludeEmpty: query.excludeEmpty,
    archivedOnly: query.archivedOnly,
    includeHosts: query.includeHosts
  };
}

export interface SessionListResponse {
  items: SessionSummary[];
  groups: SessionWorkspaceGroup[];
  total: number;
  hasMore: boolean;
  nextPageToken?: string;
  unavailableHosts: UnavailableHostEntry[];
}

export interface SessionAgentConfigPatch {
  model?: string;
  thinking?: string;
  permissionMode?: PermissionMode;
  planMode?: boolean;
  swarmMode?: boolean;
  towerMode?: boolean;
  towerBase?: string;
  goalObjective?: string;
  goalControl?: GoalControlAction;
}

export interface SessionCreateAgentConfig extends SessionAgentConfigPatch {
  profile?: string;
}

export interface CreateSessionRequest {
  title?: string;
  cwd?: string;
  workspaceId?: string;
  metadataRawJson?: string;
  agentConfig?: SessionCreateAgentConfig;
  environmentId?: string;
  environmentCwd?: string;
}

// Protocol 2.7.2 `POST /sessions/{id}/profile` accepts only title, metadata and agent_config.
// Working directories live in `metadata.cwd` and are carried here as metadataRawJson.
export interface UpdateSessionProfileRequest {
  title?: string;
  metadataRawJson?: string;
  agentConfig?: SessionAgentConfigPatch;
}

export interface GenerateTitleRequest {
  force?: boolean;
  source?: 'user_prompts' | 'first_turn' | 'digest';
}

export interface CancelSessionRequest {
  agentId?: string;
  includeBackground?: boolean;
}

export interface ForkSessionRequest {
  title?: string;
  metadataRawJson?: string;
  turnIndex?: number;
}

export interface CompactSessionRequest {
  instruction?: string;
}

export interface UndoTurnRequest {
  turnId: string;
  agentId?: string;
}

export interface RatingAppearance {
  id: string;
  survey: 'session' | 'long_context';
}

export type RatingResponse = 'bad' | 'fine' | 'good' | 'dismissed';
export type RatingEvent = 'shown' | 'abandon' | RatingResponse;

export interface UndoTurnResult {
  removedTurnIds: string[];
}

export interface BatchSessionItemResult {
  id: string;
  ok: boolean;
  error?: string;
}

export interface BatchSessionActionResult {
  results: BatchSessionItemResult[];
  succeeded: number;
  failed: number;
}

export interface SessionWarning {
  code: string;
  message: string;
  severity: SessionWarningSeverity;
}

export interface SessionEnvironmentBinding {
  workspaceId: string;
  environmentId: string;
  cwd?: string;
}

export interface SessionEnvironmentInfo {
  environmentId: string;
  type: SessionEnvironmentType;
  status: SessionEnvironmentStatus;
  connectError?: string;
}

export type GlobalSearchMode = 'terms' | 'literal';
export type GlobalSearchOp = 'AND' | 'OR';
export type GlobalSearchRole = 'user' | 'assistant' | 'title';
export type GlobalSearchSort = 'score' | 'time_desc' | 'time_asc';
export type GlobalSearchIncompleteReason = 'candidate_cap' | 'postings_budget' | 'deadline';
export type SearchIndexLifecycle = 'building' | 'ready' | 'readonly';

export interface GlobalSearchContainer {
  sessionId?: string;
  agentId?: string;
}

export interface GlobalSearchRequest {
  query: string;
  mode?: GlobalSearchMode;
  op?: GlobalSearchOp;
  container?: GlobalSearchContainer;
  role?: GlobalSearchRole;
  startTime?: number;
  endTime?: number;
  sort?: GlobalSearchSort;
  pageSize?: number;
  pageToken?: string;
}

export interface GlobalSearchHit {
  sessionId: string;
  workspaceId: string;
  sessionTitle: string;
  agentId: string;
  role: GlobalSearchRole;
  snippet: string;
  time: number;
  turn?: number;
  stepId?: string;
  score: number;
}

export interface GlobalSearchIndexState {
  state: SearchIndexLifecycle;
  indexedSessions: number;
  totalSessions: number;
  documents: number;
  stale?: boolean;
  degraded?: string;
}

export interface GlobalSearchResponse {
  items: GlobalSearchHit[];
  hasMore: boolean;
  pageToken?: string;
  incomplete?: GlobalSearchIncompleteReason;
  indexState: GlobalSearchIndexState;
}

@ObservedV2
export class SshHostItem {
  @Trace id: string = '';
  @Trace host: string = '';
  @Trace identityFile: string = '';
  @Trace remoteBin: string = '';
  @Trace name: string = '';
  @Trace enabled: boolean = true;
  @Trace status: SshHostStatus = 'pending';
  @Trace remoteVersion: string = '';
  @Trace connectError: string = '';
  @Trace connectFailure: string = '';
}

export interface SaveSshHostRequest {
  host: string;
  name?: string;
  enabled?: boolean;
  identityFile?: string;
  remoteBin?: string;
}

export interface SshConfigAlias {
  alias: string;
  hostName?: string;
  user?: string;
  port?: number;
}

export interface LocalSshConfigResponse {
  configPath: string;
  exists: boolean;
  hosts: SshConfigAlias[];
}

export interface SshHostTestResult {
  connected: boolean;
  remoteVersion?: string;
  connectError?: string;
  connectFailure?: string;
}
