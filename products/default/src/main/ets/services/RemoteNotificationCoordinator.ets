import { common, WantAgent } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { UIUtils } from '@kit.ArkUI';
import { BusinessError, commonEventManager } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  ApprovalRiskLevel,
  ConnectionHealthListener,
  ConnectionHealthState,
  DataSourceProvider,
  InteractionState,
  IRemoteDataSource,
  RemoteApiError,
  RemoteErrorCode,
  RemoteSourceSnapshot,
  SessionListResponse,
  SessionSummary,
  TurnOutcome,
  WorkspaceFocusStore,
  WsEventListener,
  WsServerFrame,
  WsSessionGlobalEvent
} from '@kimi/core_network';
import { resolveApprovalRisk } from '@kimi/feat_chat';
import { AppPreferencesStore } from '@kimi/core_storage';
import { LiveViewBridge, LiveViewPresentation } from './LiveViewBridge';
import {
  INTERACTION_DECISION_ACTION,
  makeInteractionDecisionAgent,
  makeOpenSessionAgent,
  NotificationSessionRoute
} from './NotificationSessionRoute';

const NOTIFICATION_LOG_TAG: string = 'KimiRemoteNotice';
const PREFERENCE_FIELDS: string[] = ['prefs.notifyTaskComplete', 'prefs.notifyInteraction', 'prefs.notifyBackgroundOnly',
  'prefs.liveViewEnabled'];
const TARGET_FIELDS: string[] = ['focus.activeDeviceId', 'focus.activeDataSourceMode', 'focus.activeRelayRegion',
  'focus.connectionHealth', 'focus.activeLocalOrigin', 'focus.remoteAccessState', 'focus.lastScenarioEventSeq'];
const SESSION_FIELDS: string[] = ['focus.activeSessionId', 'focus.activeHostId'];
const LIVE_VIEW_STATUS_FIELDS: string[] = ['focus.liveViewRuntimeStatus', 'focus.liveViewStatusDetail'];
const MAX_SEEN_EVENTS: number = 512;
const RECONCILE_CONCURRENCY: number = 4;
const LISTENER_RETRY_DELAY_MS: number = 5000;
const MONITOR_ERROR_MESSAGES: string[] = [
  'the target is illegal. The target must be an instance of @ObservedV2 (with at least one @Trace inside) or @ComponentV2.',
  'path must be string or Array of string.',
  'the monitorFunc is illegal, monitorFunc must be function or but cannot be an anonymous function.'
];
let notificationSequence: number = Date.now() % 80000000;

function safeErrorCode(error: BusinessError): string {
  const code: number | string | undefined = error?.code;
  if (typeof code === 'number' && Number.isSafeInteger(code)) {
    return String(code);
  }
  return typeof code === 'string' && /^13000[0-2]$/.test(code) ? code : '-1';
}

function isMonitorArgumentError(operation: string, error: BusinessError): boolean {
  const detail: string | undefined = MONITOR_ERROR_MESSAGES[Number(safeErrorCode(error)) - 130000];
  return detail !== undefined && error.message === `${operation} failed because ${detail}`;
}

function safeErrorMessage(error: BusinessError): string {
  const message: string | undefined = error?.message;
  if (typeof message !== 'string' || message.length === 0) {
    return 'no message';
  }
  return isMonitorArgumentError('addMonitor', error) || isMonitorArgumentError('clearMonitor', error)
    ? message : '[redacted]';
}

function nextNotificationId(): number {
  notificationSequence += 1;
  return notificationSequence;
}

function rememberEvent(seen: Set<string>, key: string): void {
  seen.add(key);
  if (seen.size > MAX_SEEN_EVENTS) {
    seen.delete(seen.values().next().value as string);
  }
}

class SessionActivityState {
  hostId: string = '';
  title: string = '';
  running: boolean = false;
  backgroundTasks: boolean = false;
  awaitingReconnectSummary: boolean = false;
  turnId: string = '';
  outcome?: TurnOutcome;
  lastActivityAt: number = 0;
  lastSummaryAt: number = 0;
  lastInteractionClearAt: number = 0;
  snapshotInFlight?: Promise<void>;
  snapshotRequested: boolean = false;
  activityRevision: number = 0;
  interactionRevision: number = 0;
}

class SessionReconciliation {
  readonly id: string;
  readonly state: SessionActivityState;
  readonly hostId: string;

  constructor(id: string, state: SessionActivityState) {
    this.id = id;
    this.state = state;
    this.hostId = state.hostId;
  }
}

class PendingNotification {
  readonly id: number = nextNotificationId();
  readonly nonce: string = util.generateRandomUUID();
  readonly route: NotificationSessionRoute;
  readonly interaction: InteractionState;
  readonly risk: ApprovalRiskLevel;
  readonly detail: string;
  readonly expiresAt: number;
  publishing: boolean = false;
  published: boolean = false;
  responding: boolean = false;
  expireTimer: number = -1;

  constructor(route: NotificationSessionRoute, interaction: InteractionState) {
    this.route = route;
    this.interaction = interaction;
    this.risk = resolveApprovalRisk(interaction);
    const approval = interaction.approvalRequest;
    const question = interaction.questionRequest?.questions[0];
    this.detail = (approval?.action || approval?.toolName || question?.question || '请打开会话查看详情').trim().slice(0, 180)
      || '请打开会话查看详情';
    this.expiresAt = Date.parse(approval?.expiresAt ?? '');
  }

  allowsDirectDecision(): boolean {
    const req = this.interaction.approvalRequest;
    return this.interaction.kind === 'approval' && this.interaction.status === 'pending' &&
      req !== undefined && (req.toolName.trim().length > 0 || req.action.trim().length > 0) &&
      this.risk === 'normal';
  }

  confirmationText(): string {
    if (this.risk === 'high_risk') {
      return '高危操作待确认，点击打开会话';
    }
    if (this.risk === 'plan_review') {
      return '实施计划待审阅，点击打开会话';
    }
    return '电脑有操作待确认，点击打开会话';
  }
}

// ArkUI calls each monitor with its observed target as the receiver and keys it by function name on that target.
@ObservedV2
export class RemoteNotificationCoordinator implements WsEventListener, ConnectionHealthListener {
  private readonly ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
  private readonly bundleName: string;
  private readonly context: common.UIAbilityContext;
  @Trace private focus: WorkspaceFocusStore;
  @Trace private prefs: AppPreferencesStore;
  private readonly liveView: LiveViewBridge;
  private readonly sessions: Map<string, SessionActivityState> = new Map();
  private readonly pending: Map<string, PendingNotification> = new Map();
  private readonly resolvedInteractions: Set<string> = new Set();
  private readonly endedTurns: Set<string> = new Set();
  private readonly listenerCleanup: Map<string, () => void> = new Map();
  private readonly failedListeners: Set<string> = new Set();
  private listenerRetryTimer: number = -1;
  private subscriber?: commonEventManager.CommonEventSubscriber;
  private started: boolean = false;
  private installingListeners: boolean = false;
  private disposed: boolean = false;
  private permissionRequested: boolean = false;
  private permissionCheckInFlight?: Promise<void>;
  private online: boolean = false;
  private lastHealth: ConnectionHealthState = ConnectionHealthState.DISCONNECTED;
  private connectionRevision: number = 0;
  private stateRevision: number = 0;
  private targetGeneration: number = 0;
  private targetKey: string = '';
  private reconciliationRequested: boolean = false;
  private reconciliationInFlight: boolean = false;
  private sessionsUpdatedDuringDiscovery?: Set<string>;
  private subscribing: boolean = false;

  private handleTargetChange(): void {
    if (this.started) {
      this.syncTarget();
    }
  }

  private handleSessionChange(): void {
    if (this.started) {
      this.refreshPresentations();
    }
  }

  private handlePreferencesChange(): void {
    if (this.started) {
      void this.maybeRequestNotificationPermission();
      this.refreshPresentations();
    }
  }

  private handleLiveViewStatusChange(): void {
    if (this.started) {
      this.refreshInteractionNotifications();
    }
  }

  private handleVisibilityChange(): void {
    if (!this.started) {
      return;
    }
    if (this.focus.appInForeground) {
      this.installListeners();
      this.liveView.notifyAppForeground();
    }
    if (this.online && this.ds.getMode() !== 'mock_demo') {
      void this.maybeRequestNotificationPermission();
    }
    this.refreshPresentations();
  }

  constructor(context: common.UIAbilityContext, focus: WorkspaceFocusStore, prefs: AppPreferencesStore) {
    this.context = context;
    this.bundleName = context.abilityInfo.bundleName;
    this.focus = focus;
    this.prefs = prefs;
    this.liveView = new LiveViewBridge(focus);
  }

  start(): void {
    if (this.disposed || this.installingListeners) {
      return;
    }
    this.started = true;
    if (this.subscriber === undefined && !this.subscribing) {
      void this.subscribeToDecisions();
    }
    this.installListeners();
    this.syncTarget();
    this.refreshPresentations();
  }

  private installListeners(allowDelayedRetry: boolean = true): void {
    if (!this.started || this.installingListeners || this.listenerRetryTimer >= 0) {
      return;
    }
    this.installingListeners = true;
    try {
      this.registerListener('WebSocket events', () => this.ds.addWsListener(this), () => this.ds.removeWsListener(this));
      this.registerListener('connection health', () => this.ds.addConnectionHealthListener(this),
        () => this.ds.removeConnectionHealthListener(this));
      this.registerListener('notification target', () => UIUtils.addMonitor(this, TARGET_FIELDS, this.handleTargetChange),
        () => UIUtils.clearMonitor(this, TARGET_FIELDS, this.handleTargetChange));
      this.registerListener('notification visibility',
        () => UIUtils.addMonitor(this, 'focus.appInForeground', this.handleVisibilityChange),
        () => UIUtils.clearMonitor(this, 'focus.appInForeground', this.handleVisibilityChange));
      this.registerListener('notification session', () => UIUtils.addMonitor(this, SESSION_FIELDS, this.handleSessionChange),
        () => UIUtils.clearMonitor(this, SESSION_FIELDS, this.handleSessionChange));
      this.registerListener('notification preferences',
        () => UIUtils.addMonitor(this, PREFERENCE_FIELDS, this.handlePreferencesChange),
        () => UIUtils.clearMonitor(this, PREFERENCE_FIELDS, this.handlePreferencesChange));
      this.registerListener('live view status',
        () => UIUtils.addMonitor(this, LIVE_VIEW_STATUS_FIELDS, this.handleLiveViewStatusChange),
        () => UIUtils.clearMonitor(this, LIVE_VIEW_STATUS_FIELDS, this.handleLiveViewStatusChange));
    } finally {
      this.installingListeners = false;
    }
    if (allowDelayedRetry && this.started && this.failedListeners.size > 0) {
      this.listenerRetryTimer = setTimeout((): void => {
        this.listenerRetryTimer = -1;
        this.installListeners(false);
      }, LISTENER_RETRY_DELAY_MS);
    }
  }

  private registerListener(name: string, add: () => void, remove: () => void): void {
    if (this.listenerCleanup.has(name)) {
      return;
    }
    try {
      add();
      this.listenerCleanup.set(name, remove);
      this.failedListeners.delete(name);
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      const firstFailure: boolean = !this.failedListeners.has(name);
      this.failedListeners.add(name);
      if (firstFailure) {
        this.logFailure(`observe ${name}`, failure);
      }
      if (!isMonitorArgumentError('addMonitor', failure)) {
        this.removeListener(name, remove, firstFailure);
      }
    }
  }

  private removeListener(name: string, remove: () => void, reportFailure: boolean = true): void {
    try {
      remove();
    } catch (error) {
      if (reportFailure) {
        this.logFailure(`remove ${name} listener`, error as BusinessError);
      }
    }
  }

  dispose(): void {
    if (!this.started) {
      return;
    }
    this.started = false;
    this.disposed = true;
    if (this.listenerRetryTimer >= 0) {
      clearTimeout(this.listenerRetryTimer);
      this.listenerRetryTimer = -1;
    }
    this.failedListeners.clear();
    for (const entry of this.listenerCleanup) {
      this.removeListener(entry[0], entry[1]);
    }
    this.listenerCleanup.clear();
    if (this.subscriber !== undefined) {
      this.unsubscribe(this.subscriber);
      this.subscriber = undefined;
    }
    this.resetSessions();
    this.liveView.show(false);
  }

  onHealthChanged(state: ConnectionHealthState): void {
    this.installListeners();
    this.syncTarget(state);
  }

  onConnectionReady(_generation: number, reconnected: boolean, sourceHostId?: string): void {
    this.installListeners();
    if (reconnected) {
      if (sourceHostId === undefined || sourceHostId.length === 0) {
        this.syncTarget();
      }
      this.requestReconciliation();
    }
  }

  onFrame(frame: WsServerFrame, sourceHostId?: string): void {
    if (!this.started) {
      return;
    }
    if (frame.type !== 'session' && frame.type !== 'interaction' && frame.type !== 'agent' &&
      frame.type !== 'turn.started' && frame.type !== 'turn.ended' && frame.type !== 'turns') {
      return;
    }
    this.syncTarget();
    if (frame.type === 'session') {
      this.handleSession(frame, sourceHostId);
      return;
    }
    const state: SessionActivityState | undefined = this.findSession(frame.sessionId, undefined, sourceHostId);
    if (state === undefined) {
      return;
    }
    if (frame.type === 'interaction') {
      state.interactionRevision = ++this.stateRevision;
      if (state.snapshotInFlight !== undefined) {
        state.snapshotRequested = true;
      }
      this.handleInteraction(frame.sessionId, state, frame.interaction, frame.eventCreatedAt);
      this.refreshPresentations();
      return;
    }
    const timestamp: number = Date.parse(frame.eventCreatedAt) || 0;
    if (frame.agentId !== 'main' || timestamp < state.lastActivityAt) {
      return;
    }
    if (frame.type === 'turns') {
      const active = frame.turns.find((turn) => turn.kind === 'agent' && turn.status === 'running');
      if (active === undefined || this.endedTurns.has(this.eventKey(frame.sessionId, active.turnId)) ||
        (state.running && state.turnId === active.turnId)) {
        return;
      }
      this.markRunning(state, active.turnId);
    } else if (frame.type === 'agent') {
      if (frame.status === undefined) {
        return;
      }
      if (frame.status === 'running' && frame.compacting !== true && !state.running) {
        this.markRunning(state);
      } else if (frame.status !== 'running' && state.running && !state.backgroundTasks &&
        !state.awaitingReconnectSummary) {
        this.finishSession(frame.sessionId, state, frame.eventCreatedAt);
      } else {
        return;
      }
    } else if (frame.turn.kind === 'agent') {
      const turnKey: string = this.eventKey(frame.sessionId, frame.turn.turnId);
      if (this.endedTurns.has(turnKey)) {
        return;
      }
      if (frame.type === 'turn.started' && frame.turn.status === 'running') {
        this.markRunning(state, frame.turn.turnId);
      } else if (frame.type === 'turn.ended') {
        rememberEvent(this.endedTurns, turnKey);
        if (!state.running || (state.turnId.length > 0 && state.turnId !== frame.turn.turnId)) {
          return;
        }
        state.outcome = frame.turn.outcome;
        if (state.backgroundTasks) {
          return;
        }
        this.finishSession(frame.sessionId, state, frame.eventCreatedAt);
      } else {
        return;
      }
    } else {
      return;
    }
    state.lastActivityAt = timestamp;
    state.activityRevision = ++this.stateRevision;
    this.refreshPresentations();
  }

  private readTargetKey(): string {
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
    return JSON.stringify([source.mode, source.region, source.accountId, source.deviceId,
      this.focus.activeLocalOrigin]);
  }

  private isCurrentTarget(generation: number): boolean {
    return this.started && generation === this.targetGeneration && this.targetKey === this.readTargetKey();
  }

  private syncTarget(health: ConnectionHealthState = this.focus.connectionHealth): void {
    if (!this.started) {
      return;
    }
    const key: string = this.readTargetKey();
    if (this.targetKey !== key) {
      this.targetKey = key;
      this.targetGeneration += 1;
      this.connectionRevision += 1;
      this.online = false;
      this.resetSessions();
      this.refreshPresentations();
    }
    if (health !== this.lastHealth && health !== ConnectionHealthState.ONLINE) {
      this.connectionRevision += 1;
      if (this.ds.getMode() !== 'mock_demo') {
        for (const session of this.sessions.values()) {
          if (session.running) {
            session.awaitingReconnectSummary = true;
          }
        }
      }
    }
    this.lastHealth = health;
    const online: boolean = this.ds.getActiveTarget().deviceId.length > 0 && health === ConnectionHealthState.ONLINE;
    if (online === this.online) {
      return;
    }
    this.online = online;
    if (online && this.ds.getMode() !== 'mock_demo') {
      this.requestReconciliation();
      void this.maybeRequestNotificationPermission();
    }
  }

  private requestReconciliation(): void {
    if (!this.started || !this.online || this.ds.getMode() === 'mock_demo') {
      return;
    }
    this.reconciliationRequested = true;
    if (!this.reconciliationInFlight) {
      void this.reconcileWhenOnline();
    }
  }

  private async reconcileWhenOnline(): Promise<void> {
    this.reconciliationInFlight = true;
    try {
      while (this.started && this.online && this.reconciliationRequested) {
        this.reconciliationRequested = false;
        const generation: number = this.targetGeneration;
        const connection: number = this.connectionRevision;
        await this.reconcileActiveSessions(() => this.isCurrentTarget(generation) && this.connectionRevision === connection);
      }
    } finally {
      this.reconciliationInFlight = false;
    }
  }

  private async reconcileActiveSessions(isCurrent: () => boolean): Promise<void> {
    const revision: number = this.stateRevision;
    const unavailableHosts: Set<string> = new Set();
    const pendingIds: Set<string> = new Set();
    for (const event of this.pending.values()) {
      pendingIds.add(event.route.sessionId);
    }
    const tracked: SessionReconciliation[] = [];
    const trackedIds: Set<string> = new Set();
    for (const entry of this.sessions) {
      if (entry[1].running || entry[1].snapshotInFlight !== undefined || pendingIds.has(entry[0])) {
        tracked.push(new SessionReconciliation(entry[0], entry[1]));
        trackedIds.add(entry[0]);
      }
    }
    const summaries: Map<string, SessionSummary> = new Map();
    const updated: Set<string> = new Set();
    this.sessionsUpdatedDuringDiscovery = updated;
    try {
      const result: SessionListResponse = await this.ds.listSessions({ busy: true, includeHosts: true });
      if (!isCurrent()) {
        return;
      }
      for (const host of result.unavailableHosts) {
        unavailableHosts.add(host.hostId);
      }
      for (const summary of result.items) {
        if (summary.id.length === 0 || unavailableHosts.has(summary.hostId)) {
          continue;
        }
        summaries.set(summary.id, summary);
        if (!trackedIds.has(summary.id) && !updated.has(summary.id) && !summary.archived &&
          (summary.activity !== 'idle' || summary.pendingInteraction !== 'none')) {
          const state: SessionActivityState | undefined = this.findSession(summary.id, summary);
          if (state !== undefined && state.hostId === summary.hostId) {
            tracked.push(new SessionReconciliation(summary.id, state));
            trackedIds.add(summary.id);
          }
        }
      }
    } catch (_error) {
    } finally {
      this.sessionsUpdatedDuringDiscovery = undefined;
    }
    const available: SessionReconciliation[] = tracked.filter(entry => !unavailableHosts.has(entry.hostId));
    for (let start: number = 0; start < available.length && isCurrent(); start += RECONCILE_CONCURRENCY) {
      const batch: Promise<void>[] = [];
      for (const entry of available.slice(start, start + RECONCILE_CONCURRENCY)) {
        batch.push(this.reconcileSession(entry, summaries.get(entry.id), revision, isCurrent));
      }
      await Promise.all(batch);
    }
  }

  private async reconcileSession(entry: SessionReconciliation, listed: SessionSummary | undefined,
    revision: number, isCurrent: () => boolean): Promise<void> {
    const state: SessionActivityState = entry.state;
    const canApply = (): boolean => isCurrent() && this.sessions.get(entry.id) === state && state.hostId === entry.hostId;
    if (!canApply()) {
      return;
    }
    let summary: SessionSummary | undefined = listed?.hostId === entry.hostId ? listed : undefined;
    try {
      // Absence from a busy page can mean pagination or an unavailable SSH host.
      if (summary === undefined) {
        summary = await this.ds.getSession(entry.id, undefined, entry.hostId);
      }
      if (summary.id !== entry.id || (summary.hostId.length > 0 && summary.hostId !== entry.hostId)) {
        return;
      }
    } catch (error) {
      if (!(error instanceof RemoteApiError) || error.bizCode !== RemoteErrorCode.SESSION_NOT_FOUND) {
        return;
      }
    }
    if (!canApply()) {
      return;
    }
    state.awaitingReconnectSummary = false;
    const archived: boolean = summary === undefined || summary.archived;
    if (state.activityRevision <= revision) {
      state.title = summary?.title || state.title;
      state.backgroundTasks = !archived && summary?.activity === 'background';
      if (archived || summary?.activity === 'idle') {
        state.outcome = summary?.lastTurnOutcome ?? state.outcome;
        this.completeActivity(entry.id, state);
      } else {
        this.markRunning(state);
      }
    }
    const interactionsUnchanged: boolean = state.interactionRevision <= revision;
    const noPendingInteraction: boolean = archived || summary?.pendingInteraction === 'none';
    const shouldRefreshInteractions: boolean = !interactionsUnchanged || !noPendingInteraction;
    if (!shouldRefreshInteractions) {
      state.interactionRevision = ++this.stateRevision;
      state.snapshotRequested = false;
      this.clearSessionInteractions(entry.id);
    }
    this.refreshPresentations();
    if (shouldRefreshInteractions) {
      await this.fetchPendingInteractions(entry.id, state);
    }
  }

  private needsNotificationPermission(): boolean {
    if (!this.started || !this.online || !this.focus.appInForeground || this.ds.getMode() === 'mock_demo') {
      return false;
    }
    if (this.prefs.notifyInteraction || this.prefs.notifyTaskComplete) {
      return true;
    }
    if (this.isApprovalFallbackEnabled()) {
      for (const event of this.pending.values()) {
        if (event.interaction.kind === 'approval' && this.shouldNotify(event.route.sessionId, event.route.hostId) &&
          !(Number.isFinite(event.expiresAt) && event.expiresAt <= Date.now())) {
          return true;
        }
      }
    }
    return false;
  }

  private maybeRequestNotificationPermission(): Promise<void> {
    if (this.permissionCheckInFlight !== undefined) {
      return this.permissionCheckInFlight;
    }
    if (this.permissionRequested || !this.needsNotificationPermission() ||
      !canIUse('SystemCapability.Notification.Notification')) {
      return Promise.resolve();
    }
    this.permissionCheckInFlight = this.requestNotificationPermission(this.targetGeneration);
    return this.permissionCheckInFlight;
  }

  private async requestNotificationPermission(generation: number): Promise<void> {
    try {
      const enabled: boolean | undefined = await this.readNotificationPermission();
      if (enabled === false && this.isCurrentTarget(generation) && this.needsNotificationPermission()) {
        this.permissionRequested = true;
        await notificationManager.requestEnableNotification(this.context);
        this.refreshPresentations();
      }
    } catch (error) {
      this.logFailure('notification permission request', error as BusinessError);
    } finally {
      this.permissionCheckInFlight = undefined;
    }
  }

  private resetSessions(): void {
    for (const event of this.pending.values()) {
      this.clearPendingNotification(event);
    }
    this.pending.clear();
    this.sessions.clear();
    this.endedTurns.clear();
    this.resolvedInteractions.clear();
    this.focus.hasRunningSession = false;
  }

  private eventKey(sessionId: string, eventId: string): string {
    return JSON.stringify([sessionId, eventId]);
  }

  private findSession(sessionId: string, summary?: SessionSummary, sourceHostId?: string): SessionActivityState | undefined {
    const known: SessionActivityState | undefined = this.sessions.get(sessionId);
    if (known !== undefined) {
      return sourceHostId === undefined || sourceHostId === known.hostId ? known : undefined;
    }
    if (summary === undefined && sourceHostId === undefined && sessionId !== this.focus.activeSessionId) {
      return undefined;
    }
    const state: SessionActivityState = new SessionActivityState();
    state.hostId = sourceHostId ?? summary?.hostId ?? this.focus.activeHostId;
    const isVisibleSession: boolean = sessionId === this.focus.activeSessionId && state.hostId === this.focus.activeHostId;
    state.title = summary?.title ?? (isVisibleSession ? this.focus.activeSessionTitle : '');
    this.sessions.set(sessionId, state);
    return state;
  }

  private handleSession(frame: WsSessionGlobalEvent, sourceHostId?: string): void {
    const summary: SessionSummary = frame.session;
    if (sourceHostId !== undefined && sourceHostId.length > 0 && summary.hostId.length > 0 &&
      summary.hostId !== sourceHostId) {
      return;
    }
    // The primary stream can forward summaries that identify an SSH host.
    const summarySource: string | undefined = sourceHostId === '' ? summary.hostId : sourceHostId;
    const state: SessionActivityState | undefined = this.findSession(summary.id, summary, summarySource);
    const timestamp: number = Date.parse(frame.eventCreatedAt) || 0;
    if (state === undefined || timestamp < state.lastSummaryAt) {
      return;
    }
    this.sessionsUpdatedDuringDiscovery?.add(summary.id);
    state.lastSummaryAt = timestamp;
    state.hostId = summarySource ?? summary.hostId;
    state.title = summary.title || state.title;
    if (frame.change === 'deleted' || frame.change === 'archived') {
      this.clearSessionInteractions(summary.id, frame.eventCreatedAt);
      this.sessions.delete(summary.id);
    } else {
      if (timestamp >= state.lastActivityAt) {
        state.awaitingReconnectSummary = false;
        state.activityRevision = ++this.stateRevision;
        state.backgroundTasks = summary.activity === 'background';
        if (summary.activity !== 'idle') {
          this.markRunning(state);
        } else if (state.running && summary.pendingInteraction === 'none') {
          state.outcome = summary.lastTurnOutcome ?? state.outcome;
          this.finishSession(summary.id, state, frame.eventCreatedAt);
        }
        state.lastActivityAt = timestamp;
      }
      if (summary.pendingInteraction !== 'none') {
        state.interactionRevision = ++this.stateRevision;
        void this.fetchPendingInteractions(summary.id, state);
      } else if (timestamp >= state.lastInteractionClearAt) {
        state.interactionRevision = ++this.stateRevision;
        state.snapshotRequested = false;
        state.lastInteractionClearAt = timestamp;
        this.clearSessionInteractions(summary.id, frame.eventCreatedAt);
      }
    }
    this.refreshPresentations();
  }

  private markRunning(state: SessionActivityState, turnId: string = ''): void {
    if (!state.running || (turnId.length > 0 && state.turnId !== turnId)) {
      state.turnId = turnId;
      state.outcome = undefined;
    }
    state.running = true;
  }

  private finishSession(sessionId: string, state: SessionActivityState, timestamp: string): void {
    if (!state.running) {
      return;
    }
    state.interactionRevision = ++this.stateRevision;
    state.snapshotRequested = false;
    state.lastInteractionClearAt = Math.max(state.lastInteractionClearAt, Date.parse(timestamp) || 0);
    this.clearSessionInteractions(sessionId, timestamp);
    this.completeActivity(sessionId, state);
  }

  private completeActivity(sessionId: string, state: SessionActivityState): void {
    if (!state.running) {
      return;
    }
    state.running = false;
    if (state.turnId.length > 0) {
      rememberEvent(this.endedTurns, this.eventKey(sessionId, state.turnId));
    }
    state.turnId = '';
    if (this.prefs.notifyTaskComplete && this.shouldNotify(sessionId, state.hostId)) {
      const title: string = state.outcome === 'interrupted' ? '任务已中断' :
        (state.outcome === 'failed' ? '任务执行失败' : '任务已完成');
      void this.publishCompletion(this.route(sessionId, state.hostId), title, state.title || '远程会话');
    }
  }

  private canReadPending(sessionId: string, state: SessionActivityState): boolean {
    return this.started && this.sessions.get(sessionId) === state &&
      (this.prefs.notifyInteraction || this.prefs.liveViewEnabled);
  }

  private async fetchPendingInteractions(sessionId: string, state: SessionActivityState): Promise<void> {
    if (!this.canReadPending(sessionId, state)) {
      return;
    }
    state.snapshotRequested = true;
    if (state.snapshotInFlight === undefined) {
      state.snapshotInFlight = this.drainPendingSnapshots(sessionId, state);
    }
    await state.snapshotInFlight;
  }

  private async drainPendingSnapshots(sessionId: string, state: SessionActivityState): Promise<void> {
    try {
      do {
        state.snapshotRequested = false;
        await this.readPendingInteractions(sessionId, state);
      } while (state.snapshotRequested && this.canReadPending(sessionId, state));
    } finally {
      state.snapshotInFlight = undefined;
    }
  }

  private async readPendingInteractions(sessionId: string, state: SessionActivityState): Promise<void> {
    const generation: number = this.targetGeneration;
    const connection: number = this.connectionRevision;
    const revision: number = state.interactionRevision;
    const hostId: string = state.hostId;
    try {
      const interactions: InteractionState[] = await this.ds.listPendingInteractions(sessionId, hostId);
      if (!this.isCurrentTarget(generation) || this.connectionRevision !== connection ||
        this.sessions.get(sessionId) !== state || state.hostId !== hostId || state.interactionRevision !== revision) {
        return;
      }
      const pendingIds: Set<string> = new Set();
      for (const interaction of interactions) {
        if (interaction.status === 'pending') {
          pendingIds.add(interaction.interactionId);
        }
        this.handleInteraction(sessionId, state, interaction, interaction.createdAt);
      }
      for (const event of this.pending.values()) {
        if (event.route.sessionId === sessionId && event.route.hostId === hostId &&
          !pendingIds.has(event.route.interactionId)) {
          this.resolveInteraction(this.eventKey(sessionId, event.route.interactionId));
        }
      }
      this.refreshPresentations();
    } catch (_error) {
    }
  }

  private handleInteraction(sessionId: string, state: SessionActivityState, interaction: InteractionState,
    timestamp: string): void {
    if (interaction.interactionId.length === 0) {
      return;
    }
    const key: string = this.eventKey(sessionId, interaction.interactionId);
    if (interaction.status === 'ended') {
      this.resolveInteraction(key);
      return;
    }
    const interactionAt: number = Date.parse(interaction.createdAt) || Date.parse(timestamp) || 0;
    if (this.pending.has(key) || this.resolvedInteractions.has(key) ||
      (interactionAt > 0 && interactionAt < state.lastInteractionClearAt)) {
      return;
    }
    const event: PendingNotification = new PendingNotification(this.route(sessionId, state.hostId,
      interaction.interactionId), interaction);
    if (Number.isFinite(event.expiresAt)) {
      if (event.expiresAt <= Date.now()) {
        return;
      }
      event.expireTimer = setTimeout(() => {
        this.resolveInteraction(key);
        this.refreshPresentations();
      }, event.expiresAt - Date.now());
    }
    this.pending.set(key, event);
  }

  private clearSessionInteractions(sessionId: string, timestamp?: string): void {
    const clearAt: number = timestamp === undefined ? Infinity : (Date.parse(timestamp) || Date.now());
    for (const event of this.pending.values()) {
      if (event.route.sessionId === sessionId && (Date.parse(event.interaction.createdAt) || 0) <= clearAt) {
        this.resolveInteraction(this.eventKey(sessionId, event.route.interactionId));
      }
    }
  }

  private resolveInteraction(key: string): void {
    rememberEvent(this.resolvedInteractions, key);
    const event: PendingNotification | undefined = this.pending.get(key);
    if (event !== undefined) {
      this.pending.delete(key);
      this.clearPendingNotification(event);
    }
  }

  private clearPendingNotification(event: PendingNotification): void {
    if (event.expireTimer >= 0) {
      clearTimeout(event.expireTimer);
    }
    if (event.published) {
      void this.cancelNotification(event.id);
    }
  }

  private route(sessionId: string, hostId: string, interactionId: string = ''): NotificationSessionRoute {
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, hostId);
    return new NotificationSessionRoute(sessionId, hostId, interactionId, snapshot.deviceId, snapshot.mode,
      snapshot.region, snapshot.accountId, this.focus.activeLocalOrigin);
  }

  private shouldNotify(sessionId: string, hostId: string): boolean {
    return this.started && (!this.prefs.notifyBackgroundOnly || !this.focus.appInForeground ||
      sessionId !== this.focus.activeSessionId || hostId !== this.focus.activeHostId);
  }

  private isApprovalFallbackEnabled(): boolean {
    if (!this.prefs.liveViewEnabled || this.prefs.notifyTaskComplete || this.prefs.notifyInteraction ||
      this.ds.getMode() === 'mock_demo') {
      return false;
    }
    const status: string = this.focus.liveViewRuntimeStatus;
    // When enabling Live View, the previous in-app disabled status remains until the system check finishes.
    return status === 'unsupported' || status === 'permission_restricted' || status === 'error' ||
      (status === 'disabled' && this.focus.liveViewStatusDetail !== '已在应用设置中关闭实况窗。');
  }

  private canUseInteractionNotification(event: PendingNotification): boolean {
    return this.prefs.notifyInteraction || (event.interaction.kind === 'approval' && this.isApprovalFallbackEnabled());
  }

  private refreshInteractionNotifications(): void {
    if (!this.started) {
      return;
    }
    for (const entry of this.pending) {
      const key: string = entry[0];
      const event: PendingNotification = entry[1];
      const enabled: boolean = this.canUseInteractionNotification(event);
      if (enabled && this.shouldNotify(event.route.sessionId, event.route.hostId) &&
        !event.publishing && !event.published && (!this.subscribing || event.interaction.kind === 'question')) {
        void this.publishInteraction(key, event);
      } else if (!enabled && event.published) {
        event.published = false;
        void this.cancelNotification(event.id);
      }
    }
  }

  private refreshPresentations(): void {
    if (!this.started) {
      return;
    }
    let runningId: string = '';
    let runningState: SessionActivityState | undefined;
    for (const entry of this.sessions) {
      const sessionId: string = entry[0];
      const activity: SessionActivityState = entry[1];
      if (activity.running && (runningState === undefined || sessionId === this.focus.activeSessionId)) {
        runningId = sessionId;
        runningState = activity;
      }
    }
    if (this.ds.getMode() !== 'mock_demo') {
      this.focus.hasRunningSession = runningState !== undefined;
    }
    let pendingApproval: PendingNotification | undefined;
    for (const event of this.pending.values()) {
      if (event.interaction.kind === 'approval') {
        pendingApproval = event;
        break;
      }
    }
    const liveViewEnabled: boolean = this.prefs.liveViewEnabled;
    const presentation: LiveViewPresentation | undefined = pendingApproval !== undefined
      ? this.approvalPresentation(pendingApproval)
      : this.runningPresentation(runningId, runningState);
    this.liveView.show(liveViewEnabled, presentation);
    this.refreshInteractionNotifications();
  }

  private approvalPresentation(event: PendingNotification): LiveViewPresentation {
    const title: string = this.sessions.get(event.route.sessionId)?.title || '远程会话';
    const presentation: LiveViewPresentation = {
      key: `approval:${event.nonce}:${title}`,
      title: title.slice(0, 120),
      status: event.risk === 'plan_review' ? '等待审阅计划' : '等待审批',
      detail: event.allowsDirectDecision() ? event.detail : event.confirmationText(),
      open: () => makeOpenSessionAgent(this.bundleName, event.route, event.id * 3)
    };
    if (this.subscriber !== undefined && event.allowsDirectDecision()) {
      presentation.decisionButtons = () => this.buildDecisionButtons(event);
      presentation.key += ':actionable';
    }
    return presentation;
  }

  private runningPresentation(sessionId: string, state?: SessionActivityState): LiveViewPresentation | undefined {
    if (state === undefined) {
      return undefined;
    }
    const route: NotificationSessionRoute = this.route(sessionId, state.hostId);
    return {
      key: JSON.stringify([this.targetKey, sessionId, state.hostId, state.title]),
      title: state.title.slice(0, 120) || '远程会话',
      status: '任务运行中',
      detail: '打开会话查看进度',
      open: () => makeOpenSessionAgent(this.bundleName, route, nextNotificationId() * 3)
    };
  }

  private async buildDecisionButtons(event: PendingNotification): Promise<notificationManager.NotificationActionButton[]> {
    const approve: WantAgent | undefined = await this.buildDecisionAgent(event, 'approve', 1);
    const deny: WantAgent | undefined = await this.buildDecisionAgent(event, 'deny', 2);
    if (approve === undefined || deny === undefined) {
      return [];
    }
    return [{ title: '允许', wantAgent: approve }, { title: '拒绝', wantAgent: deny }];
  }

  private async buildDecisionAgent(event: PendingNotification, decision: 'approve' | 'deny',
    requestOffset: number): Promise<WantAgent | undefined> {
    try {
      return await makeInteractionDecisionAgent(this.bundleName, event.route, decision, event.nonce,
        event.id * 3 + requestOffset);
    } catch (error) {
      this.logFailure(`notification ${decision} WantAgent`, error as BusinessError);
      return undefined;
    }
  }

  private async readNotificationPermission(): Promise<boolean | undefined> {
    try {
      if (canIUse('SystemCapability.Notification.Notification')) {
        return await notificationManager.isNotificationEnabled();
      }
    } catch (error) {
      this.logFailure('notification permission check', error as BusinessError);
    }
    return undefined;
  }

  private async buildOpenAgent(route: NotificationSessionRoute, id: number): Promise<WantAgent | undefined> {
    try {
      return await makeOpenSessionAgent(this.bundleName, route, id * 3);
    } catch (error) {
      this.logFailure('notification open session WantAgent', error as BusinessError);
      return undefined;
    }
  }

  private async publishInteraction(key: string, event: PendingNotification): Promise<void> {
    event.publishing = true;
    const generation: number = this.targetGeneration;
    const canPublish = (): boolean => this.isCurrentTarget(generation) && this.pending.get(key) === event &&
      this.canUseInteractionNotification(event) && this.shouldNotify(event.route.sessionId, event.route.hostId) &&
      !(Number.isFinite(event.expiresAt) && event.expiresAt <= Date.now());
    try {
      if (!this.prefs.notifyInteraction) {
        await this.maybeRequestNotificationPermission();
      }
      if (!canPublish() || await this.readNotificationPermission() !== true || !canPublish()) {
        return;
      }
      const open: WantAgent | undefined = await this.buildOpenAgent(event.route, event.id);
      if (open === undefined || !canPublish()) {
        return;
      }
      const buttons: notificationManager.NotificationActionButton[] =
        this.subscriber !== undefined && event.allowsDirectDecision() ? await this.buildDecisionButtons(event) : [];
      if (!canPublish()) {
        return;
      }
      const approval: boolean = event.interaction.kind === 'approval';
      const title: string = this.sessions.get(event.route.sessionId)?.title || '远程会话';
      const detail: string = approval && buttons.length === 0 ? event.confirmationText() : event.detail;
      const request: notificationManager.NotificationRequest = {
        id: event.id,
        notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
        isAlertOnce: true,
        tapDismissed: !approval || buttons.length === 0,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: { title: approval ? '会话请求审批' : '会话有新提问', text: `${title.slice(0, 70)} · ${detail}` }
        },
        wantAgent: open
      };
      if (Number.isFinite(event.expiresAt) && event.expiresAt > Date.now()) {
        request.autoDeletedTime = event.expiresAt;
      }
      if (buttons.length > 0) {
        request.actionButtons = buttons;
      }
      const current: boolean = await this.publishForTarget(event.id, generation, request);
      if (current) {
        if (canPublish()) {
          event.published = true;
        } else {
          await this.cancelNotification(event.id);
        }
      }
    } finally {
      event.publishing = false;
    }
  }

  private async publishCompletion(route: NotificationSessionRoute, title: string, sessionTitle: string): Promise<void> {
    const generation: number = this.targetGeneration;
    const canPublish = (): boolean => this.isCurrentTarget(generation) && this.prefs.notifyTaskComplete &&
      this.shouldNotify(route.sessionId, route.hostId);
    if (await this.readNotificationPermission() !== true || !canPublish()) {
      return;
    }
    const id: number = nextNotificationId();
    const open: WantAgent | undefined = await this.buildOpenAgent(route, id);
    if (open === undefined || !canPublish()) {
      return;
    }
    await this.publishForTarget(id, generation, {
      id: id,
      notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
      tapDismissed: true,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: { title: title, text: sessionTitle.slice(0, 128) }
      },
      wantAgent: open
    });
  }

  private async publishForTarget(id: number, generation: number,
    request: notificationManager.NotificationRequest): Promise<boolean> {
    try {
      await notificationManager.publish(request);
    } catch (error) {
      this.logFailure('notification publish', error as BusinessError);
      return false;
    }
    const current: boolean = this.isCurrentTarget(generation);
    if (!current) {
      await this.cancelNotification(id);
    }
    return current;
  }

  private async cancelNotification(id: number): Promise<void> {
    try {
      await notificationManager.cancel(id);
    } catch (_error) {
    }
  }

  private async subscribeToDecisions(): Promise<void> {
    this.subscribing = true;
    try {
      const subscriber = await commonEventManager.createSubscriber({
        events: [INTERACTION_DECISION_ACTION],
        publisherBundleName: this.bundleName
      });
      if (!this.started) {
        this.unsubscribe(subscriber);
        return;
      }
      commonEventManager.subscribe(subscriber, (error, data) => {
        if ((!error || error.code === 0) && data !== undefined) {
          void this.respondToDecision(data);
        }
      });
      this.subscriber = subscriber;
    } catch (error) {
      this.logFailure('subscribe approvals', error as BusinessError);
    } finally {
      this.subscribing = false;
      this.refreshPresentations();
    }
  }

  private unsubscribe(subscriber: commonEventManager.CommonEventSubscriber): void {
    try {
      commonEventManager.unsubscribe(subscriber);
    } catch (_error) {
    }
  }

  private async respondToDecision(data: commonEventManager.CommonEventData): Promise<void> {
    const params = data.parameters;
    if (!this.started || data.event !== INTERACTION_DECISION_ACTION || params === undefined) {
      return;
    }
    if (typeof params['sessionId'] !== 'string' || typeof params['interactionId'] !== 'string' ||
      (params['decision'] !== 'approve' && params['decision'] !== 'deny')) {
      return;
    }
    const sessionId: string = params['sessionId'] as string;
    const interactionId: string = params['interactionId'] as string;
    const decision: string = params['decision'] as string;
    this.syncTarget();
    const key: string = this.eventKey(sessionId, interactionId);
    const event: PendingNotification | undefined = this.pending.get(key);
    if (event === undefined || event.responding || !event.allowsDirectDecision() || event.nonce !== params['nonce'] ||
      event.route.hostId !== params['hostId'] || event.route.deviceId !== params['deviceId'] ||
      event.route.accountId !== params['accountId'] || event.route.region !== params['region'] ||
      event.route.mode !== params['mode'] || event.route.localOrigin !== params['localOrigin']) {
      return;
    }
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, event.route.hostId);
    const current = (): boolean => this.started && this.pending.get(key) === event &&
      this.sessions.get(sessionId)?.hostId === event.route.hostId &&
      event.route.matchesConnection(snapshot, this.focus.activeLocalOrigin) &&
      event.route.deviceId === snapshot.deviceId && DataSourceProvider.isRemoteSourceCurrent(snapshot, false) &&
      !(Number.isFinite(event.expiresAt) && event.expiresAt <= Date.now());
    if (!current()) {
      return;
    }
    event.responding = true;
    try {
      const pending: InteractionState[] = await snapshot.source.listPendingInteractions(sessionId, snapshot.hostId);
      if (!current()) {
        return;
      }
      const interaction: InteractionState | undefined = pending.find((item: InteractionState): boolean =>
        item.interactionId === interactionId && item.status === 'pending');
      if (interaction === undefined) {
        this.resolveInteraction(key);
        this.refreshPresentations();
        return;
      }
      if (interaction.kind !== 'approval' || interaction.approvalRequest === undefined ||
        (interaction.approvalRequest.toolName.trim().length === 0 &&
          interaction.approvalRequest.action.trim().length === 0) ||
        resolveApprovalRisk(interaction) !== 'normal') {
        return;
      }
      await snapshot.source.respondApproval(sessionId, interactionId, {
        kind: 'approval', decision: decision === 'approve' ? 'approved' : 'rejected'
      }, snapshot.hostId);
      if (current()) {
        this.resolveInteraction(key);
        this.refreshPresentations();
      }
    } catch (error) {
      this.logFailure('respond approval', error as BusinessError);
    } finally {
      event.responding = false;
    }
  }

  private logFailure(operation: string, error: BusinessError): void {
    hilog.warn(0x0000, NOTIFICATION_LOG_TAG, '%{public}s failed (%{public}s): %{public}s', operation,
      safeErrorCode(error), safeErrorMessage(error));
  }
}
