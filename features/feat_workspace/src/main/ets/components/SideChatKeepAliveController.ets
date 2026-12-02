import { util } from '@kit.ArkTS';
import {
  AgentRuntimeState,
  AgentTurnsPage,
  buildQuoteMarkdown,
  buildSideChatScopeKey,
  CapabilityAvailability,
  ConnectionHealthState,
  ConversationTurnState,
  DataSourceMode,
  DataSourceProvider,
  filterSideChatVisibleTurns,
  getWorkspaceFocusStore,
  hasForkBoundaryItem,
  IRemoteDataSource,
  PermissionMode,
  PromptContentPart,
  PromptQueueItem,
  PromptTextPart,
  RealtimeChannelReadiness,
  RelayRegion,
  RemoteSessionSubscription,
  RemoteSourceSnapshot,
  SideChatBtwResponse,
  SideChatCloseTarget,
  SideChatDraftEntry,
  SubmitPromptRequest,
  TurnItemState,
  WorkspaceFocusStore,
  WsAgentFrame,
  WsItemDeltaFrame,
  WsItemFrame,
  WsItemRemovedFrame,
  WsItemUpdatedFrame,
  WsServerFrame,
  WsTurnFrame,
  WsTurnMetadataSnapshot,
  WsTurnsFailedFrame,
  WsTurnsFrame,
  WsTurnsRemovedFrame,
  WsTurnUpdatedFrame
} from '@kimi/core_network';
import {
  describeChannelReadinessReason,
  isSideChatVisibleItem,
  matchesWsSourceHost,
  WorkspaceTone,
  WorkspaceWsBridge
} from './WorkspaceModels';

export type SideChatErrorKind = 'start' | 'history' | 'send' | 'turn' | '';

export interface SideChatToolCallPresentation {
  name: string;
  statusLabel: string;
  tone: WorkspaceTone;
  detail: string;
}

export interface SideChatControllerDeps {
  getFocus: () => WorkspaceFocusStore;
  captureRemoteSource: (sessionId?: string, hostId?: string) => RemoteSourceSnapshot;
  isRemoteSourceCurrent: (snapshot: RemoteSourceSnapshot, requireSameFocus?: boolean) => boolean;
  retainSessionSubscription: (
    snapshot: RemoteSourceSnapshot,
    agentIds?: string[]
  ) => Promise<RemoteSessionSubscription>;
  resolveSourceForMode: (mode: DataSourceMode) => IRemoteDataSource;
}

const TOOL_DETAIL_MAX_CHARS: number = 140;

export function stripSideChatAnsiCodes(raw: string): string {
  return raw.replace(
    /(?:\u001b\]|\u009d)[\s\S]*?(?:\u0007|\u001b\\|\u009c)|(?:\u001b\[|\u009b)[0-?]*[ -/]*[@-~]|\u001b[ -/]*[0-~]/g,
    ''
  );
}

export function sideChatItemMarkdownText(item: TurnItemState): string {
  if (item.type === 'notification') {
    const direct: string = stripSideChatAnsiCodes(item.text).trim();
    if (direct.length > 0) {
      return direct;
    }
    const parts: string[] = [];
    const title: string = stripSideChatAnsiCodes(item.notificationTitle).trim();
    const body: string = stripSideChatAnsiCodes(item.notificationBody).trim();
    if (title.length > 0) {
      parts.push(title);
    }
    if (body.length > 0) {
      parts.push(body);
    }
    return parts.join('\n\n');
  }
  return stripSideChatAnsiCodes(item.text);
}

function summarizeToolSnippet(raw: string): string {
  const cleaned: string = stripSideChatAnsiCodes(raw).replace(/\r\n/g, '\n').trim();
  if (cleaned.length === 0) {
    return '';
  }
  const compact: string = cleaned.replace(/\s+/g, ' ');
  if (compact.length <= TOOL_DETAIL_MAX_CHARS) {
    return compact;
  }
  return `${compact.substring(0, TOOL_DETAIL_MAX_CHARS)}…`;
}

export function presentSideChatToolCall(item: TurnItemState): SideChatToolCallPresentation {
  const name: string = item.toolName.trim().length > 0 ? item.toolName.trim() : '未知工具';
  let statusLabel: string = '已完成';
  let tone: WorkspaceTone = 'green';
  if (item.status === 'running') {
    if (item.stage === 'awaiting_approval') {
      statusLabel = '等待审批';
      tone = 'amber';
    } else {
      statusLabel = '运行中';
      tone = 'blue';
    }
  } else if (item.error.trim().length > 0 || item.outcome === 'failed') {
    statusLabel = '失败';
    tone = 'red';
  } else if (item.outcome === 'interrupted') {
    statusLabel = '已中断';
    tone = 'amber';
  }
  const detail: string = summarizeToolSnippet(item.error) ||
    summarizeToolSnippet(item.note) ||
    summarizeToolSnippet(item.inputText) ||
    summarizeToolSnippet(item.output);
  return {
    name: name,
    statusLabel: statusLabel,
    tone: tone,
    detail: detail
  };
}

function formatTurnFailureMessage(turn: ConversationTurnState | WsTurnMetadataSnapshot): string {
  const errMsg: string = turn.error?.message?.trim() ?? '';
  if (errMsg.length > 0) {
    return errMsg;
  }
  switch (turn.endReason) {
    case 'max_steps':
      return '侧边提问已达到最大步骤上限。';
    case 'blocked':
      return '侧边提问已被策略拦截，未能完成。';
    case 'filtered':
      return '侧边提问回复被安全策略过滤。';
    case 'user_cancelled':
    case 'aborted':
      return '侧边提问已中止。';
    case 'error':
      return '侧边提问回合执行出错，可重试。';
    default:
      return turn.outcome === 'failed' ? '侧边提问回合执行失败，可重试。' : '';
  }
}

function hasTurnFailure(turn: ConversationTurnState | WsTurnMetadataSnapshot): boolean {
  if (turn.outcome === 'failed' || turn.error !== undefined) {
    return true;
  }
  return turn.endReason === 'error' || turn.endReason === 'blocked' ||
    turn.endReason === 'filtered' || turn.endReason === 'max_steps';
}

@ObservedV2
export class SideChatSessionView {
  @Trace scopeKey: string = '';
  @Trace btwAgentId: string = '';
  @Trace items: TurnItemState[] = [];
  @Trace draft: string = '';
  @Trace quotedText: string = '';
  @Trace quotedSource: string = '';
  @Trace starting: boolean = false;
  @Trace submitting: boolean = false;
  @Trace generating: boolean = false;
  @Trace capability: CapabilityAvailability = 'available';
  @Trace errorText: string = '';
  @Trace errorKind: SideChatErrorKind = '';
  @Trace retryHint: string = '';
  @Trace channelCanWrite: boolean = true;
  @Trace channelBlockReason: string = '';
  @Trace lastBoundarySeen: boolean = false;
  @Trace contentRevision: number = 0;
}

class SideChatLiveRecord {
  readonly scopeKey: string;
  readonly mode: DataSourceMode;
  readonly region: RelayRegion;
  readonly deviceId: string;
  readonly hostId: string;
  readonly sessionId: string;
  readonly view: SideChatSessionView;
  snapshot: RemoteSourceSnapshot;
  subscription?: RemoteSessionSubscription;
  wsListener?: WorkspaceWsBridge;
  resolvedModel: string = '';
  resolvedThinking: string = '';
  resolvedPermissionMode?: PermissionMode = undefined;
  pendingPromptId: string = '';
  pendingPromptContent: string = '';
  historySeq: number = 0;
  streamRevision: number = 0;
  turnLifecycleSeq: number = 0;
  generation: number = 0;
  activeTurnId: string = '';
  awaitingNewTurnAfterSubmit: boolean = false;
  lastSyncedChannelRevision: number = -1;
  channelRecoverySeq: number = 0;
  pendingBootstrapAfterStart: boolean = false;
  closed: boolean = false;
  readonly knownEndedTurnIds: Set<string> = new Set<string>();
  readonly pendingReconcileItems: Set<string> = new Set<string>();
  readonly provisionalItemIds: Set<string> = new Set<string>();
  readonly itemRevisions: Map<string, number> = new Map<string, number>();
  readonly itemTurnIds: Map<string, string> = new Map<string, string>();
  readonly turnOrdinals: Map<string, number> = new Map<string, number>();
  readonly hiddenItemIds: Set<string> = new Set<string>();
  readonly removedItemIds: Set<string> = new Set<string>();
  readonly removedTurnIds: Set<string> = new Set<string>();
  boundaryTurnId: string = '';
  boundaryOrdinal?: number;
  latestHistoryOrdinal: number = -1;

  constructor(
    scopeKey: string,
    mode: DataSourceMode,
    region: RelayRegion,
    deviceId: string,
    hostId: string,
    sessionId: string,
    snapshot: RemoteSourceSnapshot
  ) {
    this.scopeKey = scopeKey;
    this.mode = mode;
    this.region = region;
    this.deviceId = deviceId;
    this.hostId = hostId;
    this.sessionId = sessionId;
    this.snapshot = snapshot;
    this.view = new SideChatSessionView();
    this.view.scopeKey = scopeKey;
  }
}

function defaultControllerDeps(): SideChatControllerDeps {
  return {
    getFocus: (): WorkspaceFocusStore => getWorkspaceFocusStore(),
    captureRemoteSource: (sessionId?: string, hostId?: string): RemoteSourceSnapshot =>
      DataSourceProvider.captureRemoteSource(sessionId, hostId),
    isRemoteSourceCurrent: (snapshot: RemoteSourceSnapshot, requireSameFocus?: boolean): boolean =>
      DataSourceProvider.isRemoteSourceCurrent(snapshot, requireSameFocus),
    retainSessionSubscription: (
      snapshot: RemoteSourceSnapshot,
      agentIds?: string[]
    ): Promise<RemoteSessionSubscription> =>
      DataSourceProvider.retainSessionSubscription(snapshot, agentIds),
    resolveSourceForMode: (mode: DataSourceMode): IRemoteDataSource =>
      mode === 'mock_demo' ? DataSourceProvider.getDemoDataSource() : DataSourceProvider.getLiveDataSource()
  };
}

function resolveMode(raw: string, fallback: DataSourceMode): DataSourceMode {
  if (raw === 'mock_demo' || raw === 'live_relay' || raw === 'live_local') {
    return raw;
  }
  return fallback;
}

function resolveRegion(raw: string, fallback: RelayRegion): RelayRegion {
  if (raw === 'mainland-cn' || raw === 'global') {
    return raw;
  }
  return fallback;
}

export class SideChatKeepAliveController {
  private readonly deps: SideChatControllerDeps;
  private readonly records: Map<string, SideChatLiveRecord> = new Map<string, SideChatLiveRecord>();
  private readonly closedAgentKeys: Set<string> = new Set<string>();
  private lastObservedScopeKey: string = '';

  constructor(deps?: SideChatControllerDeps) {
    this.deps = deps ?? defaultControllerDeps();
  }

  activateCurrentScope(
    currentModel: string = '',
    currentThinking: string = '',
    currentPermissionMode?: PermissionMode
  ): SideChatSessionView {
    const focus: WorkspaceFocusStore = this.deps.getFocus();
    const snapshot: RemoteSourceSnapshot = this.deps.captureRemoteSource(focus.activeSessionId, focus.activeHostId);
    const mode: DataSourceMode = resolveMode(focus.activeDataSourceMode, snapshot.mode);
    const region: RelayRegion = resolveRegion(focus.activeRelayRegion, snapshot.region);
    const deviceId: string = focus.activeDeviceId.length > 0 ? focus.activeDeviceId : snapshot.deviceId;
    const hostId: string = focus.activeHostId;
    const sessionId: string = focus.activeSessionId;
    const scopeKey: string = buildSideChatScopeKey(mode, region, deviceId, hostId, sessionId);
    this.lastObservedScopeKey = scopeKey;

    if (sessionId.length === 0) {
      const emptyView: SideChatSessionView = new SideChatSessionView();
      emptyView.scopeKey = scopeKey;
      emptyView.capability = snapshot.source.getCapabilities().sideChatBtw;
      return emptyView;
    }

    const existing: SideChatLiveRecord | undefined = this.records.get(scopeKey);
    if (existing !== undefined && !existing.closed && this.isRecordCurrent(existing)) {
      if (currentModel.length > 0) {
        existing.resolvedModel = currentModel;
      }
      if (currentThinking.length > 0) {
        existing.resolvedThinking = currentThinking;
      }
      if (currentPermissionMode !== undefined) {
        existing.resolvedPermissionMode = currentPermissionMode;
      }
      existing.view.capability = existing.snapshot.source.getCapabilities().sideChatBtw;
      this.refreshChannelReadiness(existing);
      this.attachWsListener(existing);
      if ((existing.view.btwAgentId.length === 0 || existing.subscription === undefined) &&
        !existing.view.starting && existing.view.capability === 'available') {
        void this.startRecord(existing, currentModel, currentThinking, currentPermissionMode);
      }
      return existing.view;
    }

    if (existing !== undefined) {
      this.disposeRecord(existing, true);
      this.records.delete(scopeKey);
    }

    const record: SideChatLiveRecord = new SideChatLiveRecord(
      scopeKey,
      mode,
      region,
      deviceId,
      hostId,
      sessionId,
      snapshot
    );
    if (currentModel.length > 0) {
      record.resolvedModel = currentModel;
    }
    if (currentThinking.length > 0) {
      record.resolvedThinking = currentThinking;
    }
    if (currentPermissionMode !== undefined) {
      record.resolvedPermissionMode = currentPermissionMode;
    }
    record.lastSyncedChannelRevision = focus.realtimeChannelRevision;
    record.view.capability = snapshot.source.getCapabilities().sideChatBtw;
    this.restoreFromDraftStore(record, focus.sideChatDrafts.get(scopeKey));
    this.refreshChannelReadiness(record);
    this.records.set(scopeKey, record);
    this.attachWsListener(record);
    if (record.view.capability === 'available') {
      void this.startRecord(record, currentModel, currentThinking, currentPermissionMode);
    }
    return record.view;
  }

  getActiveRecord(scopeKey: string): SideChatSessionView | undefined {
    return this.records.get(scopeKey)?.view;
  }

  setDraft(scopeKey: string, text: string): void {
    const record: SideChatLiveRecord | undefined = this.records.get(scopeKey);
    if (record === undefined || record.closed) {
      return;
    }
    if (record.view.draft !== text) {
      record.view.draft = text;
      this.syncDraft(record);
    }
  }

  applySeedQuote(scopeKey: string, text: string, source: string): void {
    const record: SideChatLiveRecord | undefined = this.records.get(scopeKey);
    if (record === undefined || record.closed) {
      return;
    }
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      return;
    }
    record.view.quotedText = trimmed;
    record.view.quotedSource = source;
    this.syncDraft(record);
  }

  clearQuote(scopeKey: string): void {
    const record: SideChatLiveRecord | undefined = this.records.get(scopeKey);
    const focus: WorkspaceFocusStore = this.deps.getFocus();
    focus.clearPendingSideChatSeed();
    if (record === undefined || record.closed) {
      return;
    }
    if (record.view.quotedText.length > 0 || record.view.quotedSource.length > 0) {
      record.view.quotedText = '';
      record.view.quotedSource = '';
      this.syncDraft(record);
    }
  }

  refreshActiveChannelReadiness(): void {
    this.syncForRealtimeChannelChange(false);
  }

  syncForRealtimeChannelChange(force: boolean = false): void {
    const currentRev: number = this.deps.getFocus().realtimeChannelRevision;
    this.records.forEach((record: SideChatLiveRecord): void => {
      if (record.closed) {
        return;
      }
      this.refreshChannelReadiness(record);
      if (!this.isRecordCurrent(record)) {
        return;
      }
      record.view.capability = record.snapshot.source.getCapabilities().sideChatBtw;
      this.attachWsListener(record);
      if (!record.view.channelCanWrite || record.view.capability !== 'available') {
        return;
      }
      const needsBootstrap: boolean = record.view.btwAgentId.length === 0 || record.subscription === undefined;
      const revisionAdvanced: boolean = currentRev !== record.lastSyncedChannelRevision;
      if (!force && !revisionAdvanced && !needsBootstrap) {
        return;
      }
      if (needsBootstrap) {
        if (record.view.starting) {
          record.pendingBootstrapAfterStart = true;
          return;
        }
        record.lastSyncedChannelRevision = currentRev;
        void this.startRecord(
          record,
          record.resolvedModel,
          record.resolvedThinking,
          record.resolvedPermissionMode
        );
        return;
      }
      record.lastSyncedChannelRevision = currentRev;
      void this.reconcileActiveSubscription(record);
    });
  }

  async submit(
    scopeKey: string,
    text: string,
    currentModel: string = '',
    currentThinking: string = '',
    currentPermissionMode?: PermissionMode
  ): Promise<void> {
    const record: SideChatLiveRecord | undefined = this.records.get(scopeKey);
    const question: string = text.trim();
    if (record === undefined || record.closed || question.length === 0 ||
      record.view.starting || record.view.submitting || !record.view.channelCanWrite ||
      record.view.capability !== 'available' || !this.isRecordCurrent(record)) {
      return;
    }
    const generation: number = record.generation;
    record.view.draft = question;
    record.view.submitting = true;
    this.clearError(record);
    this.syncDraft(record);

    try {
      if (record.view.btwAgentId.length === 0 || record.subscription === undefined) {
        await this.startRecord(record, currentModel, currentThinking, currentPermissionMode);
        if (record.closed || record.generation !== generation || !this.isRecordCurrent(record) ||
          record.view.btwAgentId.length === 0 || record.subscription === undefined) {
          return;
        }
      }

      const quote: string = record.view.quotedText;
      const content: PromptContentPart[] = this.buildContent(record, question);
      const encoded: string = JSON.stringify(content);
      if (record.pendingPromptId.length === 0 || record.pendingPromptContent !== encoded) {
        record.pendingPromptId = util.generateRandomUUID();
        record.pendingPromptContent = encoded;
      }
      const effectiveModel: string = currentModel.length > 0 ? currentModel : record.resolvedModel;
      const effectiveThinking: string = currentThinking.length > 0 ? currentThinking : record.resolvedThinking;
      const effectivePermission: PermissionMode | undefined = currentPermissionMode ?? record.resolvedPermissionMode;
      const request: SubmitPromptRequest = {
        agentId: record.view.btwAgentId,
        promptId: record.pendingPromptId,
        content: content,
        model: effectiveModel.length > 0 ? effectiveModel : undefined,
        thinking: effectiveThinking.length > 0 ? effectiveThinking : undefined,
        permissionMode: effectivePermission
      };

      const lifecycleBeforeSubmit: number = ++record.turnLifecycleSeq;
      record.awaitingNewTurnAfterSubmit = true;
      const queued: PromptQueueItem = await record.snapshot.source.submitPrompt(
        record.snapshot.sessionId,
        request,
        record.snapshot.hostId
      );
      if (record.closed || record.generation !== generation || !this.isRecordCurrent(record)) {
        return;
      }
      this.clearPendingPrompt(record);
      if (queued.status === 'blocked' || queued.status === 'failed') {
        record.awaitingNewTurnAfterSubmit = false;
        record.view.errorKind = 'send';
        record.view.errorText = queued.status === 'blocked'
          ? '电脑暂时阻止了这条提问。草稿和引用已保留，可稍后重试。'
          : '电脑未能接受这条提问。草稿和引用已保留，可重试。';
        this.syncDraft(record);
        return;
      }
      if (record.view.draft.trim() === question) {
        record.view.draft = '';
      }
      if (record.view.quotedText === quote) {
        record.view.quotedText = '';
        record.view.quotedSource = '';
        this.deps.getFocus().clearPendingSideChatSeed();
      }
      if (record.turnLifecycleSeq === lifecycleBeforeSubmit) {
        record.view.generating = true;
      }
      this.syncDraft(record);
      void this.reloadTurns(record);
    } catch (_err) {
      if (!record.closed && record.generation === generation && this.isRecordCurrent(record)) {
        record.awaitingNewTurnAfterSubmit = false;
        record.view.errorKind = 'send';
        record.view.errorText = '未收到发送结果。草稿和引用已保留，可重试。';
        this.syncDraft(record);
      }
    } finally {
      if (!record.closed && record.generation === generation) {
        record.view.submitting = false;
      }
    }
  }

  retry(
    scopeKey: string,
    currentModel: string = '',
    currentThinking: string = '',
    currentPermissionMode?: PermissionMode
  ): void {
    const record: SideChatLiveRecord | undefined = this.records.get(scopeKey);
    if (record === undefined || record.closed || record.view.starting || record.view.submitting ||
      record.view.capability !== 'available') {
      return;
    }
    if (record.view.errorKind === 'send') {
      if (record.view.channelCanWrite && record.view.draft.trim().length > 0) {
        void this.submit(scopeKey, record.view.draft, currentModel, currentThinking, currentPermissionMode);
      }
    } else if (record.view.errorKind === 'history' || record.view.errorKind === 'turn') {
      void this.reloadTurns(record);
    } else {
      void this.startRecord(record, currentModel, currentThinking, currentPermissionMode);
    }
  }

  async resetActiveSideChat(
    currentModel: string = '',
    currentThinking: string = '',
    currentPermissionMode?: PermissionMode
  ): Promise<SideChatSessionView> {
    const focus: WorkspaceFocusStore = this.deps.getFocus();
    const scopeKey: string = focus.getActiveSideChatScopeKey();
    const existing: SideChatLiveRecord | undefined = this.records.get(scopeKey);
    if (existing !== undefined) {
      this.disposeRecord(existing, true);
      this.records.delete(scopeKey);
    } else {
      const draft: SideChatDraftEntry | undefined = focus.sideChatDrafts.get(scopeKey);
      if (draft !== undefined && draft.btwAgentId.length > 0) {
        this.closeTargetViaMode(draft);
      }
    }
    focus.sideChatDrafts.clear(scopeKey);
    focus.clearPendingSideChatSeed();
    return this.activateCurrentScope(currentModel, currentThinking, currentPermissionMode);
  }

  syncForFocusChange(): void {
    const focus: WorkspaceFocusStore = this.deps.getFocus();
    const currentScopeKey: string = focus.getActiveSideChatScopeKey();
    if (focus.remoteAccessState === 'signed_out' || focus.activeSessionId.length === 0) {
      this.lastObservedScopeKey = currentScopeKey;
      this.closeAllActiveSideChats();
      if (focus.sideChatModalOpen) {
        focus.closeSideChatModal();
      }
      return;
    }

    let hasMismatchedRecord: boolean = false;
    this.records.forEach((record: SideChatLiveRecord, key: string): void => {
      if (key !== currentScopeKey || !this.isRecordCurrent(record)) {
        hasMismatchedRecord = true;
      }
    });

    if (hasMismatchedRecord || (this.lastObservedScopeKey.length > 0 && this.lastObservedScopeKey !== currentScopeKey)) {
      this.closeAllActiveSideChats();
    }
    this.lastObservedScopeKey = currentScopeKey;
  }

  closeAllActiveSideChats(): void {
    const focus: WorkspaceFocusStore = this.deps.getFocus();
    const capturedByKey: Map<string, SideChatLiveRecord> = new Map<string, SideChatLiveRecord>();
    this.records.forEach((record: SideChatLiveRecord, key: string): void => {
      capturedByKey.set(key, record);
    });

    const targets: SideChatCloseTarget[] = focus.sideChatDrafts.takeAllActiveForClose();
    for (let i: number = 0; i < targets.length; i++) {
      const target: SideChatCloseTarget = targets[i];
      const scopeKey: string = buildSideChatScopeKey(
        target.mode,
        target.region,
        target.deviceId,
        target.hostId,
        target.sessionId
      );
      const liveRecord: SideChatLiveRecord | undefined = capturedByKey.get(scopeKey);
      if (liveRecord !== undefined) {
        this.closeAgentOnSnapshot(liveRecord.snapshot, target.btwAgentId);
      } else {
        this.closeTargetViaMode(target);
      }
    }

    this.records.forEach((record: SideChatLiveRecord): void => {
      this.disposeRecord(record, true);
    });
    this.records.clear();
    focus.sideChatDrafts.clearAll();
  }

  private restoreFromDraftStore(record: SideChatLiveRecord, cached?: SideChatDraftEntry): void {
    if (cached === undefined) {
      return;
    }
    record.view.btwAgentId = cached.btwAgentId;
    record.view.items = cached.items.slice();
    record.view.draft = cached.draft;
    record.view.quotedText = cached.quotedText;
    record.view.quotedSource = cached.quotedSource;
    record.view.generating = cached.generating;
    record.view.lastBoundarySeen = cached.lastBoundarySeen;
  }

  private syncDraft(record: SideChatLiveRecord): void {
    if (record.closed) {
      return;
    }
    const focus: WorkspaceFocusStore = this.deps.getFocus();
    const entry: SideChatDraftEntry = {
      mode: record.mode,
      region: record.region,
      deviceId: record.deviceId,
      hostId: record.hostId,
      sessionId: record.sessionId,
      btwAgentId: record.view.btwAgentId,
      items: record.view.items.slice(),
      draft: record.view.draft,
      quotedText: record.view.quotedText,
      quotedSource: record.view.quotedSource,
      generating: record.view.generating,
      hasCachedContent: record.view.items.length > 0 || record.view.draft.trim().length > 0 ||
        record.view.quotedText.trim().length > 0,
      lastBoundarySeen: record.view.lastBoundarySeen,
      updatedAtMs: Date.now()
    };
    focus.sideChatDrafts.upsert(entry);
  }

  private isRecordCurrent(record: SideChatLiveRecord): boolean {
    return !record.closed && record.scopeKey === this.deps.getFocus().getActiveSideChatScopeKey() &&
      this.deps.isRemoteSourceCurrent(record.snapshot, false);
  }

  private refreshChannelReadiness(record: SideChatLiveRecord): void {
    if (record.snapshot.deviceId.length === 0) {
      record.view.channelCanWrite = true;
      record.view.channelBlockReason = '';
      return;
    }
    const readiness: RealtimeChannelReadiness = record.snapshot.source.getRealtimeChannelReadiness(
      record.snapshot.deviceId,
      record.snapshot.hostId
    );
    record.view.channelCanWrite = readiness.canWrite;
    record.view.channelBlockReason = describeChannelReadinessReason(readiness);
  }

  private async resolveMainRuntimeFallback(
    record: SideChatLiveRecord,
    currentModel: string,
    currentThinking: string,
    currentPermissionMode?: PermissionMode
  ): Promise<void> {
    if (currentModel.length > 0 && currentThinking.length > 0 && currentPermissionMode !== undefined) {
      return;
    }
    const generation: number = record.generation;
    try {
      const runtime: AgentRuntimeState = await record.snapshot.source.getAgentRuntimeSnapshot(
        record.snapshot.sessionId,
        'main',
        record.snapshot.hostId
      );
      if (record.closed || record.generation !== generation || !this.isRecordCurrent(record)) {
        return;
      }
      if (runtime.model.length > 0) {
        record.resolvedModel = runtime.model;
      }
      if (runtime.thinking.length > 0) {
        record.resolvedThinking = runtime.thinking;
      }
      record.resolvedPermissionMode = runtime.permissionMode;
    } catch (_err) {
    }
  }

  private async startRecord(
    record: SideChatLiveRecord,
    currentModel: string,
    currentThinking: string,
    currentPermissionMode?: PermissionMode
  ): Promise<void> {
    if (record.closed || record.sessionId.length === 0 || record.view.starting ||
      record.subscription !== undefined || record.view.capability !== 'available') {
      return;
    }
    const generation: number = record.generation;
    record.view.starting = true;
    this.clearError(record);
    try {
      void this.resolveMainRuntimeFallback(record, currentModel, currentThinking, currentPermissionMode);
      if (record.view.btwAgentId.length === 0) {
        const created: SideChatBtwResponse = await record.snapshot.source.startSideChatBtw(
          record.snapshot.sessionId,
          record.snapshot.hostId
        );
        if (record.closed || record.generation !== generation || !this.isRecordCurrent(record)) {
          if (created.agentId.length > 0) {
            this.closeAgentOnSnapshot(record.snapshot, created.agentId);
          }
          return;
        }
        if (created.agentId.length === 0) {
          throw new Error('Missing side chat agent');
        }
        record.view.btwAgentId = created.agentId;
        this.syncDraft(record);
      }
      const handle: RemoteSessionSubscription = await this.deps.retainSessionSubscription(
        record.snapshot,
        [record.view.btwAgentId]
      );
      if (record.closed || record.generation !== generation || !this.isRecordCurrent(record)) {
        void handle.release().catch(() => undefined);
        return;
      }
      record.subscription = handle;
      void this.reloadTurns(record);
    } catch (_err) {
      if (!record.closed && record.generation === generation && this.isRecordCurrent(record)) {
        record.view.errorKind = 'start';
        record.view.errorText = record.snapshot.source.getConnectionHealth() === ConnectionHealthState.HOST_SLEEPING
          ? '电脑休眠中，唤醒后可重试。'
          : '无法连接侧边提问，请重试。';
      }
    } finally {
      if (!record.closed && record.generation === generation) {
        record.view.starting = false;
        if (record.pendingBootstrapAfterStart) {
          record.pendingBootstrapAfterStart = false;
          if ((record.view.btwAgentId.length === 0 || record.subscription === undefined) &&
            record.view.channelCanWrite && record.view.capability === 'available' && this.isRecordCurrent(record)) {
            this.syncForRealtimeChannelChange(true);
          }
        }
      }
    }
  }

  private async reconcileActiveSubscription(record: SideChatLiveRecord): Promise<void> {
    if (record.closed || !this.isRecordCurrent(record) || record.view.btwAgentId.length === 0) {
      return;
    }
    const generation: number = record.generation;
    const recoverySeq: number = ++record.channelRecoverySeq;
    const previousHandle: RemoteSessionSubscription | undefined = record.subscription;
    try {
      const nextHandle: RemoteSessionSubscription = await this.deps.retainSessionSubscription(
        record.snapshot,
        [record.view.btwAgentId]
      );
      if (record.closed || record.generation !== generation || !this.isRecordCurrent(record) ||
        recoverySeq !== record.channelRecoverySeq) {
        void nextHandle.release().catch(() => undefined);
        return;
      }
      record.subscription = nextHandle;
      if (previousHandle !== undefined && previousHandle !== nextHandle) {
        void previousHandle.release().catch(() => undefined);
      }
      await this.reloadTurns(record);
    } catch (_err) {
      if (!record.closed && record.generation === generation && this.isRecordCurrent(record) &&
        recoverySeq === record.channelRecoverySeq) {
        await this.reloadTurns(record);
      }
    }
  }

  private attachWsListener(record: SideChatLiveRecord): void {
    if (record.wsListener !== undefined) {
      return;
    }
    const listener: WorkspaceWsBridge = new WorkspaceWsBridge(
      (frame: WsServerFrame, sourceHostId?: string): void => {
        this.handleWsFrame(record, frame, sourceHostId);
      },
      (sourceHostId?: string): void => {
        if (!record.closed && matchesWsSourceHost(sourceHostId, record.snapshot.hostId)) {
          this.refreshChannelReadiness(record);
          if (!this.isRecordCurrent(record)) {
            return;
          }
          if (record.view.btwAgentId.length === 0 || record.subscription === undefined) {
            if (record.view.channelCanWrite && record.view.capability === 'available' && !record.view.starting) {
              void this.startRecord(
                record,
                record.resolvedModel,
                record.resolvedThinking,
                record.resolvedPermissionMode
              );
            }
          } else {
            void this.reconcileActiveSubscription(record);
          }
        }
      }
    );
    record.wsListener = listener;
    record.snapshot.source.addWsListener(listener);
  }

  private detachWsListener(record: SideChatLiveRecord): void {
    if (record.wsListener === undefined) {
      return;
    }
    record.snapshot.source.removeWsListener(record.wsListener);
    record.wsListener = undefined;
  }

  private releaseSubscription(record: SideChatLiveRecord): void {
    const handle: RemoteSessionSubscription | undefined = record.subscription;
    record.subscription = undefined;
    if (handle !== undefined) {
      void handle.release().catch(() => undefined);
    }
  }

  private disposeRecord(record: SideChatLiveRecord, sendClose: boolean): void {
    if (record.closed) {
      return;
    }
    record.closed = true;
    record.generation += 1;
    const agentId: string = record.view.btwAgentId;
    record.view.btwAgentId = '';
    record.view.generating = false;
    record.view.submitting = false;
    record.view.starting = false;
    this.detachWsListener(record);
    this.releaseSubscription(record);
    if (sendClose && agentId.length > 0) {
      this.closeAgentOnSnapshot(record.snapshot, agentId);
    }
  }

  private closeAgentOnSnapshot(snapshot: RemoteSourceSnapshot, agentId: string): void {
    if (snapshot.sessionId.length === 0 || agentId.length === 0) {
      return;
    }
    const dedupKey: string = `${snapshot.mode}|${snapshot.region}|${snapshot.accountId}|` +
      `${snapshot.deviceId}|${snapshot.hostId}|${snapshot.sessionId}|${agentId}`;
    if (this.closedAgentKeys.has(dedupKey)) {
      return;
    }
    this.closedAgentKeys.add(dedupKey);
    void snapshot.source.closeAgent(snapshot.sessionId, agentId, snapshot.hostId).catch(() => undefined);
  }

  private closeTargetViaMode(target: SideChatCloseTarget): void {
    if (target.sessionId.length === 0 || target.btwAgentId.length === 0) {
      return;
    }
    const dedupKey: string = `${target.mode}|${target.region}||` +
      `${target.deviceId}|${target.hostId}|${target.sessionId}|${target.btwAgentId}`;
    if (this.closedAgentKeys.has(dedupKey)) {
      return;
    }
    this.closedAgentKeys.add(dedupKey);
    const source: IRemoteDataSource = this.deps.resolveSourceForMode(target.mode);
    void source.closeAgent(target.sessionId, target.btwAgentId, target.hostId).catch(() => undefined);
  }

  handleWsFrameForTesting(scopeKey: string, frame: WsServerFrame, sourceHostId?: string): void {
    const record: SideChatLiveRecord | undefined = this.records.get(scopeKey);
    if (record !== undefined) {
      this.handleWsFrame(record, frame, sourceHostId);
    }
  }

  private handleWsFrame(record: SideChatLiveRecord, frame: WsServerFrame, sourceHostId?: string): void {
    if (record.closed || !this.isRecordCurrent(record) || record.view.btwAgentId.length === 0 ||
      !matchesWsSourceHost(sourceHostId, record.snapshot.hostId)) {
      return;
    }
    const sessionId: string = record.snapshot.sessionId;
    const btwAgentId: string = record.view.btwAgentId;

    if (frame.type === 'turns') {
      const turnsFrame: WsTurnsFrame = frame;
      if (turnsFrame.sessionId !== sessionId || turnsFrame.agentId !== btwAgentId) {
        return;
      }
      void this.reloadTurns(record, { turns: turnsFrame.turns, hasMore: turnsFrame.hasMore });
      return;
    }

    if (frame.type === 'turn.started') {
      const turnFrame: WsTurnFrame = frame;
      if (turnFrame.sessionId !== sessionId || turnFrame.agentId !== btwAgentId) {
        return;
      }
      if (!this.acceptTurnFrame(record, turnFrame.turn) || record.knownEndedTurnIds.has(turnFrame.turn.turnId)) {
        return;
      }
      record.turnLifecycleSeq += 1;
      record.awaitingNewTurnAfterSubmit = false;
      record.activeTurnId = turnFrame.turn.turnId;
      record.view.generating = true;
      record.view.retryHint = '';
      if (record.view.errorKind === 'turn') {
        this.clearError(record);
      }
      this.syncDraft(record);
      return;
    }

    if (frame.type === 'turn.updated') {
      const updatedTurn: WsTurnUpdatedFrame = frame;
      if (updatedTurn.sessionId !== sessionId || updatedTurn.agentId !== btwAgentId) {
        return;
      }
      if (updatedTurn.clearRetry === true) {
        record.view.retryHint = '';
      } else if (updatedTurn.retry !== undefined) {
        record.view.retryHint =
          `模型重试中（第 ${updatedTurn.retry.nextAttempt}/${updatedTurn.retry.maxAttempts} 次）…`;
        record.view.generating = true;
        this.syncDraft(record);
      }
      return;
    }

    if (frame.type === 'turn.ended') {
      const turnFrame: WsTurnFrame = frame;
      if (turnFrame.sessionId !== sessionId || turnFrame.agentId !== btwAgentId) {
        return;
      }
      if (!this.acceptTurnFrame(record, turnFrame.turn) || record.knownEndedTurnIds.has(turnFrame.turn.turnId)) {
        return;
      }
      record.turnLifecycleSeq += 1;
      record.knownEndedTurnIds.add(turnFrame.turn.turnId);
      record.view.retryHint = '';
      if (record.activeTurnId.length === 0 || record.activeTurnId === turnFrame.turn.turnId) {
        record.awaitingNewTurnAfterSubmit = false;
        record.activeTurnId = '';
        record.view.generating = false;
      }
      for (let i: number = 0; i < record.view.items.length; i++) {
        const current: TurnItemState = record.view.items[i];
        if (record.itemTurnIds.get(current.itemId) === turnFrame.turn.turnId && current.status === 'running') {
          current.status = 'ended';
          record.itemRevisions.set(current.itemId, ++record.streamRevision);
          if (current.outcome === undefined && turnFrame.turn.outcome !== undefined) {
            current.outcome = turnFrame.turn.outcome;
          }
        }
      }
      if (hasTurnFailure(turnFrame.turn)) {
        const failureMsg: string = formatTurnFailureMessage(turnFrame.turn);
        if (failureMsg.length > 0) {
          record.view.errorKind = 'turn';
          record.view.errorText = failureMsg;
        }
      } else if (record.view.errorKind === 'turn') {
        this.clearError(record);
      }
      record.view.contentRevision += 1;
      this.syncDraft(record);
      return;
    }

    if (frame.type === 'turns.failed') {
      const failedFrame: WsTurnsFailedFrame = frame;
      if (failedFrame.sessionId !== sessionId || failedFrame.agentId !== btwAgentId) {
        return;
      }
      record.turnLifecycleSeq += 1;
      record.awaitingNewTurnAfterSubmit = false;
      record.activeTurnId = '';
      record.view.generating = false;
      record.view.retryHint = '';
      record.view.errorKind = 'turn';
      record.view.errorText = failedFrame.msg.trim().length > 0
        ? failedFrame.msg.trim()
        : '侧边提问回合执行失败，可重试。';
      this.syncDraft(record);
      return;
    }

    if (frame.type === 'item.removed') {
      const removedFrame: WsItemRemovedFrame = frame;
      if (removedFrame.sessionId !== sessionId || removedFrame.agentId !== btwAgentId) {
        return;
      }
      this.removeItemById(record, removedFrame.itemId);
      return;
    }

    if (frame.type === 'turns.removed') {
      const removedTurns: WsTurnsRemovedFrame = frame;
      if (removedTurns.sessionId !== sessionId || removedTurns.agentId !== btwAgentId) {
        return;
      }
      this.removeTurnsByIds(record, removedTurns.turnIds);
      return;
    }

    if (frame.type === 'item.delta') {
      const deltaFrame: WsItemDeltaFrame = frame;
      if (deltaFrame.sessionId !== sessionId || deltaFrame.agentId !== btwAgentId) {
        return;
      }
      this.applyItemDelta(record, deltaFrame);
      return;
    }

    if (frame.type === 'item.started' || frame.type === 'item.ended') {
      const itemFrame: WsItemFrame = frame;
      if (itemFrame.sessionId !== sessionId || itemFrame.agentId !== btwAgentId) {
        return;
      }
      this.applyItemSnapshot(record, itemFrame.item, itemFrame.turnId, frame.type === 'item.started');
      return;
    }

    if (frame.type === 'item.updated') {
      const updatedFrame: WsItemUpdatedFrame = frame;
      if (updatedFrame.sessionId !== sessionId || updatedFrame.agentId !== btwAgentId) {
        return;
      }
      this.applyItemPatch(record, updatedFrame);
      return;
    }

    if (frame.type === 'agent') {
      const agentFrame: WsAgentFrame = frame;
      if (agentFrame.sessionId !== sessionId || agentFrame.agentId !== btwAgentId) {
        return;
      }
      if (agentFrame.status === 'running') {
        record.turnLifecycleSeq += 1;
        record.view.generating = true;
        this.syncDraft(record);
      } else if (agentFrame.status === 'idle' || agentFrame.status === 'ended') {
        record.turnLifecycleSeq += 1;
        record.awaitingNewTurnAfterSubmit = false;
        record.activeTurnId = '';
        record.view.generating = false;
        record.view.retryHint = '';
        this.syncDraft(record);
      }
    }
  }

  private acceptTurnFrame(record: SideChatLiveRecord, turn: WsTurnMetadataSnapshot): boolean {
    if (turn.ordinal !== undefined) {
      record.turnOrdinals.set(turn.turnId, turn.ordinal);
    }
    return !this.isHiddenHistoryItem(record, turn.turnId, '');
  }

  private itemIndexOf(record: SideChatLiveRecord, itemId: string): number {
    for (let i: number = 0; i < record.view.items.length; i++) {
      if (record.view.items[i].itemId === itemId) {
        return i;
      }
    }
    return -1;
  }

  private applyItemDelta(record: SideChatLiveRecord, frame: WsItemDeltaFrame): void {
    if (frame.delta.length === 0 || record.knownEndedTurnIds.has(frame.turnId) ||
      this.isHiddenHistoryItem(record, frame.turnId, frame.itemId)) {
      return;
    }
    const index: number = this.itemIndexOf(record, frame.itemId);
    if (index < 0) {
      const created: TurnItemState = new TurnItemState();
      created.itemId = frame.itemId;
      created.status = 'running';
      if (frame.field === 'text') {
        created.type = 'assistant_message';
        created.text = frame.delta;
      } else if (frame.field === 'input_text') {
        created.type = 'tool_call';
        created.inputText = frame.delta;
      } else {
        created.type = 'tool_call';
        created.output = frame.delta;
      }
      record.provisionalItemIds.add(created.itemId);
      if (frame.turnId.length > 0) {
        record.itemTurnIds.set(created.itemId, frame.turnId);
        record.activeTurnId = frame.turnId;
      }
      record.itemRevisions.set(created.itemId, ++record.streamRevision);
      record.view.items = record.view.items.concat([created]);
      record.view.generating = true;
      record.awaitingNewTurnAfterSubmit = false;
      record.turnLifecycleSeq += 1;
      record.view.contentRevision += 1;
      this.syncDraft(record);
      if (!record.pendingReconcileItems.has(created.itemId)) {
        record.pendingReconcileItems.add(created.itemId);
        void this.reloadTurns(record).finally((): void => {
          record.pendingReconcileItems.delete(created.itemId);
        });
      }
      return;
    }

    const current: TurnItemState = record.view.items[index];
    record.itemRevisions.set(frame.itemId, ++record.streamRevision);
    if (frame.turnId.length > 0) {
      record.itemTurnIds.set(frame.itemId, frame.turnId);
    }
    if (frame.field === 'text') {
      current.text += frame.delta;
    } else if (frame.field === 'input_text') {
      current.inputText += frame.delta;
    } else {
      current.output += frame.delta;
    }
    record.view.contentRevision += 1;
    if (!record.view.generating) {
      record.view.generating = true;
      this.syncDraft(record);
    }
  }

  private applyItemSnapshot(
    record: SideChatLiveRecord,
    item: TurnItemState,
    turnId: string,
    isStarted: boolean
  ): void {
    if (item.type === 'system' && item.systemKind === 'fork_boundary') {
      if (!record.view.lastBoundarySeen) {
        record.boundaryTurnId = turnId;
        for (let i: number = 0; i < record.view.items.length; i++) {
          record.hiddenItemIds.add(record.view.items[i].itemId);
        }
        record.view.items = [];
        record.view.contentRevision += 1;
      }
      record.view.lastBoundarySeen = true;
      record.hiddenItemIds.add(item.itemId);
      this.syncDraft(record);
      return;
    }
    if (!isSideChatVisibleItem(item) || this.isHiddenHistoryItem(record, turnId, item.itemId) ||
      (isStarted && record.knownEndedTurnIds.has(turnId))) {
      return;
    }
    record.provisionalItemIds.delete(item.itemId);
    record.itemRevisions.set(item.itemId, ++record.streamRevision);
    if (turnId.length > 0) {
      record.itemTurnIds.set(item.itemId, turnId);
    }
    const index: number = this.itemIndexOf(record, item.itemId);
    if (index < 0) {
      record.view.items = record.view.items.concat([item]);
    } else {
      this.updateItem(record.view.items[index], item, true);
    }
    if (isStarted && item.status === 'running') {
      record.turnLifecycleSeq += 1;
      record.view.generating = true;
      record.awaitingNewTurnAfterSubmit = false;
      if (turnId.length > 0) {
        record.activeTurnId = turnId;
      }
    }
    record.view.contentRevision += 1;
    this.syncDraft(record);
  }

  private applyItemPatch(record: SideChatLiveRecord, frame: WsItemUpdatedFrame): void {
    if (this.isHiddenHistoryItem(record, frame.turnId, frame.itemId)) {
      return;
    }
    const index: number = this.itemIndexOf(record, frame.itemId);
    if (index < 0) {
      void this.reloadTurns(record);
      return;
    }
    const target: TurnItemState = record.view.items[index];
    record.itemRevisions.set(frame.itemId, ++record.streamRevision);
    if (frame.turnId.length > 0) {
      record.itemTurnIds.set(frame.itemId, frame.turnId);
    }
    if (frame.set.status !== undefined) {
      target.status = frame.set.status;
    }
    if (frame.set.outcome !== undefined) {
      target.outcome = frame.set.outcome;
    }
    if (frame.set.toolName !== undefined) {
      target.toolName = frame.set.toolName;
    }
    if (frame.set.stage !== undefined) {
      target.stage = frame.set.stage;
    }
    if (frame.set.inputText !== undefined) {
      target.inputText = frame.set.inputText;
    }
    if (frame.set.output !== undefined) {
      target.output = frame.set.output;
    }
    if (frame.set.error !== undefined) {
      target.error = frame.set.error;
    }
    if (frame.set.note !== undefined) {
      target.note = frame.set.note;
    }
    if (frame.set.startedAt !== undefined) {
      target.startedAt = frame.set.startedAt;
    }
    if (frame.set.endedAt !== undefined) {
      target.endedAt = frame.set.endedAt;
    }
    record.view.contentRevision += 1;
    this.syncDraft(record);
  }

  private removeItemById(record: SideChatLiveRecord, itemId: string): void {
    record.removedItemIds.add(itemId);
    const index: number = this.itemIndexOf(record, itemId);
    if (index < 0) {
      return;
    }
    record.itemRevisions.delete(itemId);
    record.itemTurnIds.delete(itemId);
    record.provisionalItemIds.delete(itemId);
    record.view.items = record.view.items.filter((item: TurnItemState): boolean => item.itemId !== itemId);
    record.view.contentRevision += 1;
    this.syncDraft(record);
  }

  private removeTurnsByIds(record: SideChatLiveRecord, turnIds: string[]): void {
    if (turnIds.length === 0) {
      return;
    }
    const removedSet: Set<string> = new Set<string>(turnIds);
    let hasUnmappedItems: boolean = false;
    const kept: TurnItemState[] = [];
    for (let i: number = 0; i < record.view.items.length; i++) {
      const current: TurnItemState = record.view.items[i];
      const mappedTurnId: string | undefined = record.itemTurnIds.get(current.itemId);
      if (mappedTurnId === undefined || mappedTurnId.length === 0) {
        hasUnmappedItems = true;
        kept.push(current);
      } else if (removedSet.has(mappedTurnId)) {
        record.itemTurnIds.delete(current.itemId);
        record.itemRevisions.delete(current.itemId);
        record.provisionalItemIds.delete(current.itemId);
      } else {
        kept.push(current);
      }
    }
    for (let i: number = 0; i < turnIds.length; i++) {
      record.knownEndedTurnIds.delete(turnIds[i]);
      record.removedTurnIds.add(turnIds[i]);
    }
    if (record.activeTurnId.length > 0 && removedSet.has(record.activeTurnId)) {
      record.activeTurnId = '';
      record.view.generating = false;
      record.view.retryHint = '';
    }
    record.view.items = kept;
    record.view.contentRevision += 1;
    this.syncDraft(record);
    if (hasUnmappedItems) {
      void this.reloadTurns(record);
    }
  }

  private updateItem(target: TurnItemState, incoming: TurnItemState, overwriteText: boolean): void {
    target.type = incoming.type;
    target.rawType = incoming.rawType;
    target.displayKind = incoming.displayKind;
    if (overwriteText) {
      target.text = incoming.text;
    }
    target.displayText = incoming.displayText;
    target.status = incoming.status;
    target.outcome = incoming.outcome;
    target.toolName = incoming.toolName;
    target.stage = incoming.stage;
    target.inputText = incoming.inputText;
    target.error = incoming.error;
    target.note = incoming.note;
    target.output = incoming.output;
    target.notificationTitle = incoming.notificationTitle;
    target.notificationBody = incoming.notificationBody;
    target.systemKind = incoming.systemKind;
    target.compactionTrigger = incoming.compactionTrigger;
    target.compactionSummary = incoming.compactionSummary;
    target.tokensBefore = incoming.tokensBefore;
    target.tokensAfter = incoming.tokensAfter;
    target.startedAt = incoming.startedAt;
    target.endedAt = incoming.endedAt;
    target.durationMs = incoming.durationMs;
  }

  private isHiddenHistoryItem(record: SideChatLiveRecord, turnId: string, itemId: string): boolean {
    const ordinal: number | undefined = record.turnOrdinals.get(turnId);
    return record.hiddenItemIds.has(itemId) || record.removedItemIds.has(itemId) ||
      record.removedTurnIds.has(turnId) || (record.boundaryOrdinal !== undefined && ordinal !== undefined &&
        ordinal < record.boundaryOrdinal);
  }

  private async reloadTurns(record: SideChatLiveRecord, initialPage?: AgentTurnsPage): Promise<void> {
    if (!this.isRecordCurrent(record) || record.view.btwAgentId.length === 0) {
      return;
    }
    const seq: number = ++record.historySeq;
    const streamRevision: number = record.streamRevision;
    const lifecycleSeq: number = record.turnLifecycleSeq;
    try {
      const page: AgentTurnsPage = initialPage ?? await this.readHistoryPage(record);
      if (seq !== record.historySeq || !this.isRecordCurrent(record)) {
        return;
      }
      let turns: ConversationTurnState[] = page.turns;
      let partial: boolean = page.hasMore === true;
      const startedPartial: boolean = partial;
      while (partial && !hasForkBoundaryItem(turns) && !this.overlapsKnownSideHistory(record, turns)) {
        const oldest: number = turns[0]?.ordinal ?? -1;
        if (oldest <= 0) {
          throw new Error('Missing side chat history cursor');
        }
        const earlier: AgentTurnsPage = await this.readHistoryPage(record, oldest);
        if (seq !== record.historySeq || !this.isRecordCurrent(record)) {
          return;
        }
        const preceding: ConversationTurnState[] = earlier.turns.filter(
          (turn: ConversationTurnState): boolean => turn.ordinal < oldest);
        if (preceding.length === 0 && earlier.hasMore) {
          throw new Error('Side chat history cursor did not advance');
        }
        turns = preceding.concat(turns);
        partial = earlier.hasMore;
      }
      const hasBoundary: boolean = hasForkBoundaryItem(turns);
      const overlaps: boolean = this.overlapsKnownSideHistory(record, turns);
      if (!hasBoundary && !overlaps && (startedPartial || record.view.lastBoundarySeen)) {
        throw new Error('Missing side chat history boundary');
      }
      this.applyRawTurns(record, turns, partial || overlaps, streamRevision, lifecycleSeq);
      if (record.view.errorKind === 'history') {
        this.clearError(record);
      }
    } catch (_err) {
      if (seq === record.historySeq && this.isRecordCurrent(record) &&
        record.view.errorKind !== 'send' && record.view.errorKind !== 'turn') {
        record.view.errorKind = 'history';
        record.view.errorText = '侧边提问记录读取失败，可重试。';
      }
    }
  }

  private readHistoryPage(record: SideChatLiveRecord, beforeOrdinal?: number): Promise<AgentTurnsPage> {
    return record.snapshot.source.listAgentTurns(record.snapshot.sessionId, record.view.btwAgentId,
      beforeOrdinal, undefined, record.snapshot.hostId);
  }

  private overlapsKnownSideHistory(record: SideChatLiveRecord, turns: ConversationTurnState[]): boolean {
    const oldest: number | undefined = turns[0]?.ordinal;
    return oldest !== undefined && record.boundaryOrdinal !== undefined && oldest > record.boundaryOrdinal &&
      oldest <= record.latestHistoryOrdinal + 1;
  }

  private applyRawTurns(
    record: SideChatLiveRecord,
    rawTurns: ConversationTurnState[],
    partial: boolean,
    streamRevision: number,
    lifecycleSeq: number
  ): void {
    const hasBoundary: boolean = hasForkBoundaryItem(rawTurns);
    const visibleTurns: ConversationTurnState[] = filterSideChatVisibleTurns(rawTurns);
    const visibleItemIds: Set<string> = new Set<string>();
    for (let i: number = 0; i < visibleTurns.length; i++) {
      const items: TurnItemState[] = visibleTurns[i].items;
      for (let j: number = 0; j < items.length; j++) {
        visibleItemIds.add(items[j].itemId);
      }
    }
    for (let i: number = 0; i < rawTurns.length; i++) {
      const raw: ConversationTurnState = rawTurns[i];
      record.turnOrdinals.set(raw.turnId, raw.ordinal);
      for (let j: number = 0; j < raw.items.length; j++) {
        const item: TurnItemState = raw.items[j];
        if (item.type === 'system' && item.systemKind === 'fork_boundary') {
          record.boundaryTurnId = raw.turnId;
          record.boundaryOrdinal = raw.ordinal;
          record.view.lastBoundarySeen = true;
        }
        if (hasBoundary && !visibleItemIds.has(item.itemId)) {
          record.hiddenItemIds.add(item.itemId);
        }
      }
    }
    const oldest: number = rawTurns[0]?.ordinal ?? 0;
    const previous: Map<string, TurnItemState> = new Map<string, TurnItemState>();
    for (let i: number = 0; i < record.view.items.length; i++) {
      previous.set(record.view.items[i].itemId, record.view.items[i]);
    }
    const prefix: TurnItemState[] = [];
    const next: TurnItemState[] = [];
    let anyRunning: boolean = false;
    let latestTurn: ConversationTurnState | undefined = undefined;
    let activeTurnId: string = '';
    let sawNewTurnAfterSubmit: boolean = false;
    const priorHistoryOrdinal: number = record.latestHistoryOrdinal;

    for (let t: number = 0; t < visibleTurns.length; t++) {
      const turn: ConversationTurnState = visibleTurns[t];
      if (record.removedTurnIds.has(turn.turnId) || (record.boundaryOrdinal !== undefined &&
        (turn.ordinal < record.boundaryOrdinal || (!hasBoundary && turn.ordinal === record.boundaryOrdinal)))) {
        continue;
      }
      record.latestHistoryOrdinal = Math.max(record.latestHistoryOrdinal, turn.ordinal);
      latestTurn = turn;
      if (turn.status === 'running' && !record.knownEndedTurnIds.has(turn.turnId)) {
        anyRunning = true;
        activeTurnId = turn.turnId;
        sawNewTurnAfterSubmit = true;
      } else if (turn.status === 'ended' && !record.knownEndedTurnIds.has(turn.turnId)) {
        sawNewTurnAfterSubmit = sawNewTurnAfterSubmit || turn.ordinal >= priorHistoryOrdinal;
        record.knownEndedTurnIds.add(turn.turnId);
      }
      for (let j: number = 0; j < turn.items.length; j++) {
        const item: TurnItemState = turn.items[j];
        if (!isSideChatVisibleItem(item) || this.isHiddenHistoryItem(record, turn.turnId, item.itemId)) {
          continue;
        }
        record.itemTurnIds.set(item.itemId, turn.turnId);
        const current: TurnItemState | undefined = previous.get(item.itemId);
        if (current === undefined) {
          next.push(item);
          continue;
        }
        const localRev: number = record.itemRevisions.get(item.itemId) ?? 0;
        const wasProvisional: boolean = record.provisionalItemIds.has(item.itemId);
        if (localRev <= streamRevision || wasProvisional) {
          const keepStreamText: boolean = localRev > 0 && item.status === 'running' &&
            current.text.startsWith(item.text) && current.text.length > item.text.length;
          if (current.status !== 'ended' || item.status !== 'running') {
            this.updateItem(current, item, !keepStreamText);
          }
          record.provisionalItemIds.delete(item.itemId);
        }
        next.push(current);
        previous.delete(item.itemId);
      }
    }

    previous.forEach((item: TurnItemState, itemId: string): void => {
      const turnId: string = record.itemTurnIds.get(itemId) ?? '';
      const ordinal: number | undefined = record.turnOrdinals.get(turnId);
      if (!this.isHiddenHistoryItem(record, turnId, itemId)) {
        if (!hasBoundary && ((partial && ordinal !== undefined && ordinal < oldest) ||
          (turnId.length > 0 && turnId === record.boundaryTurnId))) {
          prefix.push(item);
          return;
        }
        const localRev: number = record.itemRevisions.get(itemId) ?? 0;
        if (localRev > streamRevision || (localRev > 0 &&
          (ordinal === undefined || ordinal > (rawTurns[rawTurns.length - 1]?.ordinal ?? -1)))) {
          next.push(item);
          return;
        }
      }
      record.itemRevisions.delete(itemId);
      record.itemTurnIds.delete(itemId);
      record.provisionalItemIds.delete(itemId);
    });

    record.view.items = prefix.concat(next);
    if (record.turnLifecycleSeq === lifecycleSeq) {
      if (sawNewTurnAfterSubmit) {
        record.awaitingNewTurnAfterSubmit = false;
      }
      if (anyRunning) {
        record.view.generating = true;
        record.activeTurnId = activeTurnId;
      } else if (!record.awaitingNewTurnAfterSubmit) {
        record.view.generating = false;
        record.activeTurnId = '';
      }
      if (latestTurn !== undefined && latestTurn.status === 'ended' && hasTurnFailure(latestTurn) &&
        !record.awaitingNewTurnAfterSubmit && record.view.errorKind !== 'send') {
        const failureMsg: string = formatTurnFailureMessage(latestTurn);
        if (failureMsg.length > 0) {
          record.view.errorKind = 'turn';
          record.view.errorText = failureMsg;
        }
      }
    }

    record.view.contentRevision += 1;
    this.syncDraft(record);
  }

  private buildContent(record: SideChatLiveRecord, question: string): PromptContentPart[] {
    const parts: PromptContentPart[] = [];
    if (record.view.quotedText.length > 0) {
      const source: string = record.view.quotedSource.length > 0 ? record.view.quotedSource : '当前会话选区';
      const reference: PromptTextPart = {
        type: 'text',
        text: buildQuoteMarkdown(record.view.quotedText, source)
      };
      parts.push(reference);
    }
    const questionPart: PromptTextPart = { type: 'text', text: question };
    parts.push(questionPart);
    return parts;
  }

  private clearError(record: SideChatLiveRecord): void {
    record.view.errorText = '';
    record.view.errorKind = '';
  }

  private clearPendingPrompt(record: SideChatLiveRecord): void {
    record.pendingPromptId = '';
    record.pendingPromptContent = '';
  }
}

let sharedSideChatController: SideChatKeepAliveController | undefined = undefined;

export function getSharedSideChatKeepAliveController(): SideChatKeepAliveController {
  if (sharedSideChatController === undefined) {
    sharedSideChatController = new SideChatKeepAliveController();
  }
  return sharedSideChatController;
}

export function syncSideChatForFocusChange(): void {
  getSharedSideChatKeepAliveController().syncForFocusChange();
}

export function syncSideChatForRealtimeChannelChange(): void {
  getSharedSideChatKeepAliveController().syncForRealtimeChannelChange();
}

export function closeAllActiveSideChats(): void {
  getSharedSideChatKeepAliveController().closeAllActiveSideChats();
}
