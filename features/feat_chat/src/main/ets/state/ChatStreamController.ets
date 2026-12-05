import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AgentRuntimeState,
  AgentTurnsPage,
  ApprovalRequestPayload,
  ApprovalRiskLevel,
  ConversationTurnState,
  DataSourceProvider,
  extractSubagentTasksFromTurns,
  getWorkspaceFocusStore,
  InteractionState,
  IRemoteDataSource,
  mergeSessionTaskLists,
  PromptQueueItem,
  QuestionRequestPayload,
  RealtimeChannelReadiness,
  RealtimeChannelState,
  RemoteApiError,
  RemoteErrorCode,
  RemoteSessionSubscription,
  RemoteSourceSnapshot,
  SessionPromptsSnapshot,
  SteerPromptsResult,
  TaskState,
  TodoItemState,
  ToolCallStage,
  TurnItemState,
  TurnStepInfo,
  UndoTurnResult,
  WorkspaceFocusStore,
  WsAgentFrame,
  WsContextFrame,
  WsEventListener,
  WsGoalFrame,
  WsInteractionFrame,
  WsItemDeltaFrame,
  WsItemFrame,
  WsItemRemovedFrame,
  WsItemUpdatedFrame,
  WsNoticeFrame,
  WsServerFrame,
  WsTaskFrame,
  WsTaskListFrame,
  WsTaskOutputFrame,
  WsTodoFrame,
  WsTurnFrame,
  WsTurnUpdatedFrame,
  WsTurnsFrame,
  WsTurnsFailedFrame,
  WsTurnMetadataSnapshot,
  WsToolCallItemPatch,
  WsTurnsRemovedFrame
} from '@kimi/core_network';
import {
  ChatRowModel,
  ChatSubagentSummary,
  TransitionOwnerTracker,
  buildChatSubagentSummaries,
  buildRows,
  chatRowKey,
  mapItemKind,
  patchTurnInRows
} from '../models/ChatRowModels';
import {
  ComposerChip,
  describeChatChannelReadiness,
  isVisibleRemotePrompt,
  matchesChatSourceHost
} from '../models/ChatComposerModels';
import { ChatQueueDriver, sendBoundLocalPrompt } from './ChatQueueDriver';
import { ChatScrollSnapshot, ChatSessionCache, ChatSessionSnapshot } from './ChatSessionCache';
import { getComposerSessionDraftStore } from './ComposerSessionDraftStore';
import {
  LocalPromptDraft,
  LocalSessionPromptQueue,
  QueueStripItem,
  buildQueueStripItems,
  canonicalChatTurnId,
  chatAccountKey,
  chatTargetKey,
  localPromptQueues
} from './LocalPromptQueueStore';

const STREAM_BATCH_INTERVAL_MS: number = 16;
const MAX_TASK_OUTPUT_CHARS: number = 8000;
const HISTORY_PAGE_SIZE: number = 10;
// The host replays its subscribe snapshot asynchronously; a cold Live start can read the runtime
// cache before `agent` / `context` / `goal` / `todo` land. A short bounded re-read closes that gap.
const RUNTIME_SNAPSHOT_RETRY_DELAY_MS: number = 160;
const RUNTIME_SNAPSHOT_MAX_RETRY: number = 2;
const QUEUE_IDLE_FALLBACK_DELAY_MS: number = 800;
const REFRESH_RETRY_DELAY_MS: number = 300;
const CHAT_LOG_DOMAIN: number = 0x0000;
const CHAT_LOG_TAG: string = 'KimiChatSync';

function delayMs(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

export type ChatLoadState = 'idle' | 'loading' | 'ready' | 'failed';
export type ChatUndoResult = 'removed' | 'not_allowed' | 'history_changed' | 'failed';

export function resolveApprovalRisk(interaction: InteractionState): ApprovalRiskLevel {
  const payload: ApprovalRequestPayload | undefined = interaction.approvalRequest;
  if (payload === undefined || (payload.toolName.trim().length === 0 && payload.action.trim().length === 0)) {
    return 'high_risk';
  }
  if (payload.toolName === 'ExitPlanMode') {
    return 'plan_review';
  }
  const raw: string = payload.toolInputDisplayRawJson ?? '';
  if (raw.indexOf('"risk":"high"') >= 0 || raw.indexOf('"risk": "high"') >= 0) {
    return 'high_risk';
  }
  const action: string = payload.action.toLowerCase();
  if (action.indexOf('rm -rf') >= 0 || action.indexOf('git reset --hard') >= 0 ||
    action.indexOf('drop table') >= 0 || action.indexOf('--force') >= 0) {
    return 'high_risk';
  }
  return 'normal';
}

type FrameDispatch = (frame: WsServerFrame, sourceHostId?: string) => void;
type HistorySyncResult = 'ok' | 'stale' | 'retryable';

class DeltaEntry {
  rowKey: string = '';
  field: string = '';
  text: string = '';
}

interface ChatStreamSessionSnapshot extends ChatSessionSnapshot {
  historyCursor?: number;
  historyBridgeFloor?: number;
  removedTurnIds: string[];
}

function historyPageStart(turns: ConversationTurnState[]): number | undefined {
  let start: number | undefined = undefined;
  for (const turn of turns) {
    if (turn.turnId.length > 0 && Number.isFinite(turn.ordinal) && (start === undefined || turn.ordinal < start)) {
      start = turn.ordinal;
    }
  }
  return start;
}

function maxTurnOrdinal(turns: ConversationTurnState[]): number {
  let max: number = -1;
  for (const turn of turns) {
    if (Number.isFinite(turn.ordinal) && turn.ordinal > max) {
      max = turn.ordinal;
    }
  }
  return max;
}

function hasTimestamp(value: string): boolean {
  return Number.isFinite(Date.parse(value));
}

// Content fields a card renders directly. `item.updated` and `item.ended` can be the only frames an
// otherwise-silent tool sends, so a real change here has to count as stream activity even without an
// `item.delta` to bump the batch tick.
class RowContentSnapshot {
  text: string = '';
  input: string = '';
  output: string = '';
  displayRaw: string = '';
  displayKind: string = '';
  error: string = '';
  note: string = '';
  imageCount: number = 0;
}

function snapshotRowContent(row: ChatRowModel): RowContentSnapshot {
  const snapshot: RowContentSnapshot = new RowContentSnapshot();
  snapshot.text = row.text;
  snapshot.input = row.toolInput;
  snapshot.output = row.toolOutput;
  snapshot.displayRaw = row.displayRawJson;
  snapshot.displayKind = row.itemDisplayKind;
  snapshot.error = row.toolError;
  snapshot.note = row.toolNote;
  snapshot.imageCount = row.contextImages.length;
  return snapshot;
}

function rowContentChanged(row: ChatRowModel, before: RowContentSnapshot): boolean {
  return before.text !== row.text || before.input !== row.toolInput ||
    before.output !== row.toolOutput || before.displayRaw !== row.displayRawJson ||
    before.displayKind !== row.itemDisplayKind ||
    before.error !== row.toolError || before.note !== row.toolNote ||
    before.imageCount !== row.contextImages.length;
}

function appendClamped(previous: string, delta: string, limit: number): string {
  const merged: string = `${previous}${delta}`;
  return merged.length > limit ? merged.substring(merged.length - limit) : merged;
}

class SessionFrameListener implements WsEventListener {
  private dispatch: FrameDispatch;
  private ready: (generation: number, reconnected: boolean, sourceHostId?: string) => void;

  constructor(dispatch: FrameDispatch, ready: (generation: number, reconnected: boolean, sourceHostId?: string) => void) {
    this.dispatch = dispatch;
    this.ready = ready;
  }

  onFrame(frame: WsServerFrame, sourceHostId?: string): void {
    this.dispatch(frame, sourceHostId);
  }

  onConnectionReady(generation: number, reconnected: boolean, sourceHostId?: string): void {
    this.ready(generation, reconnected, sourceHostId);
  }
}

@ObservedV2
export class ChatStreamController {
  @Trace rows: ChatRowModel[] = [];
  @Trace runtime: AgentRuntimeState = new AgentRuntimeState();
  @Trace pendingApprovals: InteractionState[] = [];
  @Trace pendingQuestions: InteractionState[] = [];
  @Trace pendingUnsupportedInteractions: InteractionState[] = [];
  @Trace lastCompletedTurnSeq: number = 0;
  @Trace lastCompletedTurnNumber: number = -1;
  @Trace subagents: ChatSubagentSummary[] = [];
  @Trace queuedPrompts: PromptQueueItem[] = [];
  @Trace localQueue: LocalSessionPromptQueue = new LocalSessionPromptQueue();
  @Trace remoteSendingId: string = '';
  @Trace remoteQueueNotice: string = '';
  @Trace loadState: ChatLoadState = 'idle';
  @Trace isRefreshing: boolean = false;
  @Trace errorText: string = '';
  @Trace streamTick: number = 0;
  @Trace hasMoreHistory: boolean = false;
  @Trace loadingEarlier: boolean = false;
  @Trace earlierError: string = '';
  @Trace attachmentRevision: number = 0;
  @Trace interactionSnapshotRevision: number = 0;
  @Trace interactionUpdateRevision: number = 0;
  @Trace historySyncNotice: string = '';
  @Trace historyReconcileRevision: number = 0;
  @Trace channelReadinessState: RealtimeChannelState = 'ready';
  @Trace channelCanWrite: boolean = true;
  @Trace channelBlockReason: string = '';
  @Trace private bindingKey: string = '';

  private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  private dataSource: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
  private source?: RemoteSourceSnapshot;
  private cacheSource?: IRemoteDataSource;
  private cacheSourceKey: string = '';
  private cacheTargetKey: string = '';
  private readonly sessionCache: ChatSessionCache = new ChatSessionCache();
  private uiConsumers: number = 0;
  private activeUiConsumerId: number = 0;
  private nextUiConsumerSeq: number = 0;
  private subscription?: RemoteSessionSubscription;
  private subscriptionPending?: Promise<void>;
  private refreshPending?: Promise<void>;
  private earlierPending?: Promise<boolean>;
  private historyBridgePending?: Promise<HistorySyncResult>;
  private historyCursor?: number;
  private historyBridgeFloor?: number;
  private connectionGeneration: number = -1;
  private reconnectPending: boolean = false;
  private turnsSnapshotRevision: number = 0;
  private turnChangeRevision: number = 0;
  private turnChanges: Map<string, number> = new Map<string, number>();
  private turns: ConversationTurnState[] = [];
  private rowIndex: Map<string, ChatRowModel> = new Map<string, ChatRowModel>();
  private readonly transitionOwners: TransitionOwnerTracker = new TransitionOwnerTracker();
  private deltaBuffer: Map<string, DeltaEntry> = new Map<string, DeltaEntry>();
  private batchTimer: number = -1;
  private autoSendTimer: number = -1;
  private idleFallbackTimer: number = -1;
  private refreshRetryTimer: number = -1;
  private queueRuntimeIdle: boolean = false;
  private queueIdleConfirmed: boolean = false;
  private queueRequestSeq: number = 0;
  private queueConnectionReady: boolean = true;
  private queueHistoryReady: boolean = false;
  private queueTurnRead?: Promise<void>;
  private readonly backgroundQueues: Map<string, ChatQueueDriver> = new Map<string, ChatQueueDriver>();
  private activeSessionId: string = '';
  private disposed: boolean = false;
  private loadSeq: number = 0;
  private earlierSeq: number = 0;
  // Interaction and queue writes come from REST batches, WS frames and local commands. A batch that
  // started before one of those writes must not put its older snapshot back on screen, so each slice
  // carries a revision that is sampled before the read and compared before the write.
  private interactionsRevision: number = 0;
  private queueRevision: number = 0;
  private lastCompletedTurnId: string = '';
  // Turns the host already removed with `turns.removed`. A REST page requested before that frame can
  // still carry them, and re-inserting a withdrawn turn would resurrect rows the user just removed.
  private removedTurnIds: Set<string> = new Set<string>();
  private endedInteractionIds: Set<string> = new Set<string>();
  private interactionChanges: Map<string, number> = new Map<string, number>();
  private interactionReadSeq: number = 0;
  private subagentReadSeq: number = 0;

  private listener: WsEventListener = new SessionFrameListener((frame: WsServerFrame, sourceHostId?: string) => {
    this.handleFrame(frame, sourceHostId);
  }, (generation: number, reconnected: boolean, sourceHostId?: string) => {
    this.handleConnectionReady(generation, reconnected, sourceHostId);
  });

  get isStreaming(): boolean {
    return this.runtime.status === 'running' || this.hasRunningTurns();
  }

  get hasQueuedPrompts(): boolean {
    return this.localQueue.hasPending() || this.queuedPrompts.length > 0;
  }

  get contextPercent(): number {
    if (this.runtime.maxContextTokens <= 0) {
      return 0;
    }
    const ratio: number = this.runtime.contextTokens / this.runtime.maxContextTokens;
    const bounded: number = ratio > 1 ? 1 : ratio;
    return Math.round(bounded * 100);
  }

  private sessionKey(source: RemoteSourceSnapshot): string {
    return JSON.stringify([chatTargetKey(source, this.focus.activeLocalOrigin), this.focus.lastScenarioEventSeq, source.sessionId]);
  }

  private hostId(): string {
    return this.source?.hostId ?? '';
  }

  isAttachedTo(sessionId: string): boolean {
    const source: RemoteSourceSnapshot | undefined = this.source;
    return sessionId.length > 0 && source !== undefined && source.sessionId === sessionId &&
      source.hostId === this.focus.activeHostId && this.bindingKey === this.sessionKey(source) && DataSourceProvider.isRemoteSourceCurrent(source);
  }

  isCurrentAttachment(revision: number): boolean {
    return revision === this.attachmentRevision && this.isAttachedTo(this.activeSessionId);
  }

  acquireUiConsumer(): number {
    this.uiConsumers += 1;
    this.nextUiConsumerSeq += 1;
    this.activeUiConsumerId = this.nextUiConsumerSeq;
    return this.activeUiConsumerId;
  }

  isActiveUiConsumer(consumerId: number): boolean {
    return consumerId > 0 && consumerId === this.activeUiConsumerId;
  }

  releaseUiConsumer(consumerId?: number): void {
    // Chat stays attached while the square outer screen is visible without a chat stage.
    this.uiConsumers = Math.max(0, this.uiConsumers - 1);
    if (consumerId !== undefined && consumerId === this.activeUiConsumerId) {
      this.activeUiConsumerId = 0;
    }
  }

  saveUiScrollState(
    atBottom: boolean,
    visibleStartIndex: number,
    unseenNewContent: boolean,
    anchorRowKey: string = '',
    anchorOffsetRatio: number = 0,
    sessionId?: string
  ): void {
    if (sessionId !== undefined && sessionId !== this.activeSessionId) {
      return;
    }
    if (this.activeSessionId.length > 0) {
      this.sessionCache.saveScrollState(this.cacheTargetKey, this.activeSessionId, {
        atBottom: atBottom,
        visibleStartIndex: visibleStartIndex,
        unseenNewContent: unseenNewContent,
        anchorRowKey: anchorRowKey,
        anchorOffsetRatio: anchorOffsetRatio,
        savedAtMs: Date.now()
      });
    }
  }

  readSavedUiScrollState(sessionId?: string): ChatScrollSnapshot | undefined {
    if (sessionId !== undefined && sessionId !== this.activeSessionId) {
      return undefined;
    }
    return this.sessionCache.getScrollState(this.cacheTargetKey, this.activeSessionId);
  }

  readUiScrollState(): ChatScrollSnapshot {
    return this.readSavedUiScrollState() ?? {
      atBottom: true,
      visibleStartIndex: 0,
      unseenNewContent: false,
      anchorRowKey: '',
      anchorOffsetRatio: 0,
      savedAtMs: 0
    };
  }

  syncSourceScope(source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource()): void {
    const origin: string = this.focus.activeLocalOrigin;
    const signedOut: boolean = this.focus.remoteAccessState === 'signed_out';
    const key: string = JSON.stringify([chatAccountKey(source), origin, signedOut, this.focus.lastScenarioEventSeq]);
    if (this.cacheSource !== undefined && (this.cacheSource !== source.source || this.cacheSourceKey !== key)) {
      this.resetForSourceChange();
    }
    this.cacheSource = source.source;
    this.cacheSourceKey = key;
    localPromptQueues.setScope(source, source.sessionId.length > 0 && !signedOut);
    this.backgroundQueues.forEach((driver: ChatQueueDriver, binding: string): void => {
      if (!this.isQueueTargetCurrent(driver.source, binding)) {
        driver.dispose();
      }
    });
  }

  private isQueueTargetCurrent(source: RemoteSourceSnapshot, binding: string): boolean {
    return this.focus.remoteAccessState !== 'signed_out' && this.focus.activeHostId === source.hostId &&
      this.sessionKey(source) === binding && DataSourceProvider.isRemoteSourceCurrent(source, false);
  }

  resetForSourceChange(): void {
    this.sessionCache.clearAll();
    getComposerSessionDraftStore().clearAll();
    this.cacheSource = undefined;
    this.cacheSourceKey = '';
    this.backgroundQueues.forEach((driver: ChatQueueDriver): void => driver.dispose());
    if (this.activeSessionId.length > 0) {
      this.detach();
    }
  }

  async attach(sessionId: string): Promise<void> {
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, this.focus.activeHostId);
    this.syncSourceScope(source);
    if (this.isAttachedTo(sessionId) && (this.loadState === 'ready' || this.loadState === 'loading')) {
      this.ensureListener();
      return;
    }
    if (sessionId.length === 0 && this.activeSessionId.length === 0) {
      return;
    }
    this.saveSessionSnapshot();
    this.releaseSessionBinding(sessionId.length > 0 && sessionId !== this.activeSessionId);
    if (sessionId.length === 0) {
      this.applySessionSnapshot();
      return;
    }
    this.disposed = false;
    this.source = source;
    this.dataSource = source.source;
    this.activeSessionId = sessionId;
    this.bindingKey = this.sessionKey(source);
    this.cacheTargetKey = chatTargetKey(source, this.focus.activeLocalOrigin);
    this.subscription = this.backgroundQueues.get(this.bindingKey)?.stop();
    this.localQueue = localPromptQueues.forSession(this.cacheTargetKey, sessionId);
    const cached: ChatSessionSnapshot | undefined = this.sessionCache.get(this.cacheTargetKey, sessionId);
    this.applySessionSnapshot(cached);
    this.refreshChannelReadiness();
    this.ensureListener();
    if (cached !== undefined) {
      void this.refreshInPlace('attach-cached');
      return;
    }
    this.loadState = 'loading';
    const seq: number = this.loadSeq;
    const history: Promise<HistorySyncResult> = this.readSessionCore(sessionId, seq);
    void this.retainSubscription();
    this.startRuntimeRefresh(sessionId, seq);
    try {
      if (await history === 'ok' && !this.isStale(seq)) {
        this.loadState = 'ready';
      }
    } catch (_err) {
      if (!this.isStale(seq) && this.loadState === 'loading') {
        this.loadState = 'failed';
        this.errorText = '无法加载会话数据，请唤醒电脑后重试。';
      }
    } finally {
      if (!this.isStale(seq)) {
        this.refreshAfterReconnect();
      }
    }
  }

  private saveSessionSnapshot(): void {
    if (this.activeSessionId.length === 0 || (this.turns.length === 0 && this.loadState !== 'ready')) {
      return;
    }
    this.flushDeltas();
    const snapshot: ChatStreamSessionSnapshot = {
      turns: this.turns.slice(),
      rows: this.rows.slice(),
      hasMoreHistory: this.hasMoreHistory,
      runtime: this.runtime,
      pendingApprovals: this.pendingApprovals,
      pendingQuestions: this.pendingQuestions,
      pendingUnsupportedInteractions: this.pendingUnsupportedInteractions,
      historyReconcileRevision: this.historyReconcileRevision,
      cachedAtMs: Date.now(),
      historyCursor: this.historyCursor,
      historyBridgeFloor: this.historyBridgeFloor,
      removedTurnIds: Array.from(this.removedTurnIds)
    };
    this.sessionCache.set(this.cacheTargetKey, this.activeSessionId, snapshot);
  }

  private applySessionSnapshot(snapshot?: ChatSessionSnapshot): void {
    this.turns = snapshot !== undefined ? snapshot.turns.slice() : [];
    this.rows = snapshot !== undefined ? snapshot.rows.slice() : [];
    this.indexRows(this.rows);
    if (this.turns.length > 0) {
      this.rebuildRows();
    }
    this.hasMoreHistory = snapshot?.hasMoreHistory ?? false;
    const history: ChatStreamSessionSnapshot | undefined = snapshot as ChatStreamSessionSnapshot | undefined;
    this.historyCursor = history?.historyCursor ?? historyPageStart(this.turns);
    this.historyBridgeFloor = history?.historyBridgeFloor;
    this.removedTurnIds = new Set<string>(history?.removedTurnIds ?? []);
    this.historyReconcileRevision = snapshot?.historyReconcileRevision ?? 0;
    this.runtime = snapshot?.runtime ?? new AgentRuntimeState();
    this.queueRuntimeIdle = snapshot !== undefined && this.runtime.status === 'idle';
    const cachedApprovals: InteractionState[] = [];
    const cachedQuestions: InteractionState[] = [];
    const cachedUnsupported: InteractionState[] = [];
    const rawApprovals: InteractionState[] = snapshot?.pendingApprovals ?? [];
    for (let i = 0; i < rawApprovals.length; i++) {
      const item: InteractionState = rawApprovals[i];
      if (item.kind === 'approval' && item.isSupported) {
        cachedApprovals.push(item);
      } else {
        cachedUnsupported.push(item);
      }
    }
    const rawQuestions: InteractionState[] = snapshot?.pendingQuestions ?? [];
    for (let i = 0; i < rawQuestions.length; i++) {
      const item: InteractionState = rawQuestions[i];
      if (item.kind === 'question' && item.isSupported) {
        cachedQuestions.push(item);
      } else {
        cachedUnsupported.push(item);
      }
    }
    const rawUnsupported: InteractionState[] = snapshot?.pendingUnsupportedInteractions ?? [];
    for (let i = 0; i < rawUnsupported.length; i++) {
      cachedUnsupported.push(rawUnsupported[i]);
    }
    for (let i = 0; i < cachedUnsupported.length; i++) {
      this.focus.setUnsupportedInteraction(cachedUnsupported[i].interactionId);
    }
    this.pendingApprovals = cachedApprovals;
    this.pendingQuestions = cachedQuestions;
    this.pendingUnsupportedInteractions = cachedUnsupported;
    const latest: ConversationTurnState | undefined = this.latestAgentTurn(this.turns);
    this.lastCompletedTurnId = latest !== undefined && latest.status === 'ended' ? latest.turnId : '';
    this.lastCompletedTurnNumber = latest !== undefined && latest.turnNumber !== undefined ? latest.turnNumber : -1;
    this.syncFocusApproval();
    this.syncFocusQuestion();
    this.focus.liveStreamActive = this.isStreaming;
    this.loadState = snapshot !== undefined ? 'ready' : 'idle';
  }

  private isStale(seq: number): boolean {
    return this.disposed || seq !== this.loadSeq || !this.isAttachedTo(this.activeSessionId);
  }

  private async retainSubscription(): Promise<void> {
    const source: RemoteSourceSnapshot | undefined = this.source;
    if (source === undefined || this.subscription !== undefined) {
      return;
    }
    if (this.subscriptionPending !== undefined) {
      await this.subscriptionPending;
      return;
    }
    const pending: Promise<void> = this.openSubscription(source);
    this.subscriptionPending = pending;
    await pending;
    if (this.subscriptionPending === pending) {
      this.subscriptionPending = undefined;
    }
  }

  private async openSubscription(source: RemoteSourceSnapshot): Promise<void> {
    try {
      const subscription: RemoteSessionSubscription = await DataSourceProvider.retainSessionSubscription(source);
      if (this.source === source && this.isAttachedTo(source.sessionId)) {
        this.subscription = subscription;
      } else {
        const driver: ChatQueueDriver | undefined = this.backgroundQueues.get(this.sessionKey(source));
        if (driver?.source === source) {
          driver.adoptSubscription(subscription);
        } else {
          void subscription.release().catch(() => {});
        }
      }
    } catch (_err) {
      const driver: ChatQueueDriver | undefined = this.backgroundQueues.get(this.sessionKey(source));
      if (driver?.source === source) {
        driver.adoptSubscription();
      }
    }
  }

  refreshChannelReadiness(): void {
    const source: RemoteSourceSnapshot | undefined = this.source;
    const deviceId: string = source !== undefined ? source.deviceId : this.focus.activeDeviceId;
    const hostId: string = source !== undefined ? source.hostId : this.focus.activeHostId;
    if (deviceId.length === 0) {
      this.channelReadinessState = 'ready';
      this.channelCanWrite = true;
      this.channelBlockReason = '';
      return;
    }
    const ds: IRemoteDataSource = source !== undefined ? source.source : this.dataSource;
    const readiness: RealtimeChannelReadiness = ds.getRealtimeChannelReadiness(deviceId, hostId);
    const wasWritable: boolean = this.channelCanWrite;
    this.channelReadinessState = readiness.state;
    this.channelCanWrite = readiness.canWrite;
    this.channelBlockReason = describeChatChannelReadiness(readiness);
    this.queueConnectionReady = readiness.canWrite;
    if (!wasWritable && readiness.canWrite) {
      this.scheduleAutoSend();
    }
  }

  private ensureListener(): void {
    if (this.disposed || this.source === undefined) {
      return;
    }
    this.dataSource.addWsListener(this.listener);
  }

  private clearRefreshRetryTimer(): void {
    if (this.refreshRetryTimer >= 0) {
      clearTimeout(this.refreshRetryTimer);
      this.refreshRetryTimer = -1;
    }
  }

  private logSync(outcome: string, sessionId: string, pageTurns: number, snapshotAt: number): void {
    hilog.info(CHAT_LOG_DOMAIN, CHAT_LOG_TAG,
      'sync=%{public}s session=%{public}s page=%{public}d turns=%{public}d rows=%{public}d snap=%{public}d/%{public}d',
      outcome, sessionId, pageTurns, this.turns.length, this.rows.length, snapshotAt, this.turnsSnapshotRevision);
  }

  private handleConnectionReady(generation: number, reconnected: boolean, sourceHostId?: string): void {
    if (!this.isAttachedTo(this.activeSessionId) || !matchesChatSourceHost(sourceHostId, this.hostId()) ||
      generation <= this.connectionGeneration) {
      return;
    }
    this.ensureListener();
    this.connectionGeneration = generation;
    this.refreshChannelReadiness();
    if (!reconnected) {
      return;
    }
    this.invalidateQueueConfirmation();
    if (this.loadState === 'loading') {
      this.reconnectPending = true;
      return;
    }
    void this.refreshInPlace('reconnect');
  }

  private refreshAfterReconnect(): void {
    if (this.reconnectPending) {
      this.reconnectPending = false;
      void this.refreshInPlace();
    }
  }

  suspendQueueDispatch(): void {
    this.queueConnectionReady = this.source?.mode === 'mock_demo';
    this.invalidateQueueConfirmation();
  }

  private invalidateQueueConfirmation(): void {
    this.queueIdleConfirmed = false;
    this.queueRevision += 1;
  }

  // History gates the first paint; the pending interactions and the queue are optional decoration and
  // commit on their own as soon as they answer. A hanging approval or queue read therefore keeps
  // already-loaded turns off screen for nobody, and each slice carries the revision sampled before it
  // started so a WS update that landed meanwhile wins.
  private async readSessionCore(sessionId: string, seq: number): Promise<HistorySyncResult> {
    const interactionsAt: number = this.interactionsRevision;
    const snapshotAt: number = this.turnsSnapshotRevision;
    const turnChangesAt: number = this.turnChangeRevision;
    void this.commitInteractionsWhenReady(sessionId, seq, interactionsAt);
    void this.syncQueue();
    const page: AgentTurnsPage = await this.dataSource.listAgentTurns(sessionId, 'main', undefined,
      HISTORY_PAGE_SIZE, this.hostId());
    if (this.isStale(seq)) {
      this.logSync('stale', sessionId, page.turns.length, snapshotAt);
      return 'stale';
    }
    this.flushDeltas();
    if (snapshotAt === this.turnsSnapshotRevision) {
      this.applyLatestTurns(page.turns, page.hasMore, turnChangesAt);
      this.rebuildRows();
      this.historyReconcileRevision += 1;
      this.logSync('applied', sessionId, page.turns.length, snapshotAt);
    } else {
      const start: number | undefined = historyPageStart(page.turns);
      const cursor: number | undefined = this.historyCursor;
      const olderSlice: boolean = page.hasMore && this.hasMoreHistory && this.historyBridgeFloor === undefined &&
        cursor !== undefined && start !== undefined && start < cursor;
      if (olderSlice) {
        this.extendHistoryFromLateSnapshot(page);
        this.logSync('late-extended', sessionId, page.turns.length, snapshotAt);
      } else {
        this.mergeLateLatestTurns(page.turns, page.hasMore, turnChangesAt);
        this.rebuildRows();
        this.historyReconcileRevision += 1;
        this.logSync('late-merged', sessionId, page.turns.length, snapshotAt);
      }
    }
    this.queueHistoryReady = true;
    void this.refreshSubagents();
    this.scheduleAutoSend();
    return await this.bridgeHistory();
  }

  private async refreshSubagents(): Promise<void> {
    const source: RemoteSourceSnapshot | undefined = this.source;
    const seq: number = this.loadSeq;
    const readSeq: number = ++this.subagentReadSeq;
    if (source === undefined || source.sessionId.length === 0 || this.isStale(seq)) {
      return;
    }
    let remoteTasks: TaskState[] = [];
    try {
      remoteTasks = await source.source.listSessionTasks(source.sessionId, 'main', source.hostId);
    } catch (_err) {
      remoteTasks = [];
    }
    if (this.isStale(seq) || readSeq !== this.subagentReadSeq) {
      return;
    }
    const turnTasks: TaskState[] = extractSubagentTasksFromTurns(source.sessionId, this.turns);
    const merged: TaskState[] = mergeSessionTaskLists(remoteTasks, turnTasks);
    this.applySubagentTasks(merged);
  }

  private applySubagentTasks(tasks: TaskState[]): void {
    const next: ChatSubagentSummary[] = buildChatSubagentSummaries(tasks, this.subagents);
    this.subagents = next;
    let running: number = 0;
    for (let i: number = 0; i < next.length; i++) {
      if (next[i].isRunning) {
        running += 1;
      }
    }
    const primary: ChatSubagentSummary | undefined = next.length > 0 ? next[0] : undefined;
    this.focus.setSessionSubagentSummary(
      next.length,
      running,
      primary?.agentId ?? '',
      primary?.title ?? ''
    );
  }

  refreshPendingInteractions(source: RemoteSourceSnapshot | undefined = this.source): Promise<void> {
    if (source === undefined || !this.isAttachedTo(source.sessionId) || source.hostId !== this.hostId() ||
      !DataSourceProvider.isRemoteSourceCurrent(source)) {
      return Promise.resolve();
    }
    return this.commitInteractionsWhenReady(source.sessionId, this.loadSeq, this.interactionsRevision);
  }

  private async commitInteractionsWhenReady(sessionId: string, seq: number, revisionAt: number): Promise<void> {
    const readSeq: number = ++this.interactionReadSeq;
    try {
      const interactions: InteractionState[] = await this.dataSource.listPendingInteractions(sessionId, this.hostId());
      if (this.isStale(seq) || readSeq !== this.interactionReadSeq) {
        return;
      }
      const recent: InteractionState[] = this.pendingApprovals
        .concat(this.pendingQuestions, this.pendingUnsupportedInteractions)
        .filter((item: InteractionState) => (this.interactionChanges.get(item.interactionId) ?? 0) > revisionAt);
      const stable: InteractionState[] = interactions.filter((item: InteractionState) =>
        (this.interactionChanges.get(item.interactionId) ?? 0) <= revisionAt);
      this.applyInteractions(stable.concat(recent));
      this.interactionSnapshotRevision += 1;
    } catch (_err) {
      // Secondary read: the WS frames and the current approval dock stay authoritative.
    }
  }

  // The runtime snapshot only decorates the header (model, context, goal, todos), so it must not hold
  // the first painted frame hostage: read it alongside the history batch and retry an empty read in
  // the background while the already-loaded rows stay interactive.
  private startRuntimeRefresh(sessionId: string, seq: number): void {
    void this.refreshRuntimeSnapshot(sessionId, seq, 0);
  }

  private async refreshRuntimeSnapshot(sessionId: string, seq: number, attempt: number): Promise<void> {
    try {
      const snapshot: AgentRuntimeState = await this.dataSource.getAgentRuntimeSnapshot(sessionId, 'main', this.hostId());
      if (this.isStale(seq)) {
        return;
      }
      if (!this.runtimeLooksEmpty(snapshot) || attempt >= RUNTIME_SNAPSHOT_MAX_RETRY) {
        this.applyRuntimeSnapshotIfRicher(snapshot);
        return;
      }
      await delayMs(RUNTIME_SNAPSHOT_RETRY_DELAY_MS);
      if (this.isStale(seq)) {
        return;
      }
      await this.refreshRuntimeSnapshot(sessionId, seq, attempt + 1);
    } catch (_err) {
      // Runtime chrome keeps whatever the WS frames already delivered.
    }
  }

  private applyRuntimeSnapshotIfRicher(snapshot: AgentRuntimeState): void {
    // A retry that still reads empty must not roll back values the stream has delivered since.
    if (this.runtimeLooksEmpty(snapshot) && !this.runtimeLooksEmpty(this.runtime)) {
      return;
    }
    this.applyRuntimeSnapshot(snapshot);
  }

  private runtimeLooksEmpty(state: AgentRuntimeState): boolean {
    return state.model.length === 0 && state.status === 'idle' && state.contextTokens <= 0 &&
      state.maxContextTokens <= 0 && state.todos.length === 0 && state.goal === undefined;
  }

  private applyLatestTurns(turns: ConversationTurnState[], hasMore: boolean, turnChangesAt: number): void {
    const start: number | undefined = historyPageStart(turns);
    if (start === undefined && hasMore) {
      return;
    }
    const previousCursor: number | undefined = this.historyCursor;
    const existing: Map<string, ConversationTurnState> = this.turnsById();
    const overlap: boolean = previousCursor !== undefined && turns.some((turn: ConversationTurnState): boolean => {
      const old: ConversationTurnState | undefined = existing.get(canonicalChatTurnId(turn.turnId));
      return old !== undefined && old.ordinal >= previousCursor;
    });
    const incoming: ConversationTurnState[] = this.mergeHistoryPage(turns, hasMore ? start : undefined,
      undefined, turnChangesAt, true);
    if (start === undefined || !hasMore) {
      this.historyCursor = start;
      this.historyBridgeFloor = undefined;
      this.hasMoreHistory = false;
    } else if (overlap && previousCursor !== undefined && start >= previousCursor) {
      // The latest page overlaps the already reconciled range, whose older boundary still owns hasMore.
    } else {
      const cachedFloor: number | undefined = historyPageStart(this.turns);
      this.historyCursor = start;
      this.historyBridgeFloor = cachedFloor !== undefined && cachedFloor < start ? cachedFloor : undefined;
      this.hasMoreHistory = true;
    }
    if (this.localQueue.hasPending()) {
      this.localQueue.observeHistory(incoming);
    } else {
      for (const turn of incoming) {
        this.localQueue.acknowledgeTurn(turn);
      }
    }
    const latest: ConversationTurnState | undefined = this.latestAgentTurn(this.turns);
    if (latest?.status !== 'running') {
      if (this.lastCompletedTurnId.length === 0 && latest?.status === 'ended') {
        this.lastCompletedTurnId = latest.turnId;
        this.lastCompletedTurnNumber = latest.turnNumber ?? -1;
      }
      this.settleStreamingState();
    }
  }

  private turnsById(): Map<string, ConversationTurnState> {
    const byId: Map<string, ConversationTurnState> = new Map<string, ConversationTurnState>();
    for (const turn of this.turns) {
      byId.set(canonicalChatTurnId(turn.turnId), turn);
    }
    return byId;
  }

  private mergeLateLatestTurns(turns: ConversationTurnState[], hasMore: boolean, turnChangesAt: number): void {
    const start: number | undefined = historyPageStart(turns);
    if (start === undefined && hasMore) {
      return;
    }
    const incoming: ConversationTurnState[] = this.mergeHistoryPage(turns, undefined, undefined, turnChangesAt, false, true);
    if (this.historyCursor === undefined || (start !== undefined && start < this.historyCursor)) {
      this.historyCursor = start;
    }
    if (!hasMore && this.historyBridgeFloor === undefined) {
      this.hasMoreHistory = false;
    }
    if (this.localQueue.hasPending()) {
      this.localQueue.observeHistory(incoming);
    } else {
      for (const turn of incoming) {
        this.localQueue.acknowledgeTurn(turn);
      }
    }
    const latest: ConversationTurnState | undefined = this.latestAgentTurn(this.turns);
    if (latest?.status !== 'running') {
      if (this.lastCompletedTurnId.length === 0 && latest?.status === 'ended') {
        this.lastCompletedTurnId = latest.turnId;
        this.lastCompletedTurnNumber = latest.turnNumber ?? -1;
      }
      this.settleStreamingState();
    }
  }

  private mergeHistoryPage(turns: ConversationTurnState[], start: number | undefined, before: number | undefined,
    turnChangesAt: number, authoritative: boolean, acceptEndedOverPrior: boolean = false): ConversationTurnState[] {
    const existing: Map<string, ConversationTurnState> = this.turnsById();
    const incoming: Map<string, ConversationTurnState> = new Map<string, ConversationTurnState>();
    for (const source of turns) {
      const id: string = canonicalChatTurnId(source.turnId);
      if (id.length === 0 || this.removedTurnIds.has(id) || incoming.has(id) ||
        (before !== undefined && source.ordinal >= before)) {
        continue;
      }
      const prior: ConversationTurnState | undefined = existing.get(id);
      if (prior !== undefined && (
        (this.turnChanges.get(id) ?? 0) > turnChangesAt ||
        (!authoritative && !(acceptEndedOverPrior && source.status === 'ended' && prior.status !== 'ended')) ||
        (source.status === 'running' && prior.status === 'ended' && prior.outcome !== undefined)
      )) {
        incoming.set(id, prior);
      } else {
        if (prior !== undefined) {
          source.turnId = prior.turnId;
          this.carryStreamedContent(source, prior);
        }
        incoming.set(id, source);
      }
    }
    const merged: ConversationTurnState[] = Array.from(incoming.values());
    existing.forEach((turn: ConversationTurnState, id: string): void => {
      if (incoming.has(id)) {
        return;
      }
      const covered: boolean = (start === undefined || turn.ordinal >= start) &&
        (before === undefined || turn.ordinal < before);
      if (!authoritative || !covered || (this.turnChanges.get(id) ?? 0) > turnChangesAt) {
        merged.push(turn);
      } else {
        this.turnChanges.delete(id);
      }
    });
    merged.sort((left: ConversationTurnState, right: ConversationTurnState) => left.ordinal - right.ordinal);
    this.turns = merged;
    return Array.from(incoming.values());
  }

  private extendHistoryFromLateSnapshot(page: AgentTurnsPage): void {
    const cursor: number | undefined = this.historyCursor;
    const start: number | undefined = historyPageStart(page.turns);
    if (!this.hasMoreHistory || this.historyBridgeFloor !== undefined || cursor === undefined ||
      start === undefined || start >= cursor) {
      return;
    }
    const existing: Map<string, ConversationTurnState> = this.turnsById();
    if (!page.turns.some((turn: ConversationTurnState): boolean =>
      (existing.get(canonicalChatTurnId(turn.turnId))?.ordinal ?? -1) >= cursor)) {
      return;
    }
    this.mergeHistoryPage(page.turns, start, cursor, 0, false);
    this.advanceHistoryCursor(start, page.hasMore);
    this.rebuildRows();
    this.historyReconcileRevision += 1;
  }

  private advanceHistoryCursor(start: number | undefined, hasMore: boolean): void {
    this.historyCursor = start ?? this.historyCursor;
    this.hasMoreHistory = hasMore;
    if (!hasMore || (start !== undefined && this.historyBridgeFloor !== undefined && start <= this.historyBridgeFloor)) {
      this.historyBridgeFloor = undefined;
    }
  }

  private carryStreamedContent(target: ConversationTurnState, previous: ConversationTurnState): void {
    target.turnNumber = target.turnNumber ?? previous.turnNumber;
    target.turnId = previous.turnId;
    const byId: Map<string, TurnItemState> = new Map<string, TurnItemState>();
    for (let i: number = 0; i < previous.items.length; i++) {
      byId.set(previous.items[i].itemId, previous.items[i]);
    }
    const known: Set<string> = new Set<string>();
    for (let i: number = 0; i < target.items.length; i++) {
      const item: TurnItemState = target.items[i];
      known.add(item.itemId);
      const rich: TurnItemState | undefined = byId.get(item.itemId);
      if (rich === undefined) {
        continue;
      }
      // The page is stale for this item: an item this client already saw end keeps its terminal
      // state even though the snapshot still reports it as running.
      if (rich.status === 'ended' && item.status === 'running' &&
        (rich.outcome !== undefined || rich.endedAt.length > 0)) {
        item.status = rich.status;
        item.outcome = rich.outcome;
        item.endedAt = rich.endedAt;
        item.durationMs = rich.durationMs;
        item.error = rich.error;
        item.note = rich.note;
      }
      const row: ChatRowModel | undefined = this.rowIndex.get(chatRowKey(this.activeSessionId, target.turnId, item.itemId));
      if (row?.finalText !== undefined || (item.status === 'ended' && item.textPresent) ||
        (item.status !== 'ended' && rich.text.length > item.text.length)) {
        item.text = row?.finalText ?? (item.status === 'ended' ? item.text : rich.text);
      }
      if (row?.finalOutput !== undefined || (item.status === 'ended' && item.outputPresent) ||
        (item.status !== 'ended' && rich.output.length > item.output.length)) {
        item.output = row?.finalOutput ?? (item.status === 'ended' ? item.output : rich.output);
      }
      if (row?.finalInputText !== undefined || (item.status === 'ended' && item.inputTextPresent) ||
        (item.status !== 'ended' && rich.inputText.length > item.inputText.length)) {
        item.inputText = row?.finalInputText ?? (item.status === 'ended' ? item.inputText : rich.inputText);
      }
      if (item.inputRawJson.length === 0) {
        item.inputRawJson = rich.inputRawJson;
      }
      if (item.displayRawJson.length === 0) {
        item.displayRawJson = rich.displayRawJson;
      }
      if (item.displayKind.length === 0) {
        item.displayKind = rich.displayKind;
      }
      if (item.toolName.length === 0) {
        item.toolName = rich.toolName;
      }
      if (item.stage === undefined) {
        item.stage = rich.stage;
      }
      if (item.planReview === undefined) {
        item.planReview = rich.planReview;
      }
      if (item.taskId.length === 0) {
        item.taskId = rich.taskId;
      }
      if (item.interactionId.length === 0) {
        item.interactionId = rich.interactionId;
      }
    }
    const hasTargetUser: boolean = target.items.some((t: TurnItemState): boolean => t.type === 'user_message');
    const hasTargetReasoning: boolean = target.items.some((t: TurnItemState): boolean => t.type === 'reasoning');
    const hasTargetAssistant: boolean = target.items.some(
      (t: TurnItemState): boolean => t.type === 'assistant_message'
    );
    for (let i: number = 0; i < previous.items.length; i++) {
      const item: TurnItemState = previous.items[i];
      if (!known.has(item.itemId)) {
        if (item.itemId.endsWith(':prompt') && hasTargetUser) {
          continue;
        }
        if (item.itemId.indexOf(':legacy_thinking') >= 0 && hasTargetReasoning) {
          continue;
        }
        if (item.itemId.indexOf(':legacy_assistant') >= 0 && hasTargetAssistant) {
          continue;
        }
        target.items.push(item);
      }
    }
  }

  indexOfRowKey(rowKey: string): number {
    for (let i: number = 0; i < this.rows.length; i++) {
      if (this.rows[i].rowKey === rowKey) {
        return i;
      }
    }
    return -1;
  }

  loadEarlierHistory(beforeApply?: () => void): Promise<boolean> {
    if (this.earlierPending !== undefined) {
      return this.earlierPending;
    }
    const cursor: number | undefined = this.historyCursor;
    if (this.activeSessionId.length === 0 || !this.hasMoreHistory || cursor === undefined) {
      return Promise.resolve(false);
    }
    const pending: Promise<boolean> = this.readEarlierPage(cursor, beforeApply).finally((): void => {
      if (this.earlierPending === pending) {
        this.earlierPending = undefined;
      }
    });
    this.earlierPending = pending;
    return pending;
  }

  private async readEarlierPage(cursor: number, beforeApply?: () => void): Promise<boolean> {
    const revision: number = this.attachmentRevision;
    const turnChangesAt: number = this.turnChangeRevision;
    const seq: number = ++this.earlierSeq;
    this.loadingEarlier = true;
    this.earlierError = '';
    try {
      const page: AgentTurnsPage = await this.dataSource.listAgentTurns(this.activeSessionId, 'main', cursor,
        HISTORY_PAGE_SIZE, this.hostId());
      if (!this.isCurrentAttachment(revision) || !this.hasMoreHistory || this.historyCursor !== cursor) {
        return false;
      }
      const valid: ConversationTurnState[] = page.turns.filter((turn: ConversationTurnState): boolean =>
        turn.ordinal < cursor);
      const start: number | undefined = historyPageStart(valid);
      if (start === undefined && page.hasMore) {
        this.earlierError = '更早的历史加载失败，可重试。';
        return false;
      }
      beforeApply?.();
      this.flushDeltas();
      this.mergeHistoryPage(valid, page.hasMore ? start : undefined, cursor, turnChangesAt, true);
      this.advanceHistoryCursor(start, page.hasMore);
      this.rebuildRows();
      return start !== undefined;
    } catch (_err) {
      if (this.isCurrentAttachment(revision) && seq === this.earlierSeq) {
        this.earlierError = '更早的历史加载失败，可重试。';
      }
      return false;
    } finally {
      if (this.isCurrentAttachment(revision) && seq === this.earlierSeq) {
        this.loadingEarlier = false;
      }
    }
  }

  private bridgeHistory(): Promise<HistorySyncResult> {
    if (this.historyBridgeFloor === undefined) {
      return Promise.resolve<HistorySyncResult>('ok');
    }
    if (this.historyBridgePending !== undefined) {
      return this.historyBridgePending;
    }
    const pending: Promise<HistorySyncResult> = this.readHistoryBridge().finally((): void => {
      if (this.historyBridgePending === pending) {
        this.historyBridgePending = undefined;
      }
    });
    this.historyBridgePending = pending;
    return pending;
  }

  private async readHistoryBridge(): Promise<HistorySyncResult> {
    const revision: number = this.attachmentRevision;
    const requested: Set<number> = new Set<number>();
    while (this.isCurrentAttachment(revision) && this.historyBridgeFloor !== undefined) {
      const cursor: number | undefined = this.historyCursor;
      if (cursor === undefined || requested.has(cursor)) {
        this.historySyncNotice = '电脑端历史同步失败，可重试';
        this.logSync('bridge-invalid-cursor', this.activeSessionId, 0, this.turnsSnapshotRevision);
        return 'stale';
      }
      requested.add(cursor);
      const advanced: boolean = await this.loadEarlierHistory();
      if (!this.isCurrentAttachment(revision)) {
        return 'stale';
      }
      if (!advanced && this.historyCursor === cursor && this.historyBridgeFloor !== undefined) {
        this.historySyncNotice = '电脑端历史同步失败，可重试';
        return 'retryable';
      }
      this.historyReconcileRevision += 1;
    }
    if (!this.isCurrentAttachment(revision)) {
      return 'stale';
    }
    this.historySyncNotice = '';
    return 'ok';
  }

  async cancelCurrentTurn(): Promise<boolean> {
    if (this.activeSessionId.length === 0 || !this.channelCanWrite) {
      return false;
    }
    const target: string = this.activeSessionId;
    const revision: number = this.attachmentRevision;
    this.localQueue.pauseAutoSend();
    try {
      const cancelled: boolean = await this.dataSource.cancelSession(target, { agentId: 'main' },
        this.hostId());
      if (!cancelled) {
        return false;
      }
    } catch (_err) {
      return false;
    }
    if (!this.isCurrentAttachment(revision)) {
      return false;
    }
    this.settleStreamingState();
    await this.syncQueue();
    return true;
  }

  // Desktop and CLI can submit to the remote queue independently of this device.
  async syncQueue(): Promise<void> {
    if (this.activeSessionId.length === 0) {
      this.applyQueue([]);
      return;
    }
    const target: string = this.activeSessionId;
    const revision: number = this.attachmentRevision;
    const queueAt: number = this.queueRevision;
    const requestSeq: number = ++this.queueRequestSeq;
    this.queueIdleConfirmed = false;
    try {
      const snapshot: SessionPromptsSnapshot = await this.dataSource.listPrompts(target, this.hostId());
      if (!this.isCurrentAttachment(revision) || queueAt !== this.queueRevision ||
        requestSeq !== this.queueRequestSeq) {
        return;
      }
      this.applyQueueSnapshot(snapshot);
    } catch (_err) {
      // A transient queue read failure must not blank an already rendered strip.
    }
  }

  private applyQueue(items: PromptQueueItem[]): void {
    this.queuedPrompts = items;
    this.queueRevision += 1;
  }

  private applyQueueSnapshot(snapshot: SessionPromptsSnapshot): void {
    if (snapshot.active !== undefined) {
      this.localQueue.acknowledge(snapshot.active.promptId);
    }
    for (const prompt of snapshot.queued) {
      this.localQueue.acknowledge(prompt.promptId);
    }
    this.applyQueue(snapshot.queued.filter((prompt: PromptQueueItem): boolean => isVisibleRemotePrompt(prompt)));
    this.queueIdleConfirmed = snapshot.active === undefined && snapshot.queued.length === 0;
    this.scheduleAutoSend();
  }

  queueStripItems(): QueueStripItem[] {
    return buildQueueStripItems(this.localQueue.drafts, this.queuedPrompts);
  }

  enqueueIfBusy(draft: LocalPromptDraft, sessionId: string, streaming: boolean): boolean {
    const runtimeBusy: boolean = streaming || this.isStreaming || this.hasRunningTurns() ||
      this.runtime.status === 'running';
    if (!this.isAttachedTo(sessionId) || (!runtimeBusy && !this.localQueue.hasPending())) {
      return false;
    }
    this.localQueue.enqueue(draft);
    const turn: ConversationTurnState | undefined = this.latestAgentTurn(this.turns);
    if (turn?.status === 'running') {
      this.localQueue.observeTurn(turn);
    } else if (runtimeBusy) {
      this.localQueue.markAwaitingActiveRun(turn);
    }
    return true;
  }

  editLocalQueued(promptId: string): LocalPromptDraft | undefined {
    return this.isAttachedTo(this.activeSessionId) ? this.localQueue.remove(promptId) : undefined;
  }

  cancelLocalQueued(promptId: string): void {
    const draft: LocalPromptDraft | undefined = this.editLocalQueued(promptId);
    if (draft !== undefined) {
      for (const chip of draft.chips) {
        const source: RemoteSourceSnapshot | undefined = draft.source ?? this.source;
        if (chip.kind === 'upload' && source !== undefined && DataSourceProvider.isRemoteSourceCurrent(source, false)) {
          void source.source.deleteUploadedFile(chip.value, source.hostId).catch(() => false);
        }
      }
    }
  }

  private latestAgentTurn(turns: ConversationTurnState[]): ConversationTurnState | undefined {
    for (let i: number = turns.length - 1; i >= 0; i--) {
      if (turns[i].kind === 'agent') {
        return turns[i];
      }
    }
    return undefined;
  }

  private refreshQueueOutcome(reconcileIdle: boolean = false): void {
    const source: RemoteSourceSnapshot | undefined = this.source;
    if (source === undefined || this.queueTurnRead !== undefined ||
      (!this.localQueue.needsTurnOutcome() && !reconcileIdle)) {
      return;
    }
    const revision: number = this.attachmentRevision;
    const turnChangesAt: number = this.turnChangeRevision;
    const snapshotsAt: number = this.turnsSnapshotRevision;
    const pending: Promise<void> = source.source.listAgentTurns(source.sessionId, 'main', undefined,
      HISTORY_PAGE_SIZE, source.hostId).then((page: AgentTurnsPage): void => {
      if (this.isCurrentAttachment(revision) && turnChangesAt === this.turnChangeRevision &&
        snapshotsAt === this.turnsSnapshotRevision) {
        this.localQueue.observeHistory(page.turns.filter((turn: ConversationTurnState): boolean =>
          !this.removedTurnIds.has(canonicalChatTurnId(turn.turnId))));
        if (reconcileIdle) {
          this.refreshRuntime();
        }
        this.scheduleAutoSend();
      }
    }).catch((): void => {}).finally((): void => {
      if (this.queueTurnRead === pending) {
        this.queueTurnRead = undefined;
      }
    });
    this.queueTurnRead = pending;
  }

  private scheduleAutoSend(): void {
    if (this.autoSendTimer >= 0 || this.localQueue.autoSendHead() === undefined) {
      return;
    }
    const revision: number = this.attachmentRevision;
    this.autoSendTimer = setTimeout(() => {
      this.autoSendTimer = -1;
      const head: LocalPromptDraft | undefined = this.localQueue.autoSendHead();
      if (head !== undefined && this.isCurrentAttachment(revision) && this.queueRuntimeIdle && !this.isStreaming &&
        !this.hasRunningTurns() && !this.runtime.compacting && this.queueIdleConfirmed &&
        this.queueConnectionReady && this.queueHistoryReady) {
        void this.sendLocalQueued(head.id, true);
      }
    }, 0);
  }

  async sendLocalQueued(promptId: string, automatic: boolean = false): Promise<boolean> {
    const source: RemoteSourceSnapshot | undefined = this.source;
    if (source === undefined || !this.isAttachedTo(this.activeSessionId) || !this.channelCanWrite) {
      return false;
    }
    const queue: LocalSessionPromptQueue = this.localQueue;
    const binding: string = this.bindingKey;
    const steer: boolean = !automatic && (this.isStreaming || this.hasRunningTurns());
    const hint: string = steer ? '排队消息插队失败，请重试' : '排队消息发送失败，可手动重试';
    const sent: boolean = await queue.deliver(promptId, (draft: LocalPromptDraft): Promise<boolean> => {
      this.invalidateQueueConfirmation();
      if (!steer) {
        this.queueRuntimeIdle = false;
      }
      return sendBoundLocalPrompt(source, draft, steer);
    }, hint, !steer);
    if (this.isAttachedTo(source.sessionId) && this.localQueue === queue && this.bindingKey === binding) {
      void this.syncQueue();
    } else {
      this.backgroundQueues.get(binding)?.wake();
    }
    return sent;
  }

  async steerQueued(promptId: string): Promise<boolean> {
    if (!this.isAttachedTo(this.activeSessionId) || !this.channelCanWrite || this.remoteSendingId.length > 0) {
      return false;
    }
    const target: string = this.activeSessionId;
    const revision: number = this.attachmentRevision;
    this.invalidateQueueConfirmation();
    this.remoteSendingId = promptId;
    this.remoteQueueNotice = '';
    let steered: boolean = false;
    try {
      const result: SteerPromptsResult = await this.dataSource.steerQueuedPrompts(target, [promptId],
        this.hostId());
      steered = result.steered;
    } catch (_err) {
      steered = false;
    }
    if (!this.isCurrentAttachment(revision)) {
      return false;
    }
    this.remoteSendingId = '';
    if (!steered) {
      this.remoteQueueNotice = '远端排队消息插队失败，请确认会话仍在运行后重试';
    }
    void this.syncQueue();
    return steered;
  }

  async undoTurn(turnId: string): Promise<ChatUndoResult> {
    if (!this.isAttachedTo(this.activeSessionId) || !this.channelCanWrite || turnId.length === 0) {
      return 'failed';
    }
    const revision: number = this.attachmentRevision;
    try {
      const result: UndoTurnResult = await this.dataSource.undoTurn(this.activeSessionId,
        { turnId: turnId, agentId: 'main' }, this.hostId());
      if (!this.isCurrentAttachment(revision)) {
        return 'failed';
      }
      this.removeTurns(result.removedTurnIds);
      this.focus.bumpSessionMutation();
      return 'removed';
    } catch (err) {
      if (err instanceof RemoteApiError && this.isCurrentAttachment(revision)) {
        if (err.bizCode === RemoteErrorCode.UNDO_NOT_ALLOWED) {
          return 'not_allowed';
        }
        if (err.bizCode === RemoteErrorCode.SESSION_UPDATED_EXTERNALLY) {
          await this.refreshInPlace();
          return 'history_changed';
        }
      }
      return 'failed';
    }
  }

  detach(): void {
    this.backgroundQueues.forEach((driver: ChatQueueDriver): void => driver.dispose());
    this.releaseSessionBinding();
    this.applySessionSnapshot();
  }

  private retainBackgroundQueue(): void {
    const source: RemoteSourceSnapshot | undefined = this.source;
    const binding: string = this.bindingKey;
    if (source === undefined || !this.localQueue.needsDriver() || !this.isQueueTargetCurrent(source, binding)) {
      return;
    }
    const queue: LocalSessionPromptQueue = this.localQueue;
    const driver: ChatQueueDriver = new ChatQueueDriver(source, queue,
      (): boolean => this.isQueueTargetCurrent(source, binding),
      (): void => {
        if (this.backgroundQueues.get(binding) === driver) {
          this.backgroundQueues.delete(binding);
        }
      }, (): void => {
        if (this.isAttachedTo(source.sessionId) && this.localQueue === queue && this.bindingKey === binding) {
          void this.syncQueue();
        } else {
          this.backgroundQueues.get(binding)?.wake();
        }
      });
    this.backgroundQueues.set(binding, driver);
    driver.start(this.subscription, this.subscriptionPending !== undefined);
    this.subscription = undefined;
  }

  private releaseSessionBinding(keepQueue: boolean = false): void {
    if (keepQueue) {
      this.retainBackgroundQueue();
    }
    this.disposed = true;
    this.loadSeq += 1;
    this.earlierSeq += 1;
    this.attachmentRevision += 1;
    this.clearBatchTimer();
    if (this.autoSendTimer >= 0) {
      clearTimeout(this.autoSendTimer);
      this.autoSendTimer = -1;
    }
    this.clearIdleFallbackTimer();
    this.clearRefreshRetryTimer();
    this.source?.source.removeWsListener(this.listener);
    void this.subscription?.release().catch(() => {});
    this.subscription = undefined;
    this.subscriptionPending = undefined;
    this.refreshPending = undefined;
    this.earlierPending = undefined;
    this.historyBridgePending = undefined;
    this.historyCursor = undefined;
    this.historyBridgeFloor = undefined;
    this.source = undefined;
    this.connectionGeneration = -1;
    this.reconnectPending = false;
    this.deltaBuffer.clear();
    this.activeSessionId = '';
    this.bindingKey = '';
    this.cacheTargetKey = '';
    this.localQueue = new LocalSessionPromptQueue();
    this.remoteSendingId = '';
    this.remoteQueueNotice = '';
    this.queueRuntimeIdle = false;
    this.queueConnectionReady = true;
    this.queueHistoryReady = false;
    this.queueTurnRead = undefined;
    this.channelReadinessState = 'ready';
    this.channelCanWrite = true;
    this.channelBlockReason = '';
    this.invalidateQueueConfirmation();
    this.turnChanges.clear();
    this.historySyncNotice = '';
    this.isRefreshing = false;
    this.removedTurnIds.clear();
    this.endedInteractionIds.clear();
    this.interactionChanges.clear();
    this.pendingUnsupportedInteractions = [];
    this.lastCompletedTurnId = '';
    this.lastCompletedTurnNumber = -1;
    this.applyQueue([]);
    this.subagents = [];
    this.subagentReadSeq += 1;
    this.focus.setSessionSubagentSummary(0, 0, '', '');
    this.interactionsRevision += 1;
    this.interactionUpdateRevision += 1;
    this.errorText = '';
    this.loadingEarlier = false;
    this.earlierError = '';
  }

  refreshRuntime(): void {
    if (this.loadState === 'ready' && this.isAttachedTo(this.activeSessionId)) {
      this.startRuntimeRefresh(this.activeSessionId, this.loadSeq);
    }
  }

  // Same-session refresh that never tears down the live WS subscription and never blanks the list.
  // Existing rows stay mounted so scroll position, ReasoningCard expansion and liveOutput survive.
  refreshInPlace(reason: string = 'direct', allowRetry: boolean = true): Promise<void> {
    if (this.refreshPending !== undefined) {
      return this.refreshPending;
    }
    if (this.loadState === 'loading' || !this.isAttachedTo(this.activeSessionId)) {
      if (this.loadState !== 'loading' && this.activeSessionId.length > 0) {
        this.logSync(`skip-detached:${reason}`, this.activeSessionId, 0, this.turnsSnapshotRevision);
      }
      return Promise.resolve();
    }
    this.ensureListener();
    this.clearRefreshRetryTimer();
    hilog.info(CHAT_LOG_DOMAIN, CHAT_LOG_TAG,
      'refresh start reason=%{public}s session=%{public}s turns=%{public}d rows=%{public}d',
      reason, this.activeSessionId, this.turns.length, this.rows.length);
    const pending: Promise<void> = this.refreshAttachedSession(reason, allowRetry).finally((): void => {
      if (this.refreshPending === pending) {
        this.refreshPending = undefined;
      }
    });
    this.refreshPending = pending;
    return pending;
  }

  private async refreshAttachedSession(reason: string, allowRetry: boolean): Promise<void> {
    const target: string = this.activeSessionId;
    const seq: number = ++this.loadSeq;
    this.isRefreshing = true;
    this.queueHistoryReady = false;
    this.invalidateQueueConfirmation();
    const history: Promise<HistorySyncResult> = this.readSessionCore(target, seq);
    void this.retainSubscription();
    this.startRuntimeRefresh(target, seq);
    try {
      const result: HistorySyncResult = await history;
      if (this.isStale(seq)) {
        return;
      }
      if (result === 'ok') {
        this.historySyncNotice = '';
        this.errorText = '';
        this.loadState = 'ready';
      } else if (result === 'retryable') {
        this.handleRefreshFailure('bridge-retryable', reason, target, seq, allowRetry);
      }
    } catch (_err) {
      if (!this.isStale(seq)) {
        this.handleRefreshFailure('error', reason, target, seq, allowRetry);
      }
    } finally {
      if (!this.isStale(seq)) {
        this.isRefreshing = false;
      }
    }
  }

  private handleRefreshFailure(outcome: string, reason: string, target: string, seq: number, allowRetry: boolean): void {
    this.historySyncNotice = '电脑端历史同步失败，可重试';
    this.logSync(`${outcome}:${reason}`, target, 0, this.turnsSnapshotRevision);
    if (allowRetry && this.refreshRetryTimer < 0) {
      this.refreshRetryTimer = setTimeout((): void => {
        this.refreshRetryTimer = -1;
        if (!this.isStale(seq)) {
          void this.refreshInPlace(`${reason}-retry`, false);
        }
      }, REFRESH_RETRY_DELAY_MS);
    }
  }

  reload(): Promise<void> {
    if (this.activeSessionId.length === 0) {
      return Promise.resolve();
    }
    if (this.loadState === 'ready' && this.isAttachedTo(this.activeSessionId)) {
      return this.refreshInPlace();
    }
    return this.attach(this.activeSessionId);
  }

  private applyRuntimeSnapshot(snapshot: AgentRuntimeState): void {
    const target: AgentRuntimeState = new AgentRuntimeState();
    target.sessionId = snapshot.sessionId;
    target.agentId = snapshot.agentId;
    target.status = snapshot.status;
    target.compacting = snapshot.compacting;
    target.model = snapshot.model;
    target.thinking = snapshot.thinking;
    target.permissionMode = snapshot.permissionMode;
    target.planMode = snapshot.planMode;
    target.swarmMode = snapshot.swarmMode;
    target.towerMode = snapshot.towerMode;
    target.contextTokens = snapshot.contextTokens;
    target.maxContextTokens = snapshot.maxContextTokens;
    target.goal = snapshot.goal;
    const todos: TodoItemState[] = [];
    for (let i = 0; i < snapshot.todos.length; i++) {
      const source: TodoItemState = snapshot.todos[i];
      const copy: TodoItemState = new TodoItemState();
      copy.title = source.title;
      copy.status = source.status;
      todos.push(copy);
    }
    target.todos = todos;
    this.runtime = target;
    this.focus.liveStreamActive = target.status === 'running';
    this.queueRuntimeIdle = target.status === 'idle';
    this.scheduleAutoSend();
  }

  private applyInteractions(list: InteractionState[]): void {
    const approvals: InteractionState[] = [];
    const questions: InteractionState[] = [];
    const unsupported: InteractionState[] = [];
    for (let i = 0; i < list.length; i++) {
      const item: InteractionState = list[i];
      if (item.status !== 'pending' || this.endedInteractionIds.has(item.interactionId)) {
        continue;
      }
      if (item.kind === 'approval' && item.isSupported) {
        approvals.push(item);
      } else if (item.kind === 'question' && item.isSupported) {
        questions.push(item);
      } else {
        unsupported.push(item);
        this.focus.setUnsupportedInteraction(item.interactionId);
      }
    }
    this.pendingApprovals = approvals;
    this.pendingQuestions = questions;
    this.pendingUnsupportedInteractions = unsupported;
    this.interactionsRevision += 1;
    this.interactionUpdateRevision += 1;
    this.syncFocusApproval();
    this.syncFocusQuestion();
  }

  private syncFocusApproval(): void {
    if (this.pendingApprovals.length === 0) {
      if (this.focus.hasPendingApproval()) {
        this.focus.clearPendingApproval();
      }
      return;
    }
    const primary: InteractionState = this.pendingApprovals[0];
    if (!primary.isSupported) {
      if (this.focus.hasPendingApproval()) {
        this.focus.clearPendingApproval();
      }
      return;
    }
    const payload: ApprovalRequestPayload | undefined = primary.approvalRequest;
    this.focus.setPendingApproval(
      primary.interactionId,
      payload !== undefined ? payload.toolName : 'Tool',
      payload !== undefined ? payload.action : '等待确认的远端操作',
      resolveApprovalRisk(primary)
    );
  }

  private syncFocusQuestion(): void {
    if (this.pendingQuestions.length === 0) {
      if (this.focus.hasPendingQuestion()) {
        this.focus.clearPendingQuestion();
      }
      return;
    }
    const primary: InteractionState = this.pendingQuestions[0];
    const request: QuestionRequestPayload | undefined = primary.questionRequest;
    let summary: string = '远端需要补充选择后继续';
    if (request !== undefined && request.questions.length > 0) {
      summary = request.questions[0].question;
    }
    this.focus.setPendingQuestion(primary.interactionId, summary);
  }

  private handleFrame(frame: WsServerFrame, sourceHostId?: string): void {
    if (this.disposed || !this.isAttachedTo(this.activeSessionId) ||
      !matchesChatSourceHost(sourceHostId, this.hostId())) {
      return;
    }
    switch (frame.type) {
      case 'turns':
        this.onTurnsFrame(frame);
        break;
      case 'turns.failed':
        this.onTurnsFailed(frame);
        break;
      case 'turns.removed':
        this.onTurnsRemoved(frame);
        break;
      case 'turn.started':
      case 'turn.ended':
        this.onTurnFrame(frame);
        break;
      case 'turn.updated':
        this.onTurnUpdated(frame);
        break;
      case 'item.started':
      case 'item.ended':
        this.onItemFrame(frame);
        break;
      case 'item.updated':
        this.onItemUpdated(frame);
        break;
      case 'item.delta':
        this.onItemDelta(frame);
        break;
      case 'item.removed':
        this.onItemRemoved(frame);
        break;
      case 'agent':
        this.onAgentFrame(frame);
        break;
      case 'context':
        this.onContextFrame(frame);
        break;
      case 'goal':
        this.onGoalFrame(frame);
        break;
      case 'todo':
        this.onTodoFrame(frame);
        break;
      case 'task.list':
        this.onTaskListFrame(frame);
        break;
      case 'task':
        this.onTaskFrame(frame);
        break;
      case 'task.output':
        this.onTaskOutputFrame(frame);
        break;
      case 'interaction':
        this.onInteractionFrame(frame);
        break;
      case 'notice':
        this.onNoticeFrame(frame);
        break;
      default:
        break;
    }
  }

  private matchesSession(sessionId: string): boolean {
    return sessionId === this.activeSessionId;
  }

  private matchesMainAgent(sessionId: string, agentId: string): boolean {
    return this.matchesSession(sessionId) && (agentId === '' || agentId === 'main');
  }

  private onTurnsFailed(frame: WsTurnsFailedFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    this.historySyncNotice = '电脑端历史同步失败，可重试';
    if (this.loadState !== 'loading') {
      void this.refreshInPlace();
    }
  }

  private onTurnsFrame(frame: WsTurnsFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    this.flushDeltas();
    const frameMax: number = maxTurnOrdinal(frame.turns);
    const localMax: number = maxTurnOrdinal(this.turns);
    if (frameMax >= 0 && localMax > frameMax) {
      this.mergeHistoryPage(frame.turns, undefined, undefined, this.turnChangeRevision, false);
      this.rebuildRows();
      this.historyReconcileRevision += 1;
      this.logSync('stale-prefix-merged', frame.sessionId, frame.turns.length, this.turnsSnapshotRevision);
      return;
    }
    this.turnsSnapshotRevision += 1;
    this.historySyncNotice = '';
    this.applyLatestTurns(frame.turns, frame.hasMore, this.turnChangeRevision);
    void this.bridgeHistory();
    void this.refreshSubagents();
    this.queueHistoryReady = true;
    if (!this.hasRunningTurns() && !this.hasRunningItems() && this.queueRuntimeIdle &&
      this.localQueue.hasPending() && !this.queueIdleConfirmed) {
      void this.syncQueue();
    }
    this.scheduleAutoSend();
    this.rebuildRows();
    this.historyReconcileRevision += 1;
    this.errorText = '';
    this.loadState = 'ready';
    this.refreshAfterReconnect();
  }

  private onTurnsRemoved(frame: WsTurnsRemovedFrame): void {
    if (this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      this.removeTurns(frame.turnIds);
    }
  }

  private removeTurns(removed: string[]): void {
    this.localQueue.removeTurns(removed);
    const removedKeys: Set<string> = new Set<string>();
    for (const turnId of removed) {
      const key: string = canonicalChatTurnId(turnId);
      this.removedTurnIds.add(key);
      removedKeys.add(key);
    }
    this.turns = this.turns.filter((turn: ConversationTurnState) => {
      if (!removedKeys.has(canonicalChatTurnId(turn.turnId))) {
        return true;
      }
      this.turnChanges.delete(canonicalChatTurnId(turn.turnId));
      return false;
    });
    this.rebuildRows();
    this.settleStreamingState();
  }

  private onTurnFrame(frame: WsTurnFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    const snapshot: WsTurnMetadataSnapshot = frame.turn;
    if (this.removedTurnIds.has(canonicalChatTurnId(snapshot.turnId))) {
      return;
    }
    this.invalidateQueueConfirmation();
    const key: string = canonicalChatTurnId(snapshot.turnId);
    let target: ConversationTurnState | undefined = this.findTurn(snapshot.turnId);
    if (frame.type === 'turn.started' && target?.status === 'ended' && target.outcome !== undefined) {
      return;
    }
    this.turnChanges.set(key, ++this.turnChangeRevision);
    if (target === undefined) {
      target = new ConversationTurnState();
      target.turnId = snapshot.turnId;
      target.ordinal = snapshot.ordinal;
      const nextTurns: ConversationTurnState[] = this.turns.slice();
      nextTurns.push(target);
      nextTurns.sort((a: ConversationTurnState, b: ConversationTurnState) => a.ordinal - b.ordinal);
      this.turns = nextTurns;
    }
    target.kind = snapshot.kind;
    target.status = snapshot.status;
    target.outcome = snapshot.outcome;
    target.endReason = snapshot.endReason;
    target.error = snapshot.error;
    target.retry = snapshot.retry;
    target.turnNumber = snapshot.turnNumber;
    target.startedAt = snapshot.startedAt;
    target.endedAt = snapshot.endedAt ?? '';
    target.durationMs = snapshot.durationMs;
    if (snapshot.promptId !== undefined && snapshot.promptId.length > 0) {
      this.localQueue.acknowledge(snapshot.promptId);
    }
    if (snapshot.prompt !== undefined && snapshot.prompt.length > 0 &&
      !target.items.some((it: TurnItemState): boolean => it.type === 'user_message')) {
      const userItem: TurnItemState = new TurnItemState();
      userItem.itemId = `${target.turnId}:prompt`;
      userItem.type = 'user_message';
      userItem.status = 'ended';
      userItem.text = snapshot.prompt;
      if (snapshot.promptId !== undefined && snapshot.promptId.length > 0) {
        userItem.promptIds = [snapshot.promptId];
      }
      target.items = [userItem].concat(target.items);
    }
    if (frame.type === 'turn.started') {
      this.clearIdleFallbackTimer();
      if (target.kind === 'agent' && target.status === 'running') {
        this.runtime.status = 'running';
        this.queueRuntimeIdle = false;
        this.focus.liveStreamActive = true;
      }
      this.flushDeltas();
      this.rebuildTurnRows(target);
    }
    this.localQueue.observeTurn(target);
    this.scheduleAutoSend();
    if (frame.type === 'turn.ended') {
      // Buffered deltas belong to this turn and must land on the rows before the rebuild reads the
      // snapshot, otherwise the final frames are dropped on the floor.
      this.flushDeltas();
      for (let i = 0; i < target.items.length; i++) {
        if (target.items[i].status === 'running') {
          target.items[i].status = 'ended';
          const rk: string = chatRowKey(this.activeSessionId, target.turnId, target.items[i].itemId);
          const existingRow: ChatRowModel | undefined = this.rowIndex.get(rk);
          if (existingRow !== undefined) {
            existingRow.status = 'ended';
            if (existingRow.kind === 'reasoning' && existingRow.reasoningStoppedMs === 0) {
              existingRow.reasoningStoppedMs = Date.now();
            }
          }
        }
      }
      this.rebuildTurnRows(target);
      this.settleStreamingState();
      this.recordNormalTurnCompletion(target);
      this.focus.bumpSessionMutation();
      if (this.queueRuntimeIdle) {
        void this.syncQueue();
      } else if (this.localQueue.hasPending() && !this.hasRunningTurns() && !this.hasRunningItems()) {
        this.scheduleIdleFallback();
      }
    }
  }

  private onTurnUpdated(frame: WsTurnUpdatedFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    const turn: ConversationTurnState | undefined = this.findTurn(frame.turnId);
    if (turn === undefined) {
      return;
    }
    this.turnChanges.set(canonicalChatTurnId(turn.turnId), ++this.turnChangeRevision);
    if (frame.clearRetry === true) {
      turn.retry = undefined;
    } else if (frame.retry !== undefined) {
      turn.retry = frame.retry;
    }
    if (frame.step !== undefined) {
      const step: TurnStepInfo = frame.step;
      const steps: TurnStepInfo[] = turn.steps.slice();
      let replaced: boolean = false;
      for (let i = 0; i < steps.length; i++) {
        if (steps[i].index === step.index) {
          steps[i] = step;
          replaced = true;
          break;
        }
      }
      if (!replaced) {
        steps.push(step);
        steps.sort((left: TurnStepInfo, right: TurnStepInfo) => left.index - right.index);
      }
      turn.steps = steps;
      if (step.endedAt === undefined) {
        turn.status = 'running';
      } else if (step.outcome !== undefined) {
        turn.outcome = step.outcome;
      }
    }
    this.rebuildTurnRows(turn);
  }

  private clearIdleFallbackTimer(): void {
    if (this.idleFallbackTimer >= 0) {
      clearTimeout(this.idleFallbackTimer);
      this.idleFallbackTimer = -1;
    }
  }

  private scheduleIdleFallback(): void {
    this.clearIdleFallbackTimer();
    const revision: number = this.attachmentRevision;
    this.idleFallbackTimer = setTimeout(() => {
      this.idleFallbackTimer = -1;
      if (!this.isCurrentAttachment(revision) || this.queueRuntimeIdle ||
        this.hasRunningTurns() || this.hasRunningItems() || !this.localQueue.hasPending()) {
        return;
      }
      this.refreshRuntime();
      this.refreshQueueOutcome(true);
      void this.syncQueue();
    }, QUEUE_IDLE_FALLBACK_DELAY_MS);
  }

  private settleStreamingState(): void {
    if (this.hasRunningItems() || this.hasRunningTurns()) {
      return;
    }
    if (this.runtime.status === 'running') {
      this.runtime.status = 'idle';
    }
    this.focus.liveStreamActive = this.isStreaming;
    this.scheduleAutoSend();
  }

  private hasRunningItems(): boolean {
    for (let t = 0; t < this.turns.length; t++) {
      const turn: ConversationTurnState = this.turns[t];
      for (let i = 0; i < turn.items.length; i++) {
        if (turn.items[i].status === 'running') {
          return true;
        }
      }
    }
    return false;
  }

  private hasRunningTurns(): boolean {
    for (let i = 0; i < this.turns.length; i++) {
      if (this.turns[i].status === 'running') {
        return true;
      }
    }
    return false;
  }

  private onItemFrame(frame: WsItemFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    const turn: ConversationTurnState | undefined = this.findTurn(frame.turnId);
    if (turn === undefined) {
      return;
    }
    const item: TurnItemState = frame.item;
    this.turnChanges.set(canonicalChatTurnId(turn.turnId), ++this.turnChangeRevision);
    const rowKey: string = chatRowKey(this.activeSessionId, turn.turnId, item.itemId);
    const existingRow: ChatRowModel | undefined = this.findStreamRow(rowKey);
    let existingIndex: number = -1;
    for (let i = 0; i < turn.items.length; i++) {
      if (turn.items[i].itemId === item.itemId) {
        existingIndex = i;
        break;
      }
    }
    if (existingIndex < 0) {
      turn.items = turn.items.concat([item]);
    } else {
      const prior: TurnItemState = turn.items[existingIndex];
      if (frame.type === 'item.started' && prior.status === 'ended' && (prior.outcome !== undefined ||
        prior.endedAt.length > 0 || existingRow?.finalText !== undefined || existingRow?.finalOutput !== undefined ||
        existingRow?.finalInputText !== undefined)) {
        return;
      }
      turn.items[existingIndex] = item;
    }
    if (item.type === 'user_message' || item.type === 'system') {
      if (item.type === 'user_message') {
        this.localQueue.acknowledgeItem(item);
      }
      this.flushDeltas();
      if (frame.type === 'item.ended' && existingRow !== undefined) {
        existingRow.applyItem(item, true, true);
      }
      this.rebuildRows();
      this.streamTick += 1;
      if (frame.type === 'item.ended') {
        this.settleStreamingState();
      }
      return;
    }
    if (existingRow !== undefined) {
      const wasRunning: boolean = existingRow.status === 'running';
      const previousStage: ToolCallStage = existingRow.toolStage;
      const prevFilePath: string = existingRow.filePath;
      const prevHasFile: boolean = existingRow.hasFileCard;
      const prevHasDiff: boolean = existingRow.hasDiff;
      const content: RowContentSnapshot = snapshotRowContent(existingRow);
      const finalFrame: boolean = frame.type === 'item.ended';
      if (finalFrame) {
        if (item.textPresent || item.text.length > 0) {
          this.clearBufferedField(rowKey, 'text');
        }
        if (item.inputTextPresent || item.inputText.length > 0) {
          this.clearBufferedField(rowKey, 'input_text');
        }
        if (item.outputPresent || item.output.length > 0) {
          this.clearBufferedField(rowKey, 'output');
        }
        this.flushBufferedRow(rowKey);
      }
      existingRow.sessionId = this.activeSessionId;
      existingRow.hostId = this.hostId();
      existingRow.applyItem(item, true, finalFrame);
      this.syncItemContent(item, existingRow);
      if (frame.type === 'item.ended' && wasRunning && existingRow.kind === 'reasoning' &&
        item.durationMs === undefined && existingRow.reasoningStoppedMs === 0 &&
        !hasTimestamp(item.endedAt)) {
        // The trace really ran here, but the host reported neither `duration_ms` nor `ended_at`:
        // stamp the instant it ended so the card keeps a truthful short duration.
        existingRow.reasoningStoppedMs = Date.now();
      }
      if (rowContentChanged(existingRow, content)) {
        this.streamTick += 1;
      }
      if (item.type === 'assistant_message' && frame.type === 'item.ended' && turn.status === 'ended') {
        this.rebuildTurnRows(turn);
      } else if (item.type === 'tool_call' && ((item.stage !== undefined && item.stage !== previousStage) ||
        existingRow.hasSubagent)) {
        // Stage or late subagent refs decide whether a tool may be grouped.
        this.rebuildTurnRows(turn);
      } else {
        this.transitionOwners.updateRow(existingRow, prevFilePath, prevHasFile, prevHasDiff, this.rows);
      }
      if (item.type === 'tool_call' && existingRow.hasSubagent) {
        void this.refreshSubagents();
      }
      if (frame.type === 'item.ended') {
        this.settleStreamingState();
      }
      return;
    }
    const row: ChatRowModel = new ChatRowModel();
    row.kind = mapItemKind(item);
    row.sessionId = this.activeSessionId;
    row.hostId = this.hostId();
    row.turnId = turn.turnId;
    row.ordinal = turn.ordinal;
    row.rowKey = rowKey;
    row.turnNumber = turn.turnNumber ?? -1;
    row.applyItem(item, false, frame.type === 'item.ended');
    if (row.kind === 'reasoning' && row.isRunning && row.reasoningStartedMs === 0) {
      // Without `started_at` or `created_at` the trace would degrade to 「思考过程」 once it ends;
      // this is the only moment that still knows when it actually began.
      row.reasoningStartedMs = Date.now();
    }
    this.rowIndex.set(rowKey, row);
    this.appendRow(row);
    if (row.kind === 'tool_call') {
      // Only a new tool can reshape a run: it either joins the one above it or starts its own. The
      // list length may not change when it joins, so the tick is what tells the stage to follow.
      this.rebuildTurnRows(turn);
      this.streamTick += 1;
      if (row.hasSubagent) {
        void this.refreshSubagents();
      }
    } else {
      // Prose, thinking and notices never regroup anything by themselves; appending keeps the rest
      // of a long history from being re-derived on every streamed item.
      this.transitionOwners.updateRow(row, '', false, false, this.rows);
    }
    if (frame.type === 'item.ended') {
      this.settleStreamingState();
    }
  }

  // The row may keep a longer streamed copy than the frame carried; the turn snapshot has to agree,
  // otherwise the next `rebuildRows()` would feed the row a shorter placeholder again.
  private syncItemContent(item: TurnItemState, row: ChatRowModel): void {
    if (row.finalText !== undefined || row.text.length > item.text.length) {
      item.text = row.text;
    }
    if (row.finalInputText !== undefined || row.toolInput.length > item.inputText.length) {
      item.inputText = row.toolInput;
    }
    if (row.finalOutput !== undefined || row.toolOutput.length > item.output.length) {
      item.output = row.toolOutput;
    }
    if (item.toolName.length === 0) {
      item.toolName = row.toolName;
    }
    if (item.stage === undefined && row.toolStage !== 'input') {
      item.stage = row.toolStage;
    }
    if (item.inputRawJson.length === 0) {
      item.inputRawJson = row.inputRawJson;
    }
    if (item.displayRawJson.length === 0) {
      item.displayRawJson = row.displayRawJson;
    }
    if (item.displayKind.length === 0) {
      item.displayKind = row.itemDisplayKind;
    }
    if (item.durationMs === undefined && row.durationMs !== undefined) {
      item.durationMs = row.durationMs;
    }
    if (item.planReview === undefined && row.planReview !== undefined) {
      item.planReview = row.planReview;
    }
    if (item.taskId.length === 0) {
      item.taskId = row.taskId;
    }
    if (item.interactionId.length === 0) {
      item.interactionId = row.interactionId;
    }
  }

  private onItemUpdated(frame: WsItemUpdatedFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    const resolvedTurn: ConversationTurnState | undefined = this.findTurn(frame.turnId);
    const canonicalTurnId: string = resolvedTurn !== undefined ? resolvedTurn.turnId : frame.turnId;
    const rowKey: string = chatRowKey(this.activeSessionId, canonicalTurnId, frame.itemId);
    const row: ChatRowModel | undefined = this.findStreamRow(rowKey);
    if (row === undefined) {
      return;
    }
    if (resolvedTurn !== undefined) {
      this.turnChanges.set(canonicalChatTurnId(resolvedTurn.turnId), ++this.turnChangeRevision);
    }
    const patch: WsToolCallItemPatch = frame.set;
    const content: RowContentSnapshot = snapshotRowContent(row);
    // A patch carries the whole field, so a buffered delta for that same field would be appended a
    // second time once the batch flushes. Only those two fields can collide with a patch.
    if (patch.inputText !== undefined) {
      this.clearBufferedField(rowKey, 'input_text');
    }
    if (patch.output !== undefined) {
      this.clearBufferedField(rowKey, 'output');
    }
    if (patch.status === undefined && (patch.outcome !== undefined || patch.endedAt !== undefined)) {
      row.status = 'ended';
    }
    if (patch.status !== undefined) {
      row.status = patch.status;
    }
    if (patch.outcome !== undefined) {
      row.outcome = patch.outcome;
    }
    if (patch.toolName !== undefined) {
      row.toolName = patch.toolName;
    }
    if (patch.stage !== undefined) {
      row.toolStage = patch.stage;
    }
    if (patch.inputText !== undefined && row.finalInputText === undefined) {
      row.toolInput = patch.inputText;
    }
    if (patch.output !== undefined && row.finalOutput === undefined) {
      row.toolOutput = patch.output;
      row.liveOutput = '';
    }
    if (patch.error !== undefined) {
      row.toolError = patch.error;
    }
    if (patch.note !== undefined) {
      row.toolNote = patch.note;
    }
    if (patch.taskId !== undefined) {
      row.taskId = patch.taskId;
    }
    if (patch.interactionId !== undefined) {
      row.interactionId = patch.interactionId;
    }
    if (patch.planReview !== undefined) {
      row.planReview = patch.planReview;
    }
    if (patch.inputRawJson !== undefined) {
      row.inputRawJson = patch.inputRawJson;
    }
    if (patch.displayRawJson !== undefined) {
      row.displayRawJson = patch.displayRawJson;
    }
    if (patch.displayKind !== undefined) {
      row.itemDisplayKind = patch.displayKind;
    }
    if (patch.agentRefs !== undefined) {
      row.setSubagentRefs(patch.agentRefs);
    }
    if (patch.media !== undefined) {
      row.sessionId = this.activeSessionId;
      row.hostId = this.hostId();
      row.setToolMedia(patch.media);
    }
    const presentationTouched: boolean = patch.displayRawJson !== undefined ||
      patch.displayKind !== undefined ||
      patch.inputRawJson !== undefined || patch.toolName !== undefined ||
      patch.inputText !== undefined || patch.status !== undefined ||
      patch.outcome !== undefined || patch.endedAt !== undefined;
    if (presentationTouched) {
      const prevFile: string = row.filePath;
      const prevHasFile: boolean = row.hasFileCard;
      const prevHasDiff: boolean = row.hasDiff;
      row.refreshToolPresentation();
      this.transitionOwners.updateRow(row, prevFile, prevHasFile, prevHasDiff, this.rows);
    }
    // The turn snapshot settles from `turn.items`, so the patch has to land there before the
    // streaming state is re-evaluated; otherwise an implicitly ended item keeps the agent "running".
    this.syncItemPatch(frame.turnId, frame.itemId, patch, row);
    if (patch.startedAt !== undefined && patch.endedAt !== undefined) {
      row.status = 'ended';
      this.settleStreamingState();
    }
    if (rowContentChanged(row, content)) {
      this.streamTick += 1;
    }
    if (patch.stage !== undefined || patch.toolName !== undefined || patch.media !== undefined ||
      patch.agentRefs !== undefined) {
      // The stage decides whether a tool may be folded (an awaiting-approval tool never is), and a
      // late tool name or subagent ref reshapes grouping immediately.
      this.rebuildTurnRows(this.findTurn(frame.turnId));
    } else {
      this.touchRows();
    }
    if (patch.agentRefs !== undefined || row.hasSubagent) {
      void this.refreshSubagents();
    }
  }

  // `turn.items` is the source every rebuild reads, so a patch that only touched the row would be
  // lost the next time the turn list is regenerated.
  private syncItemPatch(turnId: string, itemId: string, patch: WsToolCallItemPatch, row: ChatRowModel): void {
    const turn: ConversationTurnState | undefined = this.findTurn(turnId);
    if (turn === undefined) {
      return;
    }
    for (let i: number = 0; i < turn.items.length; i++) {
      const item: TurnItemState = turn.items[i];
      if (item.itemId !== itemId) {
        continue;
      }
      if (patch.status !== undefined) {
        item.status = patch.status;
      } else if (patch.outcome !== undefined || patch.endedAt !== undefined) {
        // Mirrors the row: a terminal outcome or an end timestamp means the item ended even when the
        // patch never spells the status out.
        item.status = 'ended';
      }
      if (patch.outcome !== undefined) {
        item.outcome = patch.outcome;
      }
      if (patch.toolName !== undefined) {
        item.toolName = patch.toolName;
      }
      if (patch.stage !== undefined) {
        item.stage = patch.stage;
      }
      if (patch.inputText !== undefined && row.finalInputText === undefined) {
        item.inputText = patch.inputText;
      }
      if (patch.output !== undefined && row.finalOutput === undefined) {
        item.output = patch.output;
      }
      if (patch.error !== undefined) {
        item.error = patch.error;
      }
      if (patch.note !== undefined) {
        item.note = patch.note;
      }
      if (patch.taskId !== undefined) {
        item.taskId = patch.taskId;
      }
      if (patch.interactionId !== undefined) {
        item.interactionId = patch.interactionId;
      }
      if (patch.planReview !== undefined) {
        item.planReview = patch.planReview;
      }
      if (patch.inputRawJson !== undefined) {
        item.inputRawJson = patch.inputRawJson;
      }
      if (patch.displayRawJson !== undefined) {
        item.displayRawJson = patch.displayRawJson;
      }
      if (patch.displayKind !== undefined) {
        item.displayKind = patch.displayKind;
      }
      if (patch.startedAt !== undefined) {
        item.startedAt = patch.startedAt;
      }
      if (patch.endedAt !== undefined) {
        item.endedAt = patch.endedAt;
      }
      if (patch.agentRefs !== undefined) {
        item.agentRefs = patch.agentRefs;
      }
      if (patch.media !== undefined) {
        item.media = patch.media;
      }
      return;
    }
  }

  private onItemDelta(frame: WsItemDeltaFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    const resolvedTurn: ConversationTurnState | undefined = this.findTurn(frame.turnId);
    const canonicalTurnId: string = resolvedTurn !== undefined ? resolvedTurn.turnId : frame.turnId;
    const isLegacyDelta: boolean = frame.itemId.endsWith(':legacy_assistant') ||
      frame.itemId.endsWith(':legacy_thinking');
    let effectiveItemId: string = frame.itemId;
    if (isLegacyDelta && resolvedTurn !== undefined) {
      let toolCount: number = 0;
      for (let i: number = 0; i < resolvedTurn.items.length; i++) {
        if (resolvedTurn.items[i].type === 'tool_call') {
          toolCount += 1;
        }
      }
      if (toolCount > 0) {
        effectiveItemId = `${frame.itemId}_${toolCount}`;
      }
    }
    const rowKey: string = chatRowKey(this.activeSessionId, canonicalTurnId, effectiveItemId);
    let row: ChatRowModel | undefined = this.findStreamRow(rowKey);
    if (row === undefined && resolvedTurn !== undefined && isLegacyDelta) {
      const synthetic: TurnItemState = new TurnItemState();
      synthetic.itemId = effectiveItemId;
      synthetic.type = frame.itemId.endsWith(':legacy_thinking') ? 'reasoning' : 'assistant_message';
      synthetic.status = 'running';
      this.onItemFrame({
        type: 'item.started',
        sessionId: frame.sessionId,
        agentId: frame.agentId,
        eventCreatedAt: frame.eventCreatedAt,
        turnId: canonicalTurnId,
        item: synthetic
      });
      row = this.findStreamRow(rowKey);
    }
    if (row === undefined) {
      return;
    }
    if ((frame.field === 'text' && row.finalText !== undefined) ||
      (frame.field === 'input_text' && row.finalInputText !== undefined) ||
      (frame.field === 'output' && row.finalOutput !== undefined)) {
      return;
    }
    if (resolvedTurn !== undefined) {
      this.turnChanges.set(canonicalChatTurnId(resolvedTurn.turnId), ++this.turnChangeRevision);
    }
    const bufferKey: string = `${rowKey}::${frame.field}`;
    const existing: DeltaEntry | undefined = this.deltaBuffer.get(bufferKey);
    if (existing === undefined) {
      const entry: DeltaEntry = new DeltaEntry();
      entry.rowKey = rowKey;
      entry.field = frame.field;
      entry.text = frame.delta;
      this.deltaBuffer.set(bufferKey, entry);
    } else {
      existing.text = `${existing.text}${frame.delta}`;
    }
    this.scheduleBatchFlush();
  }

  private scheduleBatchFlush(): void {
    if (this.batchTimer >= 0) {
      return;
    }
    this.batchTimer = setTimeout(() => {
      this.batchTimer = -1;
      this.flushDeltas();
    }, STREAM_BATCH_INTERVAL_MS);
  }

  private clearBatchTimer(): void {
    if (this.batchTimer >= 0) {
      clearTimeout(this.batchTimer);
      this.batchTimer = -1;
    }
  }

  private clearBufferedField(rowKey: string, field: string): void {
    const stale: string[] = [];
    this.deltaBuffer.forEach((entry: DeltaEntry, key: string) => {
      if (entry.rowKey === rowKey && entry.field === field) {
        stale.push(key);
      }
    });
    for (let i = 0; i < stale.length; i++) {
      this.deltaBuffer.delete(stale[i]);
    }
  }

  private clearBufferedDelta(rowKey: string): void {
    const stale: string[] = [];
    this.deltaBuffer.forEach((entry: DeltaEntry, key: string) => {
      if (entry.rowKey === rowKey) {
        stale.push(key);
      }
    });
    for (let i = 0; i < stale.length; i++) {
      this.deltaBuffer.delete(stale[i]);
    }
  }

  private flushBufferedRow(rowKey: string): void {
    const pending: DeltaEntry[] = [];
    const stale: string[] = [];
    this.deltaBuffer.forEach((entry: DeltaEntry, key: string) => {
      if (entry.rowKey === rowKey) {
        pending.push(entry);
        stale.push(key);
      }
    });
    for (let i = 0; i < stale.length; i++) {
      this.deltaBuffer.delete(stale[i]);
    }
    for (let i = 0; i < pending.length; i++) {
      this.applyDelta(pending[i]);
    }
  }

  private applyDelta(entry: DeltaEntry): void {
    const row: ChatRowModel | undefined = this.rowIndex.get(entry.rowKey);
    if (row === undefined || entry.text.length === 0) {
      return;
    }
    if (entry.field === 'output') {
      row.liveOutput = appendClamped(row.liveOutput, entry.text, MAX_TASK_OUTPUT_CHARS);
    } else if (entry.field === 'input_text') {
      row.toolInput = `${row.toolInput}${entry.text}`;
      if (row.kind === 'tool_call' || row.kind === 'progress') {
        // `NotifyUser` progress and argument summaries are derived from the streamed input text, so
        // the card must be recomputed as the partial JSON grows — not only on the next tool frame.
        const prevFile: string = row.filePath;
        const prevHasFile: boolean = row.hasFileCard;
        const prevHasDiff: boolean = row.hasDiff;
        row.refreshToolPresentation();
        if (row.filePath !== prevFile || row.hasFileCard !== prevHasFile || row.hasDiff !== prevHasDiff) {
          this.transitionOwners.updateRow(row, prevFile, prevHasFile, prevHasDiff, this.rows);
        }
      }
    } else {
      row.text = `${row.text}${entry.text}`;
      // Assistant prose is streamed without quote markers; keep the rendered copy in step and bump
      // the revision so the card rebuilds its line model instead of reusing cached nodes.
      if (row.quoteCount === 0) {
        row.displayText = row.text;
      }
      row.textRevision += 1;
    }
  }

  private flushDeltas(): void {
    if (this.deltaBuffer.size === 0) {
      return;
    }
    this.deltaBuffer.forEach((entry: DeltaEntry) => {
      this.applyDelta(entry);
    });
    this.deltaBuffer.clear();
    this.streamTick += 1;
  }

  private onItemRemoved(frame: WsItemRemovedFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    const turn: ConversationTurnState | undefined = this.findTurn(frame.turnId);
    if (turn !== undefined) {
      this.turnChanges.set(canonicalChatTurnId(turn.turnId), ++this.turnChangeRevision);
      turn.items = turn.items.filter((item: TurnItemState) => item.itemId !== frame.itemId);
    }
    const rowKey: string = chatRowKey(this.activeSessionId, turn?.turnId ?? frame.turnId, frame.itemId);
    if (!this.rowIndex.has(rowKey)) {
      return;
    }
    this.rowIndex.delete(rowKey);
    this.clearBufferedDelta(rowKey);
    // The removed item may have been one member of a tool run, so the run itself is recomputed
    // instead of only dropping the row from the flat list.
    this.rebuildTurnRows(turn);
    this.settleStreamingState();
  }

  private onAgentFrame(frame: WsAgentFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    const statusProvided: boolean = frame.status !== undefined;
    const wasRunning: boolean = this.runtime.status === 'running';
    if (statusProvided) {
      this.clearIdleFallbackTimer();
      this.invalidateQueueConfirmation();
    }
    const next: AgentRuntimeState = new AgentRuntimeState();
    next.sessionId = frame.sessionId;
    next.agentId = frame.agentId;
    next.status = frame.status ?? this.runtime.status;
    next.compacting = frame.compacting ?? this.runtime.compacting;
    next.model = frame.model ?? this.runtime.model;
    next.thinking = frame.thinking ?? this.runtime.thinking;
    next.permissionMode = frame.permissionMode ?? this.runtime.permissionMode;
    next.planMode = frame.planMode ?? this.runtime.planMode;
    next.swarmMode = frame.swarmMode ?? this.runtime.swarmMode;
    next.towerMode = frame.towerMode ?? this.runtime.towerMode;
    next.contextTokens = frame.contextTokens ?? this.runtime.contextTokens;
    next.maxContextTokens = frame.maxContextTokens ?? this.runtime.maxContextTokens;
    next.goal = this.runtime.goal;
    next.todos = this.runtime.todos;
    this.runtime = next;
    if (statusProvided) {
      this.focus.liveStreamActive = next.status === 'running';
      this.queueRuntimeIdle = next.status === 'idle';
      if (next.status !== 'running') {
        this.clearStaleRunningFlags();
        this.settleStreamingState();
        if (next.status === 'idle') {
          const latest: ConversationTurnState | undefined = this.latestAgentTurn(this.turns);
          this.refreshQueueOutcome();
          this.recordNormalTurnCompletion(latest);
        }
        if (wasRunning) {
          this.focus.bumpSessionMutation();
        }
        void this.syncQueue();
      }
    }
    if (frame.compacting === false) {
      this.scheduleAutoSend();
    }
  }

  private clearStaleRunningFlags(): void {
    let changed: boolean = false;
    for (let t = 0; t < this.turns.length; t++) {
      const turn: ConversationTurnState = this.turns[t];
      if (turn.status === 'running') {
        turn.status = 'ended';
        turn.outcome = undefined;
        this.turnChanges.set(canonicalChatTurnId(turn.turnId), ++this.turnChangeRevision);
        changed = true;
      }
      for (let i = 0; i < turn.items.length; i++) {
        const item: TurnItemState = turn.items[i];
        if (item.status === 'running') {
          item.status = 'ended';
          const rowKey: string = chatRowKey(this.activeSessionId, turn.turnId, item.itemId);
          const row: ChatRowModel | undefined = this.rowIndex.get(rowKey);
          if (row !== undefined) {
            row.status = 'ended';
          }
          changed = true;
        }
      }
    }
    if (changed) {
      this.flushDeltas();
      // Rebuild so turnCompleted / turnPromptText / isTailAssistant recompute and the copy + undo
      // footer appears as soon as the agent reports idle.
      this.rebuildRows();
    }
  }

  private onContextFrame(frame: WsContextFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    this.runtime.contextTokens = frame.contextTokens;
    if (frame.maxContextTokens !== undefined) {
      this.runtime.maxContextTokens = frame.maxContextTokens;
    }
  }

  private onGoalFrame(frame: WsGoalFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    this.runtime.goal = frame.goal;
  }

  private onTodoFrame(frame: WsTodoFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    this.runtime.todos = frame.items;
  }

  private onTaskListFrame(frame: WsTaskListFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId)) {
      return;
    }
    void this.refreshSubagents();
  }

  private onTaskFrame(frame: WsTaskFrame): void {
    if (!this.matchesMainAgent(frame.sessionId, frame.agentId) || frame.task.kind !== 'subagent') {
      return;
    }
    void this.refreshSubagents();
  }

  private onTaskOutputFrame(frame: WsTaskOutputFrame): void {
    if (!this.matchesSession(frame.sessionId)) {
      return;
    }
    // A folded tool run keeps its children out of `rows`, so the log has to reach the group members
    // as well or a collapsed task would stop updating until its run is expanded again.
    for (let r = 0; r < this.rows.length; r++) {
      const row: ChatRowModel = this.rows[r];
      this.appendTaskOutput(row, frame);
      const children: ChatRowModel[] = row.groupChildren;
      for (let c = 0; c < children.length; c++) {
        this.appendTaskOutput(children[c], frame);
      }
    }
  }

  private appendTaskOutput(row: ChatRowModel, frame: WsTaskOutputFrame): void {
    if (row.taskId.length === 0 || row.taskId !== frame.taskId) {
      return;
    }
    const merged: string = `${row.liveOutput}${frame.text}`;
    row.liveOutput = merged.length > MAX_TASK_OUTPUT_CHARS
      ? merged.substring(merged.length - MAX_TASK_OUTPUT_CHARS)
      : merged;
  }

  private recordNormalTurnCompletion(turn: ConversationTurnState | undefined): void {
    if (turn === undefined || turn.kind !== 'agent' || turn.status !== 'ended' ||
      turn.outcome !== 'completed' || turn.endReason !== undefined || turn.error !== undefined ||
      turn.turnId.length === 0 || turn.turnId === this.lastCompletedTurnId) {
      return;
    }
    this.lastCompletedTurnId = turn.turnId;
    this.lastCompletedTurnNumber = turn.turnNumber ?? -1;
    this.lastCompletedTurnSeq += 1;
  }

  private onInteractionFrame(frame: WsInteractionFrame): void {
    if (!this.matchesSession(frame.sessionId)) {
      return;
    }
    const incoming: InteractionState = frame.interaction;
    if (incoming.status === 'pending' && this.endedInteractionIds.has(incoming.interactionId)) {
      return;
    }
    if (incoming.status !== 'pending') {
      this.endedInteractionIds.add(incoming.interactionId);
    }
    const approvals: InteractionState[] = [];
    const questions: InteractionState[] = [];
    const unsupported: InteractionState[] = [];
    for (let i = 0; i < this.pendingApprovals.length; i++) {
      const existing: InteractionState = this.pendingApprovals[i];
      if (existing.interactionId !== incoming.interactionId) {
        approvals.push(existing);
      }
    }
    for (let i = 0; i < this.pendingQuestions.length; i++) {
      const existing: InteractionState = this.pendingQuestions[i];
      if (existing.interactionId !== incoming.interactionId) {
        questions.push(existing);
      }
    }
    for (let i = 0; i < this.pendingUnsupportedInteractions.length; i++) {
      const existing: InteractionState = this.pendingUnsupportedInteractions[i];
      if (existing.interactionId !== incoming.interactionId) {
        unsupported.push(existing);
      }
    }
    if (incoming.status === 'pending') {
      if (incoming.kind === 'approval' && incoming.isSupported) {
        approvals.push(incoming);
      } else if (incoming.kind === 'question' && incoming.isSupported) {
        questions.push(incoming);
      } else {
        unsupported.push(incoming);
        this.focus.setUnsupportedInteraction(incoming.interactionId);
      }
    }
    this.pendingApprovals = approvals;
    this.pendingQuestions = questions;
    this.pendingUnsupportedInteractions = unsupported;
    this.interactionsRevision += 1;
    this.interactionChanges.set(incoming.interactionId, this.interactionsRevision);
    this.interactionUpdateRevision += 1;
    this.syncFocusApproval();
    this.syncFocusQuestion();
  }

  findPlanReviewRow(interactionId: string, toolCallId: string): ChatRowModel | undefined {
    const matches = (row: ChatRowModel): boolean => row.planReview !== undefined &&
      (row.interactionId === interactionId || (toolCallId.length > 0 && row.itemId === toolCallId));
    for (const row of this.rows) {
      if (matches(row)) {
        return row;
      }
      const child: ChatRowModel | undefined = row.groupChildren.find(matches);
      if (child !== undefined) {
        return child;
      }
    }
    return undefined;
  }

  hasEndedInteraction(interactionId: string): boolean {
    return this.endedInteractionIds.has(interactionId);
  }

  private onNoticeFrame(frame: WsNoticeFrame): void {
    if (!this.matchesSession(frame.sessionId)) {
      return;
    }
    const row: ChatRowModel = new ChatRowModel();
    const key: string = chatRowKey(this.activeSessionId, 'notice', `${frame.eventCreatedAt}::${frame.notice.title}`);
    row.kind = 'notification';
    row.rowKey = key;
    row.itemId = key;
    row.turnId = '';
    row.noticeTitle = frame.notice.title;
    row.text = frame.notice.detail ?? '';
    row.diagnostic = frame.notice.code ?? '';
    row.severity = frame.notice.level === 'error'
      ? 'error'
      : (frame.notice.level === 'warning' ? 'warning' : 'info');
    row.status = 'ended';
    this.rowIndex.set(key, row);
    this.appendRow(row);
  }

  private findStreamRow(rowKey: string): ChatRowModel | undefined {
    return this.rowIndex.get(rowKey);
  }

  private findTurn(turnId: string): ConversationTurnState | undefined {
    for (let i = 0; i < this.turns.length; i++) {
      if (canonicalChatTurnId(this.turns[i].turnId) === canonicalChatTurnId(turnId)) {
        return this.turns[i];
      }
    }
    return undefined;
  }

  private appendRow(row: ChatRowModel): void {
    const next: ChatRowModel[] = this.rows.slice();
    next.push(row);
    this.rows = next;
  }

  private touchRows(): void {
    this.rows = this.rows.slice();
  }

  // Rows are rebuilt from the turn list, but never recreated: `buildRows` receives the mounted
  // instances and updates them in place, so `rowIndex`, `rows` and the cards bound to them all keep
  // pointing at the same live objects.
  //
  // `rowIndex` is the reuse source because it is the only index that also holds the children of a
  // folded run. Seeding from `rows` alone would hand `buildTurnRows` a fresh model for every child
  // on each rebuild, while the mounted sub-card keeps its ForEach key and stays bound to the old
  // instance — a running tool would freeze under an expanded group.
  private rebuildTurnRows(turn: ConversationTurnState | undefined): void {
    if (turn === undefined || this.rows.length === 0) {
      this.rebuildRows();
      return;
    }
    const idx: number = this.turns.indexOf(turn);
    if (idx < 0) {
      this.rebuildRows();
      return;
    }
    this.rows = patchTurnInRows(this.activeSessionId, this.turns, idx, this.rows, this.rowIndex, this.hostId());
    this.transitionOwners.rebuild(this.rows);
  }

  private rebuildRows(): void {
    const previous: Map<string, ChatRowModel> = new Map<string, ChatRowModel>();
    this.rowIndex.forEach((row: ChatRowModel, key: string) => {
      previous.set(key, row);
    });
    const rebuilt: ChatRowModel[] = buildRows(this.activeSessionId, this.turns, previous, this.hostId());
    this.indexRows(rebuilt);
    this.rows = rebuilt;
    this.transitionOwners.rebuild(this.rows);
  }

  private indexRows(rows: ChatRowModel[]): void {
    this.rowIndex.clear();
    for (let i: number = 0; i < rows.length; i++) {
      this.rowIndex.set(rows[i].rowKey, rows[i]);
      // A folded tool still receives its own frames, so the children have to stay addressable by
      // `rowKey` even though only the group row is mounted in the list.
      const children: ChatRowModel[] = rows[i].groupChildren;
      for (let c: number = 0; c < children.length; c++) {
        this.rowIndex.set(children[c].rowKey, children[c]);
      }
    }
  }

  private assignTransitionOwners(): void {
    this.transitionOwners.rebuild(this.rows);
  }

  dispose(): void {
    this.detach();
  }
}


let sharedChatStreamController: ChatStreamController | undefined = undefined;

export function getSharedChatStreamController(): ChatStreamController {
  if (sharedChatStreamController === undefined) {
    sharedChatStreamController = new ChatStreamController();
  }
  return sharedChatStreamController;
}
