import {
  ContextItemDetail, ContextItemsPage, ContextSummarySnapshot, ListContextItemsRequest
} from '../models/ContextInspectorModels';
import {
  ConnectionHealthState,
  RelayRegion,
  RemoteApiError,
  RemoteErrorCode,
  RemoteTargetContext,
  RouteLayer
} from '../models/ProtocolEnvelope';
import {
  BuiltinCapabilityItem,
  DeviceListResponse,
  OAuthLoginCancelResult,
  OAuthLoginFlow,
  OAuthLoginStartRequest,
  OAuthLogoutResult,
  OAuthUsageResult,
  OAuthUserInfoResult,
  RealtimeChannelReadiness,
  RealtimeChannelState,
  RcDevice,
  RelayOAuthExchangeRequest,
  RelayUserProfile,
  RemoteControlTunnelStatus,
  ServerAuthSnapshot,
  ServerCapabilities,
  ServerMeta
} from '../models/AuthAndDeviceModels';
import {
  BatchSessionActionResult,
  CancelSessionRequest,
  CompactSessionRequest,
  CreateSessionRequest,
  ForkSessionRequest,
  GenerateTitleRequest,
  GlobalSearchRequest,
  GlobalSearchResponse,
  LocalSshConfigResponse,
  RegisterWorkspaceRequest,
  SaveSshHostRequest,
  SessionEnvironmentBinding,
  SessionEnvironmentInfo,
  SessionListQuery,
  SessionListResponse,
  RatingAppearance,
  RatingEvent,
  SessionSummary,
  SessionWarning,
  SshHostItem,
  SshHostTestResult,
  UndoTurnRequest,
  UndoTurnResult,
  UpdateSessionProfileRequest,
  UpdateWorkspaceRequest,
  withSessionListPageToken,
  SessionWorkspaceGroup,
  WorkspaceItem
} from '../models/WorkspaceAndSessionModels';
import {
  AgentRuntimeState,
  AgentTurnsPage,
  ConversationTurnState,
  filterSideChatVisibleTurns,
  PromptQueueItem,
  SessionPromptsSnapshot,
  SideChatBtwResponse,
  CancelPromptPredictionRequest,
  PredictPromptRequest,
  PredictPromptResponse,
  SteerPromptsResult,
  SubmitPromptRequest,
  ToolCallAgentRef
} from '../models/ConversationModels';
import {
  ApprovalDecisionRequest,
  InteractionRespondResult,
  InteractionState,
  QuestionAnswerRequest,
  SessionTasksSnapshot,
  TaskState
} from '../models/InteractionAndTaskModels';
import {
  BrowserElementAnnotation,
  BrowserTabState,
  BrowserViewportPreset,
  FileDiffRequest,
  FileDiffResponse,
  FsEntry,
  FsGrepRequest,
  FsGrepResponse,
  FsListRequest,
  FsListResponse,
  FsReadRequest,
  FsReadResponse,
  FsSearchRequest,
  FsSearchResponse,
  FsSuggestRequest,
  GitPullRequestInfo,
  GitStatusRequest,
  GitStatusResponse,
  HostBrowseResult,
  HostHomeResult,
  TurnFileHistoryChangesResponse,
  TurnFileHistoryContent,
  TurnFileHistoryPhase,
  UploadedFileMeta
} from '../models/WorkspacePanelModels';
import {
  ActivateSkillRequest,
  ActivateSkillResult,
  CatalogProviderItem,
  GlobalConfigPatch,
  GlobalConfigSnapshot,
  InstallPluginRequest,
  MarketplacePluginEntry,
  McpAuthBeginResult,
  McpAuthCancelRequest,
  McpAuthCompleteRequest,
  McpAuthStatusItem,
  McpInspectItem,
  McpInspectRequest,
  McpServerConfig,
  McpServerCreateRequest,
  McpServerEntry,
  McpServerLocator,
  McpServerTestRequest,
  McpServerTestResult,
  ModelAliasItem,
  ModelSwitchConfirmConfig,
  PluginActionKind,
  PluginItem,
  ProviderItem,
  ProviderRefreshResult,
  ProviderSaveRequest,
  SetDefaultModelResult,
  resolveThinkingSpec,
  SkillItem,
  ThinkingSpec,
  ToolItem
} from '../models/SettingsAndCatalogModels';
import { WsEventListener, WsResponseFrame, WsServerFrame, WsSessionGlobalEvent, WsTaskOutputFrame, WsTurnsFrame } from
  '../models/WsProtocolFrames';
import { getWorkspaceFocusStore, RemoteAccessState, WorkspaceFocusStore } from '../store/WorkspaceFocusStore';
import { IAuthCredentialProvider, InMemoryAuthCredentialProvider } from '../transport/AuthCredentialBridge';
import {
  asJsonMap,
  getBoolean,
  getList,
  getMap,
  getOptionalBoolean,
  getOptionalNumber,
  getOptionalString,
  getRaw,
  hasKey,
  getNumber,
  mergeJsonMaps,
  getString,
  getStringArray,
  JsonList,
  JsonMap,
  JsonRaw,
  parseJsonRaw,
  stringifyJson,
  stringifyMap,
  unwrapList
} from '../transport/JsonCodec';
import { EnvelopeOutcome, HttpVerb, isPreviewMediaMime, RcpClient, RcpFileRange, RcpHealthObserver, RcpRequestContext } from '../transport/RcpClient';
import { util } from '@kit.ArkTS';
import { RcSocketEngine, RcSocketStateObserver } from '../transport/RcSocketEngine';
import { QueryPair, RouteBuilder } from '../transport/RouteBuilder';
import { decodeContextItemDetail, decodeContextItemsPage, decodeContextSummary } from './LiveContextMappers';
import { retainTaskOutputTail, TASK_OUTPUT_TAIL_BYTES, trimTaskOutput, utf8ByteLength } from '../transport/TaskOutputCursor';
import { getRelayTargetStore, RelayTargetSelection } from '../store/RelayTargetStore';
import {
  ConnectionHealthListener,
  DataSourceMode,
  ExportSessionRequest,
  IRemoteDataSource,
  UpdateSessionProfileResult,
  UploadFilePayload
} from './IRemoteDataSource';
import { IMockScenarioController } from './MockDebugScenario';
import { DEMO_DEVICE_ID, DEMO_SLEEPING_DEVICE_ID } from './MockSeedData';
import {
  applyServerMetaToCapabilities,
  decodeBatchSessionActionResult,
  decodeBuiltinCapabilityItem,
  decodeFileDiffResponse,
  decodeFsGrepResponse,
  decodeFsListResponse,
  decodeFsReadResponse,
  decodeFsSearchResponse,
  decodeGitPullRequestInfo,
  decodeGitStatusResponse,
  decodeGlobalSearchResponse,
  decodeHostBrowseResult,
  decodeHostHomeResult,
  decodeLocalSshConfigResponse,
  decodeOAuthLoginCancelResult,
  decodeOAuthLoginFlow,
  decodeOAuthLogoutResult,
  decodeOAuthUsageResult,
  decodeOAuthUserInfoResult,
  decodeRcDevice,
  decodeRelayUserProfile,
  decodeRemoteControlTunnelStatus,
  decodeServerAuthSnapshot,
  decodeServerMeta,
  decodeSessionEnvironmentBinding,
  decodeSessionEnvironments,
  decodeSessionListResponse,
  decodeSessionSummary,
  decodeSessionWarnings,
  decodeSshHostItem,
  decodeSshHostTestResult,
  decodeTurnFileHistoryChanges,
  decodeTurnFileHistoryContent,
  decodeUploadedFileMeta,
  decodeWorkspaceItem
} from './LiveAuthAndWorkspaceMappers';
import {
  applyLegacySessionStatus,
  applyLegacyTranscriptRuntime,
  decodeActivateSkillResult,
  mergeAgentProfile,
  decodeAgentTurnsPage,
  decodeLegacyTranscriptPage,
  decodeLegacyTranscriptTasks,
  decodeCatalogProviderItem,
  decodeGlobalConfigSnapshot,
  decodeInteractionRespondResult,
  decodeInteractionState,
  decodeListField,
  decodeMarketplacePluginEntry,
  decodeMcpAuthBeginResult,
  decodeMcpAuthStatusItem,
  decodeMcpInspectItem,
  decodeMcpServerEntry,
  decodeMcpServerTestResult,
  decodeModelAliasItem,
  decodeModelSwitchConfirmConfig,
  decodePluginItem,
  decodePromptQueueItem,
  decodeProviderItem,
  decodeProviderRefreshResult,
  decodeSessionPromptsSnapshot,
  decodeSetDefaultModelResult,
  decodeSkillItem,
  decodeTaskState,
  decodeToolItem,
  extractSubagentTasksFromItem,
  extractSubagentTasksFromTurns,
  mergeSessionTaskLists
} from './LiveConversationMappers';
import {
  buildLegacySessionListQuery,
  buildSessionListQuery,
  encodeApprovalDecisionRequest,
  encodeCreateSessionRequest,
  encodeFsGrepRequest,
  encodeFsListRequest,
  encodeFsReadRequest,
  encodeFsSearchRequest,
  encodeFsSuggestRequest,
  encodeGlobalConfigPatch,
  encodeThinkingConfigPatch,
  encodeGlobalSearchRequest,
  encodeMcpServerConfig,
  encodeMcpServerLocator,
  encodeProviderSaveRequest,
  encodeQuestionAnswerRequest,
  encodeSaveSshHostRequest,
  encodeSubmitPromptRequest,
  encodeUpdateSessionProfileRequest
} from './LiveRequestEncoders';

function hasBinaryBytes(buf: ArrayBuffer): boolean {
  const sample: Uint8Array = new Uint8Array(buf, 0, Math.min(buf.byteLength, 4096));
  for (let i: number = 0; i < sample.byteLength; i++) {
    if (sample[i] === 0) {
      return true;
    }
  }
  return false;
}

function extractReportedFileSize(message: string): number {
  const match: RegExpExecArray | null = /(\d+) bytes >/i.exec(message);
  const size: number = Number(match?.[1]);
  return Number.isSafeInteger(size) ? size : 0;
}

const FILE_PREVIEW_BYTES: number = 512 * 1024;
const FS_READ_MAX_BYTES: number = 10 * 1024 * 1024;
const PROBE_BACKOFF_MS: number[] = [2000, 4000, 8000, 16000, 30000];
const TASK_OUTPUT_CACHE_LIMIT: number = 128;
const SESSION_EVENT_LIMIT: number = 512;
const SESSION_PAGE_CHAIN_LIMIT: number = 32;
const LEGACY_SESSION_CURSOR: string = 'legacy-session-v1:';

interface SessionRealtimeChanges {
  lifecycle?: WsSessionGlobalEvent;
  summary?: WsSessionGlobalEvent;
  title?: WsSessionGlobalEvent;
  lastPrompt?: WsSessionGlobalEvent;
  work?: WsSessionGlobalEvent;
}

function sessionTimestamp(value: string): number {
  return /^\d+$/.test(value) ? Number(value) : (Date.parse(value) || 0);
}

function eventTimestamp(event: WsSessionGlobalEvent): number {
  return sessionTimestamp(event.eventCreatedAt || event.session.updatedAt);
}

function newerSessionEvent(incoming: WsSessionGlobalEvent, previous?: WsSessionGlobalEvent): boolean {
  if (previous === undefined) {
    return true;
  }
  const incomingTime: number = eventTimestamp(incoming);
  const previousTime: number = eventTimestamp(previous);
  if (incomingTime > 0 && previousTime > 0 && incomingTime !== previousTime) {
    return incomingTime > previousTime;
  }
  const a: SessionSummary = incoming.session;
  const b: SessionSummary = previous.session;
  return incoming.change !== previous.change || incoming.updateKind !== previous.updateKind ||
    incoming.titleChanged !== previous.titleChanged || incoming.lastPromptChanged !== previous.lastPromptChanged ||
    a.title !== b.title || a.lastPrompt !== b.lastPrompt || a.workspaceId !== b.workspaceId || a.cwd !== b.cwd ||
    a.activity !== b.activity || a.pendingInteraction !== b.pendingInteraction || a.lastTurnOutcome !== b.lastTurnOutcome ||
    a.archived !== b.archived || a.updatedAt !== b.updatedAt || a.archivedAt !== b.archivedAt;
}

function eventCanUpdateSession(event: WsSessionGlobalEvent | undefined, snapshotTime: number): boolean {
  return event !== undefined && (eventTimestamp(event) === 0 || eventTimestamp(event) >= snapshotTime);
}

interface CachedTaskOutput {
  text: string;
  offset: number;
  hasGap: boolean;
}

interface LiveRealtimeChannel {
  engine: RcSocketEngine;
  state: RealtimeChannelState;
  reason: string;
  metaPending?: Promise<void>;
}

interface BoundBtwAgentHandle {
  readonly url: string;
  readonly mode: DataSourceMode;
  readonly region: RelayRegion;
  readonly accountId: string;
  readonly deviceId: string;
  readonly hostId: string;
  authorizeClose?: () => boolean;
  inFlight?: Promise<boolean>;
  result?: boolean;
}

class BtwCreateRequestContext implements RcpRequestContext {
  readonly mode: DataSourceMode;
  readonly region: RelayRegion;
  private readonly isOriginalFocus: () => boolean;

  constructor(mode: DataSourceMode, region: RelayRegion, isOriginalFocus: () => boolean) {
    this.mode = mode;
    this.region = region;
    this.isOriginalFocus = isOriginalFocus;
  }

  get suppressHealthSignals(): boolean {
    return !this.isOriginalFocus();
  }
}

class LiveHealthRelay implements RcpHealthObserver {
  private readonly onSignal: (state: ConnectionHealthState, reason?: string) => void;

  constructor(onSignal: (state: ConnectionHealthState, reason?: string) => void) {
    this.onSignal = onSignal;
  }

  onHttpHealthSignal(state: ConnectionHealthState, reason?: string): void {
    this.onSignal(state, reason);
  }
}

class LiveSocketRelay implements RcSocketStateObserver, WsEventListener {
  private readonly health: (state: ConnectionHealthState, reason?: string) => void;
  private readonly reconnect: () => void;
  private readonly rejected: (status: number) => void;
  private readonly resync: (sessionId: string, agentIds: string[]) => Promise<WsTurnsFrame[]>;
  private readonly frame: (frame: WsServerFrame, hostId?: string) => void;
  private readonly ready: (reconnected: boolean, hostId?: string) => void;
  private readonly taskListeningChanged: () => void;

  constructor(
    health: (state: ConnectionHealthState, reason?: string) => void,
    reconnect: () => void,
    rejected: (status: number) => void,
    resync: (sessionId: string, agentIds: string[]) => Promise<WsTurnsFrame[]>,
    frame: (frame: WsServerFrame, hostId?: string) => void,
    ready: (reconnected: boolean, hostId?: string) => void,
    taskListeningChanged: () => void
  ) {
    this.health = health;
    this.reconnect = reconnect;
    this.rejected = rejected;
    this.resync = resync;
    this.frame = frame;
    this.ready = ready;
    this.taskListeningChanged = taskListeningChanged;
  }

  onTaskListeningChanged(): void {
    this.taskListeningChanged();
  }

  onSocketHealthChanged(state: ConnectionHealthState, reason?: string): void {
    this.health(state, reason);
  }

  onSocketReconnected(): void {
    this.reconnect();
  }

  onSocketHandshakeRejected(status: number): void {
    this.rejected(status);
  }

  onLegacySessionResync(sessionId: string, agentIds: string[]): Promise<WsTurnsFrame[]> {
    return this.resync(sessionId, agentIds);
  }

  onFrame(frame: WsServerFrame, sourceHostId?: string): void {
    this.frame(frame, sourceHostId);
  }

  onConnectionReady(_generation: number, reconnected: boolean, sourceHostId?: string): void {
    this.ready(reconnected, sourceHostId);
  }
}

export class LiveRemoteDataSource implements IRemoteDataSource {
  private mode: DataSourceMode = 'live_relay';
  private region: RelayRegion = 'mainland-cn';
  private activeDeviceId: string = '';
  private targetRevision: number = 0;
  private selectionRevision: number = 0;
  private relaySignedOut: boolean = false;
  private relayAccountId: string | undefined = undefined;
  private activeHostId: string = '';
  private localBaseUrl: string = '';
  private cachedDevices: RcDevice[] = [];
  private cachedSshHosts: SshHostItem[] = [];
  private sshHostsKnown: boolean = false;
  private sshHostsRevision: number = 0;
  private lastMeta: ServerMeta | undefined = undefined;
  private readonly hostMeta: Map<string, ServerMeta> = new Map<string, ServerMeta>();
  private readonly openApi: Map<string, Promise<JsonMap | undefined>> = new Map<string, Promise<JsonMap | undefined>>();
  private readonly versionedRoutes: Map<string, Set<string>> = new Map<string, Set<string>>();
  private readonly legacyMcpHosts: Set<string> = new Set<string>();
  private readonly legacyHelloHints: Map<string, boolean> = new Map<string, boolean>();

  private readonly capabilities: ServerCapabilities = new ServerCapabilities();
  private connectionHealth: ConnectionHealthState = ConnectionHealthState.DISCONNECTED;
  private healthReason: string = '';
  private readonly healthListeners: ConnectionHealthListener[] = [];

  private credentials: IAuthCredentialProvider;
  private readonly rcpClient: RcpClient;
  private readonly realtimeChannels: Map<string, LiveRealtimeChannel> = new Map<string, LiveRealtimeChannel>();
  private readonly wsListeners: WsEventListener[] = [];
  private wsReadyGeneration: number = 0;

  private readonly unsupportedInteractions: Set<string> = new Set<string>();
  private readonly runtimeCache: Map<string, AgentRuntimeState> = new Map<string, AgentRuntimeState>();
  private readonly sessionCwds: Map<string, string> = new Map<string, string>();
  private readonly sessionEvents: Map<string, SessionRealtimeChanges> = new Map<string, SessionRealtimeChanges>();
  private readonly sessionPageChains: Map<string, Set<string>> = new Map<string, Set<string>>();
  private readonly realtimeSessionHosts: Map<string, string> = new Map<string, string>();
  private foregroundRecovery?: Promise<void>;
  private relayValidation?: Promise<void>;
  private readonly taskCache: Map<string, TaskState[]> = new Map<string, TaskState[]>();
  private readonly taskOutputCache: Map<string, CachedTaskOutput> = new Map<string, CachedTaskOutput>();
  private readonly discoveredTaskCache: Map<string, TaskState[]> = new Map<string, TaskState[]>();
  private readonly configUpdateQueues: Map<string, Promise<void>> = new Map<string, Promise<void>>();
  private readonly btwAgentHandles: Map<string, BoundBtwAgentHandle[]> = new Map<string, BoundBtwAgentHandle[]>();
  private readonly pendingBtwCloses: Set<BoundBtwAgentHandle> = new Set<BoundBtwAgentHandle>();

  private sleepProbeTimer: number = -1;
  private sleepProbeAttempt: number = 0;

  constructor(credentials?: IAuthCredentialProvider) {
    this.credentials = credentials ?? new InMemoryAuthCredentialProvider();
    const healthBridge: LiveHealthRelay = new LiveHealthRelay(
      (state: ConnectionHealthState, reason?: string): void => {
        if (state === ConnectionHealthState.AUTH_EXPIRED && this.mode === 'live_relay') {
          const region: RelayRegion = this.region;
          const accountId: string | undefined = this.credentials.getRelayAccountId?.(region);
          this.markRelaySignedOut(reason ?? '');
          void this.credentials.clearRelayCookie(region, accountId).catch((): void => {});
        } else {
          this.transitionHealth(state, reason ?? '');
        }
      }
    );
    this.rcpClient = new RcpClient(this.credentials, healthBridge);
    this.capabilities.interactiveTerminal = 'unsupported_remote';
    this.capabilities.remoteBrowser = 'unsupported_remote';
    this.capabilities.taskOutputStream = 'available';
  }

  setCredentialProvider(credentials: IAuthCredentialProvider): void {
    this.credentials = credentials;
    this.rcpClient.setCredentialProvider(credentials);
    this.realtimeChannels.forEach((channel: LiveRealtimeChannel): void => {
      channel.engine.setCredentialProvider(credentials);
    });
  }

  getCredentialProvider(): IAuthCredentialProvider {
    return this.credentials;
  }

  configureMode(mode: DataSourceMode, region: RelayRegion, localBaseUrl: string = ''): void {
    const normalizedMode: DataSourceMode = mode === 'live_local' ? 'live_local' : 'live_relay';
    const origin: string = RouteBuilder.normalizeOrigin(localBaseUrl);
    const accountId: string | undefined = normalizedMode === 'live_relay' ? this.credentials.getRelayAccountId?.(region) : undefined;
    if (this.mode !== normalizedMode || this.region !== region || this.localBaseUrl !== origin ||
      (this.activeDeviceId.length > 0 && this.relayAccountId !== accountId)) {
      this.resetTarget();
    }
    this.mode = normalizedMode;
    this.region = region;
    this.localBaseUrl = origin;
    this.relayAccountId = accountId;
  }

  getAccessState(): RemoteAccessState {
    if (this.mode === 'live_relay' && (this.relaySignedOut || this.credentials.getRelayCookie(this.region).length === 0)) {
      return 'signed_out';
    }
    return this.activeDeviceId.length > 0 && this.isCurrentRelayAccount() ? 'target_selected' : 'select_device';
  }

  private isCurrentRelayAccount(): boolean {
    return this.mode !== 'live_relay' || this.relayAccountId === undefined ||
      this.relayAccountId === this.credentials.getRelayAccountId?.(this.region);
  }

  getAccountIdentity(): string {
    return this.mode === 'live_relay' ? this.credentials.getRelayAccountId?.(this.region) ?? '' : '';
  }

  rememberSessionSelection(deviceId: string, hostId: string, sessionId: string): void {
    const accountId: string = this.getAccountIdentity();
    if (this.mode !== 'live_relay' || !this.isCurrentRelayAccount() || deviceId !== this.activeDeviceId ||
      accountId.length === 0) {
      return;
    }
    const target: RelayTargetSelection = {
      accountId: accountId,
      region: this.region,
      deviceId: deviceId,
      hostId: hostId,
      sessionId: sessionId
    };
    getRelayTargetStore().rememberSelection(target);
  }

  getTargetRevision(): number {
    return this.targetRevision;
  }

  resetTarget(): void {
    this.selectionRevision += 1;
    this.targetRevision += 1;
    this.stopSleepProbe();
    this.disconnectSockets(true);
    this.activeDeviceId = '';
    this.activeHostId = '';
    this.relaySignedOut = false;
    this.relayAccountId = undefined;
    this.foregroundRecovery = undefined;
    this.relayValidation = undefined;
    this.clearDeviceCaches();
    this.cachedDevices = [];
    this.transitionHealth(ConnectionHealthState.DISCONNECTED, '');
  }

  markRelaySignedOut(reason: string): void {
    this.resetTarget();
    this.relaySignedOut = true;
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (!focus.isDemoMode) {
      focus.clearRemoteFocus('登录后选择会话');
    }
    this.transitionHealth(ConnectionHealthState.AUTH_EXPIRED, reason);
    if (!focus.isDemoMode) {
      focus.bumpScenarioEvent();
    }
  }

  private clearDeviceCaches(): void {
    this.cachedSshHosts = [];
    this.sshHostsKnown = false;
    this.sshHostsRevision += 1;
    this.realtimeSessionHosts.clear();
    this.runtimeCache.clear();
    this.unsupportedInteractions.clear();
    this.sessionCwds.clear();
    this.sessionEvents.clear();
    this.sessionPageChains.clear();
    this.taskCache.clear();
    this.taskOutputCache.clear();
    this.discoveredTaskCache.clear();
    this.lastMeta = undefined;
    this.hostMeta.clear();
    this.openApi.clear();
    this.versionedRoutes.clear();
    this.legacyMcpHosts.clear();
    this.legacyHelloHints.clear();
    applyServerMetaToCapabilities(this.capabilities, decodeServerMeta(undefined));
  }

  disconnectRealtime(): void {
    this.stopSleepProbe();
    this.disconnectSockets(false);
    this.transitionHealth(ConnectionHealthState.DISCONNECTED, '');
  }

  dispose(): void {
    this.stopSleepProbe();
    this.disconnectSockets(true);
    this.rcpClient.dispose();
  }

  private effectiveLocalBaseUrl(): string {
    return this.localBaseUrl;
  }

  private reqCtx(timeoutMs?: number, allowEmpty204?: boolean): RcpRequestContext {
    const revision: number = this.targetRevision;
    return {
      mode: this.mode,
      region: this.region,
      timeoutMs: timeoutMs,
      allowEmpty204: allowEmpty204,
      isCurrent: (): boolean => this.targetRevision === revision && this.isCurrentRelayAccount()
    };
  }

  resolveHostId(overrideHostId?: string): string {
    if (overrideHostId !== undefined) {
      return overrideHostId.trim();
    }
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (!focus.isDemoMode && focus.activeDeviceId === this.activeDeviceId) {
      return focus.activeHostId.trim();
    }
    return this.activeHostId;
  }

  private deviceUrl(apiPath: string, hostId?: string, query?: QueryPair[]): string {
    this.requireRelayLogin();
    const resolvedHost: string = this.resolveHostId(hostId);
    if (this.getAccessState() !== 'target_selected') {
      throw new RemoteApiError({
        message: '尚未选择远程电脑，请先在设备大厅选择目标设备。',
        bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
        recoverable: true
      });
    }
    if (this.mode === 'live_local' && this.effectiveLocalBaseUrl().length === 0) {
      throw new RemoteApiError({
        message: '未配置本地服务地址，请先输入或扫码配对。',
        bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
        recoverable: true
      });
    }
    return RouteBuilder.buildDeviceRestUrl(
      this.mode,
      this.region,
      this.activeDeviceId,
      apiPath,
      resolvedHost,
      this.effectiveLocalBaseUrl(),
      query
    );
  }

  private requireRelayLogin(): void {
    if (this.getAccessState() === 'signed_out') {
      throw new RemoteApiError({
        message: '请先登录中转账号。',
        bizCode: RemoteErrorCode.UNAUTHORIZED,
        recoverable: false
      });
    }
  }

  private relayUrl(path: string, query?: QueryPair[]): string {
    if (path !== '/auth/exchange') {
      this.requireRelayLogin();
    }
    if (this.mode === 'live_local' && this.localBaseUrl.length === 0) {
      throw new RemoteApiError({ message: '请先配对本地服务。', recoverable: false });
    }
    return RouteBuilder.buildRelayUrl(
      this.mode,
      this.region,
      path,
      this.effectiveLocalBaseUrl(),
      query
    );
  }

  private cacheKey(sessionId: string, agentId: string, host: string = this.resolveHostId()): string {
    return `${encodeURIComponent(host)}|${encodeURIComponent(sessionId)}|${agentId.length > 0 ? agentId : 'main'}`;
  }

  private ensureRuntimeState(sessionId: string, agentId: string, host?: string): AgentRuntimeState {
    const normalizedAgent: string = agentId.length > 0 ? agentId : 'main';
    const key: string = this.cacheKey(sessionId, normalizedAgent, host);
    let state: AgentRuntimeState | undefined = this.runtimeCache.get(key);
    if (state === undefined) {
      state = new AgentRuntimeState();
      state.sessionId = sessionId;
      state.agentId = normalizedAgent;
      this.runtimeCache.set(key, state);
    }
    return state;
  }

  private bindSessionHost(sessionId: string, hostId: string): boolean {
    const previous: string | undefined = this.realtimeSessionHosts.get(sessionId);
    if (previous !== undefined) {
      return previous === hostId;
    }
    if (sessionId.length > 0) {
      this.realtimeSessionHosts.set(sessionId, hostId);
    }
    return sessionId.length > 0;
  }

  private sessionHostError(): RemoteApiError {
    return new RemoteApiError({
      message: '无法确认会话所属主机，请重新打开会话。',
      bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE,
      recoverable: false
    });
  }

  private async resolveSessionHost(sessionId: string, hostId?: string): Promise<string> {
    this.requireRelayLogin();
    if (sessionId.length === 0 || this.getAccessState() !== 'target_selected') {
      throw this.sessionHostError();
    }
    const known: string | undefined = this.realtimeSessionHosts.get(sessionId);
    const explicit: string | undefined = hostId?.trim();
    if (known !== undefined) {
      if (explicit !== undefined && explicit !== known) {
        throw this.sessionHostError();
      }
      return known;
    }
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const focusedHost: string | undefined = !focus.isDemoMode && focus.activeDeviceId === this.activeDeviceId &&
      focus.activeSessionId === sessionId ? focus.activeHostId.trim() : undefined;
    if (focusedHost !== undefined && explicit !== undefined && focusedHost !== explicit) {
      throw this.sessionHostError();
    }
    if (focusedHost !== undefined) {
      this.bindSessionHost(sessionId, focusedHost);
      return focusedHost;
    }
    const lookupHost: string = explicit ?? '';
    const summary: SessionSummary = await this.getSession(sessionId, lookupHost.length === 0, lookupHost);
    if (summary.id !== sessionId || (explicit !== undefined && summary.hostId !== explicit) ||
      !this.bindSessionHost(sessionId, summary.hostId)) {
      throw this.sessionHostError();
    }
    return summary.hostId;
  }

  private receiveSocketFrame(frame: WsServerFrame, hostId: string): void {
    if (frame.type !== 'session' && frame.type !== 'workspace' && frame.type !== 'event.host.changed' &&
      frame.type !== 'config' && frame.type !== 'invalidated' && frame.type !== 'event.capability.changed' &&
      frame.type !== 'response' && frame.type !== 'ping' && !this.bindSessionHost(frame.sessionId, hostId)) {
      return;
    }
    if (frame.type === 'session') {
      if (hostId.length > 0 && frame.session.hostId.length > 0 && frame.session.hostId !== hostId) {
        return;
      }
      const frameHostId: string = frame.session.hostId.trim() || hostId;
      if (frame.updateKind === 'work') {
        const previous: WsSessionGlobalEvent | undefined =
          this.sessionEvents.get(this.sessionIdentity(frameHostId, frame.session.id))?.work;
        if (previous !== undefined) {
          if (frame.session.activityReported === false) {
            frame.session.activity = previous.session.activity;
          }
          if (frame.session.pendingInteractionReported === false) {
            frame.session.pendingInteraction = previous.session.pendingInteraction;
          }
        }
      }
      if (hostId.length === 0 && frame.updateKind === 'work') {
        const bound: string | undefined = this.realtimeSessionHosts.get(frame.session.id);
        if (bound !== undefined && bound !== frameHostId) {
          return;
        }
      }
      frame.session.hostId = frameHostId;
      if (frame.session.id.length === 0 || !this.rememberSessionEvent(frame)) {
        return;
      }
      this.rememberSessionSummary(frame.session, frame.session.hostId);
    } else if (frame.type === 'workspace' && hostId.length > 0) {
      if (frame.workspace.hostId.length > 0 && frame.workspace.hostId !== hostId) {
        return;
      }
      frame.workspace.hostId = hostId;
    } else if (frame.type === 'event.host.changed' && hostId.length > 0) {
      return;
    }
    this.ingestWsFrame(frame, hostId);
    const listeners: WsEventListener[] = this.wsListeners.slice();
    for (let i: number = 0; i < listeners.length; i++) {
      try {
        listeners[i].onFrame(frame, hostId);
      } catch (_err) {
      }
    }
  }

  private ingestWsFrame(frame: WsServerFrame, hostId: string): void {
    switch (frame.type) {
      case 'interaction':
        this.rememberInteractionKind(frame.sessionId, hostId, frame.interaction);
        break;
      case 'agent': {
        const state: AgentRuntimeState = this.ensureRuntimeState(frame.sessionId, frame.agentId, hostId);
        if (frame.status !== undefined) {
          state.status = frame.status;
        }
        if (frame.compacting !== undefined) {
          state.compacting = frame.compacting;
        }
        if (frame.model !== undefined) {
          state.model = frame.model;
        }
        if (frame.thinking !== undefined) {
          state.thinking = frame.thinking;
        }
        if (frame.permissionMode !== undefined) {
          state.permissionMode = frame.permissionMode;
        }
        if (frame.planMode !== undefined) {
          state.planMode = frame.planMode;
        }
        if (frame.swarmMode !== undefined) {
          state.swarmMode = frame.swarmMode;
        }
        if (frame.towerMode !== undefined) {
          state.towerMode = frame.towerMode;
        }
        if (frame.contextTokens !== undefined) {
          state.contextTokens = frame.contextTokens;
        }
        if (frame.maxContextTokens !== undefined) {
          state.maxContextTokens = frame.maxContextTokens;
        }
        break;
      }
      case 'context': {
        const state: AgentRuntimeState = this.ensureRuntimeState(frame.sessionId, frame.agentId, hostId);
        state.contextTokens = frame.contextTokens;
        if (frame.maxContextTokens !== undefined) {
          state.maxContextTokens = frame.maxContextTokens;
        }
        break;
      }
      case 'goal': {
        const state: AgentRuntimeState = this.ensureRuntimeState(frame.sessionId, frame.agentId, hostId);
        state.goal = frame.goal;
        break;
      }
      case 'todo': {
        const state: AgentRuntimeState = this.ensureRuntimeState(frame.sessionId, frame.agentId, hostId);
        state.todos = frame.items.slice();
        break;
      }
      case 'task.list': {
        const key: string = this.cacheKey(frame.sessionId, frame.agentId, hostId);
        for (const task of frame.tasks) {
          this.mergeTaskLog(key, task);
        }
        this.taskCache.set(key, frame.tasks.slice());
        break;
      }
      case 'task': {
        const key: string = this.cacheKey(frame.sessionId, frame.agentId, hostId);
        this.upsertCachedTask(key, frame.task);
        if (frame.task.kind === 'subagent') {
          this.mergeDiscoveredTasks(key, [frame.task]);
        }
        break;
      }
      case 'turns': {
        if (frame.agentId === 'main' || frame.agentId.length === 0) {
          const key: string = this.cacheKey(frame.sessionId, 'main', hostId);
          this.mergeDiscoveredTasks(key, extractSubagentTasksFromTurns(frame.sessionId, frame.turns));
        }
        break;
      }
      case 'item.started':
      case 'item.ended': {
        if ((frame.agentId === 'main' || frame.agentId.length === 0) && frame.item.type === 'tool_call') {
          const key: string = this.cacheKey(frame.sessionId, 'main', hostId);
          this.mergeDiscoveredTasks(key, extractSubagentTasksFromItem(frame.sessionId, frame.item));
        }
        break;
      }
      case 'item.updated': {
        if ((frame.agentId === 'main' || frame.agentId.length === 0) &&
          frame.set.agentRefs !== undefined && frame.set.agentRefs.length > 0) {
          const key: string = this.cacheKey(frame.sessionId, 'main', hostId);
          const discovered: TaskState[] = [];
          for (let i: number = 0; i < frame.set.agentRefs.length; i++) {
            const ref: ToolCallAgentRef = frame.set.agentRefs[i];
            if (ref.agentId.length === 0) {
              continue;
            }
            const task: TaskState = new TaskState();
            task.sessionId = frame.sessionId;
            task.agentId = 'main';
            task.kind = 'subagent';
            task.childAgentId = ref.agentId;
            task.taskId = ref.taskId !== undefined && ref.taskId.length > 0 ? ref.taskId : `subagent:${ref.agentId}`;
            task.parentToolCallId = frame.itemId;
            task.swarmIndex = ref.swarmIndex;
            task.description = ref.agentId;
            task.status = frame.set.status === 'ended' ? 'ended' : 'running';
            if (task.status === 'ended') {
              task.outcome = frame.set.outcome === 'failed'
                ? 'failed'
                : (frame.set.outcome === 'interrupted' ? 'killed' : 'completed');
            }
            discovered.push(task);
          }
          this.mergeDiscoveredTasks(key, discovered);
        }
        break;
      }
      case 'task.output': {
        const key: string = this.cacheKey(frame.sessionId, frame.agentId, hostId);
        const list: TaskState[] = this.taskCache.get(key) ?? [];
        let task: TaskState | undefined = list.find((item: TaskState): boolean => item.taskId === frame.taskId);
        if (task === undefined) {
          task = new TaskState();
          task.taskId = frame.taskId;
          task.sessionId = frame.sessionId;
          task.agentId = frame.agentId;
          list.push(task);
          this.taskCache.set(key, list);
        }
        const output: CachedTaskOutput | undefined = this.recordTaskOutput(key, frame);
        this.applyTaskOutput(task, output);
        break;
      }
      case 'event.host.changed': {
        this.updateSshHosts(frame.hosts);
        break;
      }
      default:
        break;
    }
  }

  private upsertCachedTask(key: string, task: TaskState): void {
    const list: TaskState[] = (this.taskCache.get(key) ?? []).slice();
    const index: number = list.findIndex((item: TaskState): boolean => item.taskId === task.taskId);
    this.mergeTaskLog(key, task);
    if (index < 0) {
      list.push(task);
    } else {
      list[index] = task;
    }
    this.taskCache.set(key, list);
  }

  private mergeDiscoveredTasks(key: string, incoming: TaskState[], incomingWins: boolean = true): void {
    if (incoming.length === 0) {
      return;
    }
    for (const task of incoming) {
      this.mergeTaskLog(key, task);
    }
    const existing: TaskState[] = this.discoveredTaskCache.get(key) ?? [];
    this.discoveredTaskCache.set(
      key,
      incomingWins ? mergeSessionTaskLists(incoming, existing) : mergeSessionTaskLists(existing, incoming)
    );
  }

  private recordLegacyTranscriptTasks(sessionId: string, hostId: string | undefined, raw: JsonRaw,
    turns: ConversationTurnState[]): void {
    const key: string = this.cacheKey(sessionId, 'main', this.resolveHostId(hostId));
    const legacyTasks: TaskState[] = decodeLegacyTranscriptTasks(raw, sessionId);
    const turnSubagents: TaskState[] = extractSubagentTasksFromTurns(sessionId, turns);
    const combined: TaskState[] = mergeSessionTaskLists(legacyTasks, turnSubagents);
    this.mergeDiscoveredTasks(key, combined);
    for (let i: number = 0; i < legacyTasks.length; i++) {
      if (legacyTasks[i].status === 'running') {
        this.upsertCachedTask(key, legacyTasks[i]);
      }
    }
  }

  private taskOutputKey(sessionKey: string, taskId: string): string {
    return `${sessionKey}|${encodeURIComponent(taskId)}`;
  }

  private recordTaskOutput(sessionKey: string, frame: WsTaskOutputFrame): CachedTaskOutput | undefined {
    const key: string = this.taskOutputKey(sessionKey, frame.taskId);
    const cached: CachedTaskOutput | undefined = this.taskOutputCache.get(key);
    const chunk: WsTaskOutputFrame | undefined = trimTaskOutput(frame, cached?.offset ?? 0);
    if (chunk === undefined) {
      return cached;
    }
    const gap: boolean = cached !== undefined && chunk.offset > cached.offset;
    const text: string = (gap ? '' : (cached?.text ?? '')) + chunk.text;
    const output: CachedTaskOutput = {
      text: retainTaskOutputTail(text),
      offset: chunk.offset + utf8ByteLength(chunk.text),
      hasGap: (cached?.hasGap ?? false) || gap
    };
    this.taskOutputCache.delete(key);
    this.taskOutputCache.set(key, output);
    if (this.taskOutputCache.size > TASK_OUTPUT_CACHE_LIMIT) {
      const oldest: string | undefined = this.taskOutputCache.keys().next().value;
      if (oldest !== undefined) {
        this.taskOutputCache.delete(oldest);
      }
    }
    return output;
  }

  private applyTaskOutput(task: TaskState, output: CachedTaskOutput | undefined): void {
    if (output !== undefined) {
      task.outputText = output.text;
      task.outputOffset = output.offset;
      task.outputHasGap = task.outputHasGap || output.hasGap;
    }
  }

  private mergeTaskLog(sessionKey: string, task: TaskState): void {
    if (task.outputText.length > 0) {
      const bytes: number = utf8ByteLength(task.outputText);
      const frame: WsTaskOutputFrame = {
        type: 'task.output', sessionId: task.sessionId, agentId: task.agentId, taskId: task.taskId,
        offset: Math.max(0, task.outputOffset - bytes), text: task.outputText
      };
      this.applyTaskOutput(task, this.recordTaskOutput(sessionKey, frame));
    } else {
      this.applyTaskOutput(task, this.taskOutputCache.get(this.taskOutputKey(sessionKey, task.taskId)));
    }
  }

  private transitionHealth(state: ConnectionHealthState, reason: string): void {
    const changed: boolean = this.connectionHealth !== state || this.healthReason !== reason;
    this.connectionHealth = state;
    this.healthReason = reason;

    if (state === ConnectionHealthState.AUTH_EXPIRED) {
      this.stopSleepProbe();
      this.disconnectSockets(true);
    } else if (state === ConnectionHealthState.HOST_SLEEPING) {
      this.scheduleSleepProbe();
    } else if (state === ConnectionHealthState.ONLINE || state === ConnectionHealthState.DISCONNECTED) {
      this.stopSleepProbe();
    }

    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (!focus.isDemoMode) {
      focus.remoteAccessState = this.getAccessState();
      focus.connectionHealth = state;
      focus.connectionHealthReason = reason;
    }

    if (changed) {
      const snapshot: ConnectionHealthListener[] = this.healthListeners.slice();
      for (let i: number = 0; i < snapshot.length; i++) {
        snapshot[i].onHealthChanged(state, reason);
      }
    }
  }

  private scheduleSleepProbe(): void {
    if (this.sleepProbeTimer >= 0) {
      return;
    }
    const idx: number = Math.min(this.sleepProbeAttempt, PROBE_BACKOFF_MS.length - 1);
    const delayMs: number = PROBE_BACKOFF_MS[idx] + Math.floor(Math.random() * 500);
    this.sleepProbeAttempt += 1;
    this.sleepProbeTimer = setTimeout(() => {
      this.sleepProbeTimer = -1;
      if (this.connectionHealth !== ConnectionHealthState.HOST_SLEEPING) {
        return;
      }
      const revision: number = this.targetRevision;
      void this.checkHealth('').then((ok: boolean): void => {
        if (revision !== this.targetRevision || !this.isCurrentRelayAccount()) {
          return;
        }
        if (ok) {
          this.sleepProbeAttempt = 0;
          this.transitionHealth(ConnectionHealthState.ONLINE, '');
          this.realtimeChannels.get('')?.engine.notifyAppForeground();
          this.ensureSocketConnected('');
        } else if (this.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
          this.scheduleSleepProbe();
        }
      });
    }, delayMs);
  }

  private stopSleepProbe(): void {
    if (this.sleepProbeTimer >= 0) {
      clearTimeout(this.sleepProbeTimer);
      this.sleepProbeTimer = -1;
    }
    this.sleepProbeAttempt = 0;
  }

  private setChannelState(channel: LiveRealtimeChannel, state: RealtimeChannelState, reason: string = ''): void {
    if (channel.state !== state || channel.reason !== reason) {
      channel.state = state;
      channel.reason = reason;
      getWorkspaceFocusStore().bumpRealtimeChannelRevision();
    }
  }

  private isCurrentChannel(hostId: string, channel: LiveRealtimeChannel): boolean {
    return this.getAccessState() === 'target_selected' && this.realtimeChannels.get(hostId) === channel;
  }

  private realtimeChannel(hostId: string): LiveRealtimeChannel {
    const existing: LiveRealtimeChannel | undefined = this.realtimeChannels.get(hostId);
    if (existing !== undefined) {
      return existing;
    }
    const channel: LiveRealtimeChannel = {
      engine: new RcSocketEngine(this.credentials), state: 'disconnected', reason: '实时通道尚未连接。'
    };
    this.realtimeChannels.set(hostId, channel);
    const relay: LiveSocketRelay = new LiveSocketRelay(
      (health: ConnectionHealthState, reason?: string): void => {
        if (!this.isCurrentChannel(hostId, channel)) {
          return;
        }
        const state: RealtimeChannelState = channel.engine.isConnected() ? 'ready' :
          (channel.engine.isConnecting() ? 'connecting' : 'disconnected');
        const becameReady: boolean = channel.state !== 'ready' && state === 'ready';
        this.setChannelState(channel, state, reason);
        if (hostId.length === 0) {
          this.transitionHealth(health, reason ?? '');
          if (becameReady && this.hostMeta.get('')?.protocolTier === 'v2_7') {
            void this.listSshHosts().catch((): void => {});
          }
        }
      },
      (): void => {
        if (this.isCurrentChannel(hostId, channel)) {
          void this.refreshAfterReconnect(hostId, channel);
        }
      },
      (status: number): void => {
        if (hostId.length === 0 && status === 401 && this.isCurrentChannel(hostId, channel)) {
          void this.validateRelaySession();
        }
      },
      (sessionId: string, agentIds: string[]): Promise<WsTurnsFrame[]> => {
        return this.fetchResyncTurns(sessionId, agentIds, hostId);
      },
      (frame: WsServerFrame, sourceHostId?: string): void => {
        if (this.isCurrentChannel(hostId, channel) && sourceHostId === hostId) {
          this.receiveSocketFrame(frame, hostId);
        }
      },
      (reconnected: boolean, sourceHostId?: string): void => {
        if (!this.isCurrentChannel(hostId, channel) || sourceHostId !== hostId) {
          return;
        }
        const generation: number = ++this.wsReadyGeneration;
        const listeners: WsEventListener[] = this.wsListeners.slice();
        for (let i: number = 0; i < listeners.length; i++) {
          try {
            listeners[i].onConnectionReady?.(generation, reconnected, hostId);
          } catch (_err) {
          }
        }
      },
      (): void => {
        if (this.isCurrentChannel(hostId, channel)) {
          getWorkspaceFocusStore().bumpRealtimeChannelRevision();
        }
      }
    );
    channel.engine.setObserver(relay);
    channel.engine.addListener(relay);
    return channel;
  }

  private disconnectSockets(clear: boolean): void {
    const channels: LiveRealtimeChannel[] = Array.from(this.realtimeChannels.values());
    if (clear) {
      this.realtimeChannels.clear();
    }
    for (let i: number = 0; i < channels.length; i++) {
      channels[i].metaPending = undefined;
      channels[i].engine.disconnect(clear);
      this.setChannelState(channels[i], 'disconnected', '实时通道已断开。');
    }
  }

  private sshHostUnavailable(hostId: string): string {
    if (hostId.length === 0) {
      return '';
    }
    const host: SshHostItem | undefined = this.cachedSshHosts.find((item: SshHostItem): boolean => item.id === hostId);
    if (host === undefined) {
      return this.sshHostsKnown ? 'SSH 主机不在当前设备的主机列表中。' : '';
    }
    if (!host.enabled || host.status !== 'ready') {
      return 'SSH 代理尚未就绪，请检查受控电脑上的主机连接。';
    }
    return '';
  }

  private updateSshHosts(hosts: SshHostItem[]): void {
    this.cachedSshHosts = hosts;
    this.sshHostsKnown = true;
    this.sshHostsRevision += 1;
    this.realtimeChannels.forEach((channel: LiveRealtimeChannel, hostId: string): void => {
      const reason: string = this.sshHostUnavailable(hostId);
      if (reason.length > 0 && (channel.state !== 'disconnected' || channel.reason !== reason)) {
        channel.metaPending = undefined;
        channel.engine.disconnect();
        this.setChannelState(channel, 'disconnected', reason);
      }
    });
    for (let i: number = 0; i < hosts.length; i++) {
      if (hosts[i].id.length > 0 && hosts[i].enabled && hosts[i].status === 'ready') {
        this.ensureSocketConnected(hosts[i].id);
      }
    }
  }

  private openHostSocket(hostId: string, channel: LiveRealtimeChannel): void {
    const meta: ServerMeta | undefined = this.hostMeta.get(hostId);
    if (meta?.capabilities.websocket === false) {
      channel.engine.disconnect();
      this.setChannelState(channel, 'unsupported', '目标主机未提供实时协议。');
      return;
    }
    channel.engine.connect({
      mode: this.mode, region: this.region, deviceId: this.activeDeviceId,
      hostId: hostId, localBaseUrl: this.effectiveLocalBaseUrl(),
      expectLegacyHello: meta?.protocolTier === 'v2_7' ? false : (this.legacyHelloHints.get(hostId) ?? true)
    });
  }

  private ensureSocketConnected(hostId: string): void {
    if (this.getAccessState() !== 'target_selected') {
      return;
    }
    const channel: LiveRealtimeChannel = this.realtimeChannel(hostId);
    const reason: string = this.sshHostUnavailable(hostId);
    if (reason.length > 0) {
      this.setChannelState(channel, 'disconnected', reason);
      return;
    }
    if (this.hostMeta.has(hostId) || channel.engine.isConnected() || channel.engine.isConnecting()) {
      this.openHostSocket(hostId, channel);
      return;
    }
    if (channel.metaPending === undefined) {
      this.setChannelState(channel, 'connecting', '正在读取目标主机的实时协议能力…');
      const pending: Promise<void> = this.refreshMeta(hostId).then((): void => {}, (): void => {}).then((): void => {
        if (this.isCurrentChannel(hostId, channel) && channel.metaPending === pending) {
          channel.metaPending = undefined;
          if (this.sshHostUnavailable(hostId).length === 0) {
            this.openHostSocket(hostId, channel);
          }
        }
      });
      channel.metaPending = pending;
    }
  }

  private requireReadyChannel(hostId: string, revision: number): LiveRealtimeChannel {
    if (revision !== this.targetRevision || !this.isCurrentRelayAccount()) {
      throw this.supersededSelectionError();
    }
    const readiness: RealtimeChannelReadiness = this.getRealtimeChannelReadiness(this.activeDeviceId, hostId);
    const channel: LiveRealtimeChannel | undefined = this.realtimeChannels.get(hostId);
    if (!readiness.canWrite || channel === undefined) {
      throw new RemoteApiError({
        message: readiness.reason ?? '目标主机实时通道尚未就绪。',
        bizCode: readiness.state === 'unsupported' ? RemoteErrorCode.CAPABILITY_UNSUPPORTED :
          RemoteErrorCode.NETWORK_UNAVAILABLE,
        recoverable: readiness.state !== 'unsupported'
      });
    }
    return channel;
  }

  private requireTaskSocket(hostId: string, revision: number): RcSocketEngine {
    const channel: LiveRealtimeChannel = this.requireReadyChannel(hostId, revision);
    if (this.hostMeta.get(hostId)?.capabilities.tasks === false) {
      throw new RemoteApiError({
        message: '目标主机的实时协议未提供任务指令。', bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED,
        recoverable: false
      });
    }
    return channel.engine;
  }

  notifyAppForeground(): Promise<void> {
    if (this.getAccessState() !== 'target_selected') {
      return Promise.resolve();
    }
    if (this.foregroundRecovery !== undefined) {
      return this.foregroundRecovery;
    }
    this.reconcileBtwCloses();
    this.realtimeChannels.forEach((channel: LiveRealtimeChannel, hostId: string): void => {
      if (hostId.length > 0 && this.sshHostUnavailable(hostId).length === 0 &&
        this.hostMeta.get(hostId)?.capabilities.websocket !== false) {
        this.ensureSocketConnected(hostId);
        channel.engine.notifyAppForeground();
      }
    });
    const revision: number = this.targetRevision;
    if (this.realtimeChannels.get('')?.engine.notifyAppForeground() === true) {
      return Promise.resolve();
    }
    this.ensureSocketConnected('');
    const pending: Promise<void> = this.checkHealth('', true).then((healthy: boolean): void => {
      if (healthy && revision === this.targetRevision) {
        this.ensureSocketConnected('');
      }
    }).finally((): void => {
      if (this.foregroundRecovery === pending) {
        this.foregroundRecovery = undefined;
      }
    });
    this.foregroundRecovery = pending;
    return pending;
  }

  private validateRelaySession(): Promise<void> {
    if (this.mode !== 'live_relay' || this.getAccessState() === 'signed_out') {
      return Promise.resolve();
    }
    if (this.relayValidation !== undefined) {
      return this.relayValidation;
    }
    const pending: Promise<void> = this.getRelayUser().then((): void => {}, (): void => {}).finally((): void => {
      if (this.relayValidation === pending) {
        this.relayValidation = undefined;
      }
    });
    this.relayValidation = pending;
    return pending;
  }

  private async refreshAfterReconnect(hostId: string, channel: LiveRealtimeChannel): Promise<void> {
    try {
      await this.refreshMeta(hostId);
    } catch (_err) {
    }
    if (!this.isCurrentChannel(hostId, channel)) {
      return;
    }
    this.reconcileBtwCloses(hostId);
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (!focus.isDemoMode && focus.activeDeviceId === this.activeDeviceId && focus.activeHostId === hostId &&
      focus.activeSessionId.length > 0) {
      try {
        await this.listPendingInteractions(focus.activeSessionId, hostId);
      } catch (_err) {
      }
    }
  }

  private async fetchResyncTurns(sessionId: string, agentIds: string[], hostId: string): Promise<WsTurnsFrame[]> {
    const requests: Promise<WsTurnsFrame | undefined>[] = agentIds.map(async (agentId: string) => {
      try {
        const page: AgentTurnsPage = await this.listResyncTurns(sessionId, agentId, hostId);
        const frame: WsTurnsFrame = {
          type: 'turns',
          sessionId: sessionId,
          agentId: agentId,
          eventCreatedAt: '',
          turns: page.turns,
          hasMore: page.hasMore
        };
        return frame;
      } catch (_err) {
        return undefined;
      }
    });
    const results: (WsTurnsFrame | undefined)[] = await Promise.all(requests);
    const frames: WsTurnsFrame[] = [];
    for (let i: number = 0; i < results.length; i++) {
      const frame: WsTurnsFrame | undefined = results[i];
      if (frame !== undefined) {
        frames.push(frame);
      }
    }
    return frames;
  }

  private async listResyncTurns(sessionId: string, agentId: string, hostId: string): Promise<AgentTurnsPage> {
    const ctx: RcpRequestContext = this.reqCtx(12000);
    try {
      return await this.listAgentTurns(sessionId, agentId, undefined, undefined, hostId);
    } catch (err) {
      if (!(err instanceof RemoteApiError) || err.httpStatus !== 404 || err.bizCode !== 404 ||
        ctx.isCurrent?.() !== true) {
        throw err as Error;
      }
      const sessionPath: string = `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}`;
      const query: QueryPair[] = [{ key: 'agent_id', value: agentId }];
      const url: string = this.deviceUrl(`${sessionPath}/transcript`, hostId, query);
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, ctx);
      const page: AgentTurnsPage = decodeLegacyTranscriptPage(outcome.data);
      if (agentId === 'main') {
        applyLegacyTranscriptRuntime(outcome.data, this.ensureRuntimeState(sessionId, 'main', hostId));
        this.recordLegacyTranscriptTasks(sessionId, hostId, outcome.data, page.turns);
      }
      return page;
    }
  }

  getMode(): DataSourceMode {
    return this.mode;
  }

  getRegion(): RelayRegion {
    return this.region;
  }

  setRegion(region: RelayRegion): void {
    if (this.region === region) {
      return;
    }
    if (this.mode === 'live_local') {
      this.region = region;
      return;
    }
    this.configureMode(this.mode, region, this.localBaseUrl);
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (!focus.isDemoMode) {
      focus.clearRemoteFocus();
      focus.remoteAccessState = this.getAccessState();
    }
  }

  getActiveTarget(): RemoteTargetContext {
    if (this.getAccessState() !== 'target_selected') {
      return { deviceId: '', routeLayer: 'relay', region: this.region };
    }
    const hostId: string = this.resolveHostId();
    let layer: RouteLayer = 'relay';
    if (hostId.length > 0) {
      layer = 'ssh_host_proxy';
    } else if (this.activeDeviceId.length > 0) {
      layer = 'device_proxy';
    }
    return {
      deviceId: this.activeDeviceId,
      hostId: hostId.length > 0 ? hostId : undefined,
      routeLayer: layer,
      region: this.region
    };
  }

  async selectTarget(deviceId: string, hostId?: string): Promise<void> {
    this.requireRelayLogin();
    if (!this.isCurrentRelayAccount()) {
      throw new RemoteApiError({ message: '账号已切换，请重新进入真实远程模式。', recoverable: false });
    }
    const nextDevice: string = deviceId.trim();
    const nextHost: string = (hostId ?? '').trim();
    if (nextDevice.length === 0 || nextDevice === DEMO_DEVICE_ID || nextDevice === DEMO_SLEEPING_DEVICE_ID ||
      (this.mode === 'live_relay' && nextDevice === 'local-direct-host')) {
      throw new RemoteApiError({ message: '请选择有效的真实电脑。', recoverable: false });
    }
    if (this.mode === 'live_local' && this.localBaseUrl.length === 0) {
      throw new RemoteApiError({ message: '未配置本地服务地址，请先输入或扫码配对。', recoverable: false });
    }
    const selection: number = ++this.selectionRevision;
    const mode: DataSourceMode = this.mode;
    const region: RelayRegion = this.region;
    const origin: string = this.localBaseUrl;
    const accountId: string | undefined = mode === 'live_relay' ? this.credentials.getRelayAccountId?.(region) : undefined;
    const relayCookie: string = mode === 'live_relay' ? this.credentials.getRelayCookie(region) : '';
    const ctx: RcpRequestContext = {
      mode: mode,
      region: region,
      timeoutMs: 12000,
      suppressHealthSignals: true,
      isCurrent: (): boolean => selection === this.selectionRevision && this.mode === mode && this.region === region &&
        (mode !== 'live_relay' || (accountId !== undefined
          ? this.credentials.getRelayAccountId?.(region) === accountId
          : this.credentials.getRelayCookie(region) === relayCookie))
    };
    const url: string = RouteBuilder.buildDeviceRestUrl(mode, region, nextDevice, '/api/v1/meta', nextHost, origin);
    let meta: ServerMeta;
    try {
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, ctx);
      if (asJsonMap(outcome.data) === undefined) {
        throw new RemoteApiError({ message: '电脑未返回有效的能力信息。', bizCode: RemoteErrorCode.INVALID_RESPONSE });
      }
      meta = decodeServerMeta(outcome.data);
    } catch (err) {
      if (ctx.isCurrent?.() !== true) {
        throw this.supersededSelectionError();
      }
      if (nextHost.length === 0 && mode === 'live_relay' && err instanceof RemoteApiError && err.httpStatus === 401) {
        void this.validateRelaySession();
      }
      throw err as Error;
    }
    let legacyHello: boolean = true;
    if (meta.capabilities.websocket) {
      if (meta.protocolTier !== 'unknown') {
        legacyHello = meta.protocolTier !== 'v2_7';
      } else {
        ctx.timeoutMs = 3000;
        const schemaUrl: string = RouteBuilder.buildDeviceRestUrl(mode, region, nextDevice, '/asyncapi.json', nextHost, origin);
        legacyHello = await this.loadAsyncApiHelloHint(schemaUrl, ctx) ?? true;
      }
    }
    if (ctx.isCurrent?.() !== true) {
      throw this.supersededSelectionError();
    }

    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const prevHost: string = this.resolveHostId();
    const deviceChanged: boolean = nextDevice !== this.activeDeviceId;
    const targetChanged: boolean = deviceChanged || nextHost !== prevHost;
    const device: RcDevice | undefined = this.cachedDevices.find((item: RcDevice): boolean => item.deviceId === nextDevice);
    const host: SshHostItem | undefined = deviceChanged ? undefined :
      this.cachedSshHosts.find((item: SshHostItem): boolean => item.id === nextHost);
    if (targetChanged) {
      this.targetRevision += 1;
      this.stopSleepProbe();
      if (!focus.isDemoMode) {
        focus.clearRemoteFocus();
      }
    }
    if (deviceChanged) {
      this.disconnectSockets(true);
      this.clearDeviceCaches();
    }
    this.activeDeviceId = nextDevice;
    this.activeHostId = nextHost;
    if (!focus.isDemoMode) {
      focus.selectTarget(nextDevice, device?.alias || nextDevice, nextHost,
        host?.name || host?.host || nextHost || '宿主机本机');
    }
    this.storeHostMeta(nextHost, meta);
    this.legacyHelloHints.set(nextHost, legacyHello);
    if (deviceChanged || nextHost.length === 0) {
      this.transitionHealth(ConnectionHealthState.ONLINE, '');
    }
    this.ensureSocketConnected(nextHost);
    this.reconcileBtwCloses(nextHost);
    if (nextHost.length > 0) {
      this.ensureSocketConnected('');
    }
    if (mode === 'live_relay' && accountId !== undefined && accountId.length > 0) {
      const stored: RelayTargetSelection | undefined = getRelayTargetStore().getSelection(region, accountId);
      if (stored?.deviceId !== nextDevice || (nextHost.length > 0 && stored.hostId !== nextHost) ||
        (prevHost.length > 0 && nextHost.length === 0)) {
        this.rememberSessionSelection(nextDevice, nextHost, '');
      }
      void this.credentials.rememberRelayDevice?.(region, accountId, nextDevice, device?.alias ?? '')
        .catch(() => undefined);
    }
  }

  private supersededSelectionError(): RemoteApiError {
    return new RemoteApiError({
      message: '该目标选择已被新的选择取代。',
      bizCode: RemoteErrorCode.TARGET_SELECTION_SUPERSEDED,
      recoverable: false
    });
  }

  getCapabilities(): ServerCapabilities {
    return this.capabilities;
  }

  getConnectionHealth(): ConnectionHealthState {
    return this.connectionHealth;
  }

  getRealtimeChannelReadiness(deviceId: string, hostId?: string): RealtimeChannelReadiness {
    const host: string = (hostId ?? '').trim();
    if (deviceId !== this.activeDeviceId || this.getAccessState() !== 'target_selected') {
      return { deviceId: deviceId, hostId: host, state: 'disconnected', canWrite: false,
        reason: '目标设备当前未连接。' };
    }
    const unavailable: string = this.sshHostUnavailable(host);
    if (unavailable.length > 0) {
      return { deviceId: deviceId, hostId: host, state: 'disconnected', canWrite: false, reason: unavailable };
    }
    if (this.hostMeta.get(host)?.capabilities.websocket === false) {
      return { deviceId: deviceId, hostId: host, state: 'unsupported', canWrite: false,
        reason: '目标主机未提供实时协议。' };
    }
    const channel: LiveRealtimeChannel | undefined = this.realtimeChannels.get(host);
    if (channel?.engine.isConnected() === true && channel.state === 'ready') {
      return { deviceId: deviceId, hostId: host, state: 'ready', canWrite: true };
    }
    return {
      deviceId: deviceId, hostId: host,
      state: channel?.engine.isConnecting() === true ? 'connecting' : channel?.state ?? 'disconnected',
      canWrite: false, reason: channel?.reason || '实时通道尚未连接。'
    };
  }

  addConnectionHealthListener(listener: ConnectionHealthListener): void {
    if (this.healthListeners.indexOf(listener) < 0) {
      this.healthListeners.push(listener);
    }
  }

  removeConnectionHealthListener(listener: ConnectionHealthListener): void {
    const idx: number = this.healthListeners.indexOf(listener);
    if (idx >= 0) {
      this.healthListeners.splice(idx, 1);
    }
  }

  async checkHealth(hostId?: string, preserveSocketHealth: boolean = false): Promise<boolean> {
    try {
      const host: string = this.resolveHostId(hostId);
      const url: string = this.deviceUrl('/api/v1/healthz', host);
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx(8000));
      const m: JsonMap | undefined = asJsonMap(outcome.data);
      const ok: boolean = m === undefined ? true : getBoolean(m, 'ok', true);
      if (ok && host.length === 0 && (!preserveSocketHealth || this.hostMeta.get('')?.capabilities.websocket === false)) {
        this.transitionHealth(ConnectionHealthState.ONLINE, '');
      }
      return ok;
    } catch (_err) {
      return false;
    }
  }

  async refreshMeta(hostId?: string): Promise<ServerMeta> {
    const host: string = this.resolveHostId(hostId);
    const url: string = this.deviceUrl('/api/v1/meta', host);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx(12000));
    const meta: ServerMeta = decodeServerMeta(outcome.data);
    this.storeHostMeta(host, meta);
    return meta;
  }

  private storeHostMeta(host: string, meta: ServerMeta): void {
    const previous: ServerMeta | undefined = this.hostMeta.get(host);
    if (previous !== undefined && (previous.serverVersion !== meta.serverVersion || previous.serverId !== meta.serverId ||
      previous.startedAt !== meta.startedAt || previous.kimiAgentProtocolVersion !== meta.kimiAgentProtocolVersion)) {
      this.openApi.delete(host);
      this.versionedRoutes.delete(host);
      this.legacyMcpHosts.delete(host);
    }
    this.hostMeta.set(host, meta);
    const channel: LiveRealtimeChannel | undefined = this.realtimeChannels.get(host);
    if (meta.capabilities.websocket === false && channel !== undefined) {
      channel.engine.disconnect();
      this.setChannelState(channel, 'unsupported', '目标主机未提供实时协议。');
    } else if (previous?.capabilities.websocket === false && meta.capabilities.websocket) {
      this.ensureSocketConnected(host);
    }
    if (host === this.resolveHostId()) {
      this.lastMeta = meta;
      applyServerMetaToCapabilities(this.capabilities, meta);
    }
  }

  private async loadAsyncApiHelloHint(url: string, ctx: RcpRequestContext): Promise<boolean | undefined> {
    try {
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, ctx);
      const messages: JsonMap | undefined = getMap(getMap(asJsonMap(outcome.data), 'components'), 'messages');
      if (hasKey(messages, 'server_hello') || hasKey(messages, 'server.hello')) {
        return true;
      }
      return hasKey(messages, 'response') ? false : undefined;
    } catch (_err) {
      return undefined;
    }
  }

  private async loadOpenApiPaths(host: string): Promise<JsonMap | undefined> {
    try {
      const url: string = this.deviceUrl('/openapi.json', host);
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx(12000));
      return getMap(asJsonMap(outcome.data), 'paths');
    } catch (_err) {
      return undefined;
    }
  }

  private negotiatedApiPaths(host: string): Promise<JsonMap | undefined> {
    const cached: Promise<JsonMap | undefined> | undefined = this.openApi.get(host);
    if (cached !== undefined) {
      return cached;
    }
    const pending: Promise<JsonMap | undefined> = this.loadOpenApiPaths(host);
    this.openApi.set(host, pending);
    void pending.then((paths: JsonMap | undefined): void => {
      if (paths === undefined && this.openApi.get(host) === pending) {
        this.openApi.delete(host);
      }
    });
    return pending;
  }

  private async requestVersioned(method: HttpVerb, path: string, hostId?: string, body?: string,
    timeoutMs?: number, schemaPath: string = path, query?: QueryPair[], v2Query?: QueryPair[],
    requireRealtime: boolean = false): Promise<EnvelopeOutcome> {
    const host: string = this.resolveHostId(hostId);
    const revision: number = this.targetRevision;
    const ctx: RcpRequestContext = this.reqCtx(timeoutMs);
    const v2Path: string = path.replace('/api/v1/', '/api/v2/');
    const v2SchemaPath: string = schemaPath.replace('/api/v1/', '/api/v2/');
    const verb: string = method.toLowerCase();
    const operation: string = `${verb} ${schemaPath}`;
    if (this.versionedRoutes.get(host)?.has(operation) === true) {
      return this.rcpClient.requestDeviceEnvelope(method, this.deviceUrl(v2Path, host, v2Query ?? query), ctx, body);
    }
    try {
      return await this.rcpClient.requestDeviceEnvelope(method, this.deviceUrl(path, host, query), ctx, body);
    } catch (err) {
      if (!(err instanceof RemoteApiError) || err.httpStatus !== 404 || err.bizCode !== 404 ||
        ctx.isCurrent?.() !== true) {
        throw err as Error;
      }
      const meta: ServerMeta | undefined = this.hostMeta.get(host) ?? await this.refreshMeta(host).catch(() => undefined);
      if (meta === undefined || meta.protocolTier === 'unknown' ||
        (path.startsWith('/api/v1/mcp/') && !meta.capabilities.mcp) || ctx.isCurrent?.() !== true) {
        throw err as Error;
      }
      const discovered: JsonMap | undefined = await this.negotiatedApiPaths(host);
      if (!this.hasV2Route(discovered, schemaPath, v2SchemaPath, verb) || ctx.isCurrent?.() !== true) {
        throw err as Error;
      }
      let routes: Set<string> | undefined = this.versionedRoutes.get(host);
      if (routes === undefined) {
        routes = new Set<string>();
        this.versionedRoutes.set(host, routes);
      }
      routes.add(operation);
      if (requireRealtime) {
        this.requireReadyChannel(host, revision);
      }
      return this.rcpClient.requestDeviceEnvelope(method, this.deviceUrl(v2Path, host, v2Query ?? query), ctx, body);
    }
  }

  private hasV2Route(paths: JsonMap | undefined, v1Path: string, v2Path: string, method: string): boolean {
    return !hasKey(getMap(paths, v1Path), method) && hasKey(getMap(paths, v2Path), method);
  }

  getMockScenarioController(): IMockScenarioController | undefined {
    return undefined;
  }

  async getRelayUser(): Promise<RelayUserProfile> {
    if (this.mode === 'live_local') {
      try {
        const raw: JsonRaw = await this.rcpClient.requestRelayRaw('GET', this.relayUrl('/auth/me'), this.reqCtx(6000));
        if (raw !== null && raw !== undefined) {
          return decodeRelayUserProfile(raw);
        }
      } catch (_err) {
      }
      try {
        const oauth: OAuthUserInfoResult = await this.getOAuthUserInfo();
        if (oauth.kind === 'ok' && oauth.userInfo !== undefined) {
          return {
            userId: oauth.userInfo.userId,
            nickname: oauth.userInfo.nickname,
            avatar: oauth.userInfo.avatar ?? '',
            level: oauth.userInfo.userLevel,
            userLevelName: oauth.userInfo.userLevelName
          };
        }
      } catch (_err) {
      }
      return {
        userId: 'local-host',
        nickname: '本地直连主机',
        avatar: '',
        level: 0,
        userLevelName: 'Local'
      };
    }
    const raw: JsonRaw = await this.rcpClient.requestRelayRaw('GET', this.relayUrl('/auth/me'), this.reqCtx(10000));
    return decodeRelayUserProfile(raw);
  }

  async exchangeRelayOAuthToken(request: RelayOAuthExchangeRequest): Promise<void> {
    const payload: JsonMap = {
      'access_token': request.accessToken,
      'refresh_token': request.refreshToken,
      'expires_in': request.expiresIn
    };
    await this.rcpClient.requestRelayRaw(
      'POST',
      this.relayUrl('/auth/exchange'),
      this.reqCtx(12000, true),
      stringifyJson(payload)
    );
  }

  async logoutRelay(): Promise<void> {
    if (this.mode !== 'live_relay') {
      return;
    }
    const region: RelayRegion = this.region;
    const accountId: string | undefined = this.credentials.getRelayAccountId?.(region);
    const revision: number = this.targetRevision;
    try {
      if (this.getAccessState() !== 'signed_out') {
        await this.rcpClient.requestRelayRaw('POST', this.relayUrl('/auth/logout'), this.reqCtx(8000, true));
      }
    } catch (err) {
      if (!(err instanceof RemoteApiError) || err.httpStatus !== 401) {
        throw err as Error;
      }
    } finally {
      if (revision === this.targetRevision && this.isCurrentRelayAccount()) {
        this.markRelaySignedOut('已退出登录，请重新登录后连接真实电脑。');
        await this.credentials.clearRelayCookie(region, accountId);
      }
    }
  }

  async listDevices(): Promise<DeviceListResponse> {
    if (this.getAccessState() === 'signed_out') {
      return { devices: [], maxDevices: 0 };
    }
    if (this.mode === 'live_local') {
      try {
        const raw: JsonRaw = await this.rcpClient.requestRelayRaw(
          'GET',
          this.relayUrl('/v1/remote/devices'),
          this.reqCtx(6000)
        );
        const m: JsonMap | undefined = asJsonMap(raw);
        if (m !== undefined && getList(m, 'devices').length > 0) {
          const list: JsonList = getList(m, 'devices');
          const devices: RcDevice[] = [];
          for (let i: number = 0; i < list.length; i++) {
            devices.push(decodeRcDevice(list[i]));
          }
          this.cachedDevices = devices;
          return {
            devices: devices,
            maxDevices: getNumber(m, 'max_devices', 3)
          };
        }
      } catch (_err) {
      }
      const localDev: RcDevice = new RcDevice();
      localDev.deviceId = this.activeDeviceId.length > 0 ? this.activeDeviceId : 'local-direct-host';
      localDev.alias = this.lastMeta !== undefined && this.lastMeta.webTitle !== undefined && this.lastMeta.webTitle.length > 0
        ? this.lastMeta.webTitle
        : `本地直连 (${this.effectiveLocalBaseUrl()})`;
      localDev.clientVersion = this.lastMeta !== undefined ? this.lastMeta.serverVersion : '2.7.2';
      localDev.platform = 'darwin';
      localDev.status = this.connectionHealth === ConnectionHealthState.HOST_SLEEPING ? 'offline' : 'online';
      localDev.localBaseUrl = this.effectiveLocalBaseUrl();
      localDev.connectionHealth = this.connectionHealth === ConnectionHealthState.DISCONNECTED
        ? ConnectionHealthState.ONLINE
        : this.connectionHealth;
      localDev.isDemoDevice = false;
      this.cachedDevices = [localDev];
      return { devices: [localDev], maxDevices: 1 };
    }

    const raw: JsonRaw = await this.rcpClient.requestRelayRaw(
      'GET',
      this.relayUrl('/v1/remote/devices'),
      this.reqCtx(12000)
    );
    const m: JsonMap | undefined = asJsonMap(raw);
    const rawList: JsonList = unwrapList(raw, ['devices', 'items', 'entries']);
    const devices: RcDevice[] = [];
    for (let i: number = 0; i < rawList.length; i++) {
      devices.push(decodeRcDevice(rawList[i]));
    }
    this.cachedDevices = devices;
    return {
      devices: devices,
      maxDevices: getNumber(m, 'max_devices', 3)
    };
  }

  async renameDevice(deviceId: string, alias: string): Promise<void> {
    const body: string = stringifyMap({ 'alias': alias });
    await this.rcpClient.requestRelayRaw(
      'PATCH',
      this.relayUrl(`/v1/remote/devices/${RouteBuilder.encodePathSegment(deviceId)}`),
      this.reqCtx(10000, true),
      body
    );
  }

  async deactivateDevice(deviceId: string): Promise<void> {
    await this.rcpClient.requestRelayRaw(
      'POST',
      this.relayUrl(`/v1/remote/devices/${RouteBuilder.encodePathSegment(deviceId)}/deactivate`),
      this.reqCtx(10000, true)
    );
  }

  async deleteDevice(deviceId: string): Promise<void> {
    await this.rcpClient.requestRelayRaw(
      'DELETE',
      this.relayUrl(`/v1/remote/devices/${RouteBuilder.encodePathSegment(deviceId)}`),
      this.reqCtx(10000, true)
    );
  }

  async getRemoteControlStatus(): Promise<RemoteControlTunnelStatus> {
    const url: string = this.deviceUrl('/api/v1/remote-control', '');
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeRemoteControlTunnelStatus(outcome.data);
  }

  async setRemoteControlEnabled(enabled: boolean): Promise<RemoteControlTunnelStatus> {
    const url: string = this.deviceUrl('/api/v1/remote-control', '');
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      stringifyMap({ 'enabled': enabled })
    );
    return decodeRemoteControlTunnelStatus(outcome.data);
  }

  async listWorkspaces(includeHosts?: boolean): Promise<WorkspaceItem[]> {
    if (this.getAccessState() !== 'target_selected') {
      return [];
    }
    const query: QueryPair[] = includeHosts === true ? [{ key: 'hosts', value: 'include' }] : [];
    const url: string = this.deviceUrl('/api/v1/workspaces', includeHosts === true ? '' : undefined, query);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeListField(outcome.data, 'items', decodeWorkspaceItem);
  }

  async registerWorkspace(request: RegisterWorkspaceRequest, hostId?: string): Promise<WorkspaceItem> {
    const payload: JsonMap = { 'root': request.root };
    if (request.name !== undefined) {
      payload['name'] = request.name;
    }
    if (request.additionalDirs !== undefined) {
      payload['additional_dirs'] = request.additionalDirs;
    }
    if (request.idempotencyKey !== undefined) {
      payload['idempotency_key'] = request.idempotencyKey;
    }
    const url: string = this.deviceUrl('/api/v1/workspaces', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      stringifyJson(payload)
    );
    return decodeWorkspaceItem(outcome.data);
  }

  async updateWorkspace(workspaceId: string, request: UpdateWorkspaceRequest, hostId?: string): Promise<WorkspaceItem> {
    const payload: JsonMap = {};
    if (request.name !== undefined) {
      payload['name'] = request.name;
    }
    if (request.additionalDirs !== undefined) {
      payload['additional_dirs'] = request.additionalDirs;
    }
    const url: string = this.deviceUrl(`/api/v1/workspaces/${RouteBuilder.encodePathSegment(workspaceId)}`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'PATCH',
      url,
      this.reqCtx(),
      stringifyJson(payload)
    );
    return decodeWorkspaceItem(outcome.data);
  }

  async deleteWorkspace(workspaceId: string, hostId?: string): Promise<boolean> {
    const url: string = this.deviceUrl(`/api/v1/workspaces/${RouteBuilder.encodePathSegment(workspaceId)}`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('DELETE', url, this.reqCtx(undefined, true));
    return getBoolean(asJsonMap(outcome.data), 'deleted', true);
  }

  async promoteWorkspacePrimaryDir(workspaceId: string, path: string, hostId?: string): Promise<WorkspaceItem> {
    const url: string = this.deviceUrl(`/api/v1/workspaces/${RouteBuilder.encodePathSegment(workspaceId)}/primary`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      stringifyMap({ 'path': path })
    );
    return decodeWorkspaceItem(outcome.data);
  }

  async getWorkspaceTrust(workspaceId: string, hostId?: string): Promise<boolean> {
    const url: string = this.deviceUrl(`/api/v1/workspaces/${RouteBuilder.encodePathSegment(workspaceId)}/trust`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return getBoolean(asJsonMap(outcome.data), 'trusted', false);
  }

  async setWorkspaceTrust(workspaceId: string, trusted: boolean, hostId?: string): Promise<boolean> {
    const suffix: string = trusted ? 'trust' : 'untrust';
    const url: string = this.deviceUrl(`/api/v1/workspaces/${RouteBuilder.encodePathSegment(workspaceId)}/${suffix}`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('POST', url, this.reqCtx());
    return getBoolean(asJsonMap(outcome.data), 'trusted', trusted);
  }

  private rememberSessionSummary(session: SessionSummary, hostId: string): SessionSummary {
    const host: string = session.hostId.trim() || hostId;
    session.hostId = host;
    if (this.bindSessionHost(session.id, host) && session.cwd.length > 0) {
      this.sessionCwds.set(this.cacheKey(session.id, 'cwd', host), session.cwd);
    }
    return session;
  }

  private async requestSessionMutation(sessionId: string, suffix: string, hostId?: string, body?: string,
    timeoutMs?: number): Promise<EnvelopeOutcome> {
    const revision: number = this.targetRevision;
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    this.requireReadyChannel(host, revision);
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}${suffix}`, host);
    return this.rcpClient.requestDeviceEnvelope('POST', url, this.reqCtx(timeoutMs), body);
  }

  private async resolveSessionCwd(sessionId: string, hostId?: string): Promise<string> {
    if (sessionId.length === 0) {
      return '';
    }
    const host: string = this.resolveHostId(hostId);
    const key: string = this.cacheKey(sessionId, 'cwd', host);
    const cached: string | undefined = this.sessionCwds.get(key);
    if (cached !== undefined && cached.length > 0) {
      return cached;
    }
    try {
      const summary: SessionSummary = await this.getSession(sessionId, undefined, host);
      return summary.cwd;
    } catch (_err) {
      return '';
    }
  }

  private async resolveHostFilePath(sessionId: string, rawPath: string, hostId?: string): Promise<string> {
    const trimmed: string = rawPath.trim();
    if (trimmed.startsWith('/')) {
      return trimmed;
    }
    const cwd: string = await this.resolveSessionCwd(sessionId, hostId);
    if (cwd.length === 0) {
      return '';
    }
    const base: string = cwd.replace(/\/+$/, '');
    const rel: string = trimmed.replace(/^(?:\.\/)+/, '').replace(/^\/+/, '');
    return rel.length === 0 || rel === '.' ? base : `${base}/${rel}`;
  }

  private sessionIdentity(host: string, resourceId: string): string {
    const account: string = this.mode === 'live_relay' ? (this.relayAccountId ?? '') : this.effectiveLocalBaseUrl();
    return [this.mode, this.region, account, this.activeDeviceId, host, resourceId]
      .map((part: string): string => encodeURIComponent(part)).join('|');
  }

  private rememberSessionEvent(frame: WsSessionGlobalEvent): boolean {
    const key: string = this.sessionIdentity(frame.session.hostId, frame.session.id);
    const changes: SessionRealtimeChanges = this.sessionEvents.get(key) ?? {};
    let changed: boolean = false;
    if (frame.change === 'archived' || frame.change === 'restored' || frame.change === 'deleted') {
      if (newerSessionEvent(frame, changes.lifecycle)) {
        changes.lifecycle = frame;
        changed = true;
      }
    } else if (frame.updateKind === 'meta') {
      if (frame.titleChanged === true && newerSessionEvent(frame, changes.title)) {
        changes.title = frame;
        changed = true;
      }
      if (frame.lastPromptChanged === true && newerSessionEvent(frame, changes.lastPrompt)) {
        changes.lastPrompt = frame;
        changed = true;
      }
      if (frame.titleChanged !== true && frame.lastPromptChanged !== true) {
        return true;
      }
    } else if (frame.updateKind === 'work') {
      if (newerSessionEvent(frame, changes.work)) {
        changes.work = frame;
        changed = true;
      }
    } else if (newerSessionEvent(frame, changes.summary)) {
      changes.summary = frame;
      changed = true;
    }
    if (changed) {
      this.sessionEvents.delete(key);
      this.sessionEvents.set(key, changes);
      if (this.sessionEvents.size > SESSION_EVENT_LIMIT) {
        const oldest: string | undefined = this.sessionEvents.keys().next().value;
        if (oldest !== undefined) {
          this.sessionEvents.delete(oldest);
        }
      }
    }
    return changed;
  }

  private reconcileListedSession(item: SessionSummary, key: string): boolean {
    const changes: SessionRealtimeChanges | undefined = this.sessionEvents.get(key);
    if (changes === undefined) {
      return true;
    }
    const lifecycle: WsSessionGlobalEvent | undefined = changes.lifecycle;
    const summary: WsSessionGlobalEvent | undefined = changes.summary;
    const recreated: boolean = summary?.change === 'created' && lifecycle !== undefined &&
      eventTimestamp(summary) > eventTimestamp(lifecycle);
    if (lifecycle?.change === 'deleted' && !recreated) {
      return false;
    }
    const snapshotTime: number = sessionTimestamp(item.updatedAt);
    if (summary !== undefined && eventCanUpdateSession(summary, snapshotTime)) {
      const source: SessionSummary = summary.session;
      item.workspaceId = source.workspaceId || item.workspaceId;
      item.cwd = source.cwd || item.cwd;
      item.title = source.title || item.title;
      item.lastPrompt = source.lastPrompt || item.lastPrompt;
      item.updatedAt = source.updatedAt || item.updatedAt;
    }
    if (lifecycle !== undefined && !recreated && eventCanUpdateSession(lifecycle, snapshotTime)) {
      item.archived = lifecycle.change === 'archived';
      item.archivedAt = item.archived ? (lifecycle.session.archivedAt || lifecycle.eventCreatedAt) : '';
    }
    if (changes.title !== undefined && eventCanUpdateSession(changes.title, snapshotTime)) {
      item.title = changes.title.session.title;
    }
    if (changes.lastPrompt !== undefined && eventCanUpdateSession(changes.lastPrompt, snapshotTime)) {
      item.lastPrompt = changes.lastPrompt.session.lastPrompt;
    }
    if (changes.work !== undefined && eventCanUpdateSession(changes.work, snapshotTime)) {
      if (changes.work.session.activityReported !== false) {
        item.activity = changes.work.session.activity;
      }
      if (changes.work.session.pendingInteractionReported !== false) {
        item.pendingInteraction = changes.work.session.pendingInteraction;
      }
      item.lastTurnOutcome = changes.work.session.lastTurnOutcome ?? item.lastTurnOutcome;
    }
    return true;
  }

  private legacySessionQuery(query: SessionListQuery, params: QueryPair[]): QueryPair[] {
    const old: QueryPair[] = params.filter((pair: QueryPair): boolean => [
      'before_id', 'after_id', 'page_size', 'busy', 'workspace_id'
    ].includes(pair.key));
    if (query.archivedOnly === true || query.archived === 'true') {
      old.push({ key: 'archived_only', value: 'true' });
    } else if (query.archived === 'all' || (query.archived === undefined && query.includeArchive === true)) {
      old.push({ key: 'include_archive', value: 'true' });
    }
    if (query.hasPrompt === true || query.excludeEmpty === true) {
      old.push({ key: 'exclude_empty', value: 'true' });
    }
    return old;
  }

  async listSessions(query?: SessionListQuery): Promise<SessionListResponse> {
    if (this.getAccessState() !== 'target_selected') {
      return decodeSessionListResponse(undefined);
    }
    const requested: SessionListQuery = query ?? {};
    const host: string = requested.includeHosts === true ? '' : this.resolveHostId();
    const revision: number = this.targetRevision;
    const token: string = requested.pageToken ?? '';
    const legacyCursor: RegExpExecArray | null = /^legacy-session-v1:(before|after):(.+)$/.exec(token);
    const usable: SessionListQuery = withSessionListPageToken(requested, token);
    usable.pageSize = usable.pageSize ?? 50;
    if (token.length > 0) {
      usable.page = undefined;
      usable.beforeId = undefined;
      usable.afterId = undefined;
    }
    if (legacyCursor !== null) {
      usable.pageToken = undefined;
      if (legacyCursor[1] === 'after') {
        usable.afterId = legacyCursor[2];
      } else {
        usable.beforeId = legacyCursor[2];
      }
    }
    const queryPairs: QueryPair[] = buildSessionListQuery(usable);
    const oldHost: boolean = this.hostMeta.get(host)?.protocolTier === 'legacy_2_4';
    const route: string = '/api/v1/sessions';
    const v1Query: QueryPair[] = oldHost && (legacyCursor !== null || token.length === 0)
      ? this.legacySessionQuery(usable, queryPairs) : queryPairs;
    const outcome: EnvelopeOutcome = legacyCursor !== null
      ? await this.rcpClient.requestDeviceEnvelope('GET', this.deviceUrl(route, host, v1Query), this.reqCtx())
      : await this.requestVersioned('GET', route, host, undefined, undefined, route, v1Query,
        buildLegacySessionListQuery(usable));
    if (revision !== this.targetRevision || !this.isCurrentRelayAccount()) {
      throw this.supersededSelectionError();
    }
    const page: SessionListResponse = decodeSessionListResponse(outcome.data);
    const usingV2: boolean = this.versionedRoutes.get(host)?.has(`get ${route}`) === true;
    if (page.hasMore && (page.nextPageToken?.length ?? 0) === 0 && !usingV2 && (oldHost || usable.page === undefined)) {
      const last: SessionSummary | undefined = page.items[page.items.length - 1];
      if (last !== undefined && last.id.length > 0) {
        const direction: string = (usable.afterId !== undefined || (!oldHost && usable.sort === 'updated_at_asc'))
          ? 'after' : 'before';
        page.nextPageToken = `${LEGACY_SESSION_CURSOR}${direction}:${last.id}`;
      }
    }
    if (token.length > 0 && page.nextPageToken === token) {
      throw new RemoteApiError({
        message: '服务端会话列表游标没有前进。', bizCode: RemoteErrorCode.PAGE_TOKEN_MISMATCH,
        recoverable: false
      });
    }
    const querySignature: string = JSON.stringify(buildSessionListQuery(requested).filter((pair: QueryPair): boolean =>
      pair.key !== 'page_token'));
    const chain: string = this.sessionIdentity(host, querySignature);
    const seen: Set<string> = new Set<string>(this.sessionPageChains.get(`${chain}|${token}`) ?? []);
    this.reconcileSessionPage(page, host, usable, seen);
    if (page.hasMore && page.nextPageToken !== undefined) {
      const key: string = `${chain}|${page.nextPageToken}`;
      this.sessionPageChains.delete(key);
      this.sessionPageChains.set(key, seen);
      if (this.sessionPageChains.size > SESSION_PAGE_CHAIN_LIMIT) {
        const oldest: string | undefined = this.sessionPageChains.keys().next().value;
        if (oldest !== undefined) {
          this.sessionPageChains.delete(oldest);
        }
      }
    }
    return page;
  }

  private reconcileSessionPage(page: SessionListResponse, host: string, query: SessionListQuery, seen: Set<string>): void {
    const accepted: Map<string, SessionSummary> = new Map<string, SessionSummary>();
    const archiveFilter: string = query.archived ?? (query.archivedOnly === true ? 'true' :
      (query.includeArchive === true ? 'all' : 'false'));
    for (const item of page.items) {
      item.hostId = item.hostId.trim() || host;
      const key: string = this.sessionIdentity(item.hostId, item.id);
      if (item.id.length === 0 || seen.has(key) || !this.reconcileListedSession(item, key) ||
        (archiveFilter !== 'all' && item.archived !== (archiveFilter === 'true'))) {
        continue;
      }
      this.rememberSessionSummary(item, host);
      accepted.set(key, item);
      seen.add(key);
    }
    page.items = Array.from(accepted.values());
    const groups: Map<string, SessionWorkspaceGroup> = new Map<string, SessionWorkspaceGroup>();
    const groupedIds: Set<string> = new Set<string>();
    const sourceGroups: SessionWorkspaceGroup[] = page.groups;
    if (sourceGroups.length === 0 && query.view === 'by_workspace') {
      sourceGroups.push({ workspaceId: '', sessions: page.items, total: 0 });
    }
    for (const source of sourceGroups) {
      for (const member of source.sessions) {
        const key: string = this.sessionIdentity(member.hostId.trim() || host, member.id);
        const item: SessionSummary | undefined = accepted.get(key);
        if (item === undefined || groupedIds.has(key)) {
          continue;
        }
        groupedIds.add(key);
        const workspace: string = item.workspaceId || source.workspaceId;
        const groupKey: string = this.sessionIdentity(item.hostId, workspace);
        let group: SessionWorkspaceGroup | undefined = groups.get(groupKey);
        if (group === undefined) {
          group = { workspaceId: workspace, sessions: [], total: 0 };
          groups.set(groupKey, group);
        }
        group.sessions.push(item);
        group.total = Math.max(group.total, source.total, group.sessions.length);
      }
    }
    page.groups = Array.from(groups.values());
  }

  async loadMoreSessions(query: SessionListQuery, pageToken: string): Promise<SessionListResponse> {
    if (pageToken.length === 0) {
      throw new RemoteApiError({
        message: '缺少会话翻页游标。', bizCode: RemoteErrorCode.PAGE_TOKEN_MISMATCH, recoverable: false
      });
    }
    return this.listSessions(withSessionListPageToken(query, pageToken));
  }

  async createSession(request: CreateSessionRequest, hostId?: string): Promise<SessionSummary> {
    const host: string = this.resolveHostId(hostId);
    const url: string = this.deviceUrl('/api/v1/sessions', host);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      encodeCreateSessionRequest(request)
    );
    return this.rememberSessionSummary(decodeSessionSummary(outcome.data), host);
  }

  async getSession(sessionId: string, includeHosts?: boolean, hostId?: string): Promise<SessionSummary> {
    const query: QueryPair[] = includeHosts === true ? [{ key: 'hosts', value: 'include' }] : [];
    const host: string = hostId?.trim() ?? this.realtimeSessionHosts.get(sessionId) ?? this.resolveHostId();
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}`, host, query);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    const summary: SessionSummary = decodeSessionSummary(outcome.data);
    if (summary.id !== sessionId || (host.length > 0 && summary.hostId.trim().length > 0 && summary.hostId.trim() !== host)) {
      throw this.sessionHostError();
    }
    return this.rememberSessionSummary(summary, host);
  }

  async updateSessionProfile(
    sessionId: string,
    request: UpdateSessionProfileRequest,
    hostId?: string
  ): Promise<UpdateSessionProfileResult> {
    const revision: number = this.targetRevision;
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    this.requireReadyChannel(host, revision);
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/profile`, host);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      encodeUpdateSessionProfileRequest(request)
    );
    const m: JsonMap | undefined = asJsonMap(outcome.data);
    const session: SessionSummary = decodeSessionSummary(getMap(m, 'session') ?? m);
    const current: AgentRuntimeState = this.ensureRuntimeState(sessionId, 'main', host);
    const agent: AgentRuntimeState = mergeAgentProfile(getMap(m, 'agent') ?? m, current, getMap(m, 'agent_config'));
    this.runtimeCache.set(this.cacheKey(sessionId, 'main', host), agent);
    return { session: session, agent: agent };
  }

  async generateSessionTitle(sessionId: string, request?: GenerateTitleRequest, hostId?: string): Promise<string> {
    const payload: JsonMap = {};
    if (request !== undefined) {
      if (request.force !== undefined) {
        payload['force'] = request.force;
      }
      if (request.source !== undefined) {
        payload['source'] = request.source;
      }
    }
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, '/title/generate', hostId, stringifyJson(payload));
    return getString(asJsonMap(outcome.data), 'title');
  }

  async getSessionWarnings(sessionId: string, hostId?: string): Promise<SessionWarning[]> {
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/warnings`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeSessionWarnings(outcome.data);
  }

  async getSessionEnvironment(sessionId: string, hostId?: string): Promise<SessionEnvironmentBinding> {
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/environment`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeSessionEnvironmentBinding(outcome.data);
  }

  async getSessionEnvironments(sessionId: string, hostId?: string): Promise<SessionEnvironmentInfo[]> {
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/environments`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeSessionEnvironments(outcome.data);
  }

  async cancelSession(sessionId: string, request?: CancelSessionRequest, hostId?: string): Promise<boolean> {
    const payload: JsonMap = {};
    if (request !== undefined) {
      if (request.agentId !== undefined) {
        payload['agent_id'] = request.agentId;
      }
      if (request.includeBackground !== undefined) {
        payload['include_background'] = request.includeBackground;
      }
    }
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':cancel', hostId, stringifyJson(payload));
    return getBoolean(asJsonMap(outcome.data), 'cancelled', true);
  }

  async waitSessionIdle(sessionId: string, timeoutMs?: number, hostId?: string): Promise<SessionSummary> {
    const payload: JsonMap = {};
    if (timeoutMs !== undefined) {
      payload['timeout_ms'] = timeoutMs;
    }
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}:wait`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx((timeoutMs ?? 30000) + 5000),
      stringifyJson(payload)
    );
    const m: JsonMap | undefined = asJsonMap(outcome.data);
    return decodeSessionSummary(getMap(m, 'session') ?? m);
  }

  async archiveSession(sessionId: string, hostId?: string): Promise<boolean> {
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':archive', hostId);
    return getBoolean(asJsonMap(outcome.data), 'archived', true);
  }

  async restoreSession(sessionId: string, hostId?: string): Promise<SessionSummary> {
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':restore', hostId);
    return decodeSessionSummary(outcome.data);
  }

  async batchArchiveSessions(ids: string[], hostId?: string): Promise<BatchSessionActionResult> {
    return this.batchSessionMutation('archive', ids, hostId);
  }

  async batchRestoreSessions(ids: string[], hostId?: string): Promise<BatchSessionActionResult> {
    return this.batchSessionMutation('restore', ids, hostId);
  }

  private async batchSessionMutation(action: 'archive' | 'restore', ids: string[], hostId?: string): Promise<BatchSessionActionResult> {
    const revision: number = this.targetRevision;
    let host: string | undefined = hostId?.trim();
    for (let i: number = 0; i < ids.length; i++) {
      const owner: string = await this.resolveSessionHost(ids[i], hostId);
      if (revision !== this.targetRevision || (host !== undefined && owner !== host)) {
        throw this.sessionHostError();
      }
      host = owner;
    }
    if (host === undefined) {
      throw this.sessionHostError();
    }
    this.requireReadyChannel(host, revision);
    const path: string = `/api/v1/sessions:${action}`;
    const outcome: EnvelopeOutcome = await this.requestVersioned('POST', path, host, stringifyMap({ 'ids': ids }),
      undefined, path, undefined, undefined, true);
    return decodeBatchSessionActionResult(outcome.data);
  }

  async deleteSession(sessionId: string, hostId?: string): Promise<boolean> {
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':delete', hostId);
    return getBoolean(asJsonMap(outcome.data), 'deleted', true);
  }

  async forkSession(sessionId: string, request?: ForkSessionRequest, hostId?: string): Promise<SessionSummary> {
    const payload: JsonMap = {};
    if (request !== undefined) {
      if (request.title !== undefined) {
        payload['title'] = request.title;
      }
      if (request.metadataRawJson !== undefined && request.metadataRawJson.length > 0) {
        const parsed: JsonRaw = parseJsonRaw(request.metadataRawJson);
        if (parsed !== null && parsed !== undefined) {
          payload['metadata'] = parsed;
        }
      }
      if (request.turnIndex !== undefined) {
        payload['turn_index'] = request.turnIndex;
      }
    }
    const revision: number = this.targetRevision;
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    this.requireReadyChannel(host, revision);
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}:fork`, host);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      stringifyJson(payload)
    );
    return this.rememberSessionSummary(decodeSessionSummary(outcome.data), host);
  }

  async compactSession(sessionId: string, request?: CompactSessionRequest, hostId?: string): Promise<void> {
    const payload: JsonMap = {};
    if (request !== undefined && request.instruction !== undefined) {
      payload['instruction'] = request.instruction;
    }
    await this.requestSessionMutation(sessionId, ':compact', hostId, stringifyJson(payload), 60000);
  }

  async undoTurn(sessionId: string, request: UndoTurnRequest, hostId?: string): Promise<UndoTurnResult> {
    const payload: JsonMap = { 'turn_id': request.turnId };
    if (request.agentId !== undefined) {
      payload['agent_id'] = request.agentId;
    }
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':undo', hostId, stringifyJson(payload));
    return { removedTurnIds: getStringArray(asJsonMap(outcome.data), 'removed_turn_ids') };
  }

  async reloadSession(sessionId: string, hostId?: string): Promise<SessionSummary> {
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':reload', hostId);
    return decodeSessionSummary(outcome.data);
  }

  async supportsContinueSession(hostId?: string): Promise<boolean> {
    const revision: number = this.targetRevision;
    const paths: JsonMap | undefined = await this.negotiatedApiPaths(this.resolveHostId(hostId));
    return revision === this.targetRevision && hasKey(getMap(paths, '/api/v1/sessions/{session_id}:continue'), 'post');
  }

  async continueSession(sessionId: string, hostId?: string): Promise<boolean> {
    const revision: number = this.targetRevision;
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    if (!(await this.supportsContinueSession(host)) || revision !== this.targetRevision) {
      return false;
    }
    const result: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':continue', host);
    return getBoolean(asJsonMap(result.data), 'continued');
  }

  async evaluateRating(sessionId: string, turnId: string, hostId?: string): Promise<RatingAppearance | undefined> {
    const result: EnvelopeOutcome = await this.requestSessionMutation(sessionId, '/rating', hostId,
      stringifyMap({ 'op': 'evaluate', 'turn_id': turnId }));
    const appearance: JsonMap | undefined = getMap(asJsonMap(result.data), 'appearance');
    const id: string = getString(appearance, 'id');
    const survey: string = getString(appearance, 'survey');
    return id.length > 0 && (survey === 'session' || survey === 'long_context') ? { id: id, survey: survey } : undefined;
  }

  async reportRating(sessionId: string, id: string, event: RatingEvent, hostId?: string): Promise<void> {
    const payload: JsonMap = { 'appearance_id': id };
    if (event === 'shown' || event === 'abandon') {
      payload['op'] = event;
    } else {
      payload['op'] = 'respond';
      payload['response'] = event;
    }
    await this.requestSessionMutation(sessionId, '/rating', hostId, stringifyMap(payload));
  }

  async takeoverSession(sessionId: string, hostId?: string): Promise<boolean> {
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':takeover', hostId);
    return getBoolean(asJsonMap(outcome.data), 'taken_over', true);
  }

  async globalSearch(request: GlobalSearchRequest, hostId?: string): Promise<GlobalSearchResponse> {
    const url: string = this.deviceUrl('/api/v1/search', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      encodeGlobalSearchRequest(request)
    );
    return decodeGlobalSearchResponse(outcome.data);
  }

  addWsListener(listener: WsEventListener): void {
    if (this.wsListeners.indexOf(listener) < 0) {
      this.wsListeners.push(listener);
    }
  }

  removeWsListener(listener: WsEventListener): void {
    const index: number = this.wsListeners.indexOf(listener);
    if (index >= 0) {
      this.wsListeners.splice(index, 1);
    }
  }

  async subscribeSession(sessionId: string, agentIds?: string[], hostId?: string): Promise<void> {
    if (sessionId.length === 0 || this.getAccessState() !== 'target_selected') {
      return;
    }
    await this.retainSessionSubscription(sessionId, agentIds, hostId);
  }

  async retainSessionSubscription(sessionId: string, agentIds?: string[], hostId?: string): Promise<() => Promise<void>> {
    const revision: number = this.targetRevision;
    const mode: DataSourceMode = this.mode;
    const region: RelayRegion = this.region;
    const deviceId: string = this.activeDeviceId;
    const accountId: string = this.getAccountIdentity();
    const relayCookie: string = mode === 'live_relay' && accountId.length === 0 ? this.credentials.getRelayCookie(region) : '';
    const sameAccount: () => boolean = (): boolean => this.mode === mode && this.region === region &&
      this.getAccountIdentity() === accountId && this.isCurrentRelayAccount() &&
      (relayCookie.length === 0 || this.credentials.getRelayCookie(region) === relayCookie);
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    if (revision !== this.targetRevision || !sameAccount()) {
      throw this.supersededSelectionError();
    }
    this.ensureSocketConnected(host);
    const engine: RcSocketEngine = this.realtimeChannel(host).engine;
    await engine.subscribeSession(sessionId, agentIds);
    return async (): Promise<void> => {
      if (sameAccount() && this.activeDeviceId === deviceId && this.getAccessState() === 'target_selected' &&
        this.realtimeChannels.get(host)?.engine === engine) {
        await engine.unsubscribeSession(sessionId, agentIds);
      }
    };
  }

  async unsubscribeSession(sessionId: string, agentIds?: string[], hostId?: string): Promise<void> {
    const host: string | undefined = this.realtimeSessionHosts.get(sessionId);
    if (host !== undefined && (hostId === undefined || host === hostId.trim())) {
      await this.realtimeChannels.get(host)?.engine.unsubscribeSession(sessionId, agentIds);
    }
  }

  async listAgentTurns(
    sessionId: string,
    agentId: string,
    beforeOrdinal?: number,
    pageSize?: number,
    hostId?: string
  ): Promise<AgentTurnsPage> {
    const query: QueryPair[] = [];
    if (beforeOrdinal !== undefined) {
      query.push({ key: 'before_ordinal', value: String(beforeOrdinal) });
    }
    if (pageSize !== undefined) {
      query.push({ key: 'page_size', value: String(pageSize) });
    }
    const url: string = this.deviceUrl(
      `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/agents/${RouteBuilder.encodePathSegment(agentId)}/turns`,
      hostId,
      query
    );
    const ctx: RcpRequestContext = this.reqCtx();
    try {
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, ctx);
      const page: AgentTurnsPage = decodeAgentTurnsPage(outcome.data);
      if (agentId === 'main') {
        const key: string = this.cacheKey(sessionId, 'main', this.resolveHostId(hostId));
        this.mergeDiscoveredTasks(key, extractSubagentTasksFromTurns(sessionId, page.turns), beforeOrdinal === undefined);
      }
      return page;
    } catch (err) {
      if (!(err instanceof RemoteApiError) || ctx.isCurrent?.() !== true) {
        throw err as Error;
      }
      if (err.bizCode === 40401) {
        return { turns: [], hasMore: false };
      }
      if (err.httpStatus !== 404) {
        throw err as Error;
      }
      const transcriptUrl: string = this.deviceUrl(
        `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/transcript`,
        hostId,
        [{ key: 'agent_id', value: agentId }]
      );
      try {
        const legacyOutcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', transcriptUrl, ctx);
        const fullPage: AgentTurnsPage = decodeLegacyTranscriptPage(legacyOutcome.data);
        if (agentId === 'main') {
          applyLegacyTranscriptRuntime(legacyOutcome.data, this.ensureRuntimeState(sessionId, 'main', hostId));
          this.recordLegacyTranscriptTasks(sessionId, hostId, legacyOutcome.data, fullPage.turns);
        }
        let filtered: ConversationTurnState[] = fullPage.turns;
        if (beforeOrdinal !== undefined) {
          filtered = filtered.filter((t: ConversationTurnState): boolean => t.ordinal < beforeOrdinal);
        }
        if (pageSize !== undefined && pageSize > 0 && filtered.length > pageSize) {
          return {
            turns: filtered.slice(filtered.length - pageSize),
            hasMore: true
          };
        }
        return {
          turns: filtered,
          hasMore: beforeOrdinal === undefined ? fullPage.hasMore : false
        };
      } catch (legacyErr) {
        if (legacyErr instanceof RemoteApiError && legacyErr.bizCode === 40401) {
          return { turns: [], hasMore: false };
        }
        throw legacyErr as Error;
      }
    }
  }

  async listSideChatVisibleTurns(
    sessionId: string,
    agentId: string,
    beforeOrdinal?: number,
    pageSize?: number,
    hostId?: string
  ): Promise<AgentTurnsPage> {
    const page: AgentTurnsPage = await this.listAgentTurns(sessionId, agentId, beforeOrdinal, pageSize, hostId);
    return { turns: filterSideChatVisibleTurns(page.turns), hasMore: page.hasMore };
  }

  async getAgentRuntimeSnapshot(
    sessionId: string,
    agentId?: string,
    hostId?: string
  ): Promise<AgentRuntimeState> {
    const targetAgent: string = (agentId !== undefined && agentId.length > 0) ? agentId : 'main';
    const state: AgentRuntimeState = this.ensureRuntimeState(sessionId, targetAgent, hostId);
    if (targetAgent === 'main' && this.capabilities.protocolTier === 'legacy_2_4' && state.model.length === 0) {
      const statusUrl: string = this.deviceUrl(
        `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/status`,
        hostId
      );
      try {
        const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', statusUrl, this.reqCtx());
        applyLegacySessionStatus(outcome.data, state);
      } catch (_err) {
      }
    }
    return state;
  }

  async listSessionTasks(
    sessionId: string,
    agentId?: string,
    hostId?: string
  ): Promise<TaskState[]> {
    const host: string = hostId?.trim() ?? this.realtimeSessionHosts.get(sessionId) ?? this.resolveHostId();
    return this.readCachedSessionTasks(sessionId, agentId || 'main', host);
  }

  private readCachedSessionTasks(sessionId: string, agentId: string, host: string): TaskState[] {
    const key: string = this.cacheKey(sessionId, agentId, host);
    return mergeSessionTaskLists(this.taskCache.get(key) ?? [], this.discoveredTaskCache.get(key) ?? []);
  }

  async getSessionTasksSnapshot(
    sessionId: string,
    agentId?: string,
    hostId?: string
  ): Promise<SessionTasksSnapshot> {
    const targetAgent: string = agentId || 'main';
    const host: string = hostId?.trim() ?? this.realtimeSessionHosts.get(sessionId) ?? this.resolveHostId();
    if (!this.isCurrentRelayAccount()) {
      return { state: 'disconnected', listenerConfirmed: false, tasks: [] };
    }
    const tasks: TaskState[] = this.readCachedSessionTasks(sessionId, targetAgent, host);
    const channel: RealtimeChannelReadiness = this.getRealtimeChannelReadiness(this.activeDeviceId, host);
    const socket: RcSocketEngine | undefined = this.realtimeChannels.get(host)?.engine;
    if (channel.state === 'unsupported' || socket?.getTaskProtocolSupport() === 'unsupported' ||
      this.hostMeta.get(host)?.capabilities.tasks === false) {
      return { state: 'unsupported', listenerConfirmed: false, tasks: [] };
    }
    const watchState = socket?.getTaskWatchState(sessionId, targetAgent);
    if (channel.state === 'disconnected' || watchState === 'failed') {
      return { state: 'disconnected', listenerConfirmed: false, tasks: tasks };
    }
    if (socket?.hasConfirmedTasks(sessionId, targetAgent) !== true || watchState === 'registering') {
      return { state: 'syncing', listenerConfirmed: false, tasks: tasks };
    }
    return { state: tasks.length === 0 ? 'ready_empty' : 'ready', listenerConfirmed: true, tasks: tasks };
  }

  async listPrompts(sessionId: string, hostId?: string): Promise<SessionPromptsSnapshot> {
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/prompts`, hostId);
    try {
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
      return decodeSessionPromptsSnapshot(outcome.data);
    } catch (err) {
      if (err instanceof RemoteApiError && (err.httpStatus === 404 || err.bizCode === 40401)) {
        return { active: undefined, queued: [] };
      }
      throw err as Error;
    }
  }

  async submitPrompt(sessionId: string, request: SubmitPromptRequest, hostId?: string): Promise<PromptQueueItem> {
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, '/prompts', hostId,
      encodeSubmitPromptRequest(request));
    return decodePromptQueueItem(outcome.data);
  }

  async steerPrompt(sessionId: string, request: SubmitPromptRequest, hostId?: string): Promise<PromptQueueItem> {
    const revision: number = this.targetRevision;
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    this.requireReadyChannel(host, revision);
    if (this.hostMeta.get(host)?.protocolTier === 'legacy_2_4') {
      return await this.steerLegacyPrompt(sessionId, request, host);
    }
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/steer`, host);
    try {
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
        'POST',
        url,
        this.reqCtx(),
        encodeSubmitPromptRequest(request)
      );
      return decodePromptQueueItem(outcome.data);
    } catch (err) {
      const unsupportedLegacySteer: boolean = err instanceof RemoteApiError && (
        err.httpStatus === 404 ||
        (err.bizCode === 40001 && err.message.indexOf('unsupported action') >= 0)
      );
      if (!unsupportedLegacySteer) {
        throw err as Error;
      }
      this.requireReadyChannel(host, revision);
      return await this.steerLegacyPrompt(sessionId, request, host);
    }
  }

  private async steerLegacyPrompt(
    sessionId: string,
    request: SubmitPromptRequest,
    hostId: string
  ): Promise<PromptQueueItem> {
    const revision: number = this.targetRevision;
    const queued: PromptQueueItem = await this.submitPrompt(sessionId, request, hostId);
    if (queued.status === 'queued' && queued.promptId.length > 0) {
      this.requireReadyChannel(hostId, revision);
      await this.steerQueuedPrompts(sessionId, [queued.promptId], hostId);
      queued.status = 'running';
    }
    return queued;
  }

  async steerQueuedPrompts(sessionId: string, promptIds: string[], hostId?: string): Promise<SteerPromptsResult> {
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, '/prompts:steer', hostId,
      stringifyMap({ 'prompt_ids': promptIds }));
    const m: JsonMap | undefined = asJsonMap(outcome.data);
    return {
      steered: getBoolean(m, 'steered', true),
      promptIds: getStringArray(m, 'prompt_ids')
    };
  }

  async abortPrompt(sessionId: string, promptId: string, hostId?: string): Promise<boolean> {
    try {
      const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId,
        `/prompts/${RouteBuilder.encodePathSegment(promptId)}:abort`, hostId);
      return getBoolean(asJsonMap(outcome.data), 'aborted', true);
    } catch (err) {
      if (err instanceof RemoteApiError && err.httpStatus === 200 &&
        err.bizCode === RemoteErrorCode.PROMPT_ALREADY_COMPLETED) {
        return false;
      }
      throw err as Error;
    }
  }

  async startSideChatBtw(sessionId: string, hostId?: string): Promise<SideChatBtwResponse> {
    const mode: DataSourceMode = this.mode;
    const region: RelayRegion = this.region;
    const deviceId: string = this.activeDeviceId;
    const accountId: string = this.getAccountIdentity();
    const localOrigin: string = this.effectiveLocalBaseUrl();
    const localToken: string = mode === 'live_local' ? this.credentials.getLocalBearerToken() : '';
    const relayCookie: string = mode === 'live_relay' && accountId.length === 0 ? this.credentials.getRelayCookie(region) : '';
    const targetRevision: number = this.targetRevision;
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const focusRevision: number = focus.remoteFocusRevision;
    const isOriginalFocus: () => boolean = (): boolean => this.targetRevision === targetRevision &&
      focus.remoteFocusRevision === focusRevision && this.isCurrentRelayAccount() && this.getAccountIdentity() === accountId &&
      (mode === 'live_local' ? this.credentials.getLocalBearerToken() === localToken :
        accountId.length > 0 || this.credentials.getRelayCookie(region) === relayCookie);
    const resolvedHost: string = await this.resolveSessionHost(sessionId, hostId);
    if (!isOriginalFocus()) {
      throw this.supersededSelectionError();
    }
    const sessionPath: string = `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}`;
    const url: string = RouteBuilder.buildDeviceRestUrl(mode, region, deviceId, `${sessionPath}:btw`, resolvedHost, localOrigin);
    // The response still identifies an agent to clean up after the UI changes target.
    const ctx: RcpRequestContext = new BtwCreateRequestContext(mode, region, isOriginalFocus);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('POST', url, ctx);
    const agentId: string = getOptionalString(asJsonMap(outcome.data), 'agent_id')?.trim() ?? '';
    if (agentId.length === 0) {
      throw new RemoteApiError({ message: '远端响应缺少侧边提问的代理 ID。',
        bizCode: RemoteErrorCode.INVALID_RESPONSE, requestId: outcome.requestId });
    }
    const closePath: string = `${sessionPath}/agents/${RouteBuilder.encodePathSegment(agentId)}:close`;
    const closeUrl: string = RouteBuilder.buildDeviceRestUrl(mode, region, deviceId, closePath, resolvedHost, localOrigin);
    const key: string = stringifyJson([sessionId, agentId]);
    const handles: BoundBtwAgentHandle[] = this.btwAgentHandles.get(key) ?? [];
    const bound: BoundBtwAgentHandle = {
      url: closeUrl, mode: mode, region: region, accountId: accountId, deviceId: deviceId, hostId: resolvedHost,
      authorizeClose: (): boolean => {
        if (mode === 'live_relay') {
          return accountId.length > 0 && this.credentials.getRelayAccountId?.(region) === accountId &&
            this.credentials.getRelayCookie(region).length > 0 && !(this.relaySignedOut && this.region === region);
        }
        const storedOrigin: string = RouteBuilder.normalizeOrigin(this.credentials.getLocalBaseUrl());
        return this.credentials.getLocalBearerToken() === localToken && (storedOrigin.length > 0 ? storedOrigin === localOrigin :
          this.mode === 'live_local' && this.effectiveLocalBaseUrl() === localOrigin);
      }
    };
    handles.push(bound);
    this.btwAgentHandles.set(key, handles);
    if (!isOriginalFocus()) {
      void this.closeBoundBtwAgent(bound).catch((): void => {});
      throw this.supersededSelectionError();
    }
    return { agentId: agentId };
  }

  async closeAgent(sessionId: string, agentId: string, hostId?: string): Promise<boolean> {
    const key: string = stringifyJson([sessionId, agentId]);
    const host: string | undefined = hostId?.trim();
    const candidates: BoundBtwAgentHandle[] = (this.btwAgentHandles.get(key) ?? [])
      .filter((handle: BoundBtwAgentHandle): boolean => host === undefined || host === handle.hostId);
    if (candidates.length !== 1) {
      return false;
    }
    return this.closeBoundBtwAgent(candidates[0]);
  }

  private closeBoundBtwAgent(bound: BoundBtwAgentHandle): Promise<boolean> {
    if (bound.result !== undefined) {
      return Promise.resolve(bound.result);
    }
    if (bound.inFlight !== undefined) {
      return bound.inFlight;
    }
    this.pendingBtwCloses.add(bound);
    if (bound.authorizeClose?.() !== true) {
      return Promise.resolve(false);
    }
    const pending: Promise<boolean> = this.requestBtwClose(bound).finally((): void => {
      bound.inFlight = undefined;
    });
    bound.inFlight = pending;
    return pending;
  }

  private async requestBtwClose(bound: BoundBtwAgentHandle): Promise<boolean> {
    const ctx: RcpRequestContext = { mode: bound.mode, region: bound.region, suppressHealthSignals: true };
    let closed: boolean;
    try {
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('POST', bound.url, ctx);
      if (!getBoolean(asJsonMap(outcome.data), 'closed', true)) {
        return false;
      }
      closed = true;
    } catch (err) {
      if (!(err instanceof RemoteApiError)) {
        throw err as Error;
      }
      if (err.bizCode === RemoteErrorCode.AGENT_CANNOT_CLOSE) {
        closed = false;
      } else if (err.bizCode === RemoteErrorCode.SESSION_NOT_FOUND || (err.httpStatus === 404 && err.bizCode === 404)) {
        closed = true;
      } else {
        throw err as Error;
      }
    }
    bound.result = closed;
    bound.authorizeClose = undefined;
    this.pendingBtwCloses.delete(bound);
    return closed;
  }

  private reconcileBtwCloses(hostId?: string): void {
    this.pendingBtwCloses.forEach((bound: BoundBtwAgentHandle): void => {
      if (bound.mode === this.mode && bound.region === this.region && bound.deviceId === this.activeDeviceId &&
        bound.accountId === this.getAccountIdentity() && (hostId === undefined || hostId === bound.hostId)) {
        void this.closeBoundBtwAgent(bound).catch((): void => {});
      }
    });
  }

  async predictPrompt(sessionId: string, request: PredictPromptRequest, hostId?: string): Promise<PredictPromptResponse> {
    const body: string = stringifyMap({ 'prediction_id': request.predictionId, 'expected_turn_id': request.expectedTurnId });
    try {
      const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':predict-prompt', hostId, body, 60000);
      return { prediction: getOptionalString(asJsonMap(outcome.data), 'prediction') ?? '' };
    } catch (err) {
      if (err instanceof RemoteApiError && (err.httpStatus === 404 || err.httpStatus === 405)) {
        return { prediction: '' };
      }
      throw err as Error;
    }
  }

  async cancelPromptPrediction(sessionId: string, request: CancelPromptPredictionRequest, hostId?: string): Promise<boolean> {
    const body: JsonMap = { 'prediction_id': request.predictionId };
    if (request.reason !== undefined) {
      body['reason'] = request.reason;
    }
    try {
      const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId, ':cancel-prompt-prediction', hostId,
        stringifyMap(body));
      return getBoolean(asJsonMap(outcome.data), 'cancelled');
    } catch (err) {
      if (err instanceof RemoteApiError && (err.httpStatus === 404 || err.httpStatus === 405)) {
        return false;
      }
      throw err as Error;
    }
  }

  private async requestContext(sessionId: string, path: string, request?: ListContextItemsRequest,
    hostId?: string): Promise<JsonRaw> {
    const query: QueryPair[] = [];
    if (request?.agentId !== undefined) {
      query.push({ key: 'agent_id', value: request.agentId });
    }
    if (request?.role !== undefined) {
      query.push({ key: 'role', value: request.role });
    }
    if (request?.offset !== undefined) {
      query.push({ key: 'offset', value: String(request.offset) });
    }
    if (request?.limit !== undefined) {
      query.push({ key: 'limit', value: String(request.limit) });
    }
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/context/${path}`,
      hostId, query);
    try {
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
      return outcome.data;
    } catch (err) {
      if (err instanceof RemoteApiError && (err.httpStatus === 405 || (err.httpStatus === 404 && err.bizCode === 404))) {
        throw new RemoteApiError({ message: '这台电脑的 Kimi Code 暂不支持上下文检查器。',
          httpStatus: err.httpStatus, bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED, requestId: err.requestId });
      }
      throw err as Error;
    }
  }

  async getContextSummary(sessionId: string, agentId?: string, hostId?: string): Promise<ContextSummarySnapshot> {
    return decodeContextSummary(await this.requestContext(sessionId, 'summary', { agentId: agentId }, hostId));
  }

  async listContextItems(sessionId: string, request?: ListContextItemsRequest, hostId?: string): Promise<ContextItemsPage> {
    return decodeContextItemsPage(await this.requestContext(sessionId, 'items', request, hostId));
  }

  async getContextItemDetail(sessionId: string, itemId: string, agentId?: string, hostId?: string): Promise<ContextItemDetail> {
    return decodeContextItemDetail(await this.requestContext(sessionId, `items/${RouteBuilder.encodePathSegment(itemId)}`,
      { agentId: agentId }, hostId));
  }

  async listPendingInteractions(sessionId: string, hostId?: string): Promise<InteractionState[]> {
    const revision: number = this.targetRevision;
    const host: string = hostId?.trim() ?? this.realtimeSessionHosts.get(sessionId) ??
      await this.resolveSessionHost(sessionId);
    if (revision !== this.targetRevision || !this.isCurrentRelayAccount()) {
      throw this.supersededSelectionError();
    }
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/interactions`, host);
    let outcome: EnvelopeOutcome;
    try {
      outcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    } catch (err) {
      if (err instanceof RemoteApiError && (err.httpStatus === 404 || err.bizCode === 40401)) {
        return [];
      }
      throw err as Error;
    }
    const items: JsonList = unwrapList(outcome.data, ['items']);
    if (items.length > 0) {
      this.bindSessionHost(sessionId, host);
    }
    const interactions: InteractionState[] = [];
    for (let i: number = 0; i < items.length; i++) {
      const interaction: InteractionState | undefined = decodeInteractionState(items[i], sessionId, 'main');
      if (interaction !== undefined) {
        this.rememberInteractionKind(sessionId, host, interaction);
        interactions.push(interaction);
      }
    }
    return interactions;
  }

  private rememberInteractionKind(sessionId: string, hostId: string, interaction: InteractionState): void {
    if (interaction.isSupported) {
      return;
    }
    this.unsupportedInteractions.add(JSON.stringify([hostId, sessionId, interaction.interactionId]));
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (focus.activeSessionId === sessionId && focus.activeHostId === hostId) {
      focus.setUnsupportedInteraction(interaction.interactionId);
    }
  }

  private requireSupportedInteraction(sessionId: string, interactionId: string, hostId: string): void {
    if (this.unsupportedInteractions.has(JSON.stringify([hostId, sessionId, interactionId]))) {
      throw new RemoteApiError({ message: '当前版本无法处理这种远端交互。', bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
    }
  }

  async respondApproval(
    sessionId: string,
    interactionId: string,
    request: ApprovalDecisionRequest,
    hostId?: string
  ): Promise<InteractionRespondResult> {
    const revision: number = this.targetRevision;
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    this.requireSupportedInteraction(sessionId, interactionId, host);
    this.requireReadyChannel(host, revision);
    const url: string = this.deviceUrl(
      `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/interactions/${RouteBuilder.encodePathSegment(interactionId)}`,
      host
    );
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      encodeApprovalDecisionRequest(request)
    );
    return decodeInteractionRespondResult(outcome.data);
  }

  async respondQuestion(
    sessionId: string,
    interactionId: string,
    request: QuestionAnswerRequest,
    hostId?: string
  ): Promise<InteractionRespondResult> {
    const revision: number = this.targetRevision;
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    this.requireSupportedInteraction(sessionId, interactionId, host);
    this.requireReadyChannel(host, revision);
    const url: string = this.deviceUrl(
      `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/interactions/${RouteBuilder.encodePathSegment(interactionId)}`,
      host
    );
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      encodeQuestionAnswerRequest(request)
    );
    return decodeInteractionRespondResult(outcome.data);
  }

  async watchTaskOutput(
    sessionId: string,
    agentId: string,
    taskId: string,
    sinceOffset?: number,
    tailBytes?: number,
    hostId?: string
  ): Promise<TaskState> {
    const revision: number = this.targetRevision;
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    const socket: RcSocketEngine = this.requireTaskSocket(host, revision);
    const targetAgent: string = agentId || 'main';
    const key: string = this.cacheKey(sessionId, targetAgent, host);
    const outputKey: string = this.taskOutputKey(key, taskId);
    const cachedOffset: number = this.taskOutputCache.get(outputKey)?.offset ?? 0;
    const resp: WsResponseFrame = await socket.watchTaskOutput(
      sessionId, targetAgent, taskId, Math.max(sinceOffset ?? 0, cachedOffset), tailBytes ?? TASK_OUTPUT_TAIL_BYTES
    );
    if (revision !== this.targetRevision || !this.isCurrentRelayAccount() || this.realtimeChannels.get(host)?.engine !== socket) {
      throw this.supersededSelectionError();
    }
    const task: TaskState = resp.task ?? this.taskCache.get(key)?.find((item: TaskState): boolean => item.taskId === taskId)
      ?? new TaskState();
    task.taskId = taskId;
    task.sessionId = sessionId;
    task.agentId = targetAgent;
    if (resp.task !== undefined) {
      this.upsertCachedTask(key, task);
    } else {
      this.applyTaskOutput(task, this.taskOutputCache.get(outputKey));
    }
    return task;
  }

  async unwatchTaskOutput(sessionId: string, agentId: string, taskId: string, hostId?: string): Promise<void> {
    const host: string | undefined = this.realtimeSessionHosts.get(sessionId);
    if (host !== undefined && (hostId === undefined || host === hostId.trim())) {
      await this.realtimeChannels.get(host)?.engine.unwatchTaskOutput(sessionId, agentId, taskId);
    }
  }

  async stopTask(sessionId: string, agentId: string, taskId: string, hostId?: string): Promise<TaskState> {
    return this.runTaskAction('stop', sessionId, agentId, taskId, hostId);
  }

  async backgroundTask(sessionId: string, agentId: string, taskId: string, hostId?: string): Promise<TaskState> {
    return this.runTaskAction('background', sessionId, agentId, taskId, hostId);
  }

  private async runTaskAction(
    action: 'stop' | 'background',
    sessionId: string,
    agentId: string,
    taskId: string,
    hostId?: string
  ): Promise<TaskState> {
    const revision: number = this.targetRevision;
    const host: string = await this.resolveSessionHost(sessionId, hostId);
    const socket: RcSocketEngine = this.requireTaskSocket(host, revision);
    const key: string = this.cacheKey(sessionId, agentId, host);
    const resp: WsResponseFrame = action === 'stop'
      ? await socket.stopTask(sessionId, agentId, taskId)
      : await socket.backgroundTask(sessionId, agentId, taskId);
    if (revision !== this.targetRevision || !this.isCurrentRelayAccount() || this.realtimeChannels.get(host)?.engine !== socket) {
      throw this.supersededSelectionError();
    }
    const task: TaskState | undefined = resp.task;
    if (task === undefined || task.taskId !== taskId || (task.sessionId.length > 0 && task.sessionId !== sessionId) ||
      (action === 'stop' ? task.status !== 'ended' : !task.detached)) {
      throw new RemoteApiError({
        message: action === 'stop' ? '电脑未确认任务已停止。' : '电脑未确认任务已转入后台。',
        bizCode: RemoteErrorCode.INVALID_RESPONSE, requestId: resp.requestId
      });
    }
    const cached: TaskState | undefined = this.taskCache.get(key)?.find((item: TaskState): boolean => item.taskId === taskId);
    task.sessionId = sessionId;
    task.agentId = agentId || 'main';
    if (task.kind === 'subagent' && task.childAgentId.length === 0 && cached !== undefined) {
      task.childAgentId = cached.childAgentId;
    }
    this.upsertCachedTask(key, task);
    return task;
  }

  async listSessionFiles(sessionId: string, request?: FsListRequest, hostId?: string): Promise<FsListResponse> {
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/fs:list`, hostId);
    try {
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
        'POST',
        url,
        this.reqCtx(),
        encodeFsListRequest(request)
      );
      return decodeFsListResponse(outcome.data);
    } catch (err) {
      if (!(err instanceof RemoteApiError) || (err.httpStatus !== 404 && err.bizCode !== 40401)) {
        throw err as Error;
      }
      const targetDir: string = await this.resolveHostFilePath(sessionId, request?.path ?? '', hostId);
      if (targetDir.length === 0) {
        throw err as Error;
      }
      const browsed: HostBrowseResult = await this.browseHostDirectories(targetDir, hostId);
      const items: FsEntry[] = [];
      for (const entry of browsed.entries) {
        const item: FsEntry = {
          name: entry.name,
          path: entry.path,
          kind: entry.isDir ? 'directory' : 'file',
          isDirectory: entry.isDir,
          size: 0,
          modifiedAt: ''
        };
        items.push(item);
      }
      const fallbackRes: FsListResponse = { items: items, truncated: false };
      return fallbackRes;
    }
  }

  private async readHostFileFallback(sessionId: string, request: FsReadRequest, host: string,
    ctx: RcpRequestContext, knownMedia: boolean): Promise<FsReadResponse | undefined> {
    const absPath: string = await this.resolveHostFilePath(sessionId, request.path, host);
    if (ctx.isCurrent?.() !== true) {
      throw this.supersededSelectionError();
    }
    if (absPath.length === 0) {
      return undefined;
    }
    const url: string = this.deviceUrl('/api/v1/fs:content', host, [{ key: 'path', value: absPath }]);
    return this.readRangedPreview(url, request, ctx, knownMedia);
  }

  private async readRangedPreview(url: string, request: FsReadRequest, ctx: RcpRequestContext,
    knownMedia: boolean): Promise<FsReadResponse> {
    const offset: number = request.offset ?? 0;
    const length: number = request.length ?? (knownMedia ? 1 : FILE_PREVIEW_BYTES);
    if (!Number.isSafeInteger(offset) || offset < 0 || !Number.isSafeInteger(length) || length <= 0 ||
      length > FS_READ_MAX_BYTES || !Number.isSafeInteger(offset + length)) {
      throw new RemoteApiError({
        message: '无效的文件读取范围。', bizCode: RemoteErrorCode.VALIDATION_FAILED, recoverable: false
      });
    }
    const autoPreview: boolean = request.encoding === undefined && request.offset === undefined && request.length === undefined;
    const range: RcpFileRange = await this.rcpClient.readFileRange(url, ctx, offset, length, autoPreview);
    const media: boolean = knownMedia || isPreviewMediaMime(range.mime);
    const binary: boolean = media || hasBinaryBytes(range.bytes);
    if (binary && request.encoding === 'utf-8') {
      throw new RemoteApiError({
        message: '二进制文件不能按 UTF-8 读取。', bizCode: RemoteErrorCode.BINARY_FILE_UTF8_REJECTED, recoverable: false
      });
    }
    const base64: boolean = request.encoding === 'base64' || (request.encoding === 'auto' && binary);
    const result: FsReadResponse = {
      path: request.path,
      content: base64 ? new util.Base64Helper().encodeToStringSync(new Uint8Array(range.bytes)) :
        (binary ? '' : util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(range.bytes))),
      encoding: base64 ? 'base64' : 'utf-8',
      mime: range.mime || (binary ? 'application/octet-stream' : 'text/plain'),
      size: range.size,
      truncated: range.truncated && !(autoPreview && media),
      isBinary: binary,
      etag: range.etag
    };
    return result;
  }

  private readSessionFileEnvelope(sessionId: string, request: FsReadRequest, host: string,
    ctx: RcpRequestContext): Promise<EnvelopeOutcome> {
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/fs:read`, host);
    return this.rcpClient.requestDeviceEnvelope('POST', url, ctx, encodeFsReadRequest(request));
  }

  private isSessionFileRouteUnavailable(err: RemoteApiError): boolean {
    return err.httpStatus === 404 || err.bizCode === RemoteErrorCode.SESSION_NOT_FOUND ||
      (err.bizCode === RemoteErrorCode.VALIDATION_FAILED && /unsupported action: read\b/i.test(err.message));
  }

  private async readCompatibleFileRange(sessionId: string, request: FsReadRequest, host: string,
    ctx: RcpRequestContext, knownMedia: boolean, allowExternalSymlinks: boolean): Promise<FsReadResponse | undefined> {
    const path: string = request.path.trim();
    if (path.startsWith('/')) {
      return allowExternalSymlinks ? this.readHostFileFallback(sessionId, request, host, ctx, knownMedia) : undefined;
    }
    try {
      return await this.readRangedPreview(this.sessionFileDownloadUrl(sessionId, path, host, allowExternalSymlinks),
        request, ctx, knownMedia);
    } catch (err) {
      if (!allowExternalSymlinks || ctx.isCurrent?.() !== true || !(err instanceof RemoteApiError) ||
        !this.isSessionFileRouteUnavailable(err)) {
        throw err as Error;
      }
      const fallback: FsReadResponse | undefined = await this.readHostFileFallback(sessionId, request, host, ctx, knownMedia);
      if (fallback === undefined) {
        throw err;
      }
      return fallback;
    }
  }

  private async probeLargeSessionFile(sessionId: string, request: FsReadRequest, host: string,
    ctx: RcpRequestContext, allowExternalSymlinks: boolean, limitError: RemoteApiError): Promise<FsReadResponse> {
    let probed: FsReadResponse | undefined;
    try {
      probed = await this.readCompatibleFileRange(sessionId, request, host, ctx, false, allowExternalSymlinks);
    } catch (err) {
      if (ctx.isCurrent?.() !== true || (err instanceof RemoteApiError &&
        (err.httpStatus === 404 || err.bizCode === RemoteErrorCode.PATH_NOT_FOUND))) {
        throw err as Error;
      }
      throw limitError;
    }
    if (probed === undefined) {
      throw limitError;
    }
    if (isPreviewMediaMime(probed.mime)) {
      return probed;
    }
    if (probed.isBinary || probed.mime.toLowerCase() === 'application/octet-stream') {
      throw limitError;
    }
    probed.size = Math.max(probed.size, extractReportedFileSize(limitError.message));
    probed.truncated = true;
    probed.isBinary = false;
    return probed;
  }

  async readSessionFile(sessionId: string, request: FsReadRequest, hostId?: string): Promise<FsReadResponse> {
    const path: string = request.path.trim();
    const preview: boolean = request.offset === undefined && request.length === undefined && request.encoding === undefined;
    const allowExternalSymlinks: boolean = request.allowExternalSymlinks !== false;
    const knownMedia: boolean = preview && /\.(pdf|png|jpe?g|gif|webp|bmp|heic|heif|ico|avif)$/i.test(path);
    const host: string = hostId?.trim() ?? this.realtimeSessionHosts.get(sessionId) ?? this.resolveHostId();
    const ctx: RcpRequestContext = this.reqCtx();
    if (knownMedia) {
      const media: FsReadResponse | undefined = await this.readCompatibleFileRange(
        sessionId, request, host, ctx, true, allowExternalSymlinks);
      if (media !== undefined) {
        return media;
      }
    }
    const readRequest: FsReadRequest = {
      path: request.path,
      offset: request.offset,
      length: preview ? FILE_PREVIEW_BYTES : request.length,
      encoding: request.encoding,
      allowExternalSymlinks: allowExternalSymlinks
    };
    try {
      const outcome: EnvelopeOutcome = await this.readSessionFileEnvelope(sessionId, readRequest, host, ctx);
      const decoded: FsReadResponse = decodeFsReadResponse(outcome.data);
      if (preview && decoded.encoding === 'base64') {
        if (isPreviewMediaMime(decoded.mime)) {
          decoded.isBinary = true;
          decoded.truncated = false;
        }
        if (decoded.isBinary) {
          decoded.content = '';
        }
      }
      return decoded;
    } catch (err) {
      if (!(err instanceof RemoteApiError) || ctx.isCurrent?.() !== true) {
        throw err as Error;
      }
      if (preview && err.bizCode === RemoteErrorCode.FILE_TOO_LARGE) {
        return await this.probeLargeSessionFile(sessionId, request, host, ctx, allowExternalSymlinks, err);
      }
      if (this.isSessionFileRouteUnavailable(err) ||
        (path.startsWith('/') && err.bizCode === RemoteErrorCode.PATH_ESCAPES_WORKSPACE)) {
        const fallback: FsReadResponse | undefined = await this.readCompatibleFileRange(
          sessionId, request, host, ctx, false, allowExternalSymlinks);
        if (fallback !== undefined) {
          return fallback;
        }
      }
      throw err;
    }
  }

  async searchSessionFiles(sessionId: string, request: FsSearchRequest, hostId?: string): Promise<FsSearchResponse> {
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/fs:search`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      encodeFsSearchRequest(request)
    );
    return decodeFsSearchResponse(outcome.data);
  }

  async grepSessionFiles(sessionId: string, request: FsGrepRequest, hostId?: string): Promise<FsGrepResponse> {
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/fs:grep`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(45000),
      encodeFsGrepRequest(request)
    );
    return decodeFsGrepResponse(outcome.data);
  }

  async suggestWorkspaceFiles(workspace: string, request: FsSuggestRequest, hostId?: string): Promise<FsSearchResponse> {
    const url: string = this.deviceUrl('/api/v1/workspace/fs:suggest', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      encodeFsSuggestRequest(workspace, request)
    );
    return decodeFsSearchResponse(outcome.data);
  }

  async getGitStatus(sessionId: string, request?: GitStatusRequest, hostId?: string): Promise<GitStatusResponse> {
    const payload: JsonMap = {};
    if (request !== undefined) {
      if (request.root !== undefined) {
        payload['root'] = request.root;
      }
      if (request.paths !== undefined) {
        payload['paths'] = request.paths;
      }
      if (request.includePullRequest !== undefined) {
        payload['include_pull_request'] = request.includePullRequest;
      }
    }
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/fs:git_status`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      stringifyJson(payload)
    );
    return decodeGitStatusResponse(outcome.data);
  }

  async getPullRequest(sessionId: string, root?: string, hostId?: string): Promise<GitPullRequestInfo | undefined> {
    const payload: JsonMap = {};
    if (root !== undefined) {
      payload['root'] = root;
    }
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/fs:pull_request`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      stringifyJson(payload)
    );
    return decodeGitPullRequestInfo(outcome.data);
  }

  async getFileDiff(sessionId: string, request: FileDiffRequest, hostId?: string): Promise<FileDiffResponse> {
    const payload: JsonMap = { 'path': request.path };
    if (request.root !== undefined) {
      payload['root'] = request.root;
    }
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/fs:diff`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      stringifyJson(payload)
    );
    return decodeFileDiffResponse(outcome.data);
  }

  async getTurnFileChanges(
    sessionId: string,
    turnNumber: number,
    hostId?: string
  ): Promise<TurnFileHistoryChangesResponse> {
    const legacy: boolean = this.hostMeta.get(this.resolveHostId(hostId))?.protocolTier === 'legacy_2_4';
    const url: string = this.deviceUrl(
      `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/file-history/changes`,
      hostId,
      [{ key: legacy ? 'turn_id' : 'turn_number', value: String(turnNumber) }]
    );
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeTurnFileHistoryChanges(outcome.data);
  }

  async getTurnFileContent(
    sessionId: string,
    turnNumber: number,
    path: string,
    phase?: TurnFileHistoryPhase,
    hostId?: string
  ): Promise<TurnFileHistoryContent> {
    const legacy: boolean = this.hostMeta.get(this.resolveHostId(hostId))?.protocolTier === 'legacy_2_4';
    const query: QueryPair[] = [
      { key: legacy ? 'turn_id' : 'turn_number', value: String(turnNumber) },
      { key: 'path', value: path }
    ];
    if (phase !== undefined) {
      query.push({ key: 'phase', value: legacy ? (phase === 'before' ? 'start' : 'end') : phase });
    }
    const url: string = this.deviceUrl(
      `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/file-history/content`,
      hostId,
      query
    );
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeTurnFileHistoryContent(outcome.data);
  }

  async uploadFile(payload: UploadFilePayload, hostId?: string): Promise<UploadedFileMeta> {
    const url: string = this.deviceUrl('/api/v1/files', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.uploadMultipart(
      url,
      payload.fileName,
      payload.mimeType,
      payload.content,
      this.reqCtx(60000)
    );
    return decodeUploadedFileMeta(outcome.data);
  }

  async deleteUploadedFile(fileId: string, hostId?: string): Promise<boolean> {
    const url: string = this.deviceUrl(`/api/v1/files/${RouteBuilder.encodePathSegment(fileId)}`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('DELETE', url, this.reqCtx());
    return getBoolean(asJsonMap(outcome.data), 'deleted', true);
  }

  async downloadUploadedFileBytes(fileId: string, hostId?: string): Promise<ArrayBuffer> {
    const url: string = this.deviceUrl(`/api/v1/files/${RouteBuilder.encodePathSegment(fileId)}`, hostId);
    return await this.rcpClient.downloadBinary('GET', url, this.binaryContext('file'));
  }

  private sessionFileDownloadUrl(sessionId: string, path: string, hostId: string,
    allowExternalSymlinks: boolean = true): string {
    const encodedPath: string = RouteBuilder.encodeRelativePath(path);
    const query: QueryPair[] = allowExternalSymlinks ? [{ key: 'allow_external_symlinks', value: 'true' }] : [];
    return this.deviceUrl(
      `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/fs/${encodedPath}:download`, hostId, query);
  }

  private async downloadRelayOriginalFile(sessionId: string, path: string, host: string,
    ctx: RcpRequestContext): Promise<ArrayBuffer> {
    const request: FsReadRequest = {
      path: path, length: FS_READ_MAX_BYTES, encoding: 'base64', allowExternalSymlinks: true
    };
    let outcome: EnvelopeOutcome;
    try {
      outcome = await this.readSessionFileEnvelope(sessionId, request, host, ctx);
    } catch (err) {
      if (err instanceof RemoteApiError && !err.isAuthExpired() && err.bizCode !== RemoteErrorCode.PATH_NOT_FOUND &&
        (this.isSessionFileRouteUnavailable(err) || err.bizCode === RemoteErrorCode.PATH_ESCAPES_WORKSPACE)) {
        throw new RemoteApiError({
          message: '公网连接无法获取原始文件。', bizCode: RemoteErrorCode.ORIGINAL_FILE_UNAVAILABLE,
          requestId: err.requestId, recoverable: false
        });
      }
      throw err as Error;
    }
    const data: JsonMap | undefined = asJsonMap(outcome.data);
    const size: number = getOptionalNumber(data, 'size') ?? -1;
    const content: string | undefined = getOptionalString(data, 'content');
    if (size > FS_READ_MAX_BYTES) {
      throw new RemoteApiError({
        message: '文件超过远端读取上限。', bizCode: RemoteErrorCode.FILE_TOO_LARGE,
        requestId: outcome.requestId, recoverable: false
      });
    }
    const invalid: RemoteApiError = new RemoteApiError({
      message: '远端返回的文件数据不完整。', bizCode: RemoteErrorCode.INVALID_RESPONSE, requestId: outcome.requestId
    });
    if (!Number.isSafeInteger(size) || size < 0 || content === undefined ||
      getString(data, 'encoding') !== 'base64' || getOptionalBoolean(data, 'truncated') !== false ||
      content.length !== Math.ceil(size / 3) * 4 || !/^[A-Za-z0-9+/]*={0,2}$/.test(content)) {
      throw invalid;
    }
    if (size === 0) {
      return new ArrayBuffer(0);
    }
    let bytes: Uint8Array;
    try {
      bytes = new util.Base64Helper().decodeSync(content);
    } catch (_err) {
      throw invalid;
    }
    if (bytes.byteLength !== size) {
      throw invalid;
    }
    return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
  }

  private async downloadSessionBinaryFile(sessionId: string, path: string, host: string,
    ctx: RcpRequestContext): Promise<ArrayBuffer> {
    if (!path.startsWith('/')) {
      const url: string = this.sessionFileDownloadUrl(sessionId, path, host);
      try {
        return await this.rcpClient.downloadBinary('GET', url, ctx);
      } catch (err) {
        if (ctx.isCurrent?.() !== true || !(err instanceof RemoteApiError) ||
          (err.httpStatus !== 404 && err.bizCode !== RemoteErrorCode.SESSION_NOT_FOUND)) {
          throw err as Error;
        }
        path = await this.resolveHostFilePath(sessionId, path, host);
        if (ctx.isCurrent?.() !== true) {
          throw this.supersededSelectionError();
        }
        if (path.length === 0) {
          throw err;
        }
      }
    }
    const url: string = this.deviceUrl('/api/v1/fs:content', host, [{ key: 'path', value: path }]);
    return this.rcpClient.downloadBinary('GET', url, ctx);
  }

  async downloadSessionFileBytes(sessionId: string, path: string, hostId?: string): Promise<ArrayBuffer> {
    const trimmedPath: string = path.trim();
    const host: string = this.resolveHostId(hostId);
    const ctx: RcpRequestContext = this.binaryContext('file');
    if (ctx.mode === 'live_relay' && /\.(?:html?|xhtml|[cm]?jsx?|css)$/i.test(trimmedPath)) {
      return this.downloadRelayOriginalFile(sessionId, trimmedPath, host, ctx);
    }
    ctx.requireOriginalFile = true;
    try {
      return await this.downloadSessionBinaryFile(sessionId, trimmedPath, host, ctx);
    } catch (err) {
      if (ctx.isCurrent?.() !== true || !(err instanceof RemoteApiError) ||
        err.bizCode !== RemoteErrorCode.ORIGINAL_FILE_UNAVAILABLE) {
        throw err as Error;
      }
      return this.downloadRelayOriginalFile(sessionId, trimmedPath, host, ctx);
    }
  }

  async downloadSessionMediaBytes(sessionId: string, fileId: string, hostId?: string): Promise<ArrayBuffer> {
    const url: string = this.deviceUrl(
      `/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/media/${RouteBuilder.encodePathSegment(fileId)}`,
      hostId
    );
    try {
      return await this.rcpClient.downloadBinary('GET', url, this.binaryContext('media'));
    } catch (err) {
      if (err instanceof RemoteApiError && (err.httpStatus === 404 || err.bizCode === 40401)) {
        return await this.downloadUploadedFileBytes(fileId, hostId);
      }
      throw err as Error;
    }
  }

  async exportSessionArchive(
    sessionId: string,
    request?: ExportSessionRequest,
    hostId?: string
  ): Promise<ArrayBuffer> {
    const payload: JsonMap = {};
    if (request !== undefined) {
      if (request.webLog !== undefined) {
        payload['web_log'] = request.webLog;
      }
      if (request.desktop !== undefined) {
        payload['desktop'] = request.desktop;
      }
    }
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/export`, hostId);
    return await this.rcpClient.downloadBinary('POST', url, this.binaryContext('export'), stringifyJson(payload));
  }

  private binaryContext(kind: 'file' | 'media' | 'export'): RcpRequestContext {
    const ctx: RcpRequestContext = this.reqCtx(60000);
    ctx.binaryResponse = kind;
    return ctx;
  }

  async getHostHome(hostId?: string): Promise<HostHomeResult> {
    const url: string = this.deviceUrl('/api/v1/fs:home', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeHostHomeResult(outcome.data);
  }

  async browseHostDirectories(path?: string, hostId?: string): Promise<HostBrowseResult> {
    const query: QueryPair[] = (path !== undefined && path.length > 0) ? [{ key: 'path', value: path }] : [];
    const url: string = this.deviceUrl('/api/v1/fs:browse', hostId, query);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeHostBrowseResult(outcome.data);
  }

  async createHostDirectory(path: string, hostId?: string): Promise<string> {
    const trimmedPath: string = path.trim();
    if (trimmedPath.length === 0) {
      throw new RemoteApiError({
        message: '请输入合法的绝对目录路径',
        httpStatus: 400,
        bizCode: RemoteErrorCode.VALIDATION_FAILED
      });
    }
    const url: string = this.deviceUrl('/api/v1/fs:mkdir', hostId);
    try {
      const payload: JsonMap = {};
      payload['path'] = trimmedPath;
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
        'POST', url, this.reqCtx(), stringifyJson(payload)
      );
      const createdPath: string = getString(asJsonMap(outcome.data), 'path').trim();
      return createdPath.length > 0 ? createdPath : trimmedPath;
    } catch (err) {
      if (err instanceof RemoteApiError) {
        switch (err.bizCode) {
          case RemoteErrorCode.VALIDATION_FAILED:
            err.message = '请输入合法的绝对目录路径';
            break;
          case RemoteErrorCode.PATH_NOT_FOUND:
            err.message = '上级目录不存在';
            break;
          case 40411:
            err.message = '没有在该目录创建文件夹的权限';
            break;
          case RemoteErrorCode.PATH_ALREADY_EXISTS:
            err.message = '同名文件夹已存在';
            break;
          default:
            break;
        }
      }
      throw err as Error;
    }
  }

  private unsupportedBrowserError(): RemoteApiError {
    return new RemoteApiError({
      message: '当前公网远程协议暂未开放桌面内置浏览器远端控制能力。',
      bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED,
      recoverable: false
    });
  }

  async getBrowserState(_sessionId: string): Promise<BrowserTabState> {
    throw this.unsupportedBrowserError();
  }

  async navigateBrowser(_sessionId: string, _url: string): Promise<BrowserTabState> {
    throw this.unsupportedBrowserError();
  }

  async setBrowserViewport(_sessionId: string, _viewport: BrowserViewportPreset): Promise<BrowserTabState> {
    throw this.unsupportedBrowserError();
  }

  async setBrowserTakeover(_sessionId: string, _manualTakeover: boolean): Promise<BrowserTabState> {
    throw this.unsupportedBrowserError();
  }

  async submitBrowserAnnotation(_sessionId: string, _annotation: BrowserElementAnnotation): Promise<void> {
    throw this.unsupportedBrowserError();
  }

  async getConfig(hostId?: string): Promise<GlobalConfigSnapshot> {
    const url: string = this.deviceUrl('/api/v1/config', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeGlobalConfigSnapshot(outcome.data);
  }

  async updateConfig(patch: GlobalConfigPatch, hostId?: string): Promise<GlobalConfigSnapshot> {
    const host: string = this.resolveHostId(hostId);
    const capturedRevision: number = this.targetRevision;
    const accountId: string = this.getAccountIdentity();
    const capturedUrl: string = this.deviceUrl('/api/v1/config', host);
    const capturedCtx: RcpRequestContext = this.reqCtx();
    const isCurrent: () => boolean = (): boolean => this.targetRevision === capturedRevision &&
      this.isCurrentRelayAccount() && this.getAccountIdentity() === accountId;
    capturedCtx.isCurrent = isCurrent;
    const queueKey: string = stringifyJson([this.mode, this.region, accountId, this.activeDeviceId, host]);
    return this.enqueueHostWrite(queueKey, async (): Promise<GlobalConfigSnapshot> => {
      if (!isCurrent()) {
        throw new RemoteApiError({
          message: '目标电脑已切换，已取消过期配置写入。',
          bizCode: RemoteErrorCode.TARGET_SELECTION_SUPERSEDED,
          recoverable: false
        });
      }
      let existingModels: string | undefined = undefined;
      let secondaryDefaultKey: 'defaultModel' | 'default_model' = 'defaultModel';
      const changesSecondary: boolean = patch.secondaryDefaultModel !== undefined || patch.secondaryModel !== undefined ||
        patch.secondaryModelsRawJson !== undefined;
      if (changesSecondary) {
        const current: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', capturedUrl, capturedCtx);
        const secondary: JsonMap | undefined = getMap(asJsonMap(current.data), 'secondary_model');
        existingModels = stringifyJson(getMap(secondary, 'models'));
        if (getOptionalString(secondary, 'defaultModel') === undefined && secondary?.['default_model'] !== undefined) {
          secondaryDefaultKey = 'default_model';
        }
      }
      if (!isCurrent()) {
        throw new RemoteApiError({
          message: '目标电脑已切换，已取消过期配置写入。',
          bizCode: RemoteErrorCode.TARGET_SELECTION_SUPERSEDED,
          recoverable: false
        });
      }
      const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
        'POST', capturedUrl, capturedCtx, encodeGlobalConfigPatch(patch, existingModels, false, secondaryDefaultKey)
      );
      let snapshot: GlobalConfigSnapshot = decodeGlobalConfigSnapshot(outcome.data);
      const requestedEffort: string | undefined = encodeThinkingConfigPatch(patch)?.effort;
      if (changesSecondary || (requestedEffort !== undefined && snapshot.thinkingEffort !== requestedEffort)) {
        const readback: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', capturedUrl, capturedCtx);
        snapshot = decodeGlobalConfigSnapshot(readback.data);
      }
      const rawMap: JsonMap | undefined = asJsonMap(outcome.data);
      const expMap: JsonMap | undefined = getMap(rawMap, 'experimental');
      const touchedPrediction: boolean = patch.experimentalPromptPrediction !== undefined ||
        (patch.experimental !== undefined && patch.experimental['prompt_prediction'] !== undefined) ||
        (expMap !== undefined && expMap['prompt_prediction'] !== undefined);
      if (touchedPrediction && isCurrent()) {
        const cachedMeta: ServerMeta | undefined = this.hostMeta.get(host);
        if (cachedMeta !== undefined) {
          cachedMeta.experimentalPromptPrediction = snapshot.experimentalPromptPrediction;
          cachedMeta.experimentalFlags['prompt_prediction'] = snapshot.experimentalPromptPrediction;
        }
        if (host === this.resolveHostId()) {
          this.capabilities.experimentalPromptPrediction = snapshot.experimentalPromptPrediction;
        }
      }
      return snapshot;
    });
  }

  private async enqueueHostWrite<T>(queueKey: string, write: () => Promise<T>): Promise<T> {
    const prev: Promise<void> = this.configUpdateQueues.get(queueKey) ?? Promise.resolve();
    let releaseQueue: () => void = (): void => {};
    const currentGate: Promise<void> = new Promise<void>((resolve: () => void): void => {
      releaseQueue = resolve;
    });
    const tail: Promise<void> = prev.then((): Promise<void> => currentGate);
    this.configUpdateQueues.set(queueKey, tail);
    await prev;
    try {
      return await write();
    } finally {
      releaseQueue();
      if (this.configUpdateQueues.get(queueKey) === tail) {
        this.configUpdateQueues.delete(queueKey);
      }
    }
  }

  async getAuthSnapshot(hostId?: string): Promise<ServerAuthSnapshot> {
    const url: string = this.deviceUrl('/api/v1/auth', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeServerAuthSnapshot(outcome.data);
  }

  async startOAuthLogin(request?: OAuthLoginStartRequest, hostId?: string): Promise<OAuthLoginFlow> {
    const payload: JsonMap = {};
    if (request !== undefined) {
      if (request.provider !== undefined) {
        payload['provider'] = request.provider;
      }
      if (request.region !== undefined) {
        payload['region'] = request.region;
      }
    }
    const url: string = this.deviceUrl('/api/v1/oauth/login', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      stringifyJson(payload)
    );
    const flow: OAuthLoginFlow | undefined = decodeOAuthLoginFlow(outcome.data);
    if (flow === undefined) {
      throw new RemoteApiError({
        message: '启动 OAuth 登录流失败',
        bizCode: RemoteErrorCode.INTERNAL_ERROR
      });
    }
    return flow;
  }

  async pollOAuthLogin(provider?: string, hostId?: string): Promise<OAuthLoginFlow | undefined> {
    const query: QueryPair[] = provider !== undefined ? [{ key: 'provider', value: provider }] : [];
    const url: string = this.deviceUrl('/api/v1/oauth/login', hostId, query);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeOAuthLoginFlow(outcome.data);
  }

  async cancelOAuthLogin(provider?: string, hostId?: string): Promise<OAuthLoginCancelResult> {
    const query: QueryPair[] = provider !== undefined ? [{ key: 'provider', value: provider }] : [];
    const url: string = this.deviceUrl('/api/v1/oauth/login', hostId, query);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('DELETE', url, this.reqCtx());
    return decodeOAuthLoginCancelResult(outcome.data);
  }

  async logoutManagedOAuth(provider?: string, hostId?: string): Promise<OAuthLogoutResult> {
    const payload: JsonMap = {};
    if (provider !== undefined) {
      payload['provider'] = provider;
    }
    const url: string = this.deviceUrl('/api/v1/oauth/logout', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      stringifyJson(payload)
    );
    return decodeOAuthLogoutResult(outcome.data);
  }

  async getOAuthUsage(provider?: string, hostId?: string): Promise<OAuthUsageResult> {
    const query: QueryPair[] = provider !== undefined ? [{ key: 'provider', value: provider }] : [];
    const url: string = this.deviceUrl('/api/v1/oauth/usage', hostId, query);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeOAuthUsageResult(outcome.data);
  }

  async getOAuthUserInfo(provider?: string, hostId?: string): Promise<OAuthUserInfoResult> {
    const query: QueryPair[] = provider !== undefined ? [{ key: 'provider', value: provider }] : [];
    const url: string = this.deviceUrl('/api/v1/oauth/userinfo', hostId, query);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeOAuthUserInfoResult(outcome.data);
  }

  async listModels(hostId?: string): Promise<ModelAliasItem[]> {
    const url: string = this.deviceUrl('/api/v1/models', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeListField(outcome.data, 'models', decodeModelAliasItem, 'items');
  }

  async getThinkingSpec(modelId: string, hostId?: string): Promise<ThinkingSpec> {
    const models: ModelAliasItem[] = await this.listModels(hostId);
    const model: ModelAliasItem | undefined = models.find((item: ModelAliasItem): boolean => item.model === modelId);
    return resolveThinkingSpec(model);
  }

  async setDefaultModel(modelId: string, hostId?: string): Promise<SetDefaultModelResult> {
    const trimmedId: string = modelId.trim();
    const host: string = this.resolveHostId(hostId);
    const hasSlash: boolean = trimmedId.indexOf('/') >= 0;
    const preferConfigPatch: boolean = hasSlash && (this.mode === 'live_relay' || host.length > 0);
    if (!preferConfigPatch) {
      try {
        const url: string = this.deviceUrl(
          `/api/v1/models/${RouteBuilder.encodePathSegment(trimmedId)}:set_default`,
          hostId
        );
        const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('POST', url, this.reqCtx());
        return decodeSetDefaultModelResult(outcome.data);
      } catch (err) {
        if (!(err instanceof RemoteApiError) || !hasSlash ||
          (err.httpStatus !== 404 && err.httpStatus !== 400 && err.bizCode !== RemoteErrorCode.VALIDATION_FAILED)) {
          throw err as Error;
        }
      }
    }
    const updated: GlobalConfigSnapshot = await this.updateConfig({ defaultModel: trimmedId }, hostId);
    const effectiveId: string = (updated.defaultModel !== undefined && updated.defaultModel.length > 0)
      ? updated.defaultModel
      : trimmedId;
    let matched: ModelAliasItem | undefined = undefined;
    try {
      const list: ModelAliasItem[] = await this.listModels(hostId);
      matched = list.find((item: ModelAliasItem): boolean => item.model === effectiveId);
    } catch (_err) {
      matched = undefined;
    }
    if (matched === undefined) {
      const slash: number = effectiveId.indexOf('/');
      matched = {
        provider: slash > 0 ? effectiveId.substring(0, slash) : (updated.defaultProvider ?? ''),
        model: effectiveId,
        maxContextSize: 262144,
        capabilities: [],
        supportEfforts: []
      };
    }
    return {
      defaultModel: effectiveId,
      model: matched
    };
  }

  async getModelSwitchConfirmConfig(hostId?: string): Promise<ModelSwitchConfirmConfig> {
    const url: string = this.deviceUrl('/api/v1/client-configs/model_switch_confirm', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeModelSwitchConfirmConfig(outcome.data);
  }

  async listProviders(hostId?: string): Promise<ProviderItem[]> {
    const url: string = this.deviceUrl('/api/v1/providers', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeListField(outcome.data, 'providers', decodeProviderItem, 'items');
  }

  async getProvider(providerId: string, hostId?: string): Promise<ProviderItem> {
    const url: string = this.deviceUrl(`/api/v1/providers/${RouteBuilder.encodePathSegment(providerId)}`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeProviderItem(outcome.data);
  }

  async createProvider(request: ProviderSaveRequest, hostId?: string): Promise<ProviderItem> {
    const url: string = this.deviceUrl('/api/v1/providers', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(),
      encodeProviderSaveRequest(request)
    );
    return decodeProviderItem(outcome.data);
  }

  async updateProvider(providerId: string, request: ProviderSaveRequest, hostId?: string): Promise<ProviderItem> {
    const url: string = this.deviceUrl(`/api/v1/providers/${RouteBuilder.encodePathSegment(providerId)}`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'PUT',
      url,
      this.reqCtx(),
      encodeProviderSaveRequest(request)
    );
    return decodeProviderItem(outcome.data);
  }

  async deleteProvider(providerId: string, hostId?: string): Promise<void> {
    const url: string = this.deviceUrl(`/api/v1/providers/${RouteBuilder.encodePathSegment(providerId)}`, hostId);
    await this.rcpClient.requestDeviceEnvelope('DELETE', url, this.reqCtx(undefined, true));
  }

  async refreshProviders(providerId?: string, oauthOnly?: boolean, hostId?: string): Promise<ProviderRefreshResult> {
    let apiPath: string = '/api/v1/providers:refresh';
    if (providerId !== undefined && providerId.length > 0) {
      apiPath = `/api/v1/providers/${RouteBuilder.encodePathSegment(providerId)}:refresh`;
    } else if (oauthOnly === true) {
      apiPath = '/api/v1/providers:refresh_oauth';
    }
    const url: string = this.deviceUrl(apiPath, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('POST', url, this.reqCtx(30000));
    return decodeProviderRefreshResult(outcome.data);
  }

  async listCatalogProviders(hostId?: string): Promise<CatalogProviderItem[]> {
    const url: string = this.deviceUrl('/api/v1/catalog/providers', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeListField(outcome.data, 'providers', decodeCatalogProviderItem, 'items');
  }

  async listSessionSkills(sessionId: string, hostId?: string): Promise<SkillItem[]> {
    const url: string = this.deviceUrl(`/api/v1/sessions/${RouteBuilder.encodePathSegment(sessionId)}/skills`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeListField(outcome.data, 'skills', decodeSkillItem);
  }

  async listWorkspaceSkills(workspaceId: string, hostId?: string): Promise<SkillItem[]> {
    const url: string = this.deviceUrl(`/api/v1/workspaces/${RouteBuilder.encodePathSegment(workspaceId)}/skills`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeListField(outcome.data, 'skills', decodeSkillItem);
  }

  async activateSkill(
    sessionId: string,
    skillName: string,
    request?: ActivateSkillRequest,
    hostId?: string
  ): Promise<ActivateSkillResult> {
    const payload: JsonMap = {};
    if (request !== undefined) {
      if (request.path !== undefined) {
        payload['path'] = request.path;
      }
      if (request.args !== undefined) {
        payload['args'] = request.args;
      }
      if (request.promptId !== undefined) {
        payload['prompt_id'] = request.promptId;
      }
      if (request.metadataRawJson !== undefined && request.metadataRawJson.length > 0) {
        const parsed: JsonRaw = parseJsonRaw(request.metadataRawJson);
        if (parsed !== null && parsed !== undefined) {
          payload['metadata'] = parsed;
        }
      }
    }
    const outcome: EnvelopeOutcome = await this.requestSessionMutation(sessionId,
      `/skills/${RouteBuilder.encodePathSegment(skillName)}:activate`, hostId, stringifyJson(payload));
    return decodeActivateSkillResult(outcome.data, skillName);
  }

  async listTools(sessionId?: string, hostId?: string): Promise<ToolItem[]> {
    const query: QueryPair[] = (sessionId !== undefined && sessionId.length > 0)
      ? [{ key: 'session_id', value: sessionId }]
      : [];
    const url: string = this.deviceUrl('/api/v1/tools', hostId, query);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeListField(outcome.data, 'tools', decodeToolItem);
  }

  private usesLegacyMcp(host: string): boolean {
    return this.legacyMcpHosts.has(host) || this.hostMeta.get(host)?.protocolTier === 'legacy_2_4';
  }

  private requestMcp(method: HttpVerb, path: string, host: string, legacy: boolean, ctx: RcpRequestContext,
    body?: JsonMap, query?: QueryPair[]): Promise<EnvelopeOutcome> {
    if (ctx.isCurrent?.() !== true) {
      throw this.supersededSelectionError();
    }
    const version: string = legacy ? 'v2' : 'v1';
    return this.rcpClient.requestDeviceEnvelope(method, this.deviceUrl(`/api/${version}/mcp/${path}`, host, query),
      ctx, body === undefined ? undefined : stringifyJson(body));
  }

  private async requestMcpOperation(method: HttpVerb, path: string, host: string, ctx: RcpRequestContext,
    body?: (legacy: boolean) => JsonMap, query?: QueryPair[], schemaPath: string = path): Promise<EnvelopeOutcome> {
    if (this.usesLegacyMcp(host)) {
      return this.requestMcp(method, path, host, true, ctx, body?.(true), query);
    }
    try {
      return await this.requestMcp(method, path, host, false, ctx, body?.(false), query);
    } catch (err) {
      if (!(err instanceof RemoteApiError) || err.httpStatus !== 404 || err.bizCode !== 404 || ctx.isCurrent?.() !== true) {
        throw err as Error;
      }
      const paths: JsonMap | undefined = await this.negotiatedApiPaths(host);
      if (!this.hasV2Route(paths, `/api/v1/mcp/${schemaPath}`, `/api/v2/mcp/${schemaPath}`, method.toLowerCase())) {
        throw err;
      }
      const outcome: EnvelopeOutcome = await this.requestMcp(method, path, host, true, ctx, body?.(true), query);
      if (method === 'GET' && path === 'servers' && Array.isArray(outcome.data)) {
        this.legacyMcpHosts.add(host);
      }
      return outcome;
    }
  }

  private mcpListItems(outcome: EnvelopeOutcome): JsonList {
    const raw: JsonRaw = outcome.data;
    if (Array.isArray(raw)) {
      return raw as JsonList;
    }
    const wrapped: JsonList = getList(asJsonMap(raw), 'servers');
    if (wrapped.length > 0 && wrapped.every((item: JsonRaw): boolean => getMap(asJsonMap(item), 'config') !== undefined)) {
      return wrapped;
    }
    throw new RemoteApiError({ message: '电脑未返回 MCP 管理配置。', bizCode: RemoteErrorCode.INVALID_RESPONSE,
      requestId: outcome.requestId });
  }

  private async readMcpManagementList(host: string, ctx: RcpRequestContext): Promise<JsonList> {
    const legacy: boolean = this.usesLegacyMcp(host);
    const outcome: EnvelopeOutcome = await this.requestMcpOperation('GET', 'servers', host, ctx);
    const servers: JsonRaw = getRaw(asJsonMap(outcome.data), 'servers');
    if (!legacy && Array.isArray(servers) && (servers.length === 0 || (servers as JsonList).every((item: JsonRaw): boolean => {
      const entry: JsonMap | undefined = asJsonMap(item);
      return getMap(entry, 'config') === undefined && getOptionalString(entry, 'status') !== undefined;
    }))) {
      const items: JsonList = this.mcpListItems(await this.requestMcp('GET', 'servers', host, true, ctx));
      this.legacyMcpHosts.add(host);
      return items;
    }
    return this.mcpListItems(outcome);
  }

  async listMcpServers(hostId?: string): Promise<McpServerEntry[]> {
    const items: JsonList = await this.readMcpManagementList(this.resolveHostId(hostId), this.reqCtx());
    return items.map(decodeMcpServerEntry);
  }

  private writeMcp(host: string, write: (ctx: RcpRequestContext) => Promise<McpServerEntry[]>): Promise<McpServerEntry[]> {
    const accountId: string = this.getAccountIdentity();
    const key: string = stringifyJson([this.mode, this.region, accountId, this.activeDeviceId, host]);
    const ctx: RcpRequestContext = this.reqCtx();
    const isCurrent: (() => boolean) | undefined = ctx.isCurrent;
    const relayCookie: string = ctx.mode === 'live_relay' && accountId.length === 0 ? this.credentials.getRelayCookie(ctx.region) : '';
    ctx.isCurrent = (): boolean => isCurrent?.() === true && this.getAccountIdentity() === accountId &&
      (relayCookie.length === 0 || this.credentials.getRelayCookie(ctx.region) === relayCookie);
    return this.enqueueHostWrite(key, (): Promise<McpServerEntry[]> => write(ctx));
  }

  async setMcpServerEnabled(name: string, enabled: boolean, hostId?: string): Promise<McpServerEntry[]> {
    const host: string = this.resolveHostId(hostId);
    return this.writeMcp(host, async (ctx: RcpRequestContext): Promise<McpServerEntry[]> => {
      const items: JsonList = await this.readMcpManagementList(host, ctx);
      const match: JsonMap | undefined = asJsonMap(items.find((item: JsonRaw): boolean =>
        getOptionalString(asJsonMap(item), 'name') === name && getBoolean(asJsonMap(item), 'mutable')));
      const config: JsonMap | undefined = getMap(match, 'config');
      if (config === undefined) {
        throw new RemoteApiError({ message: '此 MCP 服务不存在或无法修改。', bizCode: RemoteErrorCode.MCP_SERVER_NOT_FOUND });
      }
      if (getBoolean(config, 'enabled', true) === enabled) {
        return items.map(decodeMcpServerEntry);
      }
      const transport: string = getString(config, 'transport');
      const stdio: boolean = transport === 'stdio';
      const values: JsonMap | undefined = getMap(config, stdio ? 'env' : 'headers');
      const reportedKeys: string[] = getStringArray(config, stdio ? 'env_keys' : 'header_keys');
      if ((!stdio && transport !== 'http' && transport !== 'sse') ||
        getString(config, stdio ? 'command' : 'url').length === 0 ||
        reportedKeys.some((key: string): boolean => typeof values?.[key] !== 'string')) {
        throw new RemoteApiError({ message: '电脑未返回完整的 MCP 配置，无法安全修改。',
          bizCode: RemoteErrorCode.INVALID_RESPONSE });
      }
      const payload: JsonMap = mergeJsonMaps(config, undefined);
      payload['env_keys'] = undefined;
      payload['envKeys'] = undefined;
      payload['header_keys'] = undefined;
      payload['headerKeys'] = undefined;
      payload['enabled'] = enabled;
      const result: EnvelopeOutcome = await this.requestMcp('PUT', `servers/${RouteBuilder.encodePathSegment(name)}`,
        host, this.usesLegacyMcp(host), ctx, payload);
      const servers: McpServerEntry[] = this.mcpListItems(result).map(decodeMcpServerEntry);
      const updated: McpServerEntry | undefined = servers.find((entry: McpServerEntry): boolean => entry.name === name && entry.mutable);
      if (updated === undefined || (updated.config.enabled !== false) !== enabled) {
        throw new RemoteApiError({ message: '电脑未确认 MCP 服务的启停状态。', bizCode: RemoteErrorCode.INVALID_RESPONSE,
          requestId: result.requestId });
      }
      return servers;
    });
  }

  async createMcpServer(request: McpServerCreateRequest, hostId?: string): Promise<McpServerEntry[]> {
    const host: string = this.resolveHostId(hostId);
    return this.writeMcp(host, async (ctx: RcpRequestContext): Promise<McpServerEntry[]> => {
      const outcome: EnvelopeOutcome = await this.requestMcpOperation('POST', 'servers', host, ctx,
        (legacy: boolean): JsonMap => {
          const payload: JsonMap = encodeMcpServerConfig(request.config, legacy);
          payload['name'] = request.name;
          return payload;
        });
      return this.mcpListItems(outcome).map(decodeMcpServerEntry);
    });
  }

  async updateMcpServer(name: string, request: McpServerCreateRequest | McpServerConfig, cwdOrHostId?: string,
    hostId?: string): Promise<McpServerEntry[]> {
    const wrapped: McpServerCreateRequest = request as McpServerCreateRequest;
    const config: McpServerConfig = wrapped.config ?? (request as McpServerConfig);
    const cwd: string | undefined = wrapped.config === undefined ? undefined : cwdOrHostId;
    const host: string = this.resolveHostId(wrapped.config === undefined ? cwdOrHostId : hostId);
    const query: QueryPair[] = cwd !== undefined && cwd.length > 0 ? [{ key: 'cwd', value: cwd }] : [];
    return this.writeMcp(host, async (ctx: RcpRequestContext): Promise<McpServerEntry[]> => {
      const outcome: EnvelopeOutcome = await this.requestMcpOperation('PUT', `servers/${RouteBuilder.encodePathSegment(name)}`,
        host, ctx, (legacy: boolean): JsonMap => encodeMcpServerConfig(config, legacy), query, 'servers/{name}');
      return this.mcpListItems(outcome).map(decodeMcpServerEntry);
    });
  }

  async deleteMcpServer(name: string, hostId?: string): Promise<McpServerEntry[]> {
    const host: string = this.resolveHostId(hostId);
    return this.writeMcp(host, async (ctx: RcpRequestContext): Promise<McpServerEntry[]> => {
      const outcome: EnvelopeOutcome = await this.requestMcpOperation('DELETE', `servers/${RouteBuilder.encodePathSegment(name)}`,
        host, ctx, undefined, undefined, 'servers/{name}');
      return this.mcpListItems(outcome).map(decodeMcpServerEntry);
    });
  }

  async inspectMcpServers(request?: McpInspectRequest, hostId?: string): Promise<McpInspectItem[]> {
    const outcome: EnvelopeOutcome = await this.requestMcpOperation('POST', 'servers:inspect', this.resolveHostId(hostId),
      this.reqCtx(), (legacy: boolean): JsonMap => {
        const payload: JsonMap = { 'cwd': request?.cwd };
        if (request?.targets !== undefined) {
          payload['targets'] = request.targets.map((target: McpServerLocator): JsonMap => encodeMcpServerLocator(target, legacy));
        }
        return payload;
      });
    return decodeListField(outcome.data, 'items', decodeMcpInspectItem);
  }

  async testMcpServer(request: McpServerTestRequest, hostId?: string): Promise<McpServerTestResult> {
    const outcome: EnvelopeOutcome = await this.requestMcpOperation('POST', 'servers:test', this.resolveHostId(hostId),
      this.reqCtx(30000), (legacy: boolean): JsonMap => {
        const payload: JsonMap = { 'name': request.name };
        if (request.server !== undefined) {
          const server: JsonMap = encodeMcpServerConfig(request.server.config, legacy);
          server['name'] = request.server.name;
          payload['server'] = server;
        }
        return payload;
      });
    return decodeMcpServerTestResult(outcome.data);
  }

  async getMcpAuthStatuses(hostId?: string): Promise<McpAuthStatusItem[]> {
    const outcome: EnvelopeOutcome = await this.requestMcpOperation('GET', 'auth-statuses', this.resolveHostId(hostId), this.reqCtx());
    return decodeListField(outcome.data, 'statuses', decodeMcpAuthStatusItem);
  }

  async beginMcpAuth(locator: McpServerLocator, hostId?: string): Promise<McpAuthBeginResult> {
    const outcome: EnvelopeOutcome = await this.requestMcpOperation('POST', 'auth:begin', this.resolveHostId(hostId),
      this.reqCtx(), (legacy: boolean): JsonMap => encodeMcpServerLocator(locator, legacy));
    return decodeMcpAuthBeginResult(outcome.data);
  }

  async completeMcpAuth(request: McpAuthCompleteRequest, hostId?: string): Promise<void> {
    await this.requestMcpOperation('POST', 'auth:complete', this.resolveHostId(hostId), this.reqCtx(request.timeoutMs ?? 60000),
      (legacy: boolean): JsonMap => legacy ? { 'flowId': request.flowId, 'timeoutMs': request.timeoutMs } :
        { 'flow_id': request.flowId, 'timeout_ms': request.timeoutMs });
  }

  async cancelMcpAuth(request: McpAuthCancelRequest, hostId?: string): Promise<void> {
    await this.requestMcpOperation('POST', 'auth:cancel', this.resolveHostId(hostId), this.reqCtx(),
      (legacy: boolean): JsonMap => legacy ? { 'flowId': request.flowId } : { 'flow_id': request.flowId });
  }

  async resetMcpAuth(locator: McpServerLocator, hostId?: string): Promise<void> {
    await this.requestMcpOperation('POST', 'auth:reset', this.resolveHostId(hostId), this.reqCtx(),
      (legacy: boolean): JsonMap => encodeMcpServerLocator(locator, legacy));
  }

  async listCapabilities(hostId?: string): Promise<BuiltinCapabilityItem[]> {
    const url: string = this.deviceUrl('/api/v1/capabilities', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    const items: BuiltinCapabilityItem[] = decodeListField(outcome.data, 'capabilities', decodeBuiltinCapabilityItem);
    for (let i: number = 0; i < items.length; i++) {
      if (items[i].id === 'kimi-webbridge') {
        this.capabilities.kimiWebBridgeState = items[i].state;
      } else if (items[i].id === 'kimi-cu') {
        this.capabilities.kimiCuState = items[i].state;
      }
    }
    return items;
  }

  async getCapability(capabilityId: string, hostId?: string): Promise<BuiltinCapabilityItem> {
    const url: string = this.deviceUrl(`/api/v1/capabilities/${RouteBuilder.encodePathSegment(capabilityId)}`, hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeBuiltinCapabilityItem(outcome.data);
  }

  async installCapability(
    capabilityId: string,
    stopRunningProcesses?: boolean,
    hostId?: string
  ): Promise<BuiltinCapabilityItem> {
    const payload: JsonMap = {};
    if (stopRunningProcesses !== undefined) {
      payload['stop_running_processes'] = stopRunningProcesses;
    }
    const url: string = this.deviceUrl(
      `/api/v1/capabilities/${RouteBuilder.encodePathSegment(capabilityId)}:install`,
      hostId
    );
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(60000),
      stringifyJson(payload)
    );
    return decodeBuiltinCapabilityItem(outcome.data);
  }

  async listPlugins(hostId?: string): Promise<PluginItem[]> {
    const url: string = this.deviceUrl('/api/v1/plugins', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeListField(outcome.data, 'plugins', decodePluginItem);
  }

  async getPlugin(pluginId: string, locale?: string, hostId?: string): Promise<PluginItem> {
    const query: QueryPair[] = (locale !== undefined && locale.length > 0)
      ? [{ key: 'locale', value: locale }]
      : [];
    const url: string = this.deviceUrl(`/api/v1/plugins/${RouteBuilder.encodePathSegment(pluginId)}`, hostId, query);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodePluginItem(outcome.data);
  }

  async listPluginMarketplace(hostId?: string): Promise<MarketplacePluginEntry[]> {
    const url: string = this.deviceUrl('/api/v1/plugins/marketplace', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeListField(outcome.data, 'plugins', decodeMarketplacePluginEntry, 'entries');
  }

  async installPlugin(request: InstallPluginRequest, hostId?: string): Promise<PluginItem> {
    const payload: JsonMap = {};
    if (request.marketplaceId !== undefined) {
      payload['marketplace_id'] = request.marketplaceId;
      if (request.expectedVersion !== undefined) {
        payload['expected_version'] = request.expectedVersion;
      }
      if (request.expectedSha256 !== undefined) {
        payload['expected_sha256'] = request.expectedSha256;
      }
    } else if (request.source !== undefined) {
      payload['source'] = request.source;
    }
    const url: string = this.deviceUrl('/api/v1/plugins', hostId);
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(180000),
      stringifyJson(payload)
    );
    return decodePluginItem(outcome.data);
  }

  async mutatePlugin(pluginId: string, action: PluginActionKind, hostId?: string): Promise<boolean> {
    const url: string = this.deviceUrl(
      `/api/v1/plugins/${RouteBuilder.encodePathSegment(pluginId)}:${action}`,
      hostId
    );
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('POST', url, this.reqCtx());
    return getBoolean(asJsonMap(outcome.data), 'ok', true);
  }

  async listSshHosts(): Promise<SshHostItem[]> {
    if (this.getAccessState() !== 'target_selected') {
      return [];
    }
    const url: string = this.deviceUrl('/api/v1/hosts', '');
    const revision: number = this.sshHostsRevision;
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    if (revision === this.sshHostsRevision &&
      (Array.isArray(outcome.data) || Array.isArray(asJsonMap(outcome.data)?.['hosts']))) {
      this.updateSshHosts(decodeListField(outcome.data, 'hosts', decodeSshHostItem));
    }
    return this.cachedSshHosts.slice();
  }

  async listLocalSshAliases(): Promise<LocalSshConfigResponse> {
    const url: string = this.deviceUrl('/api/v1/hosts:ssh-hosts', '');
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('GET', url, this.reqCtx());
    return decodeLocalSshConfigResponse(outcome.data);
  }

  async saveSshHost(id: string, request: SaveSshHostRequest): Promise<boolean> {
    const url: string = this.deviceUrl(`/api/v1/hosts/${RouteBuilder.encodePathSegment(id)}`, '');
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'PUT',
      url,
      this.reqCtx(),
      encodeSaveSshHostRequest(request)
    );
    return getBoolean(asJsonMap(outcome.data), 'ok', true);
  }

  async deleteSshHost(id: string): Promise<boolean> {
    const url: string = this.deviceUrl(`/api/v1/hosts/${RouteBuilder.encodePathSegment(id)}`, '');
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope('DELETE', url, this.reqCtx(undefined, true));
    return getBoolean(asJsonMap(outcome.data), 'ok', true);
  }

  async testSshHost(request: SaveSshHostRequest): Promise<SshHostTestResult> {
    const url: string = this.deviceUrl('/api/v1/hosts:test', '');
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(20000),
      encodeSaveSshHostRequest(request)
    );
    return decodeSshHostTestResult(outcome.data);
  }

  async connectSshHost(id: string): Promise<SshHostItem> {
    const url: string = this.deviceUrl('/api/v1/hosts:connect', '');
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(20000),
      stringifyMap({ 'id': id })
    );
    return decodeSshHostItem(outcome.data);
  }

  async copyProvidersToSshHost(id: string): Promise<string[]> {
    const url: string = this.deviceUrl('/api/v1/hosts:copy-providers', '');
    const outcome: EnvelopeOutcome = await this.rcpClient.requestDeviceEnvelope(
      'POST',
      url,
      this.reqCtx(180000),
      stringifyMap({ 'id': id })
    );
    const providers: JsonList = unwrapList(outcome.data, ['providers', 'copied', 'items', 'entries']);
    const names: string[] = [];
    for (let i: number = 0; i < providers.length; i++) {
      const name: JsonRaw = providers[i];
      if (typeof name === 'string') {
        names.push(name);
      }
    }
    return names;
  }
}
