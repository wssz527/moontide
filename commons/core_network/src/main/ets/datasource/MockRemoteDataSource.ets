import { decodeGlobalConfigSnapshot } from './LiveConversationMappers';
import { encodeGlobalConfigPatch } from './LiveRequestEncoders';
import { getMap, JsonMap, mergeJsonMaps, parseJsonMap, stringifyJson } from '../transport/JsonCodec';
import {
  ContextItemDetail, ContextItemsPage, ContextItemSummary, ContextSummarySnapshot, ListContextItemsRequest
} from '../models/ContextInspectorModels';
import {
  BuiltinCapabilityItem,
  DeviceListResponse,
  OAuthLoginCancelResult,
  OAuthLoginFlow,
  OAuthLoginStartRequest,
  OAuthLogoutResult,
  OAuthUsageResult,
  OAuthUserInfoResult,
  RcDevice,
  RealtimeChannelReadiness,
  RealtimeChannelState,
  RelayOAuthExchangeRequest,
  RelayUserProfile,
  RemoteControlTunnelStatus,
  ServerAuthSnapshot,
  ServerCapabilities,
  ServerMeta
} from '../models/AuthAndDeviceModels';
import {
  AgentRuntimeState,
  AgentTurnsPage,
  ConversationTurnState,
  filterSideChatVisibleTurns,
  GoalState,
  PromptContentPart,
  PromptQueueItem,
  SessionPromptsSnapshot,
  SideChatBtwResponse,
  CancelPromptPredictionRequest,
  PredictPromptRequest,
  PredictPromptResponse,
  SteerPromptsResult,
  SubmitPromptRequest,
  TokenUsage,
  TurnItemState,
  UserMessagePlacement,
  ItemDebugInfo,
  ItemTimingInfo,
  MessageAttachment,
  ActivatedSkillRef,
  PlanReviewDisplay,
  PlanReviewOption,
  PlanReviewDecisionState,
  ToolCallMedia,
  ToolCallAgentRef,
  NotificationSource,
  NotificationOutputSummary,
  NotificationAnswerSummary,
  TurnErrorInfo,
  TurnRetryInfo,
  TurnStepInfo,
  TodoItemState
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
  ConnectionHealthState,
  RelayRegion,
  RemoteApiError,
  RemoteErrorCode,
  RemoteTargetContext
} from '../models/ProtocolEnvelope';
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
  McpAuthStatus,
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
  ProviderModelSpec,
  ProviderRefreshResult,
  ProviderSaveRequest,
  SetDefaultModelResult,
  resolveThinkingSpec,
  SkillItem,
  ThinkingSpec,
  ToolItem
} from '../models/SettingsAndCatalogModels';
import {
  BatchSessionActionResult,
  BatchSessionItemResult,
  CancelSessionRequest,
  CompactSessionRequest,
  CreateSessionRequest,
  ForkSessionRequest,
  GenerateTitleRequest,
  GlobalSearchHit,
  GlobalSearchRequest,
  GlobalSearchResponse,
  GlobalSearchRole,
  GlobalSearchSort,
  LocalSshConfigResponse,
  RegisterWorkspaceRequest,
  SaveSshHostRequest,
  SessionAgentConfigPatch,
  SessionActivity,
  SessionEnvironmentBinding,
  SessionEnvironmentInfo,
  SessionListQuery,
  SessionListResponse,
  SessionListSort,
  RatingAppearance,
  RatingEvent,
  SessionSummary,
  SessionWarning,
  SessionWorkspaceGroup,
  SshHostItem,
  SshHostTestResult,
  UndoTurnRequest,
  UndoTurnResult,
  UpdateSessionProfileRequest,
  UpdateWorkspaceRequest,
  withSessionListPageToken,
  WorkspaceItem
} from '../models/WorkspaceAndSessionModels';
import {
  BrowserElementAnnotation,
  BrowserTabState,
  BrowserViewportPreset,
  FileDiffRequest,
  FileDiffResponse,
  FsEntry,
  FsGrepFileResult,
  FsGrepLineMatch,
  FsGrepRequest,
  FsGrepResponse,
  FsListRequest,
  FsListResponse,
  FsReadRequest,
  FsReadResponse,
  FsSearchHit,
  FsSearchRequest,
  FsSearchResponse,
  FsSuggestRequest,
  GitPullRequestInfo,
  GitStatusRequest,
  GitStatusResponse,
  HostBrowseEntry,
  HostBrowseResult,
  HostHomeResult,
  TurnFileHistoryChange,
  TurnFileHistoryChangesResponse,
  TurnFileHistoryContent,
  TurnFileHistoryPhase,
  UploadedFileMeta
} from '../models/WorkspacePanelModels';
import {
  WsAgentFrame,
  WsCapabilityChangedGlobalEvent,
  WsConfigGlobalEvent,
  WsContextFrame,
  WsEventListener,
  WsGoalFrame,
  WsHostChangedGlobalEvent,
  WsInteractionFrame,
  WsInvalidatedGlobalEvent,
  WsItemDeltaFrame,
  WsItemFrame,
  WsServerFrame,
  WsSessionGlobalEvent,
  WsTaskListFrame,
  WsTaskOutputFrame,
  WsTodoFrame,
  WsTurnFrame,
  WsTurnsFrame,
  WsTurnsRemovedFrame,
  WsWorkspaceGlobalEvent
} from '../models/WsProtocolFrames';
import {
  ConnectionHealthListener,
  DataSourceMode,
  ExportSessionRequest,
  IRemoteDataSource,
  UpdateSessionProfileResult,
  UploadFilePayload
} from './IRemoteDataSource';
import {
  IMockScenarioController,
  MOCK_SLOW_TASK_SYNC_DELAY_MS,
  MockDebugScenario,
  MockScenarioDescriptor
} from './MockDebugScenario';
import {
  createDemoAgentRuntime,
  createDemoApprovalInteraction,
  createDemoAuthSnapshot,
  createDemoBaseTurns,
  createDemoBrowserState,
  createDemoBuiltinCapabilities,
  createDemoCapabilities,
  createDemoCatalogProviders,
  createDemoDevices,
  createDemoFileContentMap,
  createDemoFileTree,
  createDemoGitStatus,
  createDemoGlobalConfig,
  createDemoMarketplacePlugins,
  createDemoMcpServers,
  createDemoModelSwitchConfirmConfig,
  createDemoModels,
  createDemoPlanInteraction,
  createDemoPlanReviewDisplay,
  createDemoPlugins,
  createDemoProviders,
  createDemoQuestionInteraction,
  createDemoRelayUser,
  createDemoServerMeta,
  createDemoSubagentTurns,
  createDemoSessions,
  createDemoSkills,
  createDemoSshHosts,
  createDemoTasks,
  createDemoTools,
  createDemoTurnFileBeforeContent,
  createDemoTurnFileChanges,
  createDemoUnifiedDiff,
  createDemoWorkspaces,
  DEMO_DEVICE_ID,
  DEMO_SESSION_ID,
  DEMO_SLEEPING_DEVICE_ID,
  DEMO_WORKSPACE_ID
} from './MockSeedData';
import { getWorkspaceFocusStore, WorkspaceFocusStore } from '../store/WorkspaceFocusStore';

const DEMO_HOST_HOME: string = '/Users/demo';
const DEMO_HOST_DIRECTORIES: string[] = [
  `${DEMO_HOST_HOME}/Projects/kimi-code-harmony/src`,
  `${DEMO_HOST_HOME}/Projects/scratch-lab`,
  `${DEMO_HOST_HOME}/Documents`,
  `${DEMO_HOST_HOME}/Desktop`
];

function mockDirectoryPath(path: string): string {
  const trimmed: string = path.trim();
  if (!trimmed.startsWith('/') || trimmed.indexOf('\u0000') >= 0) {
    throw new RemoteApiError({
      message: '请输入合法的绝对目录路径',
      httpStatus: 400,
      bizCode: RemoteErrorCode.VALIDATION_FAILED
    });
  }
  const segments: string[] = [];
  for (const segment of trimmed.split('/')) {
    if (segment === '..') {
      segments.pop();
    } else if (segment !== '' && segment !== '.') {
      segments.push(segment);
    }
  }
  return `/${segments.join('/')}`;
}

function mockDirectoryParent(path: string): string {
  return path === '/' ? '' : (path.substring(0, path.lastIndexOf('/')) || '/');
}

function addMockDirectoryWithParents(directories: Set<string>, path: string): void {
  let current: string = path;
  while (current !== '' && !directories.has(current)) {
    directories.add(current);
    current = mockDirectoryParent(current);
  }
}

const STREAM_CHUNKS: string[] = [
  '正在同步远端工作区状态，',
  '已确认 8 模块依赖图为单向无环结构：',
  '`products/default -> features/* -> commons/*`。',
  '\n\n已完成 HarmonyOS 7 纸面视觉对齐：',
  '窄屏采用无底栏 `PhoneSingleShell` + `HdsSideBar` 边缘右滑抽屉，',
  '展开内屏与平板平滑切换至 `SplitBenchShell` 双栏 / 三栏工作台，',
  '并严格确保 `MaterialGate` 仅在合法系统作用域挂载光感材质。'
];

const TASK_LOG_LINES: string[] = [
  '[16:10:21] > hvigor Finished :feat_devices:default@CompileArkTS (0.9s)\n',
  '[16:10:22] > hvigor Finished :feat_chat:default@CompileArkTS (1.1s)\n',
  '[16:10:23] > hvigor Finished :feat_workspace:default@CompileArkTS (1.0s)\n',
  '[16:10:24] > hvigor Finished :feat_settings:default@CompileArkTS (0.8s)\n',
  '[16:10:26] > hvigor Finished :default:default@PackageHap (1.4s) — 0 errors\n'
];

export class MockRemoteDataSource implements IRemoteDataSource, IMockScenarioController {
  private region: RelayRegion = 'mainland-cn';
  private activeTarget: RemoteTargetContext = {
    deviceId: DEMO_DEVICE_ID,
    routeLayer: 'device_proxy',
    region: 'mainland-cn'
  };
  private capabilities: ServerCapabilities = createDemoCapabilities();
  private healthState: ConnectionHealthState = ConnectionHealthState.ONLINE;
  private currentScenario: MockDebugScenario = MockDebugScenario.NORMAL_STREAMING;

  private readonly healthListeners: Set<ConnectionHealthListener> = new Set<ConnectionHealthListener>();
  private readonly wsListeners: Set<WsEventListener> = new Set<WsEventListener>();

  private devices: RcDevice[] = createDemoDevices();
  private sshHosts: SshHostItem[] = createDemoSshHosts();
  private workspaces: WorkspaceItem[] = createDemoWorkspaces();
  private sessions: SessionSummary[] = createDemoSessions();
  private readonly hostDirectories: Map<string, Set<string>> = new Map<string, Set<string>>();
  private runtimeBySession: Map<string, AgentRuntimeState> = new Map<string, AgentRuntimeState>();
  private turnsBySession: Map<string, ConversationTurnState[]> = new Map<string, ConversationTurnState[]>();
  private readonly promptPredictions: Set<string> = new Set<string>();
  private btwTurnsByAgent: Map<string, ConversationTurnState[]> = new Map<string, ConversationTurnState[]>();
  private interactionsBySession: Map<string, InteractionState[]> = new Map<string, InteractionState[]>();
  private tasksBySession: Map<string, TaskState[]> = new Map<string, TaskState[]>();
  private browserBySession: Map<string, BrowserTabState> = new Map<string, BrowserTabState>();
  private queuedPromptsBySession: Map<string, PromptQueueItem[]> = new Map<string, PromptQueueItem[]>();
  private activePromptBySession: Map<string, PromptQueueItem> = new Map<string, PromptQueueItem>();
  private uploadedFiles: Map<string, UploadedFileMeta> = new Map<string, UploadedFileMeta>();
  private fileTree: FsEntry[] = createDemoFileTree();
  private fileContents: Map<string, string> = createDemoFileContentMap();
  private models: ModelAliasItem[] = createDemoModels();
  private providers: ProviderItem[] = createDemoProviders();
  private globalConfig: GlobalConfigSnapshot = createDemoGlobalConfig();
  private mcpServers: McpServerEntry[] = createDemoMcpServers();
  private builtinCapabilities: BuiltinCapabilityItem[] = createDemoBuiltinCapabilities();
  private plugins: PluginItem[] = createDemoPlugins();
  private mcpAuthByServer: Map<string, McpAuthStatus> = new Map<string, McpAuthStatus>();
  private mcpAuthFlowToServer: Map<string, string> = new Map<string, string>();

  private remoteControlEnabled: boolean = true;
  private streamTimerId: number = -1;
  private taskTimerId: number = -1;
  private readonly slowTaskSyncTimers: Map<string, number> = new Map<string, number>();
  private readonly slowTaskSyncedSessions: Set<string> = new Set<string>();
  private idCounter: number = 100;

  constructor() {
    this.seedRuntimeCollections();
  }

  private seedRuntimeCollections(): void {
    this.runtimeBySession.clear();
    this.turnsBySession.clear();
    this.btwTurnsByAgent.clear();
    this.promptPredictions.clear();
    this.interactionsBySession.clear();
    this.tasksBySession.clear();
    this.browserBySession.clear();
    this.queuedPromptsBySession.clear();
    this.activePromptBySession.clear();
    this.slowTaskSyncedSessions.clear();

    for (let i = 0; i < this.sessions.length; i++) {
      const s: SessionSummary = this.sessions[i];
      this.runtimeBySession.set(s.id, createDemoAgentRuntime(s.id));
      this.turnsBySession.set(s.id, createDemoBaseTurns(s.id));
      this.interactionsBySession.set(s.id, []);
      this.tasksBySession.set(s.id, createDemoTasks(s.id));
      this.browserBySession.set(s.id, createDemoBrowserState());
    }
  }

  private nextId(prefix: string): string {
    this.idCounter += 1;
    return `${prefix}-${this.idCounter}`;
  }

  private nowIso(): string {
    return new Date().toISOString();
  }

  suspendDemo(): void {
    this.stopTimers();
  }

  private clearSlowTaskSyncTimers(): void {
    this.slowTaskSyncTimers.forEach((timerId: number): void => {
      clearTimeout(timerId);
    });
    this.slowTaskSyncTimers.clear();
  }

  private scheduleSlowTaskSync(sessionId: string): void {
    if (this.currentScenario !== MockDebugScenario.SLOW_TASK_SYNC ||
      this.healthState !== ConnectionHealthState.ONLINE ||
      this.slowTaskSyncedSessions.has(sessionId) ||
      this.slowTaskSyncTimers.has(sessionId)) {
      return;
    }
    const timerId: number = setTimeout((): void => {
      this.slowTaskSyncTimers.delete(sessionId);
      if (this.currentScenario !== MockDebugScenario.SLOW_TASK_SYNC ||
        this.healthState !== ConnectionHealthState.ONLINE) {
        return;
      }
      this.slowTaskSyncedSessions.add(sessionId);
      const tasks: TaskState[] = this.tasksBySession.get(sessionId) ?? createDemoTasks(sessionId);
      this.tasksBySession.set(sessionId, tasks);
      const taskListFrame: WsTaskListFrame = {
        type: 'task.list',
        sessionId: sessionId,
        agentId: 'main',
        tasks: tasks
      };
      this.emitWs(taskListFrame);
    }, MOCK_SLOW_TASK_SYNC_DELAY_MS);
    this.slowTaskSyncTimers.set(sessionId, timerId);
  }

  private createSideChatForkBoundaryTurns(): ConversationTurnState[] {
    const now: string = this.nowIso();
    const boundaryTurn: ConversationTurnState = new ConversationTurnState();
    boundaryTurn.turnId = this.nextId('turn-btw-boundary');
    boundaryTurn.ordinal = 1;
    boundaryTurn.kind = 'system';
    boundaryTurn.status = 'ended';
    boundaryTurn.outcome = 'completed';
    boundaryTurn.startedAt = now;
    boundaryTurn.endedAt = now;

    const boundaryItem: TurnItemState = new TurnItemState();
    boundaryItem.itemId = this.nextId('item-btw-boundary');
    boundaryItem.type = 'system';
    boundaryItem.systemKind = 'fork_boundary';
    boundaryItem.forkSource = 'btw';
    boundaryItem.forkedFromAgentId = 'main';
    boundaryItem.status = 'ended';
    boundaryItem.outcome = 'completed';
    boundaryItem.createdAt = now;
    boundaryItem.text = '已从主会话建立只读侧边提问边界。';
    boundaryTurn.items = [boundaryItem];
    return [boundaryTurn];
  }

  private stopTimers(): void {
    if (this.streamTimerId >= 0) {
      clearInterval(this.streamTimerId);
      this.streamTimerId = -1;
    }
    if (this.taskTimerId >= 0) {
      clearInterval(this.taskTimerId);
      this.taskTimerId = -1;
    }
    this.clearSlowTaskSyncTimers();
  }

  private emitHealth(state: ConnectionHealthState, reason?: string): void {
    this.healthState = state;
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (focus.isDemoMode) {
      focus.connectionHealth = state;
      focus.connectionHealthReason = reason ?? '';
      focus.bumpRealtimeChannelRevision();
    }
    this.healthListeners.forEach((listener: ConnectionHealthListener) => {
      listener.onHealthChanged(state, reason);
    });
  }

  private emitWs(frame: WsServerFrame): void {
    this.wsListeners.forEach((listener: WsEventListener) => {
      listener.onFrame(frame);
    });
  }

  private nextTurnNumber(turns: ConversationTurnState[]): number {
    let max: number = 0;
    for (let i = 0; i < turns.length; i++) {
      const number: number = turns[i].kind === 'agent' ? (turns[i].turnNumber ?? 0) : 0;
      if (number > max) {
        max = number;
      }
    }
    return max + 1;
  }

  private emitSessionGlobal(change: 'created' | 'updated' | 'archived' | 'restored' | 'deleted',
    session: SessionSummary): void {
    const frame: WsSessionGlobalEvent = {
      type: 'session',
      change: change,
      session: session,
      eventCreatedAt: this.nowIso()
    };
    this.emitWs(frame);
  }

  private cloneTokenUsage(usage: TokenUsage | undefined): TokenUsage | undefined {
    if (usage === undefined) {
      return undefined;
    }
    return {
      inputOther: usage.inputOther,
      output: usage.output,
      inputCacheRead: usage.inputCacheRead,
      inputCacheCreation: usage.inputCacheCreation
    };
  }

  private cloneItemDebug(debug: ItemDebugInfo | undefined): ItemDebugInfo | undefined {
    if (debug === undefined) {
      return undefined;
    }
    const copy: ItemDebugInfo = {
      finishReason: debug.finishReason,
      usage: this.cloneTokenUsage(debug.usage)
    };
    if (debug.timing !== undefined) {
      const timing: ItemTimingInfo = {
        firstTokenMs: debug.timing.firstTokenMs,
        streamMs: debug.timing.streamMs,
        requestBuildMs: debug.timing.requestBuildMs,
        serverFirstTokenMs: debug.timing.serverFirstTokenMs,
        serverDecodeMs: debug.timing.serverDecodeMs,
        clientConsumeMs: debug.timing.clientConsumeMs,
        clientBlockedMs: debug.timing.clientBlockedMs
      };
      copy.timing = timing;
    }
    return copy;
  }

  private cloneTurnItem(item: TurnItemState): TurnItemState {
    const copy: TurnItemState = new TurnItemState();
    copy.itemId = item.itemId;
    copy.type = item.type;
    copy.stepIndex = item.stepIndex;
    copy.status = item.status;
    copy.outcome = item.outcome;
    copy.createdAt = item.createdAt;
    copy.debug = this.cloneItemDebug(item.debug);
    copy.text = item.text;
    copy.promptIds = item.promptIds.slice();
    copy.placement = item.placement;
    if (item.origin !== undefined) {
      copy.origin = {
        kind: item.origin.kind,
        name: item.origin.name,
        path: item.origin.path,
        args: item.origin.args,
        pluginId: item.origin.pluginId,
        command: item.origin.command,
        jobId: item.origin.jobId,
        schedule: item.origin.schedule,
        recurring: item.origin.recurring,
        coalescedCount: item.origin.coalescedCount,
        stale: item.origin.stale,
        hookEvent: item.origin.hookEvent
      };
    }
    copy.attachments = item.attachments.map((attachment: MessageAttachment): MessageAttachment => {
      return {
        kind: attachment.kind,
        fileId: attachment.fileId,
        url: attachment.url,
        name: attachment.name,
        mediaType: attachment.mediaType,
        size: attachment.size,
        ordinal: attachment.ordinal
      };
    });
    copy.skills = item.skills.map((skill: ActivatedSkillRef): ActivatedSkillRef => {
      return { name: skill.name, path: skill.path, args: skill.args };
    });
    copy.metadataRawJson = item.metadataRawJson;
    copy.startedAt = item.startedAt;
    copy.endedAt = item.endedAt;
    copy.durationMs = item.durationMs;
    copy.toolName = item.toolName;
    copy.stage = item.stage;
    copy.inputText = item.inputText;
    copy.inputRawJson = item.inputRawJson;
    copy.displayRawJson = item.displayRawJson;
    if (item.planReview !== undefined) {
      const review: PlanReviewDecisionState = {
        state: item.planReview.review.state,
        selectedOption: item.planReview.review.selectedOption,
        feedback: item.planReview.review.feedback
      };
      const planReview: PlanReviewDisplay = {
        kind: 'plan_review',
        plan: item.planReview.plan,
        path: item.planReview.path,
        options: item.planReview.options.map((option: PlanReviewOption): PlanReviewOption => {
          return { label: option.label, description: option.description };
        }),
        review: review
      };
      copy.planReview = planReview;
    }
    copy.output = item.output;
    copy.media = item.media.map((media: ToolCallMedia): ToolCallMedia => {
      return { kind: media.kind, fileId: media.fileId, url: media.url, mediaType: media.mediaType };
    });
    copy.error = item.error;
    copy.note = item.note;
    copy.fieldsRawJson = item.fieldsRawJson;
    copy.taskId = item.taskId;
    copy.interactionId = item.interactionId;
    copy.agentRefs = item.agentRefs.map((ref: ToolCallAgentRef): ToolCallAgentRef => {
      return { agentId: ref.agentId, role: ref.role, swarmIndex: ref.swarmIndex, taskId: ref.taskId };
    });
    copy.notificationId = item.notificationId;
    copy.notificationTitle = item.notificationTitle;
    copy.notificationBody = item.notificationBody;
    copy.notificationSeverity = item.notificationSeverity;
    copy.notificationType = item.notificationType;
    if (item.notificationSource !== undefined) {
      const source: NotificationSource = {
        kind: item.notificationSource.kind,
        id: item.notificationSource.id
      };
      copy.notificationSource = source;
    }
    copy.notificationAgentId = item.notificationAgentId;
    if (item.notificationOutput !== undefined) {
      const output: NotificationOutputSummary = {
        file: item.notificationOutput.file,
        preview: item.notificationOutput.preview,
        bytes: item.notificationOutput.bytes,
        truncated: item.notificationOutput.truncated
      };
      copy.notificationOutput = output;
    }
    if (item.notificationAnswer !== undefined) {
      const answer: NotificationAnswerSummary = {
        answersRawJson: item.notificationAnswer.answersRawJson,
        note: item.notificationAnswer.note
      };
      copy.notificationAnswer = answer;
    }
    copy.systemKind = item.systemKind;
    copy.compactionTrigger = item.compactionTrigger;
    copy.compactionInstruction = item.compactionInstruction;
    copy.tokensBefore = item.tokensBefore;
    copy.tokensAfter = item.tokensAfter;
    copy.compactedCount = item.compactedCount;
    copy.compactionSummary = item.compactionSummary;
    copy.forkSource = item.forkSource;
    copy.forkedFromAgentId = item.forkedFromAgentId;
    return copy;
  }

  private cloneTurn(turn: ConversationTurnState): ConversationTurnState {
    const copy: ConversationTurnState = new ConversationTurnState();
    copy.turnId = turn.turnId;
    copy.ordinal = turn.ordinal;
    copy.kind = turn.kind;
    copy.status = turn.status;
    copy.outcome = turn.outcome;
    copy.endReason = turn.endReason;
    if (turn.error !== undefined) {
      const error: TurnErrorInfo = {
        code: turn.error.code,
        message: turn.error.message,
        name: turn.error.name,
        statusCode: turn.error.statusCode,
        requestId: turn.error.requestId,
        retryable: turn.error.retryable
      };
      copy.error = error;
    }
    if (turn.retry !== undefined) {
      const retry: TurnRetryInfo = {
        attempt: turn.retry.attempt,
        nextAttempt: turn.retry.nextAttempt,
        maxAttempts: turn.retry.maxAttempts,
        delayMs: turn.retry.delayMs,
        error: {
          name: turn.retry.error.name,
          message: turn.retry.error.message,
          statusCode: turn.retry.error.statusCode
        }
      };
      copy.retry = retry;
    }
    copy.turnNumber = turn.turnNumber;
    copy.startedAt = turn.startedAt;
    copy.endedAt = turn.endedAt;
    copy.durationMs = turn.durationMs;
    copy.usage = this.cloneTokenUsage(turn.usage);
    copy.steps = turn.steps.map((step: TurnStepInfo): TurnStepInfo => {
      return {
        index: step.index,
        outcome: step.outcome,
        startedAt: step.startedAt,
        endedAt: step.endedAt,
        finishReason: step.finishReason,
        usage: this.cloneTokenUsage(step.usage)
      };
    });
    copy.items = turn.items.map((item: TurnItemState): TurnItemState => this.cloneTurnItem(item));
    return copy;
  }

  private cloneRuntime(runtime: AgentRuntimeState, sessionId: string): AgentRuntimeState {
    const copy: AgentRuntimeState = new AgentRuntimeState();
    copy.sessionId = sessionId;
    copy.agentId = runtime.agentId;
    copy.status = 'idle';
    copy.compacting = false;
    copy.model = runtime.model;
    copy.thinking = runtime.thinking;
    copy.permissionMode = runtime.permissionMode;
    copy.planMode = runtime.planMode;
    copy.swarmMode = runtime.swarmMode;
    copy.towerMode = runtime.towerMode;
    copy.contextTokens = runtime.contextTokens;
    copy.maxContextTokens = runtime.maxContextTokens;
    if (runtime.goal !== undefined) {
      const goal: GoalState = new GoalState();
      goal.objective = runtime.goal.objective;
      goal.status = runtime.goal.status;
      goal.completionCriterion = runtime.goal.completionCriterion;
      goal.turnsUsed = runtime.goal.turnsUsed;
      goal.tokensUsed = runtime.goal.tokensUsed;
      goal.wallClockMs = runtime.goal.wallClockMs;
      copy.goal = goal;
    }
    copy.todos = runtime.todos.map((todo: TodoItemState): TodoItemState => {
      const todoCopy: TodoItemState = new TodoItemState();
      todoCopy.title = todo.title;
      todoCopy.status = todo.status;
      return todoCopy;
    });
    return copy;
  }

  private applyAgentConfig(agent: AgentRuntimeState, patch: SessionAgentConfigPatch | undefined): void {
    if (patch === undefined) {
      return;
    }
    if (patch.model !== undefined && patch.model.length > 0) {
      agent.model = patch.model;
    }
    if (patch.thinking !== undefined && patch.thinking.length > 0) {
      agent.thinking = patch.thinking;
    }
    if (patch.permissionMode !== undefined) {
      agent.permissionMode = patch.permissionMode;
    }
    if (patch.planMode !== undefined) {
      agent.planMode = patch.planMode;
    }
    if (patch.swarmMode !== undefined) {
      agent.swarmMode = patch.swarmMode;
    }
    if (patch.towerMode !== undefined) {
      agent.towerMode = patch.towerMode;
    }
    if (patch.goalObjective !== undefined && patch.goalObjective.trim().length > 0) {
      const goal: GoalState = agent.goal ?? new GoalState();
      goal.objective = patch.goalObjective.trim();
      goal.status = 'active';
      if (goal.completionCriterion.length === 0) {
        goal.completionCriterion = '核心交互验收通过且 8 模块零错误构建';
      }
      agent.goal = goal;
    }
    if (patch.goalControl !== undefined) {
      if (patch.goalControl === 'cancel') {
        agent.goal = undefined;
      } else if (agent.goal !== undefined) {
        if (patch.goalControl === 'pause') {
          agent.goal.status = 'paused';
        } else if (patch.goalControl === 'resume' || patch.goalControl === 'edit') {
          agent.goal.status = 'active';
        }
      }
    }
  }

  private guardNotSleeping(): void {
    if (this.currentScenario === MockDebugScenario.HOST_SLEEPING_504 ||
      this.activeTarget.deviceId === DEMO_SLEEPING_DEVICE_ID) {
      throw new RemoteApiError({
        message: '目标电脑已休眠或合盖，公网中转超时（HTTP 504），请唤醒电脑后重试。',
        httpStatus: RemoteErrorCode.HTTP_GATEWAY_TIMEOUT,
        bizCode: RemoteErrorCode.HTTP_GATEWAY_TIMEOUT,
        requestId: this.nextId('req-504'),
        recoverable: true,
        retryAfterMs: 5000
      });
    }
  }

  private syncFocusStoreSnapshot(): void {
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (!focus.isDemoMode) {
      return;
    }
    focus.currentMockScenario = this.currentScenario;
    focus.connectionHealth = this.healthState;
    focus.isDemoMode = true;
    const demoGit: GitStatusResponse = createDemoGitStatus();
    focus.activeGitBranch = demoGit.branch.length > 0 ? demoGit.branch : 'main';
    focus.activeGitChangedCount = Object.keys(demoGit.entries).length;
    const sessionId: string = focus.activeSessionId.length > 0 ? focus.activeSessionId : DEMO_SESSION_ID;
    const pendingList: InteractionState[] = this.interactionsBySession.get(sessionId) ?? [];
    focus.clearPendingApproval();
    focus.clearPendingQuestion();

    for (let i = 0; i < pendingList.length; i++) {
      const item: InteractionState = pendingList[i];
      if (item.status !== 'pending') {
        continue;
      }
      if (item.kind === 'approval' && item.approvalRequest !== undefined) {
        let risk: 'normal' | 'high_risk' | 'plan_review' = 'normal';
        if (item.approvalRequest.toolName === 'ExitPlanMode') {
          risk = 'plan_review';
        } else if (this.currentScenario === MockDebugScenario.HIGH_RISK_BLOCK) {
          risk = 'high_risk';
        }
        focus.setPendingApproval(
          item.interactionId,
          item.approvalRequest.toolName,
          item.approvalRequest.action,
          risk
        );
      } else if (item.kind === 'question' && item.questionRequest !== undefined) {
        const firstQ: string = item.questionRequest.questions.length > 0
          ? item.questionRequest.questions[0].question
          : '有待回答的结构化问题';
        focus.setPendingQuestion(item.interactionId, firstQ);
      }
    }
    focus.bumpScenarioEvent();
  }

  private startStreamingSimulation(sessionId: string): void {
    this.stopTimers();
    const turns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? createDemoBaseTurns(sessionId);
    const streamTurn: ConversationTurnState = new ConversationTurnState();
    streamTurn.turnId = this.nextId('turn-stream');
    streamTurn.ordinal = turns.length + 1;
    streamTurn.kind = 'agent';
    streamTurn.status = 'running';
    streamTurn.startedAt = this.nowIso();
    streamTurn.turnNumber = this.nextTurnNumber(turns);

    const streamItem: TurnItemState = new TurnItemState();
    streamItem.itemId = this.nextId('item-stream');
    streamItem.type = 'assistant_message';
    streamItem.status = 'running';
    streamItem.createdAt = this.nowIso();
    streamItem.text = '';
    streamTurn.items = [streamItem];

    turns.push(streamTurn);
    this.turnsBySession.set(sessionId, turns);

    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.liveStreamActive = true;
    focus.liveStreamPreviewText = '';
    focus.activeTaskProgressPercent = 35;

    const runtimeAgent: AgentRuntimeState = this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
    runtimeAgent.status = 'running';
    this.runtimeBySession.set(sessionId, runtimeAgent);
    const startAgentFrame: WsAgentFrame = {
      type: 'agent',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: this.nowIso(),
      status: 'running',
      compacting: runtimeAgent.compacting,
      model: runtimeAgent.model,
      thinking: runtimeAgent.thinking,
      permissionMode: runtimeAgent.permissionMode,
      planMode: runtimeAgent.planMode,
      swarmMode: runtimeAgent.swarmMode,
      towerMode: runtimeAgent.towerMode
    };
    this.emitWs(startAgentFrame);

    const turnStartedFrame: WsTurnFrame = {
      type: 'turn.started',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: this.nowIso(),
      turn: {
        turnId: streamTurn.turnId,
        ordinal: streamTurn.ordinal,
        kind: streamTurn.kind,
        status: 'running',
        turnNumber: streamTurn.turnNumber,
        startedAt: streamTurn.startedAt,
        steps: []
      }
    };
    this.emitWs(turnStartedFrame);

    const itemStartedFrame: WsItemFrame = {
      type: 'item.started',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: this.nowIso(),
      turnId: streamTurn.turnId,
      item: streamItem
    };
    this.emitWs(itemStartedFrame);

    let chunkIndex: number = 0;
    this.streamTimerId = setInterval(() => {
      if (chunkIndex >= STREAM_CHUNKS.length) {
        if (this.streamTimerId >= 0) {
          clearInterval(this.streamTimerId);
          this.streamTimerId = -1;
        }
        streamItem.status = 'ended';
        streamItem.outcome = 'completed';
        streamTurn.status = 'ended';
        streamTurn.outcome = 'completed';
        streamTurn.endedAt = this.nowIso();
        focus.liveStreamActive = false;
        focus.activeTaskProgressPercent = 100;
        const doneAt: string = this.nowIso();
        const endedFrame: WsItemFrame = {
          type: 'item.ended',
          sessionId: sessionId,
          agentId: 'main',
          eventCreatedAt: doneAt,
          turnId: streamTurn.turnId,
          item: streamItem
        };
        this.emitWs(endedFrame);

        const turnEndedFrame: WsTurnFrame = {
          type: 'turn.ended',
          sessionId: sessionId,
          agentId: 'main',
          eventCreatedAt: doneAt,
          turn: {
            turnId: streamTurn.turnId,
            ordinal: streamTurn.ordinal,
            kind: streamTurn.kind,
            status: 'ended',
            outcome: 'completed',
            turnNumber: streamTurn.turnNumber,
            startedAt: streamTurn.startedAt,
            endedAt: doneAt,
            steps: []
          }
        };
        this.emitWs(turnEndedFrame);

        const doneAgent: AgentRuntimeState = this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
        doneAgent.status = 'idle';
        this.runtimeBySession.set(sessionId, doneAgent);
        const idleAgentFrame: WsAgentFrame = {
          type: 'agent',
          sessionId: sessionId,
          agentId: 'main',
          eventCreatedAt: doneAt,
          status: 'idle',
          compacting: doneAgent.compacting,
          model: doneAgent.model,
          thinking: doneAgent.thinking,
          permissionMode: doneAgent.permissionMode,
          planMode: doneAgent.planMode,
          swarmMode: doneAgent.swarmMode,
          towerMode: doneAgent.towerMode
        };
        this.emitWs(idleAgentFrame);
        this.activePromptBySession.delete(sessionId);
        this.drainNextQueuedPrompt(sessionId);
        return;
      }

      const delta: string = STREAM_CHUNKS[chunkIndex];
      chunkIndex += 1;
      streamItem.text = `${streamItem.text}${delta}`;
      focus.liveStreamPreviewText = streamItem.text;
      focus.activeTaskProgressPercent = Math.min(95, 35 + Math.round((chunkIndex / STREAM_CHUNKS.length) * 60));

      const deltaFrame: WsItemDeltaFrame = {
        type: 'item.delta',
        sessionId: sessionId,
        agentId: 'main',
        eventCreatedAt: this.nowIso(),
        turnId: streamTurn.turnId,
        itemId: streamItem.itemId,
        field: 'text',
        delta: delta
      };
      this.emitWs(deltaFrame);
    }, 320);

    let logIndex: number = 0;
    const tasks: TaskState[] = this.tasksBySession.get(sessionId) ?? createDemoTasks(sessionId);
    this.tasksBySession.set(sessionId, tasks);
    this.taskTimerId = setInterval(() => {
      if (logIndex >= TASK_LOG_LINES.length || tasks.length === 0) {
        if (this.taskTimerId >= 0) {
          clearInterval(this.taskTimerId);
          this.taskTimerId = -1;
        }
        return;
      }
      const line: string = TASK_LOG_LINES[logIndex];
      logIndex += 1;
      const primaryTask: TaskState = tasks[0];
      primaryTask.outputText = `${primaryTask.outputText}${line}`;
      primaryTask.outputOffset = primaryTask.outputText.length;
      if (logIndex >= TASK_LOG_LINES.length) {
        primaryTask.status = 'ended';
        primaryTask.outcome = 'completed';
        primaryTask.endedAt = this.nowIso();
      }
      const outFrame: WsTaskOutputFrame = {
        type: 'task.output',
        sessionId: sessionId,
        agentId: 'main',
        taskId: primaryTask.taskId,
        offset: primaryTask.outputOffset,
        text: line
      };
      this.emitWs(outFrame);
    }, 520);
  }

  getMode(): DataSourceMode {
    return 'mock_demo';
  }

  getRegion(): RelayRegion {
    return this.region;
  }

  setRegion(region: RelayRegion): void {
    this.region = region;
    this.activeTarget = {
      deviceId: this.activeTarget.deviceId,
      hostId: this.activeTarget.hostId,
      routeLayer: this.activeTarget.routeLayer,
      region: region
    };
  }

  getActiveTarget(): RemoteTargetContext {
    return this.activeTarget;
  }

  notifyAppForeground(): Promise<void> {
    return Promise.resolve();
  }

  async selectTarget(deviceId: string, hostId?: string): Promise<void> {
    this.activeTarget = {
      deviceId: deviceId,
      hostId: hostId,
      routeLayer: hostId !== undefined && hostId.length > 0 ? 'ssh_host_proxy' : 'device_proxy',
      region: this.region
    };
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const matchedDevice: RcDevice | undefined = this.devices.find((d: RcDevice) => d.deviceId === deviceId);
    const matchedHost: SshHostItem | undefined = hostId !== undefined
      ? this.sshHosts.find((h: SshHostItem) => h.id === hostId)
      : undefined;
    focus.selectTarget(
      deviceId,
      matchedDevice !== undefined ? matchedDevice.alias : deviceId,
      hostId ?? '',
      matchedHost !== undefined ? matchedHost.name : '本机 macOS'
    );
    if (deviceId === DEMO_SLEEPING_DEVICE_ID) {
      this.clearSlowTaskSyncTimers();
      this.slowTaskSyncedSessions.clear();
      this.currentScenario = MockDebugScenario.HOST_SLEEPING_504;
      this.emitHealth(ConnectionHealthState.HOST_SLEEPING, 'HTTP 504: 工作室 Mac Studio 已休眠');
    } else if (this.currentScenario === MockDebugScenario.HOST_SLEEPING_504) {
      this.currentScenario = MockDebugScenario.NORMAL_STREAMING;
      this.emitHealth(ConnectionHealthState.ONLINE);
    } else if (focus.isDemoMode) {
      focus.bumpRealtimeChannelRevision();
    }
    this.syncFocusStoreSnapshot();
  }

  getCapabilities(): ServerCapabilities {
    return this.capabilities;
  }

  getConnectionHealth(): ConnectionHealthState {
    return this.healthState;
  }

  getRealtimeChannelReadiness(deviceId: string, hostId?: string): RealtimeChannelReadiness {
    const normalizedHostId: string = hostId ?? '';
    if (deviceId !== this.activeTarget.deviceId) {
      return {
        deviceId: deviceId,
        hostId: normalizedHostId,
        state: 'disconnected',
        canWrite: false,
        reason: '目标设备未连接'
      };
    }
    if (this.healthState !== ConnectionHealthState.ONLINE) {
      const state: RealtimeChannelState = (this.healthState === ConnectionHealthState.CONNECTING ||
        this.healthState === ConnectionHealthState.RECONNECTING)
        ? 'connecting'
        : 'disconnected';
      const reason: string = this.healthState === ConnectionHealthState.HOST_SLEEPING
        ? '示例主机已休眠（HTTP 504）'
        : '实时通道未连接';
      return {
        deviceId: deviceId,
        hostId: normalizedHostId,
        state: state,
        canWrite: false,
        reason: reason
      };
    }
    if (normalizedHostId.length === 0) {
      return {
        deviceId: deviceId,
        hostId: '',
        state: 'ready',
        canWrite: true
      };
    }
    const matchedHost: SshHostItem | undefined = this.sshHosts.find(
      (item: SshHostItem): boolean => item.id === normalizedHostId
    );
    if (matchedHost !== undefined && matchedHost.enabled && matchedHost.status === 'ready') {
      return {
        deviceId: deviceId,
        hostId: normalizedHostId,
        state: 'ready',
        canWrite: true
      };
    }
    if (matchedHost !== undefined && matchedHost.enabled && matchedHost.status === 'connecting') {
      return {
        deviceId: deviceId,
        hostId: normalizedHostId,
        state: 'connecting',
        canWrite: false,
        reason: 'SSH 实时通道连接中'
      };
    }
    return {
      deviceId: deviceId,
      hostId: normalizedHostId,
      state: 'disconnected',
      canWrite: false,
      reason: 'SSH 主机未就绪或未连接'
    };
  }

  addConnectionHealthListener(listener: ConnectionHealthListener): void {
    this.healthListeners.add(listener);
  }

  removeConnectionHealthListener(listener: ConnectionHealthListener): void {
    this.healthListeners.delete(listener);
  }

  async checkHealth(_hostId?: string): Promise<boolean> {
    return this.healthState === ConnectionHealthState.ONLINE;
  }

  async refreshMeta(_hostId?: string): Promise<ServerMeta> {
    this.guardNotSleeping();
    const meta: ServerMeta = createDemoServerMeta();
    meta.experimentalNotifyUser = this.globalConfig.experimentalNotifyUser;
    meta.experimentalPromptPrediction = this.globalConfig.experimentalPromptPrediction;
    meta.experimentalTower = this.globalConfig.experimentalTower;
    meta.experimentalFlags['notify_user'] = meta.experimentalNotifyUser;
    meta.experimentalFlags['prompt_prediction'] = meta.experimentalPromptPrediction;
    meta.experimentalFlags['tower'] = meta.experimentalTower;
    return meta;
  }

  getMockScenarioController(): IMockScenarioController | undefined {
    return this;
  }

  getCurrentScenario(): MockDebugScenario {
    return this.currentScenario;
  }

  listAvailableScenarios(): MockScenarioDescriptor[] {
    return [
      {
        scenario: MockDebugScenario.NORMAL_STREAMING,
        label: '流式吐字',
        summary: '模拟 16ms 级 item.delta 流式回复与远端任务日志持续输出',
        targetHealth: ConnectionHealthState.ONLINE
      },
      {
        scenario: MockDebugScenario.PENDING_APPROVAL,
        label: '待审批命令',
        summary: '触发普通 Shell 命令待审批，验证单手审批条与 326x326 外屏大按钮',
        targetHealth: ConnectionHealthState.ONLINE
      },
      {
        scenario: MockDebugScenario.HOST_SLEEPING_504,
        label: '504 电脑休眠',
        summary: '模拟目标电脑合盖休眠，触发 HTTP 504 休眠卡片与探活重试提示',
        targetHealth: ConnectionHealthState.HOST_SLEEPING
      },
      {
        scenario: MockDebugScenario.PLAN_REVIEW,
        label: 'Plan 方案审阅',
        summary: '触发 ExitPlanMode 实施计划审阅卡与多选项决策流',
        targetHealth: ConnectionHealthState.ONLINE
      },
      {
        scenario: MockDebugScenario.HIGH_RISK_BLOCK,
        label: '高危拦截',
        summary: '模拟 rm -rf / git reset --hard 高危命令红框拦截确认',
        targetHealth: ConnectionHealthState.ONLINE
      },
      {
        scenario: MockDebugScenario.QUESTION_PROMPT,
        label: '结构化多选提问',
        summary: '模拟单选 + 多选 + 自定义补充的 AskUserQuestion 交互卡',
        targetHealth: ConnectionHealthState.ONLINE
      },
      {
        scenario: MockDebugScenario.SLOW_TASK_SYNC,
        label: '慢任务同步',
        summary: '模拟任务列表约 1200ms 延迟同步，验证 syncing 到 ready / ready_empty 的状态切换',
        targetHealth: ConnectionHealthState.ONLINE
      }
    ];
  }

  async applyScenario(scenario: MockDebugScenario): Promise<void> {
    this.stopTimers();
    this.slowTaskSyncedSessions.clear();
    this.currentScenario = scenario;
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const sessionId: string = focus.activeSessionId.length > 0 ? focus.activeSessionId : DEMO_SESSION_ID;
    const targetSession: SessionSummary | undefined = this.sessions.find((s: SessionSummary) => s.id === sessionId);

    if (scenario === MockDebugScenario.SLOW_TASK_SYNC) {
      if (!this.turnsBySession.has(sessionId)) {
        this.turnsBySession.set(sessionId, createDemoBaseTurns(sessionId));
      }
      if (!this.tasksBySession.has(sessionId)) {
        this.tasksBySession.set(sessionId, createDemoTasks(sessionId));
      }
      this.interactionsBySession.set(sessionId, []);
      focus.liveStreamActive = false;
      focus.liveStreamPreviewText = '';
      this.emitHealth(ConnectionHealthState.ONLINE, '');
      if (targetSession !== undefined) {
        targetSession.pendingInteraction = 'none';
      }
      this.syncFocusStoreSnapshot();
      this.scheduleSlowTaskSync(sessionId);
      return;
    }

    const baseTurns: ConversationTurnState[] = createDemoBaseTurns(sessionId);
    this.turnsBySession.set(sessionId, baseTurns);
    this.interactionsBySession.set(sessionId, []);
    this.tasksBySession.set(sessionId, createDemoTasks(sessionId));

    if (scenario === MockDebugScenario.HOST_SLEEPING_504) {
      focus.liveStreamActive = false;
      focus.liveStreamPreviewText = '';
      this.emitHealth(
        ConnectionHealthState.HOST_SLEEPING,
        'HTTP 504 Gateway Timeout：示例演示电脑已进入合盖休眠状态，请唤醒宿主机或点击重新探活。'
      );
      if (targetSession !== undefined) {
        targetSession.pendingInteraction = 'none';
      }
      this.syncFocusStoreSnapshot();
      return;
    }

    this.emitHealth(ConnectionHealthState.ONLINE, '');

    if (scenario === MockDebugScenario.NORMAL_STREAMING) {
      if (targetSession !== undefined) {
        targetSession.activity = 'turn';
        targetSession.pendingInteraction = 'none';
      }
      this.syncFocusStoreSnapshot();
      this.startStreamingSimulation(sessionId);
      return;
    }

    focus.liveStreamActive = false;
    const scenarioTurn: ConversationTurnState = new ConversationTurnState();
    scenarioTurn.turnId = this.nextId('turn-scenario');
    scenarioTurn.ordinal = baseTurns.length + 1;
    scenarioTurn.kind = 'agent';
    scenarioTurn.status = 'running';
    scenarioTurn.startedAt = this.nowIso();

    const tc: TurnItemState = new TurnItemState();
    tc.itemId = this.nextId('item-scenario');
    tc.type = 'tool_call';
    tc.status = 'running';
    tc.stage = 'awaiting_approval';
    tc.createdAt = this.nowIso();

    let inter: InteractionState;
    if (scenario === MockDebugScenario.PENDING_APPROVAL) {
      inter = createDemoApprovalInteraction(sessionId, false);
      tc.toolName = 'Shell';
      tc.inputText = inter.approvalRequest?.action ?? '';
      tc.interactionId = inter.interactionId;
      focus.liveStreamPreviewText = `等待权限审批：${tc.inputText}`;
      if (targetSession !== undefined) {
        targetSession.pendingInteraction = 'approval';
      }
    } else if (scenario === MockDebugScenario.HIGH_RISK_BLOCK) {
      inter = createDemoApprovalInteraction(sessionId, true);
      tc.toolName = 'Shell';
      tc.inputText = inter.approvalRequest?.action ?? '';
      tc.interactionId = inter.interactionId;
      focus.liveStreamPreviewText = `高危命令已拦截：${tc.inputText}`;
      if (targetSession !== undefined) {
        targetSession.pendingInteraction = 'approval';
      }
    } else if (scenario === MockDebugScenario.PLAN_REVIEW) {
      inter = createDemoPlanInteraction(sessionId);
      tc.toolName = 'ExitPlanMode';
      tc.planReview = createDemoPlanReviewDisplay();
      tc.interactionId = inter.interactionId;
      focus.liveStreamPreviewText = '已提交 Phase 3 实施计划，等待您审阅并选择推进策略。';
      if (targetSession !== undefined) {
        targetSession.pendingInteraction = 'approval';
      }
    } else {
      inter = createDemoQuestionInteraction(sessionId);
      tc.toolName = 'AskUserQuestion';
      tc.interactionId = inter.interactionId;
      focus.liveStreamPreviewText = '有 2 项结构化配置需要确认后继续执行。';
      if (targetSession !== undefined) {
        targetSession.pendingInteraction = 'question';
      }
    }

    scenarioTurn.items = [tc];
    baseTurns.push(scenarioTurn);
    this.turnsBySession.set(sessionId, baseTurns);
    this.interactionsBySession.set(sessionId, [inter]);

    const turnsFrame: WsTurnsFrame = {
      type: 'turns',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: this.nowIso(),
      turns: baseTurns,
      hasMore: false
    };
    this.emitWs(turnsFrame);

    const interactionFrame: WsInteractionFrame = {
      type: 'interaction',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: this.nowIso(),
      interaction: inter
    };
    this.emitWs(interactionFrame);

    this.syncFocusStoreSnapshot();
  }

  async resetDemoState(): Promise<void> {
    this.stopTimers();
    this.devices = createDemoDevices();
    this.sshHosts = createDemoSshHosts();
    this.workspaces = createDemoWorkspaces();
    this.hostDirectories.clear();
    this.sessions = createDemoSessions();
    this.fileTree = createDemoFileTree();
    this.fileContents = createDemoFileContentMap();
    this.activeTarget = {
      deviceId: DEMO_DEVICE_ID,
      routeLayer: 'device_proxy',
      region: this.region
    };
    this.seedRuntimeCollections();
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.selectTarget(DEMO_DEVICE_ID, '示例演示电脑 (Demo MacBook Pro)', '', '本机 macOS');
    focus.selectSession(
      DEMO_WORKSPACE_ID,
      'kimi-code-harmony',
      DEMO_SESSION_ID,
      'HarmonyOS 7 多形态壳层与光感材质重构',
      ''
    );
    await this.applyScenario(MockDebugScenario.NORMAL_STREAMING);
  }

  async getRelayUser(): Promise<RelayUserProfile> {
    return createDemoRelayUser();
  }

  async exchangeRelayOAuthToken(_request: RelayOAuthExchangeRequest): Promise<void> {
    return;
  }

  async logoutRelay(): Promise<void> {
    this.stopTimers();
    this.emitHealth(ConnectionHealthState.DISCONNECTED, '演示模式已退出');
  }

  async listDevices(): Promise<DeviceListResponse> {
    return {
      devices: this.devices,
      maxDevices: 5
    };
  }

  async renameDevice(deviceId: string, alias: string): Promise<void> {
    const dev: RcDevice | undefined = this.devices.find((d: RcDevice) => d.deviceId === deviceId);
    if (dev !== undefined) {
      dev.alias = alias;
      dev.updatedAt = this.nowIso();
      const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
      if (focus.activeDeviceId === deviceId) {
        focus.activeDeviceName = alias;
      }
      focus.bumpSessionMutation();
    }
  }

  async deactivateDevice(deviceId: string): Promise<void> {
    const dev: RcDevice | undefined = this.devices.find((d: RcDevice) => d.deviceId === deviceId);
    if (dev !== undefined) {
      dev.status = 'deactivated';
      dev.connectionHealth = ConnectionHealthState.DISCONNECTED;
      getWorkspaceFocusStore().bumpSessionMutation();
    }
  }

  async deleteDevice(deviceId: string): Promise<void> {
    this.devices = this.devices.filter((d: RcDevice) => d.deviceId !== deviceId);
    getWorkspaceFocusStore().bumpSessionMutation();
  }

  async getRemoteControlStatus(): Promise<RemoteControlTunnelStatus> {
    return {
      enabled: this.remoteControlEnabled,
      state: this.remoteControlEnabled ? 'on' : 'off',
      url: 'https://code-rc.kimi.com/devices/demo-macbook-pro-m4',
      deviceId: DEMO_DEVICE_ID,
      deviceName: '示例演示电脑 (Demo MacBook Pro)'
    };
  }

  async setRemoteControlEnabled(enabled: boolean): Promise<RemoteControlTunnelStatus> {
    this.remoteControlEnabled = enabled;
    return this.getRemoteControlStatus();
  }

  async listWorkspaces(includeHosts?: boolean): Promise<WorkspaceItem[]> {
    this.guardNotSleeping();
    if (includeHosts === false) {
      return this.workspaces.filter((w: WorkspaceItem) => w.hostId.length === 0);
    }
    return this.workspaces;
  }

  async registerWorkspace(request: RegisterWorkspaceRequest, hostId?: string): Promise<WorkspaceItem> {
    this.guardNotSleeping();
    const ws: WorkspaceItem = new WorkspaceItem();
    ws.id = this.nextId('ws-demo');
    ws.root = request.root;
    ws.name = request.name ?? request.root.split('/').pop() ?? 'workspace';
    ws.kind = 'managed';
    ws.additionalDirs = request.additionalDirs ?? [];
    ws.createdAt = this.nowIso();
    ws.lastOpenedAt = this.nowIso();
    ws.sessionCount = 0;
    ws.hostId = hostId ?? '';
    ws.trusted = true;
    this.workspaces.push(ws);
    this.emitWorkspaceGlobal('created', ws);
    return ws;
  }

  async updateWorkspace(
    workspaceId: string,
    request: UpdateWorkspaceRequest,
    _hostId?: string
  ): Promise<WorkspaceItem> {
    this.guardNotSleeping();
    const ws: WorkspaceItem | undefined = this.workspaces.find((w: WorkspaceItem) => w.id === workspaceId);
    if (ws === undefined) {
      throw new RemoteApiError({
        message: '工作区不存在',
        httpStatus: 404,
        bizCode: RemoteErrorCode.WORKSPACE_NOT_FOUND
      });
    }
    if (request.name !== undefined) {
      ws.name = request.name;
    }
    if (request.additionalDirs !== undefined) {
      ws.additionalDirs = request.additionalDirs;
    }
    this.emitWorkspaceGlobal('updated', ws);
    return ws;
  }

  async deleteWorkspace(workspaceId: string, _hostId?: string): Promise<boolean> {
    this.guardNotSleeping();
    const found: WorkspaceItem | undefined = this.workspaces.find((w: WorkspaceItem) => w.id === workspaceId);
    if (found === undefined) {
      return false;
    }
    this.workspaces = this.workspaces.filter((w: WorkspaceItem) => w.id !== workspaceId);
    this.emitWorkspaceGlobal('deleted', found);
    return true;
  }

  async promoteWorkspacePrimaryDir(
    workspaceId: string,
    path: string,
    _hostId?: string
  ): Promise<WorkspaceItem> {
    this.guardNotSleeping();
    const ws: WorkspaceItem | undefined = this.workspaces.find((w: WorkspaceItem) => w.id === workspaceId);
    if (ws === undefined) {
      throw new RemoteApiError({
        message: '工作区不存在',
        httpStatus: 404,
        bizCode: RemoteErrorCode.WORKSPACE_NOT_FOUND
      });
    }
    ws.root = path;
    this.emitWorkspaceGlobal('updated', ws);
    return ws;
  }

  async getWorkspaceTrust(workspaceId: string, _hostId?: string): Promise<boolean> {
    const ws: WorkspaceItem | undefined = this.workspaces.find((w: WorkspaceItem) => w.id === workspaceId);
    return ws !== undefined ? ws.trusted : false;
  }

  async setWorkspaceTrust(workspaceId: string, trusted: boolean, _hostId?: string): Promise<boolean> {
    const ws: WorkspaceItem | undefined = this.workspaces.find((w: WorkspaceItem) => w.id === workspaceId);
    if (ws !== undefined) {
      ws.trusted = trusted;
      return true;
    }
    return false;
  }

  async listSessions(query?: SessionListQuery): Promise<SessionListResponse> {
    this.guardNotSleeping();
    let items: SessionSummary[] = this.sessions.slice();
    if (query !== undefined) {
      const q: SessionListQuery = query;
      const workspaceId: string = q.workspaceId ?? '';
      const workspaceIds: string[] = q.workspaceIds ?? [];
      const archivedFilter: string = q.archived ?? '';
      const includeArchive: boolean = q.includeArchive ?? true;
      const archivedOnly: boolean = q.archivedOnly ?? false;
      const excludeEmpty: boolean = q.excludeEmpty ?? false;
      const hasPrompt: boolean | undefined = q.hasPrompt;
      const busy: boolean | undefined = q.busy;
      const activities: SessionActivity[] = q.activity ?? [];
      const updatedAfter: string = q.updatedAfter ?? '';
      const updatedBefore: string = q.updatedBefore ?? '';

      if (workspaceId.length > 0) {
        items = items.filter((s: SessionSummary) => s.workspaceId === workspaceId);
      }
      if (workspaceIds.length > 0) {
        items = items.filter((s: SessionSummary) => workspaceIds.indexOf(s.workspaceId) >= 0);
      }
      if (archivedFilter === 'false' || !includeArchive) {
        items = items.filter((s: SessionSummary) => !s.archived);
      } else if (archivedFilter === 'true' || archivedOnly) {
        items = items.filter((s: SessionSummary) => s.archived);
      }
      if (excludeEmpty) {
        items = items.filter((s: SessionSummary) => s.lastPrompt.length > 0);
      }
      if (hasPrompt === true) {
        items = items.filter((s: SessionSummary) => s.lastPrompt.length > 0);
      } else if (hasPrompt === false) {
        items = items.filter((s: SessionSummary) => s.lastPrompt.length === 0);
      }
      if (busy !== undefined) {
        items = items.filter((s: SessionSummary) => (s.activity !== 'idle') === busy);
      }
      if (activities.length > 0) {
        items = items.filter((s: SessionSummary) => activities.indexOf(s.activity) >= 0);
      }
      if (updatedAfter.length > 0) {
        items = items.filter((s: SessionSummary) => s.updatedAt > updatedAfter);
      }
      if (updatedBefore.length > 0) {
        items = items.filter((s: SessionSummary) => s.updatedAt < updatedBefore);
      }
    }

    const sort: SessionListSort = query !== undefined && query.sort !== undefined
      ? query.sort
      : 'updated_at_desc';
    items = items.slice();
    items.sort((a: SessionSummary, b: SessionSummary): number => {
      if (sort === 'updated_at_asc') {
        return a.updatedAt < b.updatedAt ? -1 : (a.updatedAt > b.updatedAt ? 1 : 0);
      }
      if (sort === 'created_at_desc') {
        return a.createdAt > b.createdAt ? -1 : (a.createdAt < b.createdAt ? 1 : 0);
      }
      return a.updatedAt > b.updatedAt ? -1 : (a.updatedAt < b.updatedAt ? 1 : 0);
    });

    const totalCount: number = items.length;
    const requestedPageSize: number = query?.pageSize ?? totalCount;
    const pageSize: number = requestedPageSize > 0 ? Math.floor(requestedPageSize) : totalCount;
    const rawPageToken: string = (query?.pageToken ?? '').trim();
    const parsedOffset: number = rawPageToken.length > 0 ? Number(rawPageToken) : 0;
    const offset: number = Number.isFinite(parsedOffset) && parsedOffset >= 0
      ? Math.min(Math.floor(parsedOffset), totalCount)
      : 0;
    const endOffset: number = pageSize > 0 ? Math.min(offset + pageSize, totalCount) : totalCount;
    const hasMore: boolean = endOffset < totalCount;
    items = items.slice(offset, endOffset);

    const groupMap: Map<string, SessionSummary[]> = new Map<string, SessionSummary[]>();
    for (let i = 0; i < items.length; i++) {
      const s: SessionSummary = items[i];
      const bucket: SessionSummary[] = groupMap.get(s.workspaceId) ?? [];
      bucket.push(s);
      groupMap.set(s.workspaceId, bucket);
    }

    const groups: SessionWorkspaceGroup[] = [];
    groupMap.forEach((groupSessions: SessionSummary[], wsId: string) => {
      groups.push({
        workspaceId: wsId,
        sessions: groupSessions,
        total: groupSessions.length
      });
    });

    return {
      items: items,
      groups: groups,
      total: totalCount,
      hasMore: hasMore,
      nextPageToken: hasMore ? `${endOffset}` : undefined,
      unavailableHosts: []
    };
  }

  async loadMoreSessions(query: SessionListQuery, pageToken: string): Promise<SessionListResponse> {
    return this.listSessions(withSessionListPageToken(query, pageToken));
  }

  private findWorkspaceForCwd(workspaces: WorkspaceItem[], cwd: string): WorkspaceItem | undefined {
    let match: WorkspaceItem | undefined;
    let matchedRootLength: number = 0;
    for (const workspace of workspaces) {
      const roots: string[] = [workspace.root].concat(workspace.additionalDirs);
      for (const rawRoot of roots) {
        if (!rawRoot.startsWith('/') || rawRoot.indexOf('\u0000') >= 0) {
          continue;
        }
        const root: string = mockDirectoryPath(rawRoot);
        if (root.length > matchedRootLength && (cwd === root || cwd.startsWith(root === '/' ? '/' : `${root}/`))) {
          match = workspace;
          matchedRootLength = root.length;
        }
      }
    }
    return match;
  }

  async createSession(request: CreateSessionRequest, hostId?: string): Promise<SessionSummary> {
    this.guardNotSleeping();
    const targetHostId: string = hostId ?? this.activeTarget.hostId ?? '';
    const workspaces: WorkspaceItem[] = this.workspaces.filter((item: WorkspaceItem) => item.hostId === targetHostId);
    let workspaceId: string | undefined = request.workspaceId;
    const requestedWorkspace: WorkspaceItem | undefined = workspaces.find((item: WorkspaceItem) =>
      item.id === workspaceId);
    const customCwd: string = request.cwd?.trim() ?? '';
    const cwd: string = customCwd.length > 0 ? mockDirectoryPath(customCwd) :
      (requestedWorkspace?.root ?? workspaces[0]?.root ?? DEMO_HOST_HOME);
    if (workspaceId === undefined) {
      let workspace: WorkspaceItem | undefined = workspaces[0];
      if (customCwd.length > 0) {
        workspace = this.findWorkspaceForCwd(workspaces, cwd);
      }
      workspaceId = (workspace ?? await this.registerWorkspace({ root: cwd }, targetHostId)).id;
    }
    const s: SessionSummary = new SessionSummary();
    s.id = this.nextId('sess-demo');
    s.workspaceId = workspaceId;
    s.cwd = cwd;
    s.title = request.title !== undefined && request.title.trim().length > 0
      ? request.title.trim()
      : '新建远程会话';
    s.createdAt = this.nowIso();
    s.updatedAt = this.nowIso();
    s.activity = 'idle';
    s.pendingInteraction = 'none';
    s.archived = false;
    s.metadataRawJson = request.metadataRawJson ?? '';
    s.hostId = targetHostId;
    this.sessions.unshift(s);

    const runtime: AgentRuntimeState = createDemoAgentRuntime(s.id);
    const defaults: GlobalConfigSnapshot = this.globalConfig;
    runtime.model = defaults.defaultModel ?? runtime.model;
    runtime.permissionMode = defaults.defaultPermissionMode ?? runtime.permissionMode;
    runtime.planMode = defaults.defaultPlanMode ?? defaults.planMode ?? false;
    runtime.swarmMode = false;
    runtime.towerMode = false;
    runtime.thinking = defaults.thinkingEffort === 'on' ? runtime.thinking : defaults.thinkingEffort;
    runtime.contextTokens = 0;
    runtime.goal = undefined;
    runtime.todos = [];
    this.applyAgentConfig(runtime, request.agentConfig);
    this.runtimeBySession.set(s.id, runtime);
    this.turnsBySession.set(s.id, []);
    this.interactionsBySession.set(s.id, []);
    this.tasksBySession.set(s.id, []);
    this.browserBySession.set(s.id, createDemoBrowserState());
    this.emitSessionGlobal('created', s);
    return s;
  }

  async getSession(sessionId: string, _includeHosts?: boolean, _hostId?: string): Promise<SessionSummary> {
    this.guardNotSleeping();
    const found: SessionSummary | undefined = this.sessions.find((s: SessionSummary) => s.id === sessionId);
    if (found === undefined) {
      throw new RemoteApiError({
        message: '会话不存在',
        httpStatus: 404,
        bizCode: RemoteErrorCode.SESSION_NOT_FOUND
      });
    }
    return found;
  }

  async updateSessionProfile(
    sessionId: string,
    request: UpdateSessionProfileRequest,
    _hostId?: string
  ): Promise<UpdateSessionProfileResult> {
    this.guardNotSleeping();
    const session: SessionSummary = await this.getSession(sessionId);
    let profileChanged: boolean = false;
    if (request.title !== undefined && request.title.length > 0) {
      session.title = request.title;
      profileChanged = true;
    }
    if (request.metadataRawJson !== undefined) {
      session.metadataRawJson = request.metadataRawJson;
      profileChanged = true;
    }
    session.updatedAt = this.nowIso();
    const agent: AgentRuntimeState = this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
    this.applyAgentConfig(agent, request.agentConfig);
    this.runtimeBySession.set(sessionId, agent);
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (request.title !== undefined && request.title.length > 0 && focus.activeSessionId === sessionId) {
      focus.activeSessionTitle = request.title;
    }
    const agentFrame: WsAgentFrame = {
      type: 'agent',
      sessionId: sessionId,
      agentId: agent.agentId,
      eventCreatedAt: this.nowIso(),
      status: agent.status,
      compacting: agent.compacting,
      model: agent.model,
      thinking: agent.thinking,
      permissionMode: agent.permissionMode,
      planMode: agent.planMode,
      swarmMode: agent.swarmMode,
      towerMode: agent.towerMode
    };
    this.emitWs(agentFrame);
    if (profileChanged) {
      this.emitSessionGlobal('updated', session);
    }
    return { session: session, agent: agent };
  }

  async generateSessionTitle(
    sessionId: string,
    _request?: GenerateTitleRequest,
    _hostId?: string
  ): Promise<string> {
    const session: SessionSummary = await this.getSession(sessionId);
    return session.title;
  }

  async getSessionWarnings(sessionId: string, hostId?: string): Promise<SessionWarning[]> {
    this.guardNotSleeping();
    const session: SessionSummary = await this.getSession(sessionId, undefined, hostId);
    const warnings: SessionWarning[] = [];
    if (session.cwd.length === 0) {
      warnings.push({
        code: 'workspace-root-missing',
        message: '该会话尚未绑定工作区目录，请在会话信息中重新选择目录。',
        severity: 'warning'
      });
    }
    if (session.metadataRawJson.indexOf('"oversized"') >= 0) {
      warnings.push({
        code: 'agents-md-oversized',
        message: 'AGENTS.md 体积超过建议上限，可能拖慢首轮上下文构建。',
        severity: 'warning'
      });
    }
    if (session.hostId.length > 0) {
      const host: SshHostItem | undefined = this.sshHosts.find((h: SshHostItem) => h.id === session.hostId);
      if (host !== undefined && host.status !== 'ready') {
        warnings.push({
          code: 'host-not-ready',
          message: `SSH 主机「${host.name}」当前状态为 ${host.status}，会话可能无法立即执行。`,
          severity: 'error'
        });
      }
    }
    return warnings;
  }

  async getSessionEnvironment(sessionId: string, _hostId?: string): Promise<SessionEnvironmentBinding> {
    const session: SessionSummary = await this.getSession(sessionId);
    return {
      workspaceId: session.workspaceId,
      environmentId: session.hostId.length > 0 ? session.hostId : 'local',
      cwd: session.cwd
    };
  }

  async getSessionEnvironments(sessionId: string, _hostId?: string): Promise<SessionEnvironmentInfo[]> {
    const session: SessionSummary = await this.getSession(sessionId);
    const list: SessionEnvironmentInfo[] = [
      { environmentId: 'local', type: 'local', status: 'ready' }
    ];
    for (let i = 0; i < this.sshHosts.length; i++) {
      const host: SshHostItem = this.sshHosts[i];
      list.push({
        environmentId: host.id,
        type: 'ssh',
        status: host.status === 'ready' ? 'ready' : (host.status === 'connecting' ? 'connecting' : 'disconnected'),
        connectError: host.connectError.length > 0 ? host.connectError : undefined
      });
    }
    if (session.hostId.length > 0) {
      const bound: SessionEnvironmentInfo | undefined = list.find(
        (item: SessionEnvironmentInfo) => item.environmentId === session.hostId
      );
      if (bound === undefined) {
        list.push({ environmentId: session.hostId, type: 'ssh', status: 'pending' });
      }
    }
    return list;
  }

  async cancelSession(sessionId: string, _request?: CancelSessionRequest, _hostId?: string): Promise<boolean> {
    this.stopTimers();
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.liveStreamActive = false;
    const s: SessionSummary | undefined = this.sessions.find((item: SessionSummary) => item.id === sessionId);
    if (s !== undefined) {
      s.activity = 'idle';
    }
    const agent: AgentRuntimeState = this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
    agent.status = 'idle';
    this.runtimeBySession.set(sessionId, agent);
    const idleFrame: WsAgentFrame = {
      type: 'agent',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: this.nowIso(),
      status: 'idle',
      compacting: agent.compacting,
      model: agent.model,
      thinking: agent.thinking,
      permissionMode: agent.permissionMode,
      planMode: agent.planMode,
      swarmMode: agent.swarmMode,
      towerMode: agent.towerMode
    };
    this.emitWs(idleFrame);
    return true;
  }

  async waitSessionIdle(sessionId: string, _timeoutMs?: number, _hostId?: string): Promise<SessionSummary> {
    return this.getSession(sessionId);
  }

  async archiveSession(sessionId: string, _hostId?: string): Promise<boolean> {
    const s: SessionSummary | undefined = this.sessions.find((item: SessionSummary) => item.id === sessionId);
    if (s === undefined) {
      return false;
    }
    s.archived = true;
    s.archivedAt = this.nowIso();
    s.updatedAt = s.archivedAt;
    this.emitSessionGlobal('archived', s);
    return true;
  }

  async restoreSession(sessionId: string, _hostId?: string): Promise<SessionSummary> {
    const s: SessionSummary = await this.getSession(sessionId);
    s.archived = false;
    s.archivedAt = '';
    s.updatedAt = this.nowIso();
    this.emitSessionGlobal('restored', s);
    return s;
  }

  async batchArchiveSessions(ids: string[], _hostId?: string): Promise<BatchSessionActionResult> {
    const results: BatchSessionItemResult[] = [];
    let succeeded: number = 0;
    for (let i = 0; i < ids.length; i++) {
      const ok: boolean = await this.archiveSession(ids[i]);
      if (ok) {
        succeeded += 1;
      }
      results.push({ id: ids[i], ok: ok });
    }
    return { results: results, succeeded: succeeded, failed: ids.length - succeeded };
  }

  async batchRestoreSessions(ids: string[], _hostId?: string): Promise<BatchSessionActionResult> {
    const results: BatchSessionItemResult[] = [];
    let succeeded: number = 0;
    for (let i = 0; i < ids.length; i++) {
      try {
        await this.restoreSession(ids[i]);
        succeeded += 1;
        results.push({ id: ids[i], ok: true });
      } catch (_err) {
        results.push({ id: ids[i], ok: false, error: 'Not found' });
      }
    }
    return { results: results, succeeded: succeeded, failed: ids.length - succeeded };
  }

  async deleteSession(sessionId: string, _hostId?: string): Promise<boolean> {
    const found: SessionSummary | undefined = this.sessions.find((s: SessionSummary) => s.id === sessionId);
    if (found === undefined) {
      return false;
    }
    this.sessions = this.sessions.filter((s: SessionSummary) => s.id !== sessionId);
    this.runtimeBySession.delete(sessionId);
    this.turnsBySession.delete(sessionId);
    this.interactionsBySession.delete(sessionId);
    this.tasksBySession.delete(sessionId);
    this.queuedPromptsBySession.delete(sessionId);
    this.activePromptBySession.delete(sessionId);
    this.emitSessionGlobal('deleted', found);
    return true;
  }

  async forkSession(sessionId: string, request?: ForkSessionRequest, _hostId?: string): Promise<SessionSummary> {
    const origin: SessionSummary = await this.getSession(sessionId);
    const originTurns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? [];
    const originRuntime: AgentRuntimeState =
      this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
    const requestedIndex: number | undefined = request?.turnIndex;
    // `turn_index` is the engine turn number, not the list ordinal: keep every completed turn
    // whose turnNumber is inside the window, then append the fork boundary system turn.
    const keptTurns: ConversationTurnState[] = [];
    let forkTurnNumber: number = 0;
    for (let i = 0; i < originTurns.length; i++) {
      const turn: ConversationTurnState = originTurns[i];
      if (turn.status !== 'ended') {
        continue;
      }
      const engineTurn: number = turn.turnNumber ?? 0;
      if (requestedIndex !== undefined && (engineTurn <= 0 || engineTurn > requestedIndex)) {
        continue;
      }
      keptTurns.push(this.cloneTurn(turn));
      if (engineTurn > forkTurnNumber) {
        forkTurnNumber = engineTurn;
      }
    }

    const created: SessionSummary = await this.createSession({
      title: request?.title ?? `${origin.title} (分支)`,
      cwd: origin.cwd,
      workspaceId: origin.workspaceId,
      metadataRawJson: request?.metadataRawJson,
      agentConfig: {
        model: originRuntime.model,
        thinking: originRuntime.thinking,
        permissionMode: originRuntime.permissionMode,
        planMode: originRuntime.planMode,
        swarmMode: originRuntime.swarmMode,
        towerMode: originRuntime.towerMode
      }
    });

    const now: string = this.nowIso();
    const boundaryTurn: ConversationTurnState = new ConversationTurnState();
    boundaryTurn.turnId = this.nextId('turn-fork-boundary');
    boundaryTurn.ordinal = keptTurns.length + 1;
    boundaryTurn.kind = 'system';
    boundaryTurn.status = 'ended';
    boundaryTurn.outcome = 'completed';
    boundaryTurn.startedAt = now;
    boundaryTurn.endedAt = now;

    const boundaryItem: TurnItemState = new TurnItemState();
    boundaryItem.itemId = this.nextId('item-fork-boundary');
    boundaryItem.type = 'system';
    boundaryItem.systemKind = 'fork_boundary';
    boundaryItem.forkSource = 'fork';
    boundaryItem.forkedFromAgentId = 'main';
    boundaryItem.status = 'ended';
    boundaryItem.outcome = 'completed';
    boundaryItem.createdAt = now;
    boundaryItem.text = forkTurnNumber > 0
      ? `已从「${origin.title}」第 ${forkTurnNumber} 回合分叉，后续改动不影响源会话。`
      : `已从「${origin.title}」分叉，源会话保持独立。`;
    boundaryTurn.items = [boundaryItem];
    keptTurns.push(boundaryTurn);

    this.turnsBySession.set(created.id, keptTurns);
    this.runtimeBySession.set(created.id, this.cloneRuntime(originRuntime, created.id));
    created.lastPrompt = origin.lastPrompt;
    this.interactionsBySession.set(created.id, []);
    this.tasksBySession.set(created.id, []);

    const turnsFrame: WsTurnsFrame = {
      type: 'turns',
      sessionId: created.id,
      agentId: 'main',
      eventCreatedAt: now,
      turns: keptTurns,
      hasMore: false
    };
    this.emitWs(turnsFrame);
    return created;
  }

  async compactSession(sessionId: string, request?: CompactSessionRequest, _hostId?: string): Promise<void> {
    this.guardNotSleeping();
    const agent: AgentRuntimeState = this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
    const beforeTokens: number = agent.contextTokens > 0 ? agent.contextTokens : 48200;
    const afterTokens: number = Math.max(12400, Math.round(beforeTokens * 0.36));
    agent.contextTokens = afterTokens;
    this.runtimeBySession.set(sessionId, agent);

    const turns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? createDemoBaseTurns(sessionId);
    const now: string = this.nowIso();
    const sysTurn: ConversationTurnState = new ConversationTurnState();
    sysTurn.turnId = this.nextId('turn-compact');
    sysTurn.ordinal = turns.length + 1;
    sysTurn.kind = 'system';
    sysTurn.status = 'ended';
    sysTurn.outcome = 'completed';
    sysTurn.startedAt = now;
    sysTurn.endedAt = now;

    const sysItem: TurnItemState = new TurnItemState();
    sysItem.itemId = this.nextId('item-compact');
    sysItem.type = 'system';
    sysItem.systemKind = 'compaction';
    sysItem.compactionTrigger = 'manual';
    sysItem.compactionInstruction = request?.instruction ?? '';
    sysItem.tokensBefore = beforeTokens;
    sysItem.tokensAfter = afterTokens;
    sysItem.compactedCount = Math.max(2, turns.length);
    sysItem.compactionSummary = `已手动压缩上下文：保留关键文件改动、设计决策与待审批状态，Token 从 ${beforeTokens} 缩减至 ${afterTokens}。`;
    sysItem.status = 'ended';
    sysItem.outcome = 'completed';
    sysItem.createdAt = now;
    sysTurn.items = [sysItem];
    turns.push(sysTurn);
    this.turnsBySession.set(sessionId, turns);

    const turnStartedFrame: WsTurnFrame = {
      type: 'turn.started',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      turn: {
        turnId: sysTurn.turnId,
        ordinal: sysTurn.ordinal,
        kind: 'system',
        status: 'ended',
        outcome: 'completed',
        turnNumber: sysTurn.turnNumber,
        startedAt: now,
        endedAt: now,
        steps: []
      }
    };
    this.emitWs(turnStartedFrame);

    const itemEndedFrame: WsItemFrame = {
      type: 'item.ended',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      turnId: sysTurn.turnId,
      item: sysItem
    };
    this.emitWs(itemEndedFrame);

    const ctxFrame: WsContextFrame = {
      type: 'context',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      contextTokens: afterTokens,
      maxContextTokens: agent.maxContextTokens
    };
    this.emitWs(ctxFrame);
  }

  async undoTurn(sessionId: string, request: UndoTurnRequest, _hostId?: string): Promise<UndoTurnResult> {
    const turns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? [];
    const targetIndex: number = turns.findIndex((t: ConversationTurnState) => t.turnId === request.turnId);
    if (targetIndex < 0) {
      throw new RemoteApiError({
        message: '要撤销的回合不存在或已被清理',
        httpStatus: 404,
        bizCode: RemoteErrorCode.TURN_NOT_FOUND
      });
    }
    const target: ConversationTurnState = turns[targetIndex];
    if (target.kind !== 'agent' || target.status === 'running') {
      throw new RemoteApiError({
        message: '当前回合不可撤销：请等待运行中的回合结束后重试',
        httpStatus: 409,
        bizCode: RemoteErrorCode.UNDO_NOT_ALLOWED
      });
    }

    const removedTurns: ConversationTurnState[] = turns.slice(targetIndex);
    const removedIds: string[] = [];
    for (let i = 0; i < removedTurns.length; i++) {
      removedIds.push(removedTurns[i].turnId);
    }
    const keptTurns: ConversationTurnState[] = turns.slice(0, targetIndex);
    this.turnsBySession.set(sessionId, keptTurns);

    const session: SessionSummary | undefined = this.sessions.find((s: SessionSummary) => s.id === sessionId);
    if (session !== undefined) {
      let lastPrompt: string = '';
      for (let i = 0; i < keptTurns.length; i++) {
        const items: TurnItemState[] = keptTurns[i].items;
        for (let j = 0; j < items.length; j++) {
          if (items[j].type === 'user_message' && items[j].text.length > 0) {
            lastPrompt = items[j].text;
          }
        }
      }
      session.lastPrompt = lastPrompt;
      session.updatedAt = this.nowIso();
      session.activity = 'idle';
      this.emitSessionGlobal('updated', session);
    }

    const agent: AgentRuntimeState = this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
    agent.status = 'idle';
    let tokens: number = 0;
    for (let i = 0; i < keptTurns.length; i++) {
      const usage: TokenUsage | undefined = keptTurns[i].usage;
      if (usage !== undefined) {
        tokens += usage.inputOther + usage.output + usage.inputCacheRead + usage.inputCacheCreation;
      }
    }
    agent.contextTokens = tokens;
    this.runtimeBySession.set(sessionId, agent);

    const removedFrame: WsTurnsRemovedFrame = {
      type: 'turns.removed',
      sessionId: sessionId,
      agentId: request.agentId ?? 'main',
      eventCreatedAt: this.nowIso(),
      turnIds: removedIds
    };
    // `turn.ended` must arrive before `turns.removed`: subscribers still hold the turn at that point,
    // so the frame closes it instead of recreating a phantom empty turn from an unknown id.
    const endedAt: string = this.nowIso();
    const endedFrame: WsTurnFrame = {
      type: 'turn.ended',
      sessionId: sessionId,
      agentId: request.agentId ?? 'main',
      eventCreatedAt: endedAt,
      turn: {
        turnId: target.turnId,
        ordinal: target.ordinal,
        kind: target.kind,
        status: 'ended',
        outcome: 'interrupted',
        turnNumber: target.turnNumber,
        startedAt: target.startedAt,
        endedAt: endedAt,
        steps: []
      }
    };
    const ctxFrame: WsContextFrame = {
      type: 'context',
      sessionId: sessionId,
      agentId: request.agentId ?? 'main',
      eventCreatedAt: endedAt,
      contextTokens: agent.contextTokens,
      maxContextTokens: agent.maxContextTokens
    };
    this.emitWs(ctxFrame);
    this.emitWs(endedFrame);
    this.emitWs(removedFrame);

    const idleFrame: WsAgentFrame = {
      type: 'agent',
      sessionId: sessionId,
      agentId: agent.agentId,
      eventCreatedAt: endedAt,
      status: 'idle',
      compacting: agent.compacting,
      model: agent.model,
      thinking: agent.thinking,
      permissionMode: agent.permissionMode,
      planMode: agent.planMode,
      swarmMode: agent.swarmMode,
      towerMode: agent.towerMode
    };
    this.emitWs(idleFrame);
    return { removedTurnIds: removedIds };
  }

  async reloadSession(sessionId: string, _hostId?: string): Promise<SessionSummary> {
    return this.getSession(sessionId);
  }

  async supportsContinueSession(_hostId?: string): Promise<boolean> {
    return false;
  }

  async continueSession(_sessionId: string, _hostId?: string): Promise<boolean> {
    return false;
  }

  private readonly closedRatings: Set<string> = new Set<string>();

  async evaluateRating(sessionId: string, turnId: string, hostId?: string): Promise<RatingAppearance | undefined> {
    const page: AgentTurnsPage = await this.listAgentTurns(sessionId, 'main', undefined, 1, hostId);
    const turn: ConversationTurnState | undefined = page.turns.filter((item: ConversationTurnState): boolean =>
      item.kind === 'agent').sort((a: ConversationTurnState, b: ConversationTurnState): number => b.ordinal - a.ordinal)[0];
    const id: string = `${sessionId}:${turnId}`;
    return turn?.turnId === turnId && turn.status === 'ended' && !this.closedRatings.has(id)
      ? { id: id, survey: 'session' } : undefined;
  }

  async reportRating(_sessionId: string, id: string, event: RatingEvent, _hostId?: string): Promise<void> {
    if (event !== 'shown') {
      this.closedRatings.add(id);
    }
  }

  async takeoverSession(sessionId: string, _hostId?: string): Promise<boolean> {
    this.guardNotSleeping();
    const session: SessionSummary = await this.getSession(sessionId);
    // Demo has no competing writer: takeover is a no-op that confirms the lock is ours and
    // broadcasts the refreshed session so other panels re-read state.
    this.emitSessionGlobal('updated', session);
    return true;
  }

  async globalSearch(request: GlobalSearchRequest, _hostId?: string): Promise<GlobalSearchResponse> {
    this.guardNotSleeping();
    const keyword: string = request.query.trim().toLowerCase();
    const wantRole: GlobalSearchRole | undefined = request.role;
    const hits: GlobalSearchHit[] = [];

    const matches = (text: string): boolean => keyword.length === 0 || text.toLowerCase().includes(keyword);

    for (let i = 0; i < this.sessions.length; i++) {
      const s: SessionSummary = this.sessions[i];
      if (request.container !== undefined) {
        const containerSession: string = request.container.sessionId ?? '';
        if (containerSession.length > 0 && containerSession !== s.id) {
          continue;
        }
      }
      const time: number = Date.parse(s.updatedAt);
      const hitTime: number = Number.isNaN(time) ? Date.now() : time;
      if (request.startTime !== undefined && hitTime < request.startTime) {
        continue;
      }
      if (request.endTime !== undefined && hitTime > request.endTime) {
        continue;
      }

      if ((wantRole === undefined || wantRole === 'title') && matches(s.title)) {
        hits.push({
          sessionId: s.id,
          workspaceId: s.workspaceId,
          sessionTitle: s.title,
          agentId: 'main',
          role: 'title',
          snippet: s.title,
          time: hitTime,
          score: 1.0
        });
      }

      const wantUser: boolean = wantRole === undefined || wantRole === 'user';
      const wantAssistant: boolean = wantRole === undefined || wantRole === 'assistant';
      if (!wantUser && !wantAssistant) {
        continue;
      }
      const turns: ConversationTurnState[] = this.turnsBySession.get(s.id) ?? [];
      for (let t = 0; t < turns.length; t++) {
        const turn: ConversationTurnState = turns[t];
        for (let k = 0; k < turn.items.length; k++) {
          const item: TurnItemState = turn.items[k];
          let hitRole: GlobalSearchRole | undefined = undefined;
          if (wantUser && item.type === 'user_message') {
            hitRole = 'user';
          } else if (wantAssistant && item.type === 'assistant_message') {
            hitRole = 'assistant';
          }
          if (hitRole === undefined || item.text.length === 0 || !matches(item.text)) {
            continue;
          }
          hits.push({
            sessionId: s.id,
            workspaceId: s.workspaceId,
            sessionTitle: s.title,
            agentId: 'main',
            role: hitRole,
            snippet: item.text.length > 160 ? `${item.text.substring(0, 160)}…` : item.text,
            time: hitTime,
            turn: turn.turnNumber,
            score: 1.0
          });
        }
      }
    }

    const sort: GlobalSearchSort = request.sort !== undefined ? request.sort : 'score';
    hits.sort((a: GlobalSearchHit, b: GlobalSearchHit): number => {
      if (sort === 'time_asc') {
        return a.time - b.time;
      }
      if (sort === 'time_desc') {
        return b.time - a.time;
      }
      return b.score - a.score;
    });
    const pageSize: number = request.pageSize !== undefined && request.pageSize > 0 ? request.pageSize : 20;
    const sliced: GlobalSearchHit[] = hits.slice(0, pageSize);
    return {
      items: sliced,
      hasMore: hits.length > sliced.length,
      incomplete: hits.length > sliced.length ? 'candidate_cap' : undefined,
      indexState: {
        state: 'ready',
        indexedSessions: this.sessions.length,
        totalSessions: this.sessions.length,
        documents: this.sessions.length * 4
      }
    };
  }

  addWsListener(listener: WsEventListener): void {
    this.wsListeners.add(listener);
  }

  removeWsListener(listener: WsEventListener): void {
    this.wsListeners.delete(listener);
  }

  async subscribeSession(sessionId: string, agentIds?: string[], _hostId?: string): Promise<void> {
    this.guardNotSleeping();
    const targetAgentId: string = (agentIds !== undefined && agentIds.length > 0) ? agentIds[0] : 'main';
    const now: string = this.nowIso();

    if (targetAgentId !== 'main') {
      const subTurns: ConversationTurnState[] = this.resolveNonMainAgentTurns(sessionId, targetAgentId);
      const subFrame: WsTurnsFrame = {
        type: 'turns',
        sessionId: sessionId,
        agentId: targetAgentId,
        eventCreatedAt: now,
        turns: subTurns,
        hasMore: false
      };
      this.emitWs(subFrame);
      return;
    }

    const agent: AgentRuntimeState = this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
    this.runtimeBySession.set(sessionId, agent);
    const agentFrame: WsAgentFrame = {
      type: 'agent',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      status: agent.status,
      compacting: agent.compacting,
      model: agent.model,
      thinking: agent.thinking,
      permissionMode: agent.permissionMode,
      planMode: agent.planMode,
      swarmMode: agent.swarmMode,
      towerMode: agent.towerMode
    };
    this.emitWs(agentFrame);

    const ctxFrame: WsContextFrame = {
      type: 'context',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      contextTokens: agent.contextTokens,
      maxContextTokens: agent.maxContextTokens
    };
    this.emitWs(ctxFrame);

    const goalFrame: WsGoalFrame = {
      type: 'goal',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      goal: agent.goal
    };
    this.emitWs(goalFrame);

    const todoFrame: WsTodoFrame = {
      type: 'todo',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      items: agent.todos
    };
    this.emitWs(todoFrame);

    const tasks: TaskState[] = this.tasksBySession.get(sessionId) ?? createDemoTasks(sessionId);
    this.tasksBySession.set(sessionId, tasks);
    if (this.currentScenario === MockDebugScenario.SLOW_TASK_SYNC && !this.slowTaskSyncedSessions.has(sessionId)) {
      this.scheduleSlowTaskSync(sessionId);
    } else {
      const taskListFrame: WsTaskListFrame = {
        type: 'task.list',
        sessionId: sessionId,
        agentId: 'main',
        tasks: tasks
      };
      this.emitWs(taskListFrame);
    }

    const turns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? createDemoBaseTurns(sessionId);
    this.turnsBySession.set(sessionId, turns);
    const frame: WsTurnsFrame = {
      type: 'turns',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      turns: turns,
      hasMore: false
    };
    this.emitWs(frame);

    const pending: InteractionState[] = this.interactionsBySession.get(sessionId) ?? [];
    for (let i = 0; i < pending.length; i++) {
      if (pending[i].status === 'pending') {
        const interFrame: WsInteractionFrame = {
          type: 'interaction',
          sessionId: sessionId,
          agentId: pending[i].agentId,
          eventCreatedAt: now,
          interaction: pending[i]
        };
        this.emitWs(interFrame);
      }
    }

    if (this.currentScenario === MockDebugScenario.NORMAL_STREAMING && this.streamTimerId < 0) {
      const lastTurn: ConversationTurnState | undefined = turns.length > 0 ? turns[turns.length - 1] : undefined;
      if (lastTurn !== undefined && lastTurn.status === 'ended' &&
        lastTurn.items.length === 1 && lastTurn.items[0].type === 'user_message') {
        this.startStreamingSimulation(sessionId);
      }
    }
  }

  private resolveNonMainAgentTurns(sessionId: string, agentId: string): ConversationTurnState[] {
    const key: string = `${sessionId}::${agentId}`;
    const existing: ConversationTurnState[] | undefined = this.btwTurnsByAgent.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const seeded: ConversationTurnState[] = createDemoSubagentTurns(agentId);
    if (seeded.length > 0) {
      this.btwTurnsByAgent.set(key, seeded);
    }
    return seeded;
  }

  async unsubscribeSession(_sessionId: string, agentIds?: string[], _hostId?: string): Promise<void> {
    if (agentIds === undefined || agentIds.length === 0 || agentIds.indexOf('main') >= 0) {
      this.stopTimers();
    }
  }

  async listAgentTurns(
    sessionId: string,
    agentId: string,
    _beforeOrdinal?: number,
    _pageSize?: number,
    _hostId?: string
  ): Promise<AgentTurnsPage> {
    this.guardNotSleeping();
    if (agentId.length > 0 && agentId !== 'main') {
      return {
        turns: this.resolveNonMainAgentTurns(sessionId, agentId),
        hasMore: false
      };
    }
    return {
      turns: this.turnsBySession.get(sessionId) ?? [],
      hasMore: false
    };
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
    _agentId?: string,
    _hostId?: string
  ): Promise<AgentRuntimeState> {
    const existing: AgentRuntimeState | undefined = this.runtimeBySession.get(sessionId);
    if (existing !== undefined) {
      return existing;
    }
    const created: AgentRuntimeState = createDemoAgentRuntime(sessionId);
    this.runtimeBySession.set(sessionId, created);
    return created;
  }

  async listSessionTasks(
    sessionId: string,
    _agentId?: string,
    _hostId?: string
  ): Promise<TaskState[]> {
    const existing: TaskState[] | undefined = this.tasksBySession.get(sessionId);
    if (existing !== undefined) {
      return existing;
    }
    const created: TaskState[] = createDemoTasks(sessionId);
    this.tasksBySession.set(sessionId, created);
    return created;
  }

  async getSessionTasksSnapshot(
    sessionId: string,
    agentId?: string,
    hostId?: string
  ): Promise<SessionTasksSnapshot> {
    if (this.healthState !== ConnectionHealthState.ONLINE) {
      return { state: 'disconnected', listenerConfirmed: false, tasks: [] };
    }
    if (!this.capabilities.tasks) {
      return { state: 'unsupported', listenerConfirmed: false, tasks: [] };
    }
    if (this.currentScenario === MockDebugScenario.SLOW_TASK_SYNC && !this.slowTaskSyncedSessions.has(sessionId)) {
      this.scheduleSlowTaskSync(sessionId);
      return { state: 'syncing', listenerConfirmed: false, tasks: [] };
    }
    const tasks: TaskState[] = await this.listSessionTasks(sessionId, agentId, hostId);
    return {
      state: tasks.length > 0 ? 'ready' : 'ready_empty',
      listenerConfirmed: true,
      tasks: tasks
    };
  }

  async listPrompts(sessionId: string, _hostId?: string): Promise<SessionPromptsSnapshot> {
    const queued: PromptQueueItem[] = this.queuedPromptsBySession.get(sessionId) ?? [];
    const copy: PromptQueueItem[] = [];
    for (let i = 0; i < queued.length; i++) {
      copy.push(queued[i]);
    }
    return {
      active: this.activePromptBySession.get(sessionId),
      queued: copy
    };
  }

  private extractPromptText(parts: PromptContentPart[]): string {
    const textChunks: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const part: PromptContentPart = parts[i];
      if (part.type === 'text' && part.text.trim().length > 0) {
        textChunks.push(part.text);
      }
    }
    const baseText: string = textChunks.join('\n').trim();
    const chunks: string[] = baseText.length > 0 ? [baseText] : [];
    for (let i = 0; i < parts.length; i++) {
      const part: PromptContentPart = parts[i];
      if (part.type === 'file') {
        const path: string = (part.path ?? '').trim();
        if (path.length > 0) {
          if (baseText.indexOf(path) < 0) {
            chunks.push(`@${path}`);
          }
        } else {
          const label: string = (part.name ?? '').trim() || (part.fileId ?? '').trim() || '文件';
          chunks.push(`[附件: ${label}]`);
        }
      } else if (part.type === 'image') {
        chunks.push(`[图片: ${(part.name ?? '').trim() || 'image'}]`);
      } else if (part.type === 'video') {
        chunks.push(`[视频: ${(part.name ?? '').trim() || 'video'}]`);
      }
    }
    return chunks.join(' ').trim();
  }

  private extractPromptAttachments(parts: PromptContentPart[]): MessageAttachment[] {
    const attachments: MessageAttachment[] = [];
    for (let i = 0; i < parts.length; i++) {
      const part: PromptContentPart = parts[i];
      if (part.type === 'file') {
        const path: string = (part.path ?? '').trim();
        const fileId: string = (part.fileId ?? '').trim();
        const name: string = (part.name ?? '').trim() ||
          (path.length > 0 ? (path.split('/').pop() ?? path) : fileId);
        attachments.push({
          kind: 'file',
          fileId: fileId.length > 0 ? fileId : undefined,
          url: path.length > 0 ? path : undefined,
          name: name.length > 0 ? name : undefined,
          mediaType: part.mediaType,
          ordinal: attachments.length
        });
      } else if (part.type === 'image' || part.type === 'video') {
        let fileId: string | undefined = undefined;
        let url: string | undefined = undefined;
        if (part.source.kind === 'file' || part.source.kind === 'session_media') {
          fileId = part.source.fileId;
        } else if (part.source.kind === 'url') {
          url = part.source.url;
        } else if (part.source.kind === 'path') {
          url = part.source.path;
        }
        attachments.push({
          kind: part.type,
          fileId: fileId,
          url: url,
          name: part.name,
          ordinal: attachments.length
        });
      }
    }
    return attachments;
  }

  private dispatchMainPrompt(
    sessionId: string,
    request: SubmitPromptRequest,
    promptId: string,
    userMessageId: string,
    now: string,
    placement: UserMessagePlacement
  ): PromptQueueItem {
    const promptText: string = this.extractPromptText(request.content);
    const item: PromptQueueItem = {
      promptId: promptId,
      userMessageId: userMessageId,
      status: 'running',
      content: request.content,
      createdAt: now
    };
    this.activePromptBySession.set(sessionId, item);

    const turns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? createDemoBaseTurns(sessionId);
    const userTurn: ConversationTurnState = new ConversationTurnState();
    userTurn.turnId = this.nextId('turn-user');
    userTurn.ordinal = turns.length + 1;
    userTurn.kind = 'agent';
    userTurn.status = 'running';
    userTurn.startedAt = now;
    userTurn.turnNumber = this.nextTurnNumber(turns);

    const uItem: TurnItemState = new TurnItemState();
    uItem.itemId = userMessageId;
    uItem.type = 'user_message';
    uItem.placement = placement;
    uItem.status = 'ended';
    uItem.outcome = 'completed';
    uItem.createdAt = now;
    uItem.text = promptText;
    uItem.attachments = this.extractPromptAttachments(request.content);
    if (request.skills !== undefined && request.skills.length > 0) {
      uItem.skills = request.skills;
    }
    userTurn.items = [uItem];
    turns.push(userTurn);
    this.turnsBySession.set(sessionId, turns);

    const session: SessionSummary | undefined = this.sessions.find((s: SessionSummary) => s.id === sessionId);
    if (session !== undefined) {
      session.lastPrompt = promptText;
      session.updatedAt = now;
      session.activity = 'turn';
    }

    const turnStartedFrame: WsTurnFrame = {
      type: 'turn.started',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      turn: {
        turnId: userTurn.turnId,
        ordinal: userTurn.ordinal,
        kind: 'agent',
        status: 'running',
        turnNumber: userTurn.turnNumber,
        startedAt: now,
        steps: []
      }
    };
    this.emitWs(turnStartedFrame);

    const uItemFrame: WsItemFrame = {
      type: 'item.ended',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      turnId: userTurn.turnId,
      item: uItem
    };
    this.emitWs(uItemFrame);

    userTurn.status = 'ended';
    userTurn.outcome = 'completed';
    userTurn.endedAt = now;

    this.startStreamingSimulation(sessionId);
    return item;
  }

  private drainNextQueuedPrompt(sessionId: string): void {
    const queue: PromptQueueItem[] = this.queuedPromptsBySession.get(sessionId) ?? [];
    if (queue.length === 0) {
      return;
    }
    const nextItem: PromptQueueItem = queue[0];
    this.queuedPromptsBySession.set(sessionId, queue.slice(1));
    const req: SubmitPromptRequest = {
      content: nextItem.content,
      promptId: nextItem.promptId
    };
    this.dispatchMainPrompt(sessionId, req, nextItem.promptId, nextItem.userMessageId, this.nowIso(), 'opener');
  }

  async submitPrompt(
    sessionId: string,
    request: SubmitPromptRequest,
    _hostId?: string
  ): Promise<PromptQueueItem> {
    this.guardNotSleeping();
    const promptId: string = request.promptId ?? this.nextId('prompt');
    const userMessageId: string = this.nextId('msg-u');
    const promptText: string = this.extractPromptText(request.content);
    const targetAgentId: string = request.agentId !== undefined && request.agentId.length > 0
      ? request.agentId
      : 'main';
    const now: string = this.nowIso();

    if (targetAgentId !== 'main') {
      const item: PromptQueueItem = {
        promptId: promptId,
        userMessageId: userMessageId,
        status: 'running',
        content: request.content,
        createdAt: now
      };
      const key: string = `${sessionId}::${targetAgentId}`;
      const openTurns: ConversationTurnState[] | undefined = this.btwTurnsByAgent.get(key);
      if (targetAgentId.startsWith('agent-btw-') && openTurns === undefined) {
        throw new RemoteApiError({ message: '侧边提问已关闭。', httpStatus: 404, bizCode: RemoteErrorCode.SESSION_NOT_FOUND });
      }
      const btwTurns: ConversationTurnState[] = openTurns ?? [];
      const turn: ConversationTurnState = new ConversationTurnState();
      turn.turnId = this.nextId('turn-btw');
      turn.ordinal = btwTurns.length + 1;
      turn.kind = 'agent';
      turn.status = 'ended';
      turn.outcome = 'completed';
      turn.startedAt = now;
      turn.endedAt = now;

      const uItem: TurnItemState = new TurnItemState();
      uItem.itemId = userMessageId;
      uItem.type = 'user_message';
      uItem.status = 'ended';
      uItem.outcome = 'completed';
      uItem.createdAt = now;
      uItem.text = promptText;

      const aItem: TurnItemState = new TurnItemState();
      aItem.itemId = this.nextId('item-btw-a');
      aItem.type = 'assistant_message';
      aItem.status = 'ended';
      aItem.outcome = 'completed';
      aItem.createdAt = now;
      aItem.text = `基于当前会话只读上下文回答「${promptText}」：\n当前主分支共有 6 处改动，涵盖 DesignTokens 月之亮面/月之暗面色板、MaterialGate 合法作用域修正与 PhoneSingleShell 无底栏壳层。此侧边问答不写入主会话历史，也不会触发远端文件修改。`;

      turn.items = [uItem, aItem];
      btwTurns.push(turn);
      this.btwTurnsByAgent.set(key, btwTurns);

      const turnsFrame: WsTurnsFrame = {
        type: 'turns',
        sessionId: sessionId,
        agentId: targetAgentId,
        eventCreatedAt: now,
        turns: btwTurns,
        hasMore: false
      };
      this.emitWs(turnsFrame);
      return item;
    }

    const runtimeAgent: AgentRuntimeState = this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
    // `plan_mode` / `goal_objective` / `goal_control` are accepted by the submit schema even though
    // the submit route itself does not apply them; mirror that by applying them to the agent here.
    if (request.planMode !== undefined || request.goalObjective !== undefined || request.goalControl !== undefined) {
      const patch: SessionAgentConfigPatch = {
        planMode: request.planMode,
        goalObjective: request.goalObjective,
        goalControl: request.goalControl
      };
      this.applyAgentConfig(runtimeAgent, patch);
      this.runtimeBySession.set(sessionId, runtimeAgent);
    }
    if (runtimeAgent.status === 'running' || this.streamTimerId >= 0) {
      const queuedItem: PromptQueueItem = {
        promptId: promptId,
        userMessageId: userMessageId,
        status: 'queued',
        content: request.content,
        createdAt: now
      };
      const queue: PromptQueueItem[] = this.queuedPromptsBySession.get(sessionId) ?? [];
      queue.push(queuedItem);
      this.queuedPromptsBySession.set(sessionId, queue);
      return queuedItem;
    }

    return this.dispatchMainPrompt(sessionId, request, promptId, userMessageId, now, 'opener');
  }

  async steerPrompt(
    sessionId: string,
    request: SubmitPromptRequest,
    _hostId?: string
  ): Promise<PromptQueueItem> {
    this.guardNotSleeping();
    const agent: AgentRuntimeState = this.runtimeBySession.get(sessionId) ?? createDemoAgentRuntime(sessionId);
    const isBusy: boolean = agent.status === 'running' || this.streamTimerId >= 0;
    const promptId: string = request.promptId ?? this.nextId('prompt');
    const userMessageId: string = this.nextId('msg-u');
    const now: string = this.nowIso();

    if (!isBusy) {
      // Nothing is running, so the message cannot be steered into an existing turn: the protocol
      // would record it as the turn's opener instead of a 'steer' input.
      return this.dispatchMainPrompt(sessionId, request, promptId, userMessageId, now, 'opener');
    }

    const promptText: string = this.extractPromptText(request.content);
    const item: PromptQueueItem = {
      promptId: promptId,
      userMessageId: userMessageId,
      status: 'running',
      content: request.content,
      createdAt: now
    };
    const turns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? [];
    const runningTurn: ConversationTurnState | undefined = turns.length > 0 ? turns[turns.length - 1] : undefined;
    if (runningTurn === undefined || runningTurn.status !== 'running') {
      return this.dispatchMainPrompt(sessionId, request, promptId, userMessageId, now, 'opener');
    }

    const steerItem: TurnItemState = new TurnItemState();
    steerItem.itemId = userMessageId;
    steerItem.type = 'user_message';
    steerItem.placement = 'steer';
    steerItem.status = 'ended';
    steerItem.outcome = 'completed';
    steerItem.createdAt = now;
    steerItem.text = promptText;
    steerItem.promptIds = [promptId];
    if (request.skills !== undefined && request.skills.length > 0) {
      steerItem.skills = request.skills;
    }
    runningTurn.items.push(steerItem);
    this.activePromptBySession.set(sessionId, item);

    const session: SessionSummary | undefined = this.sessions.find((s: SessionSummary) => s.id === sessionId);
    if (session !== undefined) {
      session.lastPrompt = promptText;
      session.updatedAt = now;
    }

    const steerFrame: WsItemFrame = {
      type: 'item.ended',
      sessionId: sessionId,
      agentId: 'main',
      eventCreatedAt: now,
      turnId: runningTurn.turnId,
      item: steerItem
    };
    this.emitWs(steerFrame);
    return item;
  }

  async steerQueuedPrompts(
    sessionId: string,
    promptIds: string[],
    _hostId?: string
  ): Promise<SteerPromptsResult> {
    this.guardNotSleeping();
    const queue: PromptQueueItem[] = this.queuedPromptsBySession.get(sessionId) ?? [];
    const targetSet: Set<string> = new Set<string>(promptIds);
    const steeredItems: PromptQueueItem[] = [];
    const remaining: PromptQueueItem[] = [];
    for (let i = 0; i < queue.length; i++) {
      const q: PromptQueueItem = queue[i];
      if (targetSet.has(q.promptId)) {
        steeredItems.push(q);
      } else {
        remaining.push(q);
      }
    }
    this.queuedPromptsBySession.set(sessionId, remaining);
    if (steeredItems.length > 0) {
      const turns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? [];
      const runningTurn: ConversationTurnState | undefined = turns.length > 0 ? turns[turns.length - 1] : undefined;
      if (runningTurn !== undefined && runningTurn.status === 'running') {
        // Queued inputs are pulled into the running turn; the stream itself keeps going.
        for (let i = 0; i < steeredItems.length; i++) {
          const steerItem: TurnItemState = new TurnItemState();
          steerItem.itemId = steeredItems[i].userMessageId;
          steerItem.type = 'user_message';
          steerItem.placement = 'steer';
          steerItem.status = 'ended';
          steerItem.outcome = 'completed';
          steerItem.createdAt = this.nowIso();
          steerItem.promptIds = [steeredItems[i].promptId];
          steerItem.text = this.extractPromptText(steeredItems[i].content);
          runningTurn.items.push(steerItem);
          const frame: WsItemFrame = {
            type: 'item.ended',
            sessionId: sessionId,
            agentId: 'main',
            eventCreatedAt: steerItem.createdAt,
            turnId: runningTurn.turnId,
            item: steerItem
          };
          this.emitWs(frame);
        }
        const last: PromptQueueItem = steeredItems[steeredItems.length - 1];
        const session: SessionSummary | undefined = this.sessions.find((s: SessionSummary) => s.id === sessionId);
        if (session !== undefined) {
          session.lastPrompt = this.extractPromptText(last.content);
          session.updatedAt = this.nowIso();
        }
      } else {
        this.stopTimers();
        const first: PromptQueueItem = steeredItems[0];
        const req: SubmitPromptRequest = {
          content: first.content,
          promptId: first.promptId
        };
        this.dispatchMainPrompt(sessionId, req, first.promptId, first.userMessageId, this.nowIso(), 'steer');
      }
    }
    return { steered: steeredItems.length > 0, promptIds: promptIds };
  }

  async abortPrompt(sessionId: string, promptId: string, _hostId?: string): Promise<boolean> {
    const queue: PromptQueueItem[] = this.queuedPromptsBySession.get(sessionId) ?? [];
    const filtered: PromptQueueItem[] = queue.filter((q: PromptQueueItem) => q.promptId !== promptId);
    if (filtered.length !== queue.length) {
      this.queuedPromptsBySession.set(sessionId, filtered);
      return true;
    }
    this.activePromptBySession.delete(sessionId);
    return this.cancelSession(sessionId);
  }

  async startSideChatBtw(sessionId: string, _hostId?: string): Promise<SideChatBtwResponse> {
    this.guardNotSleeping();
    await this.getSession(sessionId);
    const agentId: string = this.nextId('agent-btw');
    const key: string = `${sessionId}::${agentId}`;
    if (!this.btwTurnsByAgent.has(key)) {
      this.btwTurnsByAgent.set(key, this.createSideChatForkBoundaryTurns());
    }
    return { agentId: agentId };
  }

  async closeAgent(sessionId: string, agentId: string, _hostId?: string): Promise<boolean> {
    this.guardNotSleeping();
    this.btwTurnsByAgent.delete(`${sessionId}::${agentId}`);
    return true;
  }

  async predictPrompt(sessionId: string, request: PredictPromptRequest, _hostId?: string): Promise<PredictPromptResponse> {
    this.guardNotSleeping();
    if (!this.globalConfig.experimentalPromptPrediction) {
      return { prediction: '' };
    }
    const key: string = JSON.stringify([sessionId, request.predictionId]);
    this.promptPredictions.add(key);
    if (this.promptPredictions.size > 50) {
      const first = this.promptPredictions.keys().next();
      if (!first.done) {
        this.promptPredictions.delete(first.value);
      }
    }
    return { prediction: '请总结本轮改动，并列出需要继续验证的事项。' };
  }

  async cancelPromptPrediction(sessionId: string, request: CancelPromptPredictionRequest,
    _hostId?: string): Promise<boolean> {
    this.guardNotSleeping();
    return this.promptPredictions.delete(JSON.stringify([sessionId, request.predictionId]));
  }

  private contextContent(sessionId: string, agentId: string): ContextItemsPage {
    const summary: ContextSummarySnapshot = {
      sessionId: sessionId, agentId: agentId, tokens: { used: 5712, max: 262144 },
      groups: [
        { role: 'system', count: 1, tokens: 3824 }, { role: 'tool', count: 2, tokens: 1276 },
        { role: 'user', count: 1, tokens: 240 }, { role: 'assistant', count: 1, tokens: 372 }
      ]
    };
    return {
      summary: summary,
      tools: [
        { id: 'tool-read', role: 'tool', name: 'Read', preview: '读取工作区内的文本文件。', tokens: 680, hasMedia: false },
        { id: 'tool-grep', role: 'tool', name: 'Grep', preview: '按文本或正则表达式搜索工作区。', tokens: 596, hasMedia: false }
      ],
      items: [
        { id: 'system', role: 'system', sequence: 0, preview: '协助用户处理工作区内的软件工程任务。', tokens: 3824, hasMedia: false },
        { id: 'user-1', role: 'user', sequence: 1, preview: '请核对协议升级的改动与回归范围。', tokens: 240, hasMedia: false },
        { id: 'assistant-1', role: 'assistant', sequence: 2, preview: '我会核对接口路径、响应和旧版兼容。', tokens: 372, hasMedia: false }
      ],
      offset: 0, limit: 50, total: 3, hasMore: false
    };
  }

  async getContextSummary(sessionId: string, agentId: string = 'main', _hostId?: string): Promise<ContextSummarySnapshot> {
    this.guardNotSleeping();
    return this.contextContent(sessionId, agentId).summary;
  }

  async listContextItems(sessionId: string, request?: ListContextItemsRequest, _hostId?: string): Promise<ContextItemsPage> {
    this.guardNotSleeping();
    const page: ContextItemsPage = this.contextContent(sessionId, request?.agentId ?? 'main');
    if (request?.role !== undefined) {
      page.items = page.items.filter((item: ContextItemSummary): boolean => item.role === request.role);
    }
    page.offset = Math.max(0, request?.offset ?? 0);
    page.limit = Math.max(1, request?.limit ?? 50);
    page.total = page.items.length;
    page.hasMore = page.offset + page.limit < page.total;
    page.items = page.items.slice(page.offset, page.offset + page.limit);
    return page;
  }

  async getContextItemDetail(sessionId: string, itemId: string, agentId: string = 'main',
    _hostId?: string): Promise<ContextItemDetail> {
    this.guardNotSleeping();
    const page: ContextItemsPage = this.contextContent(sessionId, agentId);
    const item: ContextItemSummary | undefined = page.items.concat(page.tools)
      .find((entry: ContextItemSummary): boolean => entry.id === itemId);
    if (item === undefined) {
      throw new RemoteApiError({ message: '找不到该上下文条目。', httpStatus: 404 });
    }
    if (item.name !== undefined) {
      const parameters: JsonMap = { 'type': 'object' };
      const definition: JsonMap = { 'name': item.name, 'description': item.preview, 'parameters': parameters };
      const rawJson: string = stringifyJson(definition);
      return { item: item, parts: [{ kind: 'definition', name: item.name, dataRawJson: rawJson }], rawJson: rawJson };
    }
    const raw: JsonMap = { 'role': item.role, 'content': item.preview };
    return { item: item, parts: [{ kind: 'text', text: item.preview }], rawJson: stringifyJson(raw) };
  }

  async listPendingInteractions(sessionId: string, _hostId?: string): Promise<InteractionState[]> {
    this.guardNotSleeping();
    const list: InteractionState[] = this.interactionsBySession.get(sessionId) ?? [];
    return list.filter((item: InteractionState) => item.status === 'pending');
  }

  async respondApproval(
    sessionId: string,
    interactionId: string,
    request: ApprovalDecisionRequest,
    _hostId?: string
  ): Promise<InteractionRespondResult> {
    this.guardNotSleeping();
    const list: InteractionState[] = this.interactionsBySession.get(sessionId) ?? [];
    const target: InteractionState | undefined = list.find(
      (item: InteractionState) => item.interactionId === interactionId
    );
    if (target !== undefined && target.kind !== 'approval') {
      throw new RemoteApiError({ message: '该交互不支持这项操作。', bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
    }
    const endedAt: string = this.nowIso();
    if (target !== undefined) {
      target.status = 'ended';
      target.outcome = request.decision;
      target.endedAt = endedAt;
      target.approvalResponse = {
        decision: request.decision,
        scope: request.scope,
        feedback: request.feedback,
        selectedLabel: request.selectedLabel
      };
      const frame: WsInteractionFrame = {
        type: 'interaction',
        sessionId: sessionId,
        agentId: target.agentId,
        eventCreatedAt: endedAt,
        interaction: target
      };
      this.emitWs(frame);

      const sessionTurns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? [];
      for (let tIdx = 0; tIdx < sessionTurns.length; tIdx++) {
        const tItems: TurnItemState[] = sessionTurns[tIdx].items;
        for (let iIdx = 0; iIdx < tItems.length; iIdx++) {
          const item: TurnItemState = tItems[iIdx];
          if (item.interactionId === interactionId) {
            item.status = 'ended';
            item.outcome = request.decision === 'approved' ? 'completed' : 'interrupted';
            if (item.planReview !== undefined) {
              item.planReview = {
                kind: 'plan_review',
                plan: item.planReview.plan,
                path: item.planReview.path,
                options: item.planReview.options,
                review: {
                  state: request.decision,
                  selectedOption: request.selectedLabel,
                  feedback: request.feedback
                }
              };
            }
            const itemEndFrame: WsItemFrame = {
              type: 'item.ended',
              sessionId: sessionId,
              agentId: target.agentId,
              eventCreatedAt: endedAt,
              turnId: sessionTurns[tIdx].turnId,
              item: item
            };
            this.emitWs(itemEndFrame);
          }
        }
      }
    }
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.clearPendingApproval();
    focus.liveStreamPreviewText = request.decision === 'approved'
      ? '已批准远端命令执行，正在继续推进任务...'
      : '已拒绝本次权限请求，远端任务已安全暂停。';
    const session: SessionSummary | undefined = this.sessions.find((s: SessionSummary) => s.id === sessionId);
    if (session !== undefined) {
      session.pendingInteraction = 'none';
    }
    focus.bumpScenarioEvent();
    return { outcome: request.decision, endedAt: endedAt };
  }

  async respondQuestion(
    sessionId: string,
    interactionId: string,
    request: QuestionAnswerRequest,
    _hostId?: string
  ): Promise<InteractionRespondResult> {
    this.guardNotSleeping();
    const list: InteractionState[] = this.interactionsBySession.get(sessionId) ?? [];
    const target: InteractionState | undefined = list.find(
      (item: InteractionState) => item.interactionId === interactionId
    );
    if (target !== undefined && target.kind !== 'question') {
      throw new RemoteApiError({ message: '该交互不支持这项操作。', bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
    }
    const endedAt: string = this.nowIso();
    const outcome = request.dismissed === true ? 'dismissed' : 'answered';
    if (target !== undefined) {
      target.status = 'ended';
      target.outcome = outcome;
      target.endedAt = endedAt;
      if (request.answers !== undefined) {
        target.questionResponse = {
          answers: request.answers,
          method: request.method
        };
      }
      const frame: WsInteractionFrame = {
        type: 'interaction',
        sessionId: sessionId,
        agentId: target.agentId,
        eventCreatedAt: endedAt,
        interaction: target
      };
      this.emitWs(frame);
    }
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.clearPendingQuestion();
    focus.liveStreamPreviewText = outcome === 'answered'
      ? '已收到您的多选配置，正按选定策略继续执行。'
      : '已跳过提问，保持默认配置。';
    focus.bumpScenarioEvent();
    return { outcome: outcome, endedAt: endedAt };
  }

  async watchTaskOutput(
    sessionId: string,
    _agentId: string,
    taskId: string,
    _sinceOffset?: number,
    _tailBytes?: number,
    _hostId?: string
  ): Promise<TaskState> {
    this.guardNotSleeping();
    const tasks: TaskState[] = this.tasksBySession.get(sessionId) ?? [];
    const found: TaskState | undefined = tasks.find((t: TaskState) => t.taskId === taskId);
    if (found === undefined) {
      throw new RemoteApiError({
        message: `任务 ${taskId} 不存在或已结束并被清理`,
        httpStatus: 404,
        bizCode: RemoteErrorCode.TASK_NOT_FOUND
      });
    }
    return found;
  }

  async unwatchTaskOutput(
    _sessionId: string,
    _agentId: string,
    _taskId: string,
    _hostId?: string
  ): Promise<void> {
    if (this.taskTimerId >= 0) {
      clearInterval(this.taskTimerId);
      this.taskTimerId = -1;
    }
  }

  async stopTask(
    sessionId: string,
    _agentId: string,
    taskId: string,
    _hostId?: string
  ): Promise<TaskState> {
    const task: TaskState = await this.watchTaskOutput(sessionId, 'main', taskId);
    task.status = 'ended';
    task.outcome = 'killed';
    task.endedAt = this.nowIso();
    return task;
  }

  async backgroundTask(
    sessionId: string,
    _agentId: string,
    taskId: string,
    _hostId?: string
  ): Promise<TaskState> {
    const task: TaskState = await this.watchTaskOutput(sessionId, 'main', taskId);
    task.detached = true;
    return task;
  }

  async listSessionFiles(
    _sessionId: string,
    _request?: FsListRequest,
    _hostId?: string
  ): Promise<FsListResponse> {
    this.guardNotSleeping();
    return {
      items: this.fileTree,
      truncated: false
    };
  }

  async readSessionFile(
    _sessionId: string,
    request: FsReadRequest,
    _hostId?: string
  ): Promise<FsReadResponse> {
    this.guardNotSleeping();
    const meta: FsEntry | undefined = this.fileTree.find((f: FsEntry) => f.path === request.path);
    const content: string = this.fileContents.get(request.path) ??
      `// Demo preview for ${request.path}\nexport const demoReady: boolean = true;\n`;
    return {
      path: request.path,
      content: content,
      encoding: 'utf-8',
      size: meta?.size ?? content.length,
      truncated: false,
      etag: meta?.etag ?? 'etag-demo-file',
      mime: meta?.mime ?? 'text/plain',
      languageId: meta?.languageId ?? 'typescript',
      lineCount: content.split('\n').length,
      isBinary: meta?.isBinary ?? false
    };
  }

  async searchSessionFiles(
    _sessionId: string,
    request: FsSearchRequest,
    _hostId?: string
  ): Promise<FsSearchResponse> {
    this.guardNotSleeping();
    const q: string = request.query.toLowerCase();
    const items: FsSearchHit[] = [];
    for (let i = 0; i < this.fileTree.length; i++) {
      const f: FsEntry = this.fileTree[i];
      if (q.length === 0 || f.path.toLowerCase().includes(q) || f.name.toLowerCase().includes(q)) {
        items.push({
          path: f.path,
          name: f.name,
          kind: f.kind,
          score: 1.0,
          matchPositions: []
        });
      }
    }
    return { items: items, truncated: false };
  }

  async grepSessionFiles(
    _sessionId: string,
    request: FsGrepRequest,
    _hostId?: string
  ): Promise<FsGrepResponse> {
    this.guardNotSleeping();
    const files: FsGrepFileResult[] = [];
    const pattern: string = request.pattern.toLowerCase();
    this.fileContents.forEach((content: string, path: string) => {
      const lines: string[] = content.split('\n');
      const matches: FsGrepLineMatch[] = [];
      for (let idx = 0; idx < lines.length; idx++) {
        if (lines[idx].toLowerCase().includes(pattern)) {
          matches.push({
            line: idx + 1,
            col: 1,
            text: lines[idx],
            before: [],
            after: []
          });
        }
      }
      if (matches.length > 0) {
        files.push({ path: path, matches: matches });
      }
    });
    return {
      files: files,
      filesScanned: this.fileContents.size,
      truncated: false,
      elapsedMs: 12
    };
  }

  async suggestWorkspaceFiles(
    _workspace: string,
    request: FsSuggestRequest,
    hostId?: string
  ): Promise<FsSearchResponse> {
    return this.searchSessionFiles(DEMO_SESSION_ID, request, hostId);
  }

  async getGitStatus(
    _sessionId: string,
    _request?: GitStatusRequest,
    _hostId?: string
  ): Promise<GitStatusResponse> {
    this.guardNotSleeping();
    return createDemoGitStatus();
  }

  async getPullRequest(
    _sessionId: string,
    _root?: string,
    _hostId?: string
  ): Promise<GitPullRequestInfo | undefined> {
    this.guardNotSleeping();
    return createDemoGitStatus().pullRequest;
  }

  async getFileDiff(
    _sessionId: string,
    request: FileDiffRequest,
    _hostId?: string
  ): Promise<FileDiffResponse> {
    this.guardNotSleeping();
    return {
      path: request.path,
      diff: createDemoUnifiedDiff(request.path),
      truncated: false
    };
  }

  async getTurnFileChanges(
    sessionId: string,
    turnNumber: number,
    _hostId?: string
  ): Promise<TurnFileHistoryChangesResponse> {
    this.guardNotSleeping();
    const turns: ConversationTurnState[] = this.turnsBySession.get(sessionId) ?? [];
    let hasAgentTurn: boolean = false;
    for (let i = 0; i < turns.length; i++) {
      if (turns[i].kind === 'agent' && turns[i].turnNumber === turnNumber) {
        hasAgentTurn = true;
        break;
      }
    }
    if (!hasAgentTurn) {
      return {
        changes: [],
        recorded: false
      };
    }
    return {
      changes: createDemoTurnFileChanges(),
      recorded: true
    };
  }

  async getTurnFileContent(
    sessionId: string,
    turnNumber: number,
    path: string,
    phase?: TurnFileHistoryPhase,
    hostId?: string
  ): Promise<TurnFileHistoryContent> {
    const history: TurnFileHistoryChangesResponse = await this.getTurnFileChanges(sessionId, turnNumber, hostId);
    const change: TurnFileHistoryChange | undefined = history.changes.find(
      (item: TurnFileHistoryChange) => item.path === path
    );
    if (change === undefined) {
      return {
        version: turnNumber,
        content: '',
        binary: false
      };
    }
    let content: string = '';
    if (phase === 'before') {
      content = change.status === 'added' ? '' : createDemoTurnFileBeforeContent(path);
    } else {
      const file: FsReadResponse = await this.readSessionFile(sessionId, { path: path }, hostId);
      content = file.content;
    }
    return {
      version: turnNumber,
      content: content,
      binary: false
    };
  }

  async uploadFile(payload: UploadFilePayload, _hostId?: string): Promise<UploadedFileMeta> {
    this.guardNotSleeping();
    const meta: UploadedFileMeta = {
      id: this.nextId('file-demo'),
      name: payload.fileName,
      mediaType: payload.mimeType,
      size: payload.content.byteLength,
      createdAt: this.nowIso()
    };
    this.uploadedFiles.set(meta.id, meta);
    return meta;
  }

  async deleteUploadedFile(fileId: string, _hostId?: string): Promise<boolean> {
    return this.uploadedFiles.delete(fileId);
  }

  private demoPngBytes(): ArrayBuffer {
    return new Uint8Array([
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
      0, 0, 0, 16, 0, 0, 0, 12, 8, 2, 0, 0, 0, 228, 133, 170, 214,
      0, 0, 0, 21, 73, 68, 65, 84, 120, 218, 99, 16, 111, 254, 79,
      18, 98, 24, 213, 48, 170, 1, 59, 2, 0, 177, 93, 50, 208, 186,
      145, 215, 196, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130
    ]).buffer;
  }

  async downloadUploadedFileBytes(_fileId: string, _hostId?: string): Promise<ArrayBuffer> {
    return this.demoPngBytes();
  }

  async downloadSessionFileBytes(_sessionId: string, path: string, _hostId?: string): Promise<ArrayBuffer> {
    const lower: string = path.trim().toLowerCase();
    if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.webp')) {
      return this.demoPngBytes();
    }
    return new Uint8Array([75, 105, 109, 105]).buffer;
  }

  async downloadSessionMediaBytes(_sessionId: string, _fileId: string, _hostId?: string): Promise<ArrayBuffer> {
    return this.demoPngBytes();
  }

  async exportSessionArchive(
    _sessionId: string,
    _request?: ExportSessionRequest,
    _hostId?: string
  ): Promise<ArrayBuffer> {
    return new Uint8Array([80, 75, 3, 4]).buffer;
  }

  private directoriesForHost(hostId: string): Set<string> {
    let directories: Set<string> | undefined = this.hostDirectories.get(hostId);
    if (directories === undefined) {
      directories = new Set<string>();
      for (const path of DEMO_HOST_DIRECTORIES) {
        addMockDirectoryWithParents(directories, path);
      }
      this.hostDirectories.set(hostId, directories);
    }
    for (const workspace of this.workspaces) {
      if (workspace.hostId === hostId && workspace.root.startsWith('/')) {
        addMockDirectoryWithParents(directories, mockDirectoryPath(workspace.root));
      }
    }
    return directories;
  }

  async getHostHome(hostId?: string): Promise<HostHomeResult> {
    this.guardNotSleeping();
    const targetHostId: string = hostId ?? this.activeTarget.hostId ?? '';
    const recentRoots: string[] = this.workspaces.filter((workspace: WorkspaceItem) => workspace.hostId === targetHostId)
      .map((workspace: WorkspaceItem) => workspace.root);
    recentRoots.push(`${DEMO_HOST_HOME}/Projects`);
    return { home: DEMO_HOST_HOME, recentRoots: recentRoots };
  }

  async browseHostDirectories(path?: string, hostId?: string): Promise<HostBrowseResult> {
    this.guardNotSleeping();
    const current: string = mockDirectoryPath(path?.trim() || DEMO_HOST_HOME);
    const directories: Set<string> = this.directoriesForHost(hostId ?? this.activeTarget.hostId ?? '');
    if (!directories.has(current)) {
      throw new RemoteApiError({
        message: '目录不存在',
        httpStatus: 404,
        bizCode: RemoteErrorCode.PATH_NOT_FOUND
      });
    }
    const entries: HostBrowseEntry[] = [];
    directories.forEach((directory: string) => {
      if (mockDirectoryParent(directory) === current) {
        entries.push({ name: directory.substring(directory.lastIndexOf('/') + 1), path: directory, isDir: true });
      }
    });
    entries.sort((left: HostBrowseEntry, right: HostBrowseEntry) => left.name.localeCompare(right.name));
    return { path: current, parent: mockDirectoryParent(current), entries: entries };
  }

  async createHostDirectory(path: string, hostId?: string): Promise<string> {
    this.guardNotSleeping();
    const current: string = mockDirectoryPath(path);
    const directories: Set<string> = this.directoriesForHost(hostId ?? this.activeTarget.hostId ?? '');
    if (directories.has(current)) {
      throw new RemoteApiError({
        message: '同名文件夹已存在',
        httpStatus: 409,
        bizCode: RemoteErrorCode.PATH_ALREADY_EXISTS
      });
    }
    if (!directories.has(mockDirectoryParent(current))) {
      throw new RemoteApiError({
        message: '上级目录不存在',
        httpStatus: 404,
        bizCode: RemoteErrorCode.PATH_NOT_FOUND
      });
    }
    directories.add(current);
    return current;
  }

  async getBrowserState(sessionId: string): Promise<BrowserTabState> {
    this.guardNotSleeping();
    const tab: BrowserTabState = this.browserBySession.get(sessionId) ?? createDemoBrowserState();
    this.browserBySession.set(sessionId, tab);
    return tab;
  }

  async navigateBrowser(sessionId: string, url: string): Promise<BrowserTabState> {
    const tab: BrowserTabState = await this.getBrowserState(sessionId);
    tab.url = url;
    tab.title = `演示预览 · ${url}`;
    tab.history.unshift({
      url: url,
      title: tab.title,
      visitedAt: this.nowIso()
    });
    return tab;
  }

  async setBrowserViewport(sessionId: string, viewport: BrowserViewportPreset): Promise<BrowserTabState> {
    const tab: BrowserTabState = await this.getBrowserState(sessionId);
    tab.viewport = viewport;
    return tab;
  }

  async setBrowserTakeover(sessionId: string, manualTakeover: boolean): Promise<BrowserTabState> {
    const tab: BrowserTabState = await this.getBrowserState(sessionId);
    tab.manualTakeover = manualTakeover;
    return tab;
  }

  async submitBrowserAnnotation(sessionId: string, annotation: BrowserElementAnnotation): Promise<void> {
    const tab: BrowserTabState = await this.getBrowserState(sessionId);
    tab.annotations.push(annotation);
  }

  async getConfig(_hostId?: string): Promise<GlobalConfigSnapshot> {
    this.guardNotSleeping();
    return this.globalConfig;
  }

  async updateConfig(patch: GlobalConfigPatch, _hostId?: string): Promise<GlobalConfigSnapshot> {
    this.guardNotSleeping();
    if (patch.defaultProvider !== undefined) {
      this.globalConfig.defaultProvider = patch.defaultProvider;
    }
    if (patch.defaultModel !== undefined) {
      this.globalConfig.defaultModel = patch.defaultModel;
    }
    if (patch.defaultPermissionMode !== undefined) {
      this.globalConfig.defaultPermissionMode = patch.defaultPermissionMode;
    }
    if (patch.planMode !== undefined) {
      this.globalConfig.planMode = patch.planMode;
    }
    if (patch.defaultPlanMode !== undefined) {
      this.globalConfig.defaultPlanMode = patch.defaultPlanMode;
    }
    if (patch.yolo !== undefined) {
      this.globalConfig.yolo = patch.yolo;
    }
    if (patch.autoSessionTitle !== undefined) {
      this.globalConfig.autoSessionTitle = patch.autoSessionTitle;
    }
    const wire: JsonMap | undefined = parseJsonMap(encodeGlobalConfigPatch(patch, this.globalConfig.secondaryModelsRawJson));
    const thinking: JsonMap | undefined = getMap(wire, 'thinking');
    if (thinking !== undefined) {
      const decoded: GlobalConfigSnapshot = decodeGlobalConfigSnapshot(wire);
      this.globalConfig.thinking = decoded.thinking;
      this.globalConfig.thinkingEnabled = decoded.thinkingEnabled;
      this.globalConfig.thinkingEffort = decoded.thinkingEffort;
    }
    if (patch.hooks !== undefined) {
      this.globalConfig.hooks = patch.hooks;
    }
    const secondary: JsonMap | undefined = getMap(wire, 'secondary_model');
    if (secondary !== undefined) {
      const decoded: GlobalConfigSnapshot = decodeGlobalConfigSnapshot(wire);
      this.globalConfig.secondaryModel = decoded.secondaryModel;
      this.globalConfig.secondaryDefaultModel = decoded.secondaryDefaultModel;
      this.globalConfig.secondaryModelsRawJson = decoded.secondaryModelsRawJson;
    }
    if (patch.mergeAllAvailableSkills !== undefined) {
      this.globalConfig.mergeAllAvailableSkills = patch.mergeAllAvailableSkills;
    }
    if (patch.extraSkillDirs !== undefined) {
      this.globalConfig.extraSkillDirs = patch.extraSkillDirs;
    }
    const experimental: JsonMap | undefined = getMap(wire, 'experimental');
    if (experimental !== undefined) {
      const merged: JsonMap = mergeJsonMaps(this.globalConfig.experimental, experimental);
      const config: JsonMap = { 'experimental': merged };
      const decoded: GlobalConfigSnapshot = decodeGlobalConfigSnapshot(config);
      this.globalConfig.experimental = decoded.experimental;
      this.globalConfig.experimentalNotifyUser = decoded.experimentalNotifyUser;
      this.globalConfig.experimentalPromptPrediction = decoded.experimentalPromptPrediction;
      this.globalConfig.experimentalTower = decoded.experimentalTower;
      this.globalConfig.experimentalToolSelect = decoded.experimentalToolSelect;
      this.capabilities.experimentalNotifyUser = decoded.experimentalNotifyUser;
      this.capabilities.experimentalPromptPrediction = decoded.experimentalPromptPrediction;
      this.capabilities.experimentalTower = decoded.experimentalTower;
      this.capabilities.towerMode = decoded.experimentalTower;
    }
    if (patch.telemetry !== undefined) {
      this.globalConfig.telemetry = patch.telemetry;
    }
    if (patch.disableFeedbackSurvey !== undefined) {
      this.globalConfig.disableFeedbackSurvey = patch.disableFeedbackSurvey;
    }
    // Raw JSON sections are opaque to the demo, but they must never be dropped silently: keep the
    // last applied payload so a later GET reflects what the caller sent.
    if (patch.modelsRawJson !== undefined) {
      this.globalConfig.modelsRawJson = patch.modelsRawJson;
    }
    if (patch.permissionRawJson !== undefined) {
      this.globalConfig.permissionRawJson = patch.permissionRawJson;
    }
    if (patch.servicesRawJson !== undefined) {
      this.globalConfig.servicesRawJson = patch.servicesRawJson;
    }
    if (patch.loopControlRawJson !== undefined) {
      this.globalConfig.loopControlRawJson = patch.loopControlRawJson;
    }
    if (patch.backgroundRawJson !== undefined) {
      this.globalConfig.backgroundRawJson = patch.backgroundRawJson;
    }
    if (patch.subagentRawJson !== undefined) {
      this.globalConfig.subagentRawJson = patch.subagentRawJson;
    }
    // Provider edits update typed `providers`; they must not overwrite the full raw configuration.
    // The demo accepts provider patches through the typed provider management methods.

    const cfgFrame: WsConfigGlobalEvent = {
      type: 'config',
      config: this.globalConfig,
      eventCreatedAt: this.nowIso()
    };
    this.emitWs(cfgFrame);
    return this.globalConfig;
  }

  async getAuthSnapshot(_hostId?: string): Promise<ServerAuthSnapshot> {
    return createDemoAuthSnapshot();
  }

  async startOAuthLogin(request?: OAuthLoginStartRequest, _hostId?: string): Promise<OAuthLoginFlow> {
    return {
      flowId: this.nextId('oauth'),
      provider: request?.provider ?? 'kimi',
      status: 'authenticated',
      userCode: 'DEMO-2600'
    };
  }

  async pollOAuthLogin(_provider?: string, _hostId?: string): Promise<OAuthLoginFlow | undefined> {
    return undefined;
  }

  async cancelOAuthLogin(_provider?: string, _hostId?: string): Promise<OAuthLoginCancelResult> {
    return { cancelled: true, status: 'cancelled' };
  }

  async logoutManagedOAuth(provider?: string, _hostId?: string): Promise<OAuthLogoutResult> {
    return { loggedOut: true, provider: provider ?? 'kimi' };
  }

  async getOAuthUsage(_provider?: string, _hostId?: string): Promise<OAuthUsageResult> {
    return {
      kind: 'ok',
      quota: {
        usages: {
          limit5h: { usedRatio: 0.24, resetAt: '2026-11-24T00:00:00Z' },
          limit7d: { usedRatio: 0.41, resetAt: '2026-11-29T00:00:00Z' },
          monthTotal: { usedRatio: 0.36 }
        },
        extraUsage: {
          balanceCents: 2860,
          totalCents: 5000,
          monthlyChargeLimitEnabled: true,
          monthlyChargeLimitCents: 10000,
          monthlyUsedCents: 2140,
          currency: 'CNY'
        }
      }
    };
  }

  async getOAuthUserInfo(_provider?: string, _hostId?: string): Promise<OAuthUserInfoResult> {
    return {
      kind: 'ok',
      userInfo: {
        userId: 'usr-kimi-demo-001',
        nickname: 'Demo 开发者',
        status: 'active',
        region: 'cn',
        userLevel: 3,
        userLevelName: 'Pro',
        domain: 1,
        domainName: 'kimi.com'
      }
    };
  }

  async listModels(_hostId?: string): Promise<ModelAliasItem[]> {
    return this.models;
  }

  async getThinkingSpec(modelId: string, _hostId?: string): Promise<ThinkingSpec> {
    const model: ModelAliasItem | undefined = this.models.find((item: ModelAliasItem): boolean => item.model === modelId);
    return resolveThinkingSpec(model);
  }

  async setDefaultModel(modelId: string, _hostId?: string): Promise<SetDefaultModelResult> {
    const found: ModelAliasItem = this.models.find((m: ModelAliasItem) => m.model === modelId) ?? this.models[0];
    this.globalConfig.defaultModel = found.model;
    const frame: WsConfigGlobalEvent = {
      type: 'config',
      config: this.globalConfig,
      eventCreatedAt: this.nowIso()
    };
    this.emitWs(frame);
    return { defaultModel: found.model, model: found };
  }

  async getModelSwitchConfirmConfig(_hostId?: string): Promise<ModelSwitchConfirmConfig> {
    return createDemoModelSwitchConfirmConfig();
  }

  async listProviders(_hostId?: string): Promise<ProviderItem[]> {
    return this.providers;
  }

  async getProvider(providerId: string, _hostId?: string): Promise<ProviderItem> {
    const found: ProviderItem | undefined = this.providers.find((p: ProviderItem) => p.id === providerId);
    if (found !== undefined) {
      return found;
    }
    return this.providers[0];
  }

  async createProvider(request: ProviderSaveRequest, _hostId?: string): Promise<ProviderItem> {
    const item: ProviderItem = {
      id: request.id ?? this.nextId('provider'),
      type: request.type,
      baseUrl: request.baseUrl,
      defaultModel: request.defaultModel,
      hasApiKey: request.apiKey !== undefined && request.apiKey.length > 0,
      status: 'connected',
      models: request.models.map((m) => m.model)
    };
    this.providers.push(item);
    return item;
  }

  async updateProvider(
    providerId: string,
    request: ProviderSaveRequest,
    _hostId?: string
  ): Promise<ProviderItem> {
    const existing: ProviderItem = await this.getProvider(providerId);
    existing.type = request.type;
    existing.baseUrl = request.baseUrl;
    existing.defaultModel = request.defaultModel;
    if (request.models.length > 0) {
      existing.models = request.models.map((item: ProviderModelSpec): string => item.model);
    }
    return existing;
  }

  async deleteProvider(providerId: string, _hostId?: string): Promise<void> {
    this.providers = this.providers.filter((p: ProviderItem) => p.id !== providerId);
  }

  async refreshProviders(
    _providerId?: string,
    _oauthOnly?: boolean,
    _hostId?: string
  ): Promise<ProviderRefreshResult> {
    return { changed: [], unchanged: ['kimi'], failed: [] };
  }

  async listCatalogProviders(_hostId?: string): Promise<CatalogProviderItem[]> {
    return createDemoCatalogProviders();
  }

  async listSessionSkills(_sessionId: string, _hostId?: string): Promise<SkillItem[]> {
    return createDemoSkills();
  }

  async listWorkspaceSkills(_workspaceId: string, _hostId?: string): Promise<SkillItem[]> {
    return createDemoSkills();
  }

  async activateSkill(
    _sessionId: string,
    skillName: string,
    _request?: ActivateSkillRequest,
    _hostId?: string
  ): Promise<ActivateSkillResult> {
    return { activated: true, skillName: skillName };
  }

  async listTools(_sessionId?: string, _hostId?: string): Promise<ToolItem[]> {
    return createDemoTools();
  }

  async listMcpServers(_hostId?: string): Promise<McpServerEntry[]> {
    return this.mcpServers;
  }

  private isOauthMcpConfig(config: McpServerConfig): boolean {
    if (config.transport === 'http' || config.transport === 'sse') {
      return config.auth === 'oauth';
    }
    return false;
  }

  private mcpAuthStatusOf(entry: McpServerEntry): McpAuthStatus {
    const config: McpServerConfig = entry.config;
    if (config.transport === 'http' || config.transport === 'sse') {
      if (config.auth !== 'oauth') {
        const bearer: string | undefined = config.bearerTokenEnvVar;
        return bearer !== undefined && bearer.length > 0 ? 'bearer-token' : 'not-applicable';
      }
      return this.mcpAuthByServer.get(entry.name) ?? 'oauth-required';
    }
    return 'not-applicable';
  }

  private findMcpEntry(locator: McpServerLocator): McpServerEntry {
    if (locator.source === 'global') {
      const found: McpServerEntry | undefined = this.mcpServers.find(
        (entry: McpServerEntry) => entry.name === locator.name
      );
      if (found !== undefined) {
        return found;
      }
    } else {
      const byPlugin: McpServerEntry | undefined = this.mcpServers.find(
        (entry: McpServerEntry) => entry.name === locator.serverName && entry.origin === 'plugin'
      );
      if (byPlugin !== undefined) {
        return byPlugin;
      }
    }
    throw new RemoteApiError({
      message: 'MCP 服务不存在或不属于当前可管理范围',
      httpStatus: 404,
      bizCode: RemoteErrorCode.MCP_SERVER_NOT_FOUND
    });
  }

  private emitCatalogInvalidation(kind: 'models' | 'plugins'): void {
    const frame: WsInvalidatedGlobalEvent = {
      type: 'invalidated',
      kind: kind,
      eventCreatedAt: this.nowIso()
    };
    this.emitWs(frame);
  }

  private emitWorkspaceGlobal(change: 'created' | 'updated' | 'deleted', workspace: WorkspaceItem): void {
    const frame: WsWorkspaceGlobalEvent = {
      type: 'workspace',
      change: change,
      workspace: workspace,
      eventCreatedAt: this.nowIso()
    };
    this.emitWs(frame);
  }

  private emitHostChanged(): void {
    const frame: WsHostChangedGlobalEvent = {
      type: 'event.host.changed',
      hosts: this.sshHosts.slice(),
      eventCreatedAt: this.nowIso()
    };
    this.emitWs(frame);
  }

  async createMcpServer(request: McpServerCreateRequest, _hostId?: string): Promise<McpServerEntry[]> {
    if (request.name.trim().length === 0) {
      throw new RemoteApiError({
        message: 'MCP 服务名称不能为空',
        httpStatus: 400,
        bizCode: RemoteErrorCode.VALIDATION_FAILED
      });
    }
    const duplicate: McpServerEntry | undefined = this.mcpServers.find(
      (entry: McpServerEntry) => entry.name === request.name
    );
    if (duplicate !== undefined) {
      throw new RemoteApiError({
        message: `MCP 服务 ${request.name} 已存在，请改名后再添加`,
        httpStatus: 400,
        bizCode: RemoteErrorCode.VALIDATION_FAILED
      });
    }
    this.mcpServers.push({
      name: request.name,
      config: request.config,
      source: 'global',
      origin: 'global',
      mutable: true
    });
    await this.updateConfig({});
    return this.mcpServers;
  }

  async updateMcpServer(name: string, request: McpServerCreateRequest | McpServerConfig, _cwdOrHostId?: string,
    _hostId?: string): Promise<McpServerEntry[]> {
    const config: McpServerConfig = (request as McpServerCreateRequest).config ?? (request as McpServerConfig);
    const found: McpServerEntry | undefined = this.mcpServers.find((m: McpServerEntry) => m.name === name);
    if (found === undefined) {
      throw new RemoteApiError({
        message: `MCP 服务 ${name} 不存在`,
        httpStatus: 404,
        bizCode: RemoteErrorCode.MCP_SERVER_NOT_FOUND
      });
    }
    found.config = config;
    if (!this.isOauthMcpConfig(config)) {
      this.mcpAuthByServer.delete(name);
    }
    await this.updateConfig({});
    return this.mcpServers;
  }

  async deleteMcpServer(name: string, _hostId?: string): Promise<McpServerEntry[]> {
    const found: McpServerEntry | undefined = this.mcpServers.find((m: McpServerEntry) => m.name === name);
    if (found === undefined) {
      throw new RemoteApiError({
        message: `MCP 服务 ${name} 不存在`,
        httpStatus: 404,
        bizCode: RemoteErrorCode.MCP_SERVER_NOT_FOUND
      });
    }
    this.mcpServers = this.mcpServers.filter((m: McpServerEntry) => m.name !== name);
    this.mcpAuthByServer.delete(name);
    await this.updateConfig({});
    return this.mcpServers;
  }

  async inspectMcpServers(_request?: McpInspectRequest, _hostId?: string): Promise<McpInspectItem[]> {
    return this.mcpServers.map((entry: McpServerEntry): McpInspectItem => {
      return {
        serverId: entry.name,
        locator: { source: 'global', name: entry.name },
        runtimeName: entry.name,
        origin: 'global',
        config: entry.config,
        enabled: entry.config.enabled !== false,
        editable: entry.mutable,
        authStatus: this.mcpAuthStatusOf(entry),
        checkedAt: Date.now()
      };
    });
  }

  async testMcpServer(request: McpServerTestRequest, _hostId?: string): Promise<McpServerTestResult> {
    const name: string | undefined = request.name ?? (request.server !== undefined ? request.server.name : undefined);
    if (name === undefined) {
      throw new RemoteApiError({
        message: '需要提供服务名称或服务配置才能执行连通性测试',
        httpStatus: 400,
        bizCode: RemoteErrorCode.VALIDATION_FAILED
      });
    }
    const found: McpServerEntry | undefined = this.mcpServers.find((m: McpServerEntry) => m.name === name);
    if (found === undefined) {
      return { success: false, output: `未找到 MCP 服务 ${name}，无法执行握手测试` };
    }
    if (found.config.enabled === false) {
      return { success: false, output: `${name} 已停用，启用后才能执行连通性测试` };
    }
    const transport: string = found.config.transport;
    return { success: true, output: `${name}（${transport}）握手成功，工具列表已同步（18ms）` };
  }

  async getMcpAuthStatuses(_hostId?: string): Promise<McpAuthStatusItem[]> {
    return this.mcpServers.map((entry: McpServerEntry): McpAuthStatusItem => {
      return { name: entry.name, authStatus: this.mcpAuthStatusOf(entry) };
    });
  }

  async beginMcpAuth(locator: McpServerLocator, _hostId?: string): Promise<McpAuthBeginResult> {
    const entry: McpServerEntry = this.findMcpEntry(locator);
    if (!this.isOauthMcpConfig(entry.config)) {
      throw new RemoteApiError({
        message: `${entry.name} 未配置 OAuth，静态凭据服务无需交互式授权`,
        httpStatus: 400,
        bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED
      });
    }
    const current: McpAuthStatus = this.mcpAuthStatusOf(entry);
    if (current === 'oauth-authorized') {
      return { status: 'already-authorized' };
    }
    const flowId: string = this.nextId('mcp-flow');
    this.mcpAuthFlowToServer.set(flowId, entry.name);
    this.mcpAuthByServer.set(entry.name, 'oauth-required');
    return {
      status: 'authorization-required',
      flowId: flowId,
      authorizationUrl: `https://auth.example.com/oauth/authorize?server=${entry.name}&flow=${flowId}`
    };
  }

  async completeMcpAuth(request: McpAuthCompleteRequest, _hostId?: string): Promise<void> {
    const serverName: string | undefined = this.mcpAuthFlowToServer.get(request.flowId);
    if (serverName === undefined) {
      throw new RemoteApiError({
        message: 'OAuth 授权流程不存在或已取消，请重新发起授权',
        httpStatus: 409,
        bizCode: RemoteErrorCode.MCP_OAUTH_FAILED
      });
    }
    this.mcpAuthFlowToServer.delete(request.flowId);
    this.mcpAuthByServer.set(serverName, 'oauth-authorized');
  }

  async cancelMcpAuth(request: McpAuthCancelRequest, _hostId?: string): Promise<void> {
    const serverName: string | undefined = this.mcpAuthFlowToServer.get(request.flowId);
    if (serverName === undefined) {
      throw new RemoteApiError({
        message: 'OAuth 授权流程不存在或已结束，无需取消',
        httpStatus: 404,
        bizCode: RemoteErrorCode.MCP_OAUTH_FAILED
      });
    }
    this.mcpAuthFlowToServer.delete(request.flowId);
    this.mcpAuthByServer.set(serverName, 'oauth-required');
  }

  async resetMcpAuth(locator: McpServerLocator, _hostId?: string): Promise<void> {
    const entry: McpServerEntry = this.findMcpEntry(locator);
    if (!this.isOauthMcpConfig(entry.config)) {
      throw new RemoteApiError({
        message: `${entry.name} 未使用 OAuth，没有可清除的授权凭据`,
        httpStatus: 400,
        bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED
      });
    }
    const pendingFlow: string[] = [];
    this.mcpAuthFlowToServer.forEach((server: string, flowId: string) => {
      if (server === entry.name) {
        pendingFlow.push(flowId);
      }
    });
    for (let i = 0; i < pendingFlow.length; i++) {
      this.mcpAuthFlowToServer.delete(pendingFlow[i]);
    }
    this.mcpAuthByServer.set(entry.name, 'oauth-required');
  }

  async listCapabilities(_hostId?: string): Promise<BuiltinCapabilityItem[]> {
    return this.builtinCapabilities;
  }

  async getCapability(capabilityId: string, _hostId?: string): Promise<BuiltinCapabilityItem> {
    const found: BuiltinCapabilityItem | undefined = this.builtinCapabilities.find(
      (c: BuiltinCapabilityItem) => c.id === capabilityId
    );
    if (found !== undefined) {
      return found;
    }
    throw new RemoteApiError({
      message: `能力 ${capabilityId} 未注册`,
      httpStatus: 404,
      bizCode: RemoteErrorCode.CAPABILITY_NOT_FOUND
    });
  }

  async installCapability(
    capabilityId: string,
    _stopRunningProcesses?: boolean,
    _hostId?: string
  ): Promise<BuiltinCapabilityItem> {
    const cap: BuiltinCapabilityItem = await this.getCapability(capabilityId);
    if (!cap.supported) {
      throw new RemoteApiError({
        message: `能力 ${cap.displayName} 在当前平台不受支持`,
        httpStatus: 400,
        bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED
      });
    }
    cap.state = 'ready';
    cap.install = { running: false, percent: 100, note: '演示环境：安装步骤已全部通过' };
    for (let i = 0; i < cap.steps.length; i++) {
      cap.steps[i].state = 'ok';
    }
    const frame: WsCapabilityChangedGlobalEvent = {
      type: 'event.capability.changed',
      capabilityId: cap.id,
      install: cap.install,
      eventCreatedAt: this.nowIso()
    };
    this.emitWs(frame);
    return cap;
  }

  async listPlugins(_hostId?: string): Promise<PluginItem[]> {
    return this.plugins;
  }

  async getPlugin(pluginId: string, _locale?: string, _hostId?: string): Promise<PluginItem> {
    const found: PluginItem | undefined = this.plugins.find((p: PluginItem) => p.id === pluginId);
    if (found !== undefined) {
      return found;
    }
    throw new RemoteApiError({
      message: `插件 ${pluginId} 未安装`,
      httpStatus: 404,
      bizCode: RemoteErrorCode.PLUGIN_NOT_FOUND
    });
  }

  async listPluginMarketplace(_hostId?: string): Promise<MarketplacePluginEntry[]> {
    const entries: MarketplacePluginEntry[] = createDemoMarketplacePlugins();
    // Merge live install state so the marketplace mirrors listPlugins() instead of a static catalog.
    for (let i = 0; i < entries.length; i++) {
      const entry: MarketplacePluginEntry = entries[i];
      const installed: PluginItem | undefined = this.plugins.find((p: PluginItem) => p.id === entry.id);
      if (installed !== undefined) {
        entry.installed = { version: installed.version, enabled: installed.enabled };
        entry.updateAvailable = entry.version !== undefined && installed.version !== undefined &&
          entry.version !== installed.version;
      } else {
        entry.installed = undefined;
        entry.updateAvailable = false;
      }
    }
    return entries;
  }

  async installPlugin(request: InstallPluginRequest, _hostId?: string): Promise<PluginItem> {
    const pluginId: string = request.marketplaceId ?? this.nextId('plugin');
    const existing: PluginItem | undefined = this.plugins.find((p: PluginItem) => p.id === pluginId);
    if (existing !== undefined) {
      throw new RemoteApiError({
        message: `插件 ${pluginId} 已安装，如需更新请先移除后重装`,
        httpStatus: 409,
        bizCode: RemoteErrorCode.PATH_ALREADY_EXISTS
      });
    }
    if (request.marketplaceId === undefined && (request.source === undefined || request.source.length === 0)) {
      throw new RemoteApiError({
        message: '安装插件需要 marketplaceId 或自定义 source 路径',
        httpStatus: 400,
        bizCode: RemoteErrorCode.VALIDATION_FAILED
      });
    }
    const catalogEntry: MarketplacePluginEntry | undefined = request.marketplaceId !== undefined
      ? createDemoMarketplacePlugins().find((e: MarketplacePluginEntry) => e.id === request.marketplaceId)
      : undefined;
    const item: PluginItem = {
      id: pluginId,
      displayName: catalogEntry !== undefined ? catalogEntry.displayName : pluginId,
      shortDescription: catalogEntry !== undefined ? catalogEntry.shortDescription : '自定义来源演示插件',
      version: request.expectedVersion ?? (catalogEntry !== undefined ? catalogEntry.version : '1.0.0'),
      enabled: true,
      state: 'ok',
      skillCount: 1,
      mcpServerCount: 0,
      enabledMcpServerCount: 0,
      hookCount: 0,
      commandCount: 0,
      hasErrors: false,
      source: request.source !== undefined && request.source.length > 0 ? 'local-path' : 'github',
      origin: catalogEntry !== undefined ? 'marketplace' : 'custom',
      catalogId: request.marketplaceId,
      originalSource: request.source,
      installedAt: this.nowIso()
    };
    this.plugins.push(item);
    this.emitCatalogInvalidation('plugins');
    return item;
  }

  async mutatePlugin(pluginId: string, action: PluginActionKind, _hostId?: string): Promise<boolean> {
    const found: PluginItem | undefined = this.plugins.find((p: PluginItem) => p.id === pluginId);
    if (found === undefined) {
      throw new RemoteApiError({
        message: `插件 ${pluginId} 未安装，无法执行 ${action}`,
        httpStatus: 404,
        bizCode: RemoteErrorCode.PLUGIN_NOT_FOUND
      });
    }
    if (action === 'remove') {
      this.plugins = this.plugins.filter((p: PluginItem) => p.id !== pluginId);
      this.emitCatalogInvalidation('plugins');
      return true;
    }
    found.enabled = action === 'enable';
    found.state = found.enabled ? 'ok' : found.state;
    this.emitCatalogInvalidation('plugins');
    return true;
  }

  async listSshHosts(): Promise<SshHostItem[]> {
    return this.sshHosts;
  }

  async listLocalSshAliases(): Promise<LocalSshConfigResponse> {
    return {
      configPath: '~/.ssh/config',
      exists: true,
      hosts: [
        { alias: 'shanghai-a100', hostName: '10.24.8.19', user: 'dev', port: 22 },
        { alias: 'studio-mac-ultra', hostName: '192.168.9.24', user: 'demo', port: 22 }
      ]
    };
  }

  async saveSshHost(id: string, request: SaveSshHostRequest): Promise<boolean> {
    if (id.trim().length === 0) {
      throw new RemoteApiError({
        message: '保存 SSH 主机需要提供主机 id',
        httpStatus: 400,
        bizCode: RemoteErrorCode.VALIDATION_FAILED
      });
    }
    if (request.host.trim().length === 0) {
      throw new RemoteApiError({
        message: 'SSH 主机地址不能为空（例如 dev@10.24.8.19）',
        httpStatus: 400,
        bizCode: RemoteErrorCode.VALIDATION_FAILED
      });
    }
    const existing: SshHostItem | undefined = this.sshHosts.find((h: SshHostItem) => h.id === id);
    if (existing !== undefined) {
      existing.host = request.host;
      existing.name = request.name ?? existing.name;
      existing.enabled = request.enabled ?? existing.enabled;
      if (request.identityFile !== undefined) {
        existing.identityFile = request.identityFile;
      }
      if (request.remoteBin !== undefined) {
        existing.remoteBin = request.remoteBin;
      }
      if (!existing.enabled) {
        existing.status = 'disconnected';
      }
      this.emitHostChanged();
      return true;
    }
    const created: SshHostItem = new SshHostItem();
    created.id = id;
    created.host = request.host;
    created.name = request.name ?? request.host;
    created.enabled = request.enabled ?? true;
    created.identityFile = request.identityFile ?? '';
    created.remoteBin = request.remoteBin ?? '';
    created.status = 'pending';
    created.remoteVersion = '';
    this.sshHosts.push(created);
    this.emitHostChanged();
    return true;
  }

  async deleteSshHost(id: string): Promise<boolean> {
    const before: number = this.sshHosts.length;
    this.sshHosts = this.sshHosts.filter((h: SshHostItem) => h.id !== id);
    const removed: boolean = this.sshHosts.length < before;
    if (removed) {
      this.workspaces = this.workspaces.filter((w: WorkspaceItem) => w.hostId !== id);
      this.emitHostChanged();
    }
    return removed;
  }

  async testSshHost(request: SaveSshHostRequest): Promise<SshHostTestResult> {
    if (request.host.trim().length === 0) {
      throw new RemoteApiError({
        message: '测试 SSH 主机需要提供主机地址',
        httpStatus: 400,
        bizCode: RemoteErrorCode.VALIDATION_FAILED
      });
    }
    const unreachable: boolean = request.host.indexOf('unreachable') >= 0 ||
      request.host.indexOf('0.0.0.0') >= 0;
    if (unreachable) {
      return {
        connected: false,
        connectError: '演示环境：目标地址不可达',
        connectFailure: 'ssh: connect to host port 22: No route to host'
      };
    }
    return { connected: true, remoteVersion: '2.7.2' };
  }

  async connectSshHost(id: string): Promise<SshHostItem> {
    const host: SshHostItem | undefined = this.sshHosts.find((h: SshHostItem) => h.id === id);
    if (host === undefined) {
      throw new RemoteApiError({
        message: `SSH 主机 ${id} 不存在`,
        httpStatus: 404,
        bizCode: RemoteErrorCode.HOST_NOT_FOUND
      });
    }
    if (!host.enabled) {
      throw new RemoteApiError({
        message: `SSH 主机 ${host.name} 已停用，请先启用后再连接`,
        httpStatus: 409,
        bizCode: RemoteErrorCode.HOST_NOT_READY
      });
    }
    if (host.host.indexOf('0.0.0.0') >= 0) {
      host.status = 'disconnected';
      host.connectError = '演示环境：目标地址不可达';
      throw new RemoteApiError({
        message: host.connectError,
        httpStatus: 503,
        bizCode: RemoteErrorCode.HOST_NOT_READY,
        recoverable: true
      });
    }
    host.status = 'ready';
    host.connectError = '';
    host.connectFailure = '';
    host.remoteVersion = host.remoteVersion.length > 0 ? host.remoteVersion : '2.7.2';
    this.emitHostChanged();
    return host;
  }

  async copyProvidersToSshHost(_id: string): Promise<string[]> {
    return ['kimi'];
  }
}
