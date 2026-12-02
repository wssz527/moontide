import {
  ContextItemDetail, ContextItemsPage, ContextSummarySnapshot, ListContextItemsRequest
} from '../models/ContextInspectorModels';
import {
  ConnectionHealthState,
  RelayRegion,
  RemoteApiError,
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
import { WsEventListener, WsServerFrame } from '../models/WsProtocolFrames';
import { getWorkspaceFocusStore, RemoteAccessState, WorkspaceFocusStore } from '../store/WorkspaceFocusStore';
import { IAuthCredentialProvider } from '../transport/AuthCredentialBridge';
import {
  ConnectionHealthListener,
  DataSourceMode,
  ExportSessionRequest,
  IRemoteDataSource,
  RemoteSourceSnapshot,
  RemoteSessionSubscription,
  UpdateSessionProfileResult,
  UploadFilePayload
} from './IRemoteDataSource';
import { LiveRemoteDataSource } from './LiveRemoteDataSource';
import { getRelayTargetStore, RelayTargetSelection } from '../store/RelayTargetStore';
import { IMockScenarioController } from './MockDebugScenario';
import { MockRemoteDataSource } from './MockRemoteDataSource';
import { DEMO_DEVICE_ID, DEMO_SESSION_ID, DEMO_SLEEPING_DEVICE_ID, DEMO_WORKSPACE_ID } from './MockSeedData';

function workspaceStructureSignature(ws: WorkspaceItem): string {
  const dirs: string = ws.additionalDirs.join('\n');
  return `${ws.name}\n${ws.root}\n${ws.trusted ? '1' : '0'}\n${dirs}`;
}

class GlobalMutationBridge implements WsEventListener {
  private readonly workspaceSignatures: Map<string, string> = new Map<string, string>();

  seedWorkspaces(items: WorkspaceItem[]): void {
    for (let i: number = 0; i < items.length; i++) {
      const ws: WorkspaceItem = items[i];
      if (ws.id.length > 0) {
        this.workspaceSignatures.set(`${ws.hostId}|${ws.id}`, workspaceStructureSignature(ws));
      }
    }
  }

  clearWorkspaces(): void {
    this.workspaceSignatures.clear();
  }

  onFrame(frame: WsServerFrame): void {
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    switch (frame.type) {
      case 'config':
        focus.bumpConfigMutation();
        break;
      case 'session':
        focus.bumpSessionMutation();
        break;
      case 'workspace': {
        const ws: WorkspaceItem = frame.workspace;
        const key: string = `${ws.hostId}|${ws.id}`;
        if (frame.change === 'deleted') {
          this.workspaceSignatures.delete(key);
          focus.bumpWorkspaceMutation();
          break;
        }
        if (ws.id.length > 0) {
          const nextSig: string = workspaceStructureSignature(ws);
          const prevSig: string | undefined = this.workspaceSignatures.get(key);
          this.workspaceSignatures.set(key, nextSig);
          if (frame.change === 'updated' && prevSig === nextSig) {
            break;
          }
        }
        focus.bumpWorkspaceMutation();
        break;
      }
      case 'event.host.changed':
        focus.bumpHostMutation();
        break;
      case 'event.capability.changed':
        focus.bumpCapabilityMutation();
        break;
      case 'invalidated':
        focus.bumpCatalogInvalidation();
        break;
      default:
        break;
    }
  }
}

class SwitchableRemoteDataSource implements IRemoteDataSource {
  private delegate: IRemoteDataSource;
  private sourceRevision: number = 0;
  private readonly wsListeners: WsEventListener[] = [];
  private readonly healthListeners: ConnectionHealthListener[] = [];

  constructor(initial: IRemoteDataSource) {
    this.delegate = initial;
  }

  getDelegate(): IRemoteDataSource {
    return this.delegate;
  }

  getSourceRevision(): number {
    return this.sourceRevision;
  }

  setDelegate(next: IRemoteDataSource): void {
    if (this.delegate === next) {
      return;
    }
    const prev: IRemoteDataSource = this.delegate;
    for (let i: number = 0; i < this.wsListeners.length; i++) {
      prev.removeWsListener(this.wsListeners[i]);
    }
    for (let i: number = 0; i < this.healthListeners.length; i++) {
      prev.removeConnectionHealthListener(this.healthListeners[i]);
    }
    if (prev instanceof LiveRemoteDataSource) {
      prev.resetTarget();
    } else if (prev instanceof MockRemoteDataSource) {
      prev.suspendDemo();
    }
    this.delegate = next;
    this.sourceRevision += 1;
    for (let i: number = 0; i < this.wsListeners.length; i++) {
      next.addWsListener(this.wsListeners[i]);
    }
    for (let i: number = 0; i < this.healthListeners.length; i++) {
      next.addConnectionHealthListener(this.healthListeners[i]);
    }
  }

  getMode(): DataSourceMode {
    return this.delegate.getMode();
  }

  getRegion(): RelayRegion {
    return this.delegate.getRegion();
  }

  setRegion(region: RelayRegion): void {
    this.delegate.setRegion(region);
    getWorkspaceFocusStore().activeRelayRegion = region;
  }

  getActiveTarget(): RemoteTargetContext {
    return this.delegate.getActiveTarget();
  }

  selectTarget(deviceId: string, hostId?: string): Promise<void> {
    return this.delegate.selectTarget(deviceId, hostId);
  }

  notifyAppForeground(): Promise<void> {
    return this.delegate.notifyAppForeground();
  }

  getCapabilities(): ServerCapabilities {
    return this.delegate.getCapabilities();
  }

  getConnectionHealth(): ConnectionHealthState {
    return this.delegate.getConnectionHealth();
  }

  getRealtimeChannelReadiness(deviceId: string, hostId?: string): RealtimeChannelReadiness {
    return this.delegate.getRealtimeChannelReadiness(deviceId, hostId);
  }

  addConnectionHealthListener(listener: ConnectionHealthListener): void {
    if (this.healthListeners.indexOf(listener) < 0) {
      this.healthListeners.push(listener);
    }
    this.delegate.addConnectionHealthListener(listener);
  }

  removeConnectionHealthListener(listener: ConnectionHealthListener): void {
    const idx: number = this.healthListeners.indexOf(listener);
    if (idx >= 0) {
      this.healthListeners.splice(idx, 1);
    }
    this.delegate.removeConnectionHealthListener(listener);
  }

  checkHealth(hostId?: string): Promise<boolean> {
    return this.delegate.checkHealth(hostId);
  }

  refreshMeta(hostId?: string): Promise<ServerMeta> {
    return this.delegate.refreshMeta(hostId);
  }

  getMockScenarioController(): IMockScenarioController | undefined {
    return this.delegate.getMockScenarioController();
  }

  getRelayUser(): Promise<RelayUserProfile> {
    return this.delegate.getRelayUser();
  }

  exchangeRelayOAuthToken(request: RelayOAuthExchangeRequest): Promise<void> {
    return this.delegate.exchangeRelayOAuthToken(request);
  }

  logoutRelay(): Promise<void> {
    return this.delegate.logoutRelay();
  }

  listDevices(): Promise<DeviceListResponse> {
    return this.delegate.listDevices();
  }

  renameDevice(deviceId: string, alias: string): Promise<void> {
    return this.delegate.renameDevice(deviceId, alias);
  }

  deactivateDevice(deviceId: string): Promise<void> {
    return this.delegate.deactivateDevice(deviceId);
  }

  deleteDevice(deviceId: string): Promise<void> {
    return this.delegate.deleteDevice(deviceId);
  }

  getRemoteControlStatus(): Promise<RemoteControlTunnelStatus> {
    return this.delegate.getRemoteControlStatus();
  }

  setRemoteControlEnabled(enabled: boolean): Promise<RemoteControlTunnelStatus> {
    return this.delegate.setRemoteControlEnabled(enabled);
  }

  listWorkspaces(includeHosts?: boolean): Promise<WorkspaceItem[]> {
    return this.delegate.listWorkspaces(includeHosts).then((items: WorkspaceItem[]): WorkspaceItem[] => {
      DataSourceProvider.seedWorkspaceSignatures(items);
      return items;
    });
  }

  registerWorkspace(request: RegisterWorkspaceRequest, hostId?: string): Promise<WorkspaceItem> {
    return this.delegate.registerWorkspace(request, hostId);
  }

  updateWorkspace(workspaceId: string, request: UpdateWorkspaceRequest, hostId?: string): Promise<WorkspaceItem> {
    return this.delegate.updateWorkspace(workspaceId, request, hostId);
  }

  deleteWorkspace(workspaceId: string, hostId?: string): Promise<boolean> {
    return this.delegate.deleteWorkspace(workspaceId, hostId);
  }

  promoteWorkspacePrimaryDir(workspaceId: string, path: string, hostId?: string): Promise<WorkspaceItem> {
    return this.delegate.promoteWorkspacePrimaryDir(workspaceId, path, hostId);
  }

  getWorkspaceTrust(workspaceId: string, hostId?: string): Promise<boolean> {
    return this.delegate.getWorkspaceTrust(workspaceId, hostId);
  }

  setWorkspaceTrust(workspaceId: string, trusted: boolean, hostId?: string): Promise<boolean> {
    return this.delegate.setWorkspaceTrust(workspaceId, trusted, hostId);
  }

  listSessions(query?: SessionListQuery): Promise<SessionListResponse> {
    return this.delegate.listSessions(query);
  }

  loadMoreSessions(query: SessionListQuery, pageToken: string): Promise<SessionListResponse> {
    return this.delegate.loadMoreSessions(query, pageToken);
  }

  createSession(request: CreateSessionRequest, hostId?: string): Promise<SessionSummary> {
    return this.delegate.createSession(request, hostId);
  }

  getSession(sessionId: string, includeHosts?: boolean, hostId?: string): Promise<SessionSummary> {
    return this.delegate.getSession(sessionId, includeHosts, hostId);
  }

  updateSessionProfile(
    sessionId: string,
    request: UpdateSessionProfileRequest,
    hostId?: string
  ): Promise<UpdateSessionProfileResult> {
    return this.delegate.updateSessionProfile(sessionId, request, hostId);
  }

  generateSessionTitle(sessionId: string, request?: GenerateTitleRequest, hostId?: string): Promise<string> {
    return this.delegate.generateSessionTitle(sessionId, request, hostId);
  }

  getSessionWarnings(sessionId: string, hostId?: string): Promise<SessionWarning[]> {
    return this.delegate.getSessionWarnings(sessionId, hostId);
  }

  getSessionEnvironment(sessionId: string, hostId?: string): Promise<SessionEnvironmentBinding> {
    return this.delegate.getSessionEnvironment(sessionId, hostId);
  }

  getSessionEnvironments(sessionId: string, hostId?: string): Promise<SessionEnvironmentInfo[]> {
    return this.delegate.getSessionEnvironments(sessionId, hostId);
  }

  cancelSession(sessionId: string, request?: CancelSessionRequest, hostId?: string): Promise<boolean> {
    return this.delegate.cancelSession(sessionId, request, hostId);
  }

  waitSessionIdle(sessionId: string, timeoutMs?: number, hostId?: string): Promise<SessionSummary> {
    return this.delegate.waitSessionIdle(sessionId, timeoutMs, hostId);
  }

  archiveSession(sessionId: string, hostId?: string): Promise<boolean> {
    return this.delegate.archiveSession(sessionId, hostId);
  }

  restoreSession(sessionId: string, hostId?: string): Promise<SessionSummary> {
    return this.delegate.restoreSession(sessionId, hostId);
  }

  batchArchiveSessions(ids: string[], hostId?: string): Promise<BatchSessionActionResult> {
    return this.delegate.batchArchiveSessions(ids, hostId);
  }

  batchRestoreSessions(ids: string[], hostId?: string): Promise<BatchSessionActionResult> {
    return this.delegate.batchRestoreSessions(ids, hostId);
  }

  deleteSession(sessionId: string, hostId?: string): Promise<boolean> {
    return this.delegate.deleteSession(sessionId, hostId);
  }

  forkSession(sessionId: string, request?: ForkSessionRequest, hostId?: string): Promise<SessionSummary> {
    return this.delegate.forkSession(sessionId, request, hostId);
  }

  compactSession(sessionId: string, request?: CompactSessionRequest, hostId?: string): Promise<void> {
    return this.delegate.compactSession(sessionId, request, hostId);
  }

  undoTurn(sessionId: string, request: UndoTurnRequest, hostId?: string): Promise<UndoTurnResult> {
    return this.delegate.undoTurn(sessionId, request, hostId);
  }

  reloadSession(sessionId: string, hostId?: string): Promise<SessionSummary> {
    return this.delegate.reloadSession(sessionId, hostId);
  }

  supportsContinueSession(hostId?: string): Promise<boolean> {
    return this.delegate.supportsContinueSession(hostId);
  }

  continueSession(sessionId: string, hostId?: string): Promise<boolean> {
    return this.delegate.continueSession(sessionId, hostId);
  }

  evaluateRating(sessionId: string, turnId: string, hostId?: string): Promise<RatingAppearance | undefined> {
    return this.delegate.evaluateRating(sessionId, turnId, hostId);
  }

  reportRating(sessionId: string, id: string, event: RatingEvent, hostId?: string): Promise<void> {
    return this.delegate.reportRating(sessionId, id, event, hostId);
  }

  takeoverSession(sessionId: string, hostId?: string): Promise<boolean> {
    return this.delegate.takeoverSession(sessionId, hostId);
  }

  globalSearch(request: GlobalSearchRequest, hostId?: string): Promise<GlobalSearchResponse> {
    return this.delegate.globalSearch(request, hostId);
  }

  addWsListener(listener: WsEventListener): void {
    if (this.wsListeners.indexOf(listener) < 0) {
      this.wsListeners.push(listener);
    }
    this.delegate.addWsListener(listener);
  }

  removeWsListener(listener: WsEventListener): void {
    const idx: number = this.wsListeners.indexOf(listener);
    if (idx >= 0) {
      this.wsListeners.splice(idx, 1);
    }
    this.delegate.removeWsListener(listener);
  }

  subscribeSession(sessionId: string, agentIds?: string[], hostId?: string): Promise<void> {
    return this.delegate.subscribeSession(sessionId, agentIds, hostId);
  }

  unsubscribeSession(sessionId: string, agentIds?: string[], hostId?: string): Promise<void> {
    return this.delegate.unsubscribeSession(sessionId, agentIds, hostId);
  }

  listAgentTurns(
    sessionId: string,
    agentId: string,
    beforeOrdinal?: number,
    pageSize?: number,
    hostId?: string
  ): Promise<AgentTurnsPage> {
    return this.delegate.listAgentTurns(sessionId, agentId, beforeOrdinal, pageSize, hostId);
  }

  listSideChatVisibleTurns(
    sessionId: string,
    agentId: string,
    beforeOrdinal?: number,
    pageSize?: number,
    hostId?: string
  ): Promise<AgentTurnsPage> {
    return this.delegate.listSideChatVisibleTurns(sessionId, agentId, beforeOrdinal, pageSize, hostId);
  }

  getAgentRuntimeSnapshot(sessionId: string, agentId?: string, hostId?: string): Promise<AgentRuntimeState> {
    return this.delegate.getAgentRuntimeSnapshot(sessionId, agentId, hostId);
  }

  listSessionTasks(sessionId: string, agentId?: string, hostId?: string): Promise<TaskState[]> {
    return this.delegate.listSessionTasks(sessionId, agentId, hostId);
  }

  getSessionTasksSnapshot(
    sessionId: string,
    agentId?: string,
    hostId?: string
  ): Promise<SessionTasksSnapshot> {
    return this.delegate.getSessionTasksSnapshot(sessionId, agentId, hostId);
  }

  listPrompts(sessionId: string, hostId?: string): Promise<SessionPromptsSnapshot> {
    return this.delegate.listPrompts(sessionId, hostId);
  }

  submitPrompt(sessionId: string, request: SubmitPromptRequest, hostId?: string): Promise<PromptQueueItem> {
    return this.delegate.submitPrompt(sessionId, request, hostId);
  }

  steerPrompt(sessionId: string, request: SubmitPromptRequest, hostId?: string): Promise<PromptQueueItem> {
    return this.delegate.steerPrompt(sessionId, request, hostId);
  }

  steerQueuedPrompts(sessionId: string, promptIds: string[], hostId?: string): Promise<SteerPromptsResult> {
    return this.delegate.steerQueuedPrompts(sessionId, promptIds, hostId);
  }

  abortPrompt(sessionId: string, promptId: string, hostId?: string): Promise<boolean> {
    return this.delegate.abortPrompt(sessionId, promptId, hostId);
  }

  startSideChatBtw(sessionId: string, hostId?: string): Promise<SideChatBtwResponse> {
    return this.delegate.startSideChatBtw(sessionId, hostId);
  }

  closeAgent(sessionId: string, agentId: string, hostId?: string): Promise<boolean> {
    return this.delegate.closeAgent(sessionId, agentId, hostId);
  }

  predictPrompt(sessionId: string, request: PredictPromptRequest, hostId?: string): Promise<PredictPromptResponse> {
    return this.delegate.predictPrompt(sessionId, request, hostId);
  }

  cancelPromptPrediction(sessionId: string, request: CancelPromptPredictionRequest, hostId?: string): Promise<boolean> {
    return this.delegate.cancelPromptPrediction(sessionId, request, hostId);
  }

  getContextSummary(sessionId: string, agentId?: string, hostId?: string): Promise<ContextSummarySnapshot> {
    return this.delegate.getContextSummary(sessionId, agentId, hostId);
  }

  listContextItems(sessionId: string, request?: ListContextItemsRequest, hostId?: string): Promise<ContextItemsPage> {
    return this.delegate.listContextItems(sessionId, request, hostId);
  }

  getContextItemDetail(sessionId: string, itemId: string, agentId?: string, hostId?: string): Promise<ContextItemDetail> {
    return this.delegate.getContextItemDetail(sessionId, itemId, agentId, hostId);
  }

  listPendingInteractions(sessionId: string, hostId?: string): Promise<InteractionState[]> {
    return this.delegate.listPendingInteractions(sessionId, hostId);
  }

  respondApproval(
    sessionId: string,
    interactionId: string,
    request: ApprovalDecisionRequest,
    hostId?: string
  ): Promise<InteractionRespondResult> {
    return this.delegate.respondApproval(sessionId, interactionId, request, hostId);
  }

  respondQuestion(
    sessionId: string,
    interactionId: string,
    request: QuestionAnswerRequest,
    hostId?: string
  ): Promise<InteractionRespondResult> {
    return this.delegate.respondQuestion(sessionId, interactionId, request, hostId);
  }

  watchTaskOutput(
    sessionId: string,
    agentId: string,
    taskId: string,
    sinceOffset?: number,
    tailBytes?: number,
    hostId?: string
  ): Promise<TaskState> {
    return this.delegate.watchTaskOutput(sessionId, agentId, taskId, sinceOffset, tailBytes, hostId);
  }

  unwatchTaskOutput(sessionId: string, agentId: string, taskId: string, hostId?: string): Promise<void> {
    return this.delegate.unwatchTaskOutput(sessionId, agentId, taskId, hostId);
  }

  stopTask(sessionId: string, agentId: string, taskId: string, hostId?: string): Promise<TaskState> {
    return this.delegate.stopTask(sessionId, agentId, taskId, hostId);
  }

  backgroundTask(sessionId: string, agentId: string, taskId: string, hostId?: string): Promise<TaskState> {
    return this.delegate.backgroundTask(sessionId, agentId, taskId, hostId);
  }

  listSessionFiles(sessionId: string, request?: FsListRequest, hostId?: string): Promise<FsListResponse> {
    return this.delegate.listSessionFiles(sessionId, request, hostId);
  }

  readSessionFile(sessionId: string, request: FsReadRequest, hostId?: string): Promise<FsReadResponse> {
    return this.delegate.readSessionFile(sessionId, request, hostId);
  }

  searchSessionFiles(sessionId: string, request: FsSearchRequest, hostId?: string): Promise<FsSearchResponse> {
    return this.delegate.searchSessionFiles(sessionId, request, hostId);
  }

  grepSessionFiles(sessionId: string, request: FsGrepRequest, hostId?: string): Promise<FsGrepResponse> {
    return this.delegate.grepSessionFiles(sessionId, request, hostId);
  }

  suggestWorkspaceFiles(workspace: string, request: FsSuggestRequest, hostId?: string): Promise<FsSearchResponse> {
    return this.delegate.suggestWorkspaceFiles(workspace, request, hostId);
  }

  getGitStatus(sessionId: string, request?: GitStatusRequest, hostId?: string): Promise<GitStatusResponse> {
    return this.delegate.getGitStatus(sessionId, request, hostId);
  }

  getPullRequest(sessionId: string, root?: string, hostId?: string): Promise<GitPullRequestInfo | undefined> {
    return this.delegate.getPullRequest(sessionId, root, hostId);
  }

  getFileDiff(sessionId: string, request: FileDiffRequest, hostId?: string): Promise<FileDiffResponse> {
    return this.delegate.getFileDiff(sessionId, request, hostId);
  }

  getTurnFileChanges(sessionId: string, turnNumber: number, hostId?: string): Promise<TurnFileHistoryChangesResponse> {
    return this.delegate.getTurnFileChanges(sessionId, turnNumber, hostId);
  }

  getTurnFileContent(
    sessionId: string,
    turnNumber: number,
    path: string,
    phase?: TurnFileHistoryPhase,
    hostId?: string
  ): Promise<TurnFileHistoryContent> {
    return this.delegate.getTurnFileContent(sessionId, turnNumber, path, phase, hostId);
  }

  uploadFile(payload: UploadFilePayload, hostId?: string): Promise<UploadedFileMeta> {
    return this.delegate.uploadFile(payload, hostId);
  }

  deleteUploadedFile(fileId: string, hostId?: string): Promise<boolean> {
    return this.delegate.deleteUploadedFile(fileId, hostId);
  }

  downloadUploadedFileBytes(fileId: string, hostId?: string): Promise<ArrayBuffer> {
    return this.delegate.downloadUploadedFileBytes(fileId, hostId);
  }

  downloadSessionFileBytes(sessionId: string, path: string, hostId?: string): Promise<ArrayBuffer> {
    return this.delegate.downloadSessionFileBytes(sessionId, path, hostId);
  }

  downloadSessionMediaBytes(sessionId: string, fileId: string, hostId?: string): Promise<ArrayBuffer> {
    return this.delegate.downloadSessionMediaBytes(sessionId, fileId, hostId);
  }

  exportSessionArchive(sessionId: string, request?: ExportSessionRequest, hostId?: string): Promise<ArrayBuffer> {
    return this.delegate.exportSessionArchive(sessionId, request, hostId);
  }

  getHostHome(hostId?: string): Promise<HostHomeResult> {
    return this.delegate.getHostHome(hostId);
  }

  browseHostDirectories(path?: string, hostId?: string): Promise<HostBrowseResult> {
    return this.delegate.browseHostDirectories(path, hostId);
  }

  createHostDirectory(path: string, hostId?: string): Promise<string> {
    return this.delegate.createHostDirectory(path, hostId);
  }

  getBrowserState(sessionId: string): Promise<BrowserTabState> {
    return this.delegate.getBrowserState(sessionId);
  }

  navigateBrowser(sessionId: string, url: string): Promise<BrowserTabState> {
    return this.delegate.navigateBrowser(sessionId, url);
  }

  setBrowserViewport(sessionId: string, viewport: BrowserViewportPreset): Promise<BrowserTabState> {
    return this.delegate.setBrowserViewport(sessionId, viewport);
  }

  setBrowserTakeover(sessionId: string, manualTakeover: boolean): Promise<BrowserTabState> {
    return this.delegate.setBrowserTakeover(sessionId, manualTakeover);
  }

  submitBrowserAnnotation(sessionId: string, annotation: BrowserElementAnnotation): Promise<void> {
    return this.delegate.submitBrowserAnnotation(sessionId, annotation);
  }

  getConfig(hostId?: string): Promise<GlobalConfigSnapshot> {
    return this.delegate.getConfig(hostId);
  }

  updateConfig(patch: GlobalConfigPatch, hostId?: string): Promise<GlobalConfigSnapshot> {
    return this.delegate.updateConfig(patch, hostId);
  }

  getAuthSnapshot(hostId?: string): Promise<ServerAuthSnapshot> {
    return this.delegate.getAuthSnapshot(hostId);
  }

  startOAuthLogin(request?: OAuthLoginStartRequest, hostId?: string): Promise<OAuthLoginFlow> {
    return this.delegate.startOAuthLogin(request, hostId);
  }

  pollOAuthLogin(provider?: string, hostId?: string): Promise<OAuthLoginFlow | undefined> {
    return this.delegate.pollOAuthLogin(provider, hostId);
  }

  cancelOAuthLogin(provider?: string, hostId?: string): Promise<OAuthLoginCancelResult> {
    return this.delegate.cancelOAuthLogin(provider, hostId);
  }

  logoutManagedOAuth(provider?: string, hostId?: string): Promise<OAuthLogoutResult> {
    return this.delegate.logoutManagedOAuth(provider, hostId);
  }

  getOAuthUsage(provider?: string, hostId?: string): Promise<OAuthUsageResult> {
    return this.delegate.getOAuthUsage(provider, hostId);
  }

  getOAuthUserInfo(provider?: string, hostId?: string): Promise<OAuthUserInfoResult> {
    return this.delegate.getOAuthUserInfo(provider, hostId);
  }

  listModels(hostId?: string): Promise<ModelAliasItem[]> {
    return this.delegate.listModels(hostId);
  }

  getThinkingSpec(modelId: string, hostId?: string): Promise<ThinkingSpec> {
    return this.delegate.getThinkingSpec(modelId, hostId);
  }

  setDefaultModel(modelId: string, hostId?: string): Promise<SetDefaultModelResult> {
    return this.delegate.setDefaultModel(modelId, hostId);
  }

  getModelSwitchConfirmConfig(hostId?: string): Promise<ModelSwitchConfirmConfig> {
    return this.delegate.getModelSwitchConfirmConfig(hostId);
  }

  listProviders(hostId?: string): Promise<ProviderItem[]> {
    return this.delegate.listProviders(hostId);
  }

  getProvider(providerId: string, hostId?: string): Promise<ProviderItem> {
    return this.delegate.getProvider(providerId, hostId);
  }

  createProvider(request: ProviderSaveRequest, hostId?: string): Promise<ProviderItem> {
    return this.delegate.createProvider(request, hostId);
  }

  updateProvider(providerId: string, request: ProviderSaveRequest, hostId?: string): Promise<ProviderItem> {
    return this.delegate.updateProvider(providerId, request, hostId);
  }

  deleteProvider(providerId: string, hostId?: string): Promise<void> {
    return this.delegate.deleteProvider(providerId, hostId);
  }

  refreshProviders(providerId?: string, oauthOnly?: boolean, hostId?: string): Promise<ProviderRefreshResult> {
    return this.delegate.refreshProviders(providerId, oauthOnly, hostId);
  }

  listCatalogProviders(hostId?: string): Promise<CatalogProviderItem[]> {
    return this.delegate.listCatalogProviders(hostId);
  }

  listSessionSkills(sessionId: string, hostId?: string): Promise<SkillItem[]> {
    return this.delegate.listSessionSkills(sessionId, hostId);
  }

  listWorkspaceSkills(workspaceId: string, hostId?: string): Promise<SkillItem[]> {
    return this.delegate.listWorkspaceSkills(workspaceId, hostId);
  }

  activateSkill(
    sessionId: string,
    skillName: string,
    request?: ActivateSkillRequest,
    hostId?: string
  ): Promise<ActivateSkillResult> {
    return this.delegate.activateSkill(sessionId, skillName, request, hostId);
  }

  listTools(sessionId?: string, hostId?: string): Promise<ToolItem[]> {
    return this.delegate.listTools(sessionId, hostId);
  }

  listMcpServers(hostId?: string): Promise<McpServerEntry[]> {
    return this.delegate.listMcpServers(hostId);
  }

  createMcpServer(request: McpServerCreateRequest, hostId?: string): Promise<McpServerEntry[]> {
    return this.delegate.createMcpServer(request, hostId);
  }

  updateMcpServer(name: string, request: McpServerCreateRequest | McpServerConfig, cwdOrHostId?: string,
    hostId?: string): Promise<McpServerEntry[]> {
    return this.delegate.updateMcpServer(name, request, cwdOrHostId, hostId);
  }

  deleteMcpServer(name: string, hostId?: string): Promise<McpServerEntry[]> {
    return this.delegate.deleteMcpServer(name, hostId);
  }

  inspectMcpServers(request?: McpInspectRequest, hostId?: string): Promise<McpInspectItem[]> {
    return this.delegate.inspectMcpServers(request, hostId);
  }

  testMcpServer(request: McpServerTestRequest, hostId?: string): Promise<McpServerTestResult> {
    return this.delegate.testMcpServer(request, hostId);
  }

  getMcpAuthStatuses(hostId?: string): Promise<McpAuthStatusItem[]> {
    return this.delegate.getMcpAuthStatuses(hostId);
  }

  beginMcpAuth(locator: McpServerLocator, hostId?: string): Promise<McpAuthBeginResult> {
    return this.delegate.beginMcpAuth(locator, hostId);
  }

  completeMcpAuth(request: McpAuthCompleteRequest, hostId?: string): Promise<void> {
    return this.delegate.completeMcpAuth(request, hostId);
  }

  cancelMcpAuth(request: McpAuthCancelRequest, hostId?: string): Promise<void> {
    return this.delegate.cancelMcpAuth(request, hostId);
  }

  resetMcpAuth(locator: McpServerLocator, hostId?: string): Promise<void> {
    return this.delegate.resetMcpAuth(locator, hostId);
  }

  listCapabilities(hostId?: string): Promise<BuiltinCapabilityItem[]> {
    return this.delegate.listCapabilities(hostId);
  }

  getCapability(capabilityId: string, hostId?: string): Promise<BuiltinCapabilityItem> {
    return this.delegate.getCapability(capabilityId, hostId);
  }

  installCapability(
    capabilityId: string,
    stopRunningProcesses?: boolean,
    hostId?: string
  ): Promise<BuiltinCapabilityItem> {
    return this.delegate.installCapability(capabilityId, stopRunningProcesses, hostId);
  }

  listPlugins(hostId?: string): Promise<PluginItem[]> {
    return this.delegate.listPlugins(hostId);
  }

  getPlugin(pluginId: string, locale?: string, hostId?: string): Promise<PluginItem> {
    return this.delegate.getPlugin(pluginId, locale, hostId);
  }

  listPluginMarketplace(hostId?: string): Promise<MarketplacePluginEntry[]> {
    return this.delegate.listPluginMarketplace(hostId);
  }

  installPlugin(request: InstallPluginRequest, hostId?: string): Promise<PluginItem> {
    return this.delegate.installPlugin(request, hostId);
  }

  mutatePlugin(pluginId: string, action: PluginActionKind, hostId?: string): Promise<boolean> {
    return this.delegate.mutatePlugin(pluginId, action, hostId);
  }

  listSshHosts(): Promise<SshHostItem[]> {
    return this.delegate.listSshHosts();
  }

  listLocalSshAliases(): Promise<LocalSshConfigResponse> {
    return this.delegate.listLocalSshAliases();
  }

  saveSshHost(id: string, request: SaveSshHostRequest): Promise<boolean> {
    return this.delegate.saveSshHost(id, request);
  }

  deleteSshHost(id: string): Promise<boolean> {
    return this.delegate.deleteSshHost(id);
  }

  testSshHost(request: SaveSshHostRequest): Promise<SshHostTestResult> {
    return this.delegate.testSshHost(request);
  }

  connectSshHost(id: string): Promise<SshHostItem> {
    return this.delegate.connectSshHost(id);
  }

  copyProvidersToSshHost(id: string): Promise<string[]> {
    return this.delegate.copyProvidersToSshHost(id);
  }
}

class RetainedRemoteSessionSubscription implements RemoteSessionSubscription {
  private readonly releaseSubscription: () => Promise<void>;
  private released: boolean = false;

  constructor(releaseSubscription: () => Promise<void>) {
    this.releaseSubscription = releaseSubscription;
  }

  async release(): Promise<void> {
    if (this.released) {
      return;
    }
    this.released = true;
    await this.releaseSubscription();
  }
}

export class DataSourceProvider {
  private static hub: SwitchableRemoteDataSource | undefined = undefined;
  private static demoSource: MockRemoteDataSource | undefined = undefined;
  private static liveSource: LiveRemoteDataSource | undefined = undefined;
  private static globalBridge: GlobalMutationBridge | undefined = undefined;

  static seedWorkspaceSignatures(items: WorkspaceItem[]): void {
    DataSourceProvider.globalBridge?.seedWorkspaces(items);
  }

  private static ensureHub(): SwitchableRemoteDataSource {
    if (DataSourceProvider.hub === undefined) {
      DataSourceProvider.hub = new SwitchableRemoteDataSource(DataSourceProvider.getLiveDataSource());
      if (DataSourceProvider.globalBridge === undefined) {
        DataSourceProvider.globalBridge = new GlobalMutationBridge();
      }
      DataSourceProvider.hub.addWsListener(DataSourceProvider.globalBridge);
      getWorkspaceFocusStore().setSessionSelectionListener((deviceId: string, hostId: string, sessionId: string): void => {
        const source: IRemoteDataSource = DataSourceProvider.ensureHub().getDelegate();
        if (source instanceof LiveRemoteDataSource) {
          source.rememberSessionSelection(deviceId, hostId, sessionId);
        }
      });
    }
    return DataSourceProvider.hub;
  }

  static bindCredentialProvider(provider: IAuthCredentialProvider): void {
    DataSourceProvider.getLiveDataSource().setCredentialProvider(provider);
  }

  static getDemoDataSource(): MockRemoteDataSource {
    if (DataSourceProvider.demoSource === undefined) {
      DataSourceProvider.demoSource = new MockRemoteDataSource();
    }
    return DataSourceProvider.demoSource;
  }

  static getLiveDataSource(): LiveRemoteDataSource {
    if (DataSourceProvider.liveSource === undefined) {
      DataSourceProvider.liveSource = new LiveRemoteDataSource();
    }
    return DataSourceProvider.liveSource;
  }

  static getActiveDataSource(): IRemoteDataSource {
    return DataSourceProvider.ensureHub();
  }

  static captureRemoteSource(sessionId?: string, hostId?: string): RemoteSourceSnapshot {
    const hub: SwitchableRemoteDataSource = DataSourceProvider.ensureHub();
    const source: IRemoteDataSource = hub.getDelegate();
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const target: RemoteTargetContext = source.getActiveTarget();
    const live: LiveRemoteDataSource | undefined = source instanceof LiveRemoteDataSource ? source : undefined;
    return {
      source: source,
      mode: source.getMode(),
      region: source.getRegion(),
      accountId: live?.getAccountIdentity() ?? '',
      deviceId: target.deviceId,
      hostId: hostId?.trim() ?? target.hostId ?? '',
      sessionId: sessionId ?? focus.activeSessionId,
      sourceRevision: live?.getTargetRevision() ?? hub.getSourceRevision(),
      focusRevision: focus.remoteFocusRevision
    };
  }

  static isRemoteSourceCurrent(snapshot: RemoteSourceSnapshot, requireSameFocus: boolean = true): boolean {
    const current: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
    return current.source === snapshot.source && current.mode === snapshot.mode && current.region === snapshot.region &&
      current.accountId === snapshot.accountId && current.deviceId === snapshot.deviceId &&
      current.sourceRevision === snapshot.sourceRevision &&
      (!requireSameFocus || current.focusRevision === snapshot.focusRevision);
  }

  static notifyAppForeground(): Promise<void> {
    return DataSourceProvider.ensureHub().notifyAppForeground();
  }

  static async retainSessionSubscription(snapshot: RemoteSourceSnapshot,
    agentIds?: string[]): Promise<RemoteSessionSubscription> {
    if (!DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
      throw new RemoteApiError({ message: '远程账号或会话已切换。', recoverable: false });
    }
    const agents: string[] = agentIds !== undefined && agentIds.length > 0 ? agentIds.slice() : ['main'];
    if (snapshot.source instanceof LiveRemoteDataSource) {
      const release: () => Promise<void> = await snapshot.source.retainSessionSubscription(
        snapshot.sessionId, agents, snapshot.hostId
      );
      return new RetainedRemoteSessionSubscription(release);
    }
    await snapshot.source.subscribeSession(snapshot.sessionId, agents, snapshot.hostId);
    return new RetainedRemoteSessionSubscription(async (): Promise<void> => {
      if (DataSourceProvider.isRemoteSourceCurrent(snapshot, false)) {
        await snapshot.source.unsubscribeSession(snapshot.sessionId, agents, snapshot.hostId);
      }
    });
  }

  static async disconnectLocalDirect(): Promise<void> {
    const live: LiveRemoteDataSource = DataSourceProvider.getLiveDataSource();
    if (live.getMode() === 'live_local') {
      const focus: WorkspaceFocusStore = DataSourceProvider.prepareLive(live, 'live_relay', live.getRegion());
      focus.clearPendingJump();
      focus.pendingLiveLocalOrigin = '';
      focus.bumpScenarioEvent();
    }
    await live.getCredentialProvider().clearLocalConnection();
  }

  static setActiveDataSource(source: IRemoteDataSource): void {
    const hub: SwitchableRemoteDataSource = DataSourceProvider.ensureHub();
    if (source === hub) {
      return;
    }
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (hub.getDelegate() !== source) {
      focus.clearRemoteFocus();
      focus.clearPendingJump();
    }
    DataSourceProvider.activateSource(source, focus);
    focus.bumpScenarioEvent();
  }

  private static activateSource(source: IRemoteDataSource, focus: WorkspaceFocusStore): void {
    DataSourceProvider.ensureHub().setDelegate(source);
    const mode: DataSourceMode = source.getMode();
    focus.isDemoMode = mode === 'mock_demo';
    focus.activeDataSourceMode = mode;
    focus.activeRelayRegion = source.getRegion();
    focus.remoteAccessState = source instanceof LiveRemoteDataSource ? source.getAccessState() : 'demo';
    focus.connectionHealth = source.getConnectionHealth();
    focus.connectionHealthReason = '';
  }

  static getRemoteAccessState(): RemoteAccessState {
    const source: IRemoteDataSource = DataSourceProvider.ensureHub().getDelegate();
    return source instanceof LiveRemoteDataSource ? source.getAccessState() : 'demo';
  }

  static resolveRelayDeviceId(preferredDeviceId: string = '', rememberedDeviceId: string = ''): string {
    const candidates: string[] = [preferredDeviceId.trim(), rememberedDeviceId.trim()];
    return candidates.find((id: string): boolean => id.length > 0 &&
      id !== DEMO_DEVICE_ID && id !== DEMO_SLEEPING_DEVICE_ID && id !== 'local-direct-host') ?? '';
  }

  static resetToDemoDataSource(): MockRemoteDataSource {
    const demo: MockRemoteDataSource = DataSourceProvider.getDemoDataSource();
    if (DataSourceProvider.ensureHub().getDelegate() !== demo) {
      void DataSourceProvider.switchToDemoMode();
    }
    return demo;
  }

  static async switchToDemoMode(): Promise<void> {
    const demo: MockRemoteDataSource = DataSourceProvider.getDemoDataSource();
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.clearRemoteFocus();
    focus.clearPendingJump();
    focus.activeLocalOrigin = '';
    focus.closeAuthLoginSheet();
    DataSourceProvider.activateSource(demo, focus);
    focus.selectSession(DEMO_WORKSPACE_ID, 'kimi-code-harmony', DEMO_SESSION_ID,
      'HarmonyOS 7 多形态壳层与光感材质重构');
    await demo.selectTarget(DEMO_DEVICE_ID, '');
  }

  private static prepareLive(live: LiveRemoteDataSource, mode: DataSourceMode, region: RelayRegion,
    origin: string = ''): WorkspaceFocusStore {
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.clearRemoteFocus();
    focus.activeLocalOrigin = origin;
    live.resetTarget();
    live.configureMode(mode, region, origin);
    DataSourceProvider.activateSource(live, focus);
    return focus;
  }

  static switchToLoggedOutRelay(region: RelayRegion, reason: string): void {
    const live: LiveRemoteDataSource = DataSourceProvider.getLiveDataSource();
    const focus: WorkspaceFocusStore = DataSourceProvider.prepareLive(live, 'live_relay', region);
    focus.clearPendingJump();
    focus.pendingLiveDeviceId = '';
    focus.pendingLiveDeviceAlias = '';
    focus.pendingLiveLocalOrigin = '';
    focus.closeAuthLoginSheet();
    live.markRelaySignedOut(reason);
  }

  static async switchToLiveRelay(region: RelayRegion, preferredDeviceId: string = '',
    rememberedDeviceId: string = '', preferRemembered?: boolean): Promise<void> {
    const live: LiveRemoteDataSource = DataSourceProvider.getLiveDataSource();
    if (live.getCredentialProvider().getRelayCookie(region).length === 0) {
      DataSourceProvider.switchToLoggedOutRelay(region, '当前未登录，请登录后连接真实电脑。');
      return;
    }
    const focus: WorkspaceFocusStore = DataSourceProvider.prepareLive(live, 'live_relay', region);
    focus.activeSessionTitle = '选择电脑后打开会话';
    focus.bumpScenarioEvent();
    const stored: RelayTargetSelection | undefined = getRelayTargetStore().getSelection(region, live.getAccountIdentity());
    const storedDeviceId: string = stored?.deviceId ?? live.getCredentialProvider().getRememberedRelayDeviceId?.(region) ?? '';
    const preferred: string = DataSourceProvider.resolveRelayDeviceId(preferredDeviceId, rememberedDeviceId);
    const pendingPairing: boolean = preferredDeviceId.length > 0 && focus.pendingLiveDeviceId === preferredDeviceId;
    const targetId: string = (preferRemembered ?? (!pendingPairing && rememberedDeviceId.length === 0))
      ? DataSourceProvider.resolveRelayDeviceId(storedDeviceId, preferred)
      : DataSourceProvider.resolveRelayDeviceId(preferred, storedDeviceId);
    if (targetId.length === 0) {
      return;
    }
    try {
      await live.selectTarget(targetId, '');
      if (focus.activeDeviceId === targetId) {
        await DataSourceProvider.syncLiveSessionFocus(live, stored);
      }
    } catch (err) {
      if (live.getAccessState() !== 'signed_out') {
        throw err as Error;
      }
    }
  }

  static async switchToLiveLocal(
    localBaseUrl: string,
    bearerToken: string = '',
    deviceId: string = 'local-direct-host'
  ): Promise<void> {
    const live: LiveRemoteDataSource = DataSourceProvider.getLiveDataSource();
    const origin: string = localBaseUrl.trim().replace(/\/+$/, '');
    const focus: WorkspaceFocusStore = DataSourceProvider.prepareLive(live, 'live_local', live.getRegion(), origin);
    focus.bumpScenarioEvent();
    const revision: number = live.getTargetRevision();
    await live.getCredentialProvider().setLocalConnection(origin, bearerToken);
    if (revision !== live.getTargetRevision()) {
      return;
    }
    if (origin.length === 0) {
      DataSourceProvider.switchToLoggedOutRelay(live.getRegion(), '请先配对本地服务。');
      return;
    }
    const targetId: string = DataSourceProvider.resolveRelayDeviceId(deviceId) || 'local-direct-host';
    await live.selectTarget(targetId, '');
    if (focus.activeDeviceId === targetId) {
      await DataSourceProvider.syncLiveSessionFocus(live);
    }
  }

  static getRememberedRelayTarget(region: RelayRegion, accountId: string): RelayTargetSelection | undefined {
    return getRelayTargetStore().getSelection(region, accountId);
  }

  static async syncLiveSessionFocus(live: LiveRemoteDataSource, remembered?: RelayTargetSelection): Promise<void> {
    const hub: SwitchableRemoteDataSource = DataSourceProvider.ensureHub();
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (hub.getDelegate() !== live || live.getAccessState() !== 'target_selected' ||
      focus.activeSessionId.length > 0) {
      return;
    }
    const revision: number = live.getTargetRevision();
    const deviceId: string = focus.activeDeviceId;
    const region: RelayRegion = live.getRegion();
    const accountId: string = live.getAccountIdentity();
    const stored: RelayTargetSelection | undefined = remembered ?? getRelayTargetStore().getSelection(region, accountId);
    let first: SessionSummary | undefined;
    let hostId: string | undefined;
    if (live.getMode() === 'live_relay' && stored?.deviceId === deviceId && stored.sessionId.length > 0 &&
      stored.accountId === accountId && stored.region === region) {
      const savedSession: SessionSummary | undefined = await live.getSession(stored.sessionId, undefined, stored.hostId)
        .catch(() => undefined);
      if (savedSession?.id === stored.sessionId && !savedSession.archived) {
        first = savedSession;
        hostId = stored.hostId;
      }
    }
    if (hub.getDelegate() !== live || revision !== live.getTargetRevision() || focus.activeSessionId.length > 0 ||
      accountId !== live.getAccountIdentity()) {
      return;
    }
    if (first === undefined) {
      try {
        const sessionsResp: SessionListResponse = await live.listSessions({
          archived: 'false',
          includeArchive: false,
          includeHosts: true,
          includeGit: true,
          hasPrompt: true
        });
        first = sessionsResp.items[0];
      } catch (_err) {
      }
    }
    if (hub.getDelegate() !== live || revision !== live.getTargetRevision() ||
      live.getAccessState() !== 'target_selected' || focus.activeSessionId.length > 0 || accountId !== live.getAccountIdentity()) {
      return;
    }
    if (first === undefined) {
      focus.selectSession('', '', '', '未选择会话', focus.activeHostId);
      return;
    }
    focus.selectSession(first.workspaceId, first.cwd, first.id, first.title || first.id, hostId ?? first.hostId);
    focus.activeGitBranch = first.git?.branch ?? '—';
  }
}
