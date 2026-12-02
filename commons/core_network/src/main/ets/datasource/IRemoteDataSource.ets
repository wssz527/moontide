import {
  ContextItemDetail, ContextItemsPage, ContextSummarySnapshot, ListContextItemsRequest
} from '../models/ContextInspectorModels';
import {
  ConnectionHealthState,
  RelayRegion,
  RemoteTargetContext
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
  WorkspaceItem
} from '../models/WorkspaceAndSessionModels';
import {
  AgentRuntimeState,
  AgentTurnsPage,
  PromptQueueItem,
  SessionPromptsSnapshot,
  SideChatBtwResponse,
  CancelPromptPredictionRequest,
  PredictPromptRequest,
  PredictPromptResponse,
  SteerPromptsResult,
  SubmitPromptRequest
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
  SkillItem,
  ThinkingSpec,
  ToolItem
} from '../models/SettingsAndCatalogModels';
import { WsEventListener } from '../models/WsProtocolFrames';
import { IMockScenarioController } from './MockDebugScenario';

export type DataSourceMode = 'mock_demo' | 'live_relay' | 'live_local';

export interface ConnectionHealthListener {
  onHealthChanged(state: ConnectionHealthState, reason?: string): void;
}

export interface UpdateSessionProfileResult {
  session: SessionSummary;
  agent: AgentRuntimeState;
}

export interface UploadFilePayload {
  fileName: string;
  mimeType: string;
  content: ArrayBuffer;
}

export interface ExportSessionRequest {
  webLog?: string;
  desktop?: boolean;
}

export interface RemoteSessionSubscription {
  release(): Promise<void>;
}

export interface RemoteSourceSnapshot {
  readonly source: IRemoteDataSource;
  readonly mode: DataSourceMode;
  readonly region: RelayRegion;
  readonly accountId: string;
  readonly deviceId: string;
  readonly hostId: string;
  readonly sessionId: string;
  readonly sourceRevision: number;
  readonly focusRevision: number;
}

export interface IRemoteDataSource {
  getMode(): DataSourceMode;
  getRegion(): RelayRegion;
  setRegion(region: RelayRegion): void;
  getActiveTarget(): RemoteTargetContext;
  selectTarget(deviceId: string, hostId?: string): Promise<void>;
  notifyAppForeground(): Promise<void>;
  getCapabilities(): ServerCapabilities;
  getConnectionHealth(): ConnectionHealthState;
  getRealtimeChannelReadiness(deviceId: string, hostId?: string): RealtimeChannelReadiness;
  addConnectionHealthListener(listener: ConnectionHealthListener): void;
  removeConnectionHealthListener(listener: ConnectionHealthListener): void;
  checkHealth(hostId?: string): Promise<boolean>;
  refreshMeta(hostId?: string): Promise<ServerMeta>;
  getMockScenarioController(): IMockScenarioController | undefined;

  getRelayUser(): Promise<RelayUserProfile>;
  exchangeRelayOAuthToken(request: RelayOAuthExchangeRequest): Promise<void>;
  logoutRelay(): Promise<void>;
  listDevices(): Promise<DeviceListResponse>;
  renameDevice(deviceId: string, alias: string): Promise<void>;
  deactivateDevice(deviceId: string): Promise<void>;
  deleteDevice(deviceId: string): Promise<void>;
  getRemoteControlStatus(): Promise<RemoteControlTunnelStatus>;
  setRemoteControlEnabled(enabled: boolean): Promise<RemoteControlTunnelStatus>;

  listWorkspaces(includeHosts?: boolean): Promise<WorkspaceItem[]>;
  registerWorkspace(request: RegisterWorkspaceRequest, hostId?: string): Promise<WorkspaceItem>;
  updateWorkspace(workspaceId: string, request: UpdateWorkspaceRequest, hostId?: string): Promise<WorkspaceItem>;
  deleteWorkspace(workspaceId: string, hostId?: string): Promise<boolean>;
  promoteWorkspacePrimaryDir(workspaceId: string, path: string, hostId?: string): Promise<WorkspaceItem>;
  getWorkspaceTrust(workspaceId: string, hostId?: string): Promise<boolean>;
  setWorkspaceTrust(workspaceId: string, trusted: boolean, hostId?: string): Promise<boolean>;

  listSessions(query?: SessionListQuery): Promise<SessionListResponse>;
  loadMoreSessions(query: SessionListQuery, pageToken: string): Promise<SessionListResponse>;
  createSession(request: CreateSessionRequest, hostId?: string): Promise<SessionSummary>;
  getSession(sessionId: string, includeHosts?: boolean, hostId?: string): Promise<SessionSummary>;
  updateSessionProfile(
    sessionId: string,
    request: UpdateSessionProfileRequest,
    hostId?: string
  ): Promise<UpdateSessionProfileResult>;
  generateSessionTitle(sessionId: string, request?: GenerateTitleRequest, hostId?: string): Promise<string>;
  getSessionWarnings(sessionId: string, hostId?: string): Promise<SessionWarning[]>;
  getSessionEnvironment(sessionId: string, hostId?: string): Promise<SessionEnvironmentBinding>;
  getSessionEnvironments(sessionId: string, hostId?: string): Promise<SessionEnvironmentInfo[]>;
  cancelSession(sessionId: string, request?: CancelSessionRequest, hostId?: string): Promise<boolean>;
  waitSessionIdle(sessionId: string, timeoutMs?: number, hostId?: string): Promise<SessionSummary>;
  archiveSession(sessionId: string, hostId?: string): Promise<boolean>;
  restoreSession(sessionId: string, hostId?: string): Promise<SessionSummary>;
  batchArchiveSessions(ids: string[], hostId?: string): Promise<BatchSessionActionResult>;
  batchRestoreSessions(ids: string[], hostId?: string): Promise<BatchSessionActionResult>;
  deleteSession(sessionId: string, hostId?: string): Promise<boolean>;
  forkSession(sessionId: string, request?: ForkSessionRequest, hostId?: string): Promise<SessionSummary>;
  compactSession(sessionId: string, request?: CompactSessionRequest, hostId?: string): Promise<void>;
  undoTurn(sessionId: string, request: UndoTurnRequest, hostId?: string): Promise<UndoTurnResult>;
  reloadSession(sessionId: string, hostId?: string): Promise<SessionSummary>;
  takeoverSession(sessionId: string, hostId?: string): Promise<boolean>;
  supportsContinueSession(hostId?: string): Promise<boolean>;
  continueSession(sessionId: string, hostId?: string): Promise<boolean>;
  evaluateRating(sessionId: string, turnId: string, hostId?: string): Promise<RatingAppearance | undefined>;
  reportRating(sessionId: string, appearanceId: string, event: RatingEvent, hostId?: string): Promise<void>;
  globalSearch(request: GlobalSearchRequest, hostId?: string): Promise<GlobalSearchResponse>;

  addWsListener(listener: WsEventListener): void;
  removeWsListener(listener: WsEventListener): void;
  subscribeSession(sessionId: string, agentIds?: string[], hostId?: string): Promise<void>;
  unsubscribeSession(sessionId: string, agentIds?: string[], hostId?: string): Promise<void>;
  listAgentTurns(
    sessionId: string,
    agentId: string,
    beforeOrdinal?: number,
    pageSize?: number,
    hostId?: string
  ): Promise<AgentTurnsPage>;
  listSideChatVisibleTurns(
    sessionId: string,
    agentId: string,
    beforeOrdinal?: number,
    pageSize?: number,
    hostId?: string
  ): Promise<AgentTurnsPage>;
  getAgentRuntimeSnapshot(
    sessionId: string,
    agentId?: string,
    hostId?: string
  ): Promise<AgentRuntimeState>;
  listSessionTasks(
    sessionId: string,
    agentId?: string,
    hostId?: string
  ): Promise<TaskState[]>;
  getSessionTasksSnapshot(
    sessionId: string,
    agentId?: string,
    hostId?: string
  ): Promise<SessionTasksSnapshot>;
  listPrompts(sessionId: string, hostId?: string): Promise<SessionPromptsSnapshot>;
  submitPrompt(sessionId: string, request: SubmitPromptRequest, hostId?: string): Promise<PromptQueueItem>;
  steerPrompt(sessionId: string, request: SubmitPromptRequest, hostId?: string): Promise<PromptQueueItem>;
  steerQueuedPrompts(sessionId: string, promptIds: string[], hostId?: string): Promise<SteerPromptsResult>;
  abortPrompt(sessionId: string, promptId: string, hostId?: string): Promise<boolean>;
  startSideChatBtw(sessionId: string, hostId?: string): Promise<SideChatBtwResponse>;
  closeAgent(sessionId: string, agentId: string, hostId?: string): Promise<boolean>;
  predictPrompt(sessionId: string, request: PredictPromptRequest, hostId?: string): Promise<PredictPromptResponse>;
  cancelPromptPrediction(sessionId: string, request: CancelPromptPredictionRequest, hostId?: string): Promise<boolean>;
  getContextSummary(sessionId: string, agentId?: string, hostId?: string): Promise<ContextSummarySnapshot>;
  listContextItems(sessionId: string, request?: ListContextItemsRequest, hostId?: string): Promise<ContextItemsPage>;
  getContextItemDetail(sessionId: string, itemId: string, agentId?: string, hostId?: string): Promise<ContextItemDetail>;
  listPendingInteractions(sessionId: string, hostId?: string): Promise<InteractionState[]>;
  respondApproval(
    sessionId: string,
    interactionId: string,
    request: ApprovalDecisionRequest,
    hostId?: string
  ): Promise<InteractionRespondResult>;
  respondQuestion(
    sessionId: string,
    interactionId: string,
    request: QuestionAnswerRequest,
    hostId?: string
  ): Promise<InteractionRespondResult>;

  watchTaskOutput(
    sessionId: string,
    agentId: string,
    taskId: string,
    sinceOffset?: number,
    tailBytes?: number,
    hostId?: string
  ): Promise<TaskState>;
  unwatchTaskOutput(sessionId: string, agentId: string, taskId: string, hostId?: string): Promise<void>;
  stopTask(sessionId: string, agentId: string, taskId: string, hostId?: string): Promise<TaskState>;
  backgroundTask(sessionId: string, agentId: string, taskId: string, hostId?: string): Promise<TaskState>;

  listSessionFiles(sessionId: string, request?: FsListRequest, hostId?: string): Promise<FsListResponse>;
  readSessionFile(sessionId: string, request: FsReadRequest, hostId?: string): Promise<FsReadResponse>;
  searchSessionFiles(sessionId: string, request: FsSearchRequest, hostId?: string): Promise<FsSearchResponse>;
  grepSessionFiles(sessionId: string, request: FsGrepRequest, hostId?: string): Promise<FsGrepResponse>;
  suggestWorkspaceFiles(workspace: string, request: FsSuggestRequest, hostId?: string): Promise<FsSearchResponse>;
  getGitStatus(sessionId: string, request?: GitStatusRequest, hostId?: string): Promise<GitStatusResponse>;
  getPullRequest(sessionId: string, root?: string, hostId?: string): Promise<GitPullRequestInfo | undefined>;
  getFileDiff(sessionId: string, request: FileDiffRequest, hostId?: string): Promise<FileDiffResponse>;
  getTurnFileChanges(
    sessionId: string,
    turnNumber: number,
    hostId?: string
  ): Promise<TurnFileHistoryChangesResponse>;
  getTurnFileContent(
    sessionId: string,
    turnNumber: number,
    path: string,
    phase?: TurnFileHistoryPhase,
    hostId?: string
  ): Promise<TurnFileHistoryContent>;
  uploadFile(payload: UploadFilePayload, hostId?: string): Promise<UploadedFileMeta>;
  deleteUploadedFile(fileId: string, hostId?: string): Promise<boolean>;
  // Binary endpoints require code-rc-session Cookie under relay; fetch bytes via data source rather than raw Image(url).
  downloadUploadedFileBytes(fileId: string, hostId?: string): Promise<ArrayBuffer>;
  downloadSessionFileBytes(sessionId: string, path: string, hostId?: string): Promise<ArrayBuffer>;
  downloadSessionMediaBytes(sessionId: string, fileId: string, hostId?: string): Promise<ArrayBuffer>;
  exportSessionArchive(sessionId: string, request?: ExportSessionRequest, hostId?: string): Promise<ArrayBuffer>;
  getHostHome(hostId?: string): Promise<HostHomeResult>;
  browseHostDirectories(path?: string, hostId?: string): Promise<HostBrowseResult>;
  createHostDirectory(path: string, hostId?: string): Promise<string>;

  // Guarded by capabilities.remoteBrowser; live relay throws CAPABILITY_UNSUPPORTED until remote server exposes it.
  getBrowserState(sessionId: string): Promise<BrowserTabState>;
  navigateBrowser(sessionId: string, url: string): Promise<BrowserTabState>;
  setBrowserViewport(sessionId: string, viewport: BrowserViewportPreset): Promise<BrowserTabState>;
  setBrowserTakeover(sessionId: string, manualTakeover: boolean): Promise<BrowserTabState>;
  submitBrowserAnnotation(sessionId: string, annotation: BrowserElementAnnotation): Promise<void>;

  getConfig(hostId?: string): Promise<GlobalConfigSnapshot>;
  updateConfig(patch: GlobalConfigPatch, hostId?: string): Promise<GlobalConfigSnapshot>;
  getAuthSnapshot(hostId?: string): Promise<ServerAuthSnapshot>;
  startOAuthLogin(request?: OAuthLoginStartRequest, hostId?: string): Promise<OAuthLoginFlow>;
  pollOAuthLogin(provider?: string, hostId?: string): Promise<OAuthLoginFlow | undefined>;
  cancelOAuthLogin(provider?: string, hostId?: string): Promise<OAuthLoginCancelResult>;
  logoutManagedOAuth(provider?: string, hostId?: string): Promise<OAuthLogoutResult>;
  getOAuthUsage(provider?: string, hostId?: string): Promise<OAuthUsageResult>;
  getOAuthUserInfo(provider?: string, hostId?: string): Promise<OAuthUserInfoResult>;

  listModels(hostId?: string): Promise<ModelAliasItem[]>;
  getThinkingSpec(modelId: string, hostId?: string): Promise<ThinkingSpec>;
  setDefaultModel(modelId: string, hostId?: string): Promise<SetDefaultModelResult>;
  getModelSwitchConfirmConfig(hostId?: string): Promise<ModelSwitchConfirmConfig>;

  listProviders(hostId?: string): Promise<ProviderItem[]>;
  getProvider(providerId: string, hostId?: string): Promise<ProviderItem>;
  createProvider(request: ProviderSaveRequest, hostId?: string): Promise<ProviderItem>;
  updateProvider(providerId: string, request: ProviderSaveRequest, hostId?: string): Promise<ProviderItem>;
  deleteProvider(providerId: string, hostId?: string): Promise<void>;
  refreshProviders(providerId?: string, oauthOnly?: boolean, hostId?: string): Promise<ProviderRefreshResult>;
  listCatalogProviders(hostId?: string): Promise<CatalogProviderItem[]>;

  listSessionSkills(sessionId: string, hostId?: string): Promise<SkillItem[]>;
  listWorkspaceSkills(workspaceId: string, hostId?: string): Promise<SkillItem[]>;
  activateSkill(
    sessionId: string,
    skillName: string,
    request?: ActivateSkillRequest,
    hostId?: string
  ): Promise<ActivateSkillResult>;
  listTools(sessionId?: string, hostId?: string): Promise<ToolItem[]>;

  listMcpServers(hostId?: string): Promise<McpServerEntry[]>;
  createMcpServer(request: McpServerCreateRequest, hostId?: string): Promise<McpServerEntry[]>;
  updateMcpServer(name: string, request: McpServerCreateRequest | McpServerConfig, cwdOrHostId?: string,
    hostId?: string): Promise<McpServerEntry[]>;
  deleteMcpServer(name: string, hostId?: string): Promise<McpServerEntry[]>;
  inspectMcpServers(request?: McpInspectRequest, hostId?: string): Promise<McpInspectItem[]>;
  testMcpServer(request: McpServerTestRequest, hostId?: string): Promise<McpServerTestResult>;
  getMcpAuthStatuses(hostId?: string): Promise<McpAuthStatusItem[]>;
  beginMcpAuth(locator: McpServerLocator, hostId?: string): Promise<McpAuthBeginResult>;
  completeMcpAuth(request: McpAuthCompleteRequest, hostId?: string): Promise<void>;
  cancelMcpAuth(request: McpAuthCancelRequest, hostId?: string): Promise<void>;
  resetMcpAuth(locator: McpServerLocator, hostId?: string): Promise<void>;

  listCapabilities(hostId?: string): Promise<BuiltinCapabilityItem[]>;
  getCapability(capabilityId: string, hostId?: string): Promise<BuiltinCapabilityItem>;
  installCapability(
    capabilityId: string,
    stopRunningProcesses?: boolean,
    hostId?: string
  ): Promise<BuiltinCapabilityItem>;

  listPlugins(hostId?: string): Promise<PluginItem[]>;
  getPlugin(pluginId: string, locale?: string, hostId?: string): Promise<PluginItem>;
  listPluginMarketplace(hostId?: string): Promise<MarketplacePluginEntry[]>;
  installPlugin(request: InstallPluginRequest, hostId?: string): Promise<PluginItem>;
  mutatePlugin(pluginId: string, action: PluginActionKind, hostId?: string): Promise<boolean>;

  listSshHosts(): Promise<SshHostItem[]>;
  listLocalSshAliases(): Promise<LocalSshConfigResponse>;
  saveSshHost(id: string, request: SaveSshHostRequest): Promise<boolean>;
  deleteSshHost(id: string): Promise<boolean>;
  testSshHost(request: SaveSshHostRequest): Promise<SshHostTestResult>;
  connectSshHost(id: string): Promise<SshHostItem>;
  copyProvidersToSshHost(id: string): Promise<string[]>;
}
