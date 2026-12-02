import { HdsNavDestination } from '@kit.UIDesignKit';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ActivateSkillResult,
  AgentRuntimeState,
  AgentTurnsPage,
  ContextItemDetail,
  ContextItemPart,
  ContextItemsPage,
  ContextItemSummary,
  ContextRoleGroup,
  ContextSummarySnapshot,
  ConversationTurnState,
  DataSourceProvider,
  getWorkspaceFocusStore,
  IRemoteDataSource,
  ModelAliasItem,
  RemoteApiError,
  RemoteErrorCode,
  RemoteSourceSnapshot,
  SessionGitSummary,
  SessionSummary,
  SkillItem,
  TodoItemState,
  UndoTurnResult,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';

import { SessionRatingCard } from '../components/SessionRatingCard';

type FetchLoadState = 'loading' | 'ready' | 'failed';
type ContextInspectorState = 'idle' | 'loading' | 'ready' | 'unsupported' | 'failed';
const CONTEXT_PAGE_LIMIT: number = 20;
const CONTEXT_LONG_TEXT_THRESHOLD: number = 320;
const CONTEXT_ROLE_FILTERS: string[] = ['all', 'user', 'assistant', 'tool', 'system'];

// The three reads behind the session info page are independent; one batch keeps the page from
// revealing itself in three steps.
class SessionInfoBatch {
  runtime: AgentRuntimeState = new AgentRuntimeState();
  summary: SessionSummary = new SessionSummary();
  page: AgentTurnsPage | undefined = undefined;
}

@Builder
export function chatSessionInfoRouteBuilder(): void {
  ChatSessionInfoRoutePage();
}

@ComponentV2
export struct ChatSessionInfoRoutePage {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private runtime: AgentRuntimeState = new AgentRuntimeState();
  @Local private summaries: SessionSummary = new SessionSummary();
  @Local private lastTurnId: string = '';
  @Local private lastTurnNumber: number = -1;
  @Local private turnsCount: number = 0;
  @Local private ratingTurnId: string = '';
  @Local private continueTurnId: string = '';
  @Local private fetchState: FetchLoadState = 'loading';
  @Local private actionMessage: string = '';
  @Local private actionFailed: boolean = false;
  @Local private busyKey: string = '';
  @Local private undoArmed: boolean = false;
  @Local private takeoverHint: string = '';
  @Local private skills: SkillItem[] = [];
  @Local private skillsState: FetchLoadState = 'loading';
  @Local private activeSkills: string[] = [];
  @Local private skillMessage: string = '';
  @Local private skillFailed: boolean = false;
  @Local private contextSummaryState: ContextInspectorState = 'idle';
  @Local private contextSummary: ContextSummarySnapshot | undefined = undefined;
  @Local private contextOutlineOpen: boolean = false;
  @Local private contextItemsState: ContextInspectorState = 'idle';
  @Local private contextRoleFilter: string = 'all';
  @Local private contextTools: ContextItemSummary[] = [];
  @Local private contextToolsExpanded: boolean = false;
  @Local private contextItems: ContextItemSummary[] = [];
  @Local private contextTotal: number = 0;
  @Local private contextHasMore: boolean = false;
  @Local private contextLoadingMore: boolean = false;
  @Local private expandedContextItemId: string = '';
  @Local private contextDetailState: ContextInspectorState = 'idle';
  @Local private contextDetail: ContextItemDetail | undefined = undefined;
  @Local private expandedPartKeys: string[] = [];
  @Local private rawJsonOpen: boolean = false;
  @Local private contextCopyNotice: string = '';
  private snapshotRequest: number = 0;
  private skillsRequest: number = 0;
  private contextSummaryRequest: number = 0;
  private contextItemsRequest: number = 0;
  private contextDetailRequest: number = 0;
  private readonly contextDetailCache: Map<string, ContextItemDetail> = new Map<string, ContextItemDetail>();

  private readonly useHdsNavDestination: boolean = MaterialGate.isHdsNavigationSupported();

  aboutToAppear(): void {
    void this.loadSnapshot();
    void this.loadSkills();
    if (this.prefs.isContextInspectorEnabled()) {
      void this.loadContextSummary();
    }
  }

  aboutToDisappear(): void {
    this.snapshotRequest += 1;
    this.skillsRequest += 1;
    this.contextSummaryRequest += 1;
    this.contextItemsRequest += 1;
    this.contextDetailRequest += 1;
  }

  @Monitor('prefs.labContextInspectorEnabled')
  onLabContextInspectorChanged(): void {
    if (this.prefs.isContextInspectorEnabled() && this.contextSummaryState === 'idle') {
      void this.loadContextSummary();
    }
  }

  @Monitor('focus.lastSessionMutationSeq')
  onSessionMutated(): void {
    if (this.busyKey.length > 0) {
      return;
    }
    void this.loadSnapshot();
    if (this.prefs.isContextInspectorEnabled()) {
      void this.loadContextSummary();
      if (this.contextOutlineOpen) {
        void this.loadContextItems(true);
      }
    }
  }

  @Monitor('focus.activeSessionId', 'focus.activeWorkspaceId', 'focus.activeHostId', 'focus.activeDeviceId',
    'focus.remoteFocusRevision')
  onSessionChanged(): void {
    this.actionMessage = '';
    this.actionFailed = false;
    this.busyKey = '';
    this.takeoverHint = '';
    this.undoArmed = false;
    this.fetchState = 'loading';
    this.ratingTurnId = '';
    this.continueTurnId = '';
    this.skills = [];
    this.activeSkills = [];
    this.skillMessage = '';
    this.skillFailed = false;
    this.resetContextInspector();
    void this.loadSnapshot();
    void this.loadSkills();
    if (this.prefs.isContextInspectorEnabled()) {
      void this.loadContextSummary();
    }
  }

  private resetContextInspector(): void {
    this.contextSummaryRequest += 1;
    this.contextItemsRequest += 1;
    this.contextDetailRequest += 1;
    this.contextSummaryState = 'idle';
    this.contextSummary = undefined;
    this.contextOutlineOpen = false;
    this.contextItemsState = 'idle';
    this.contextRoleFilter = 'all';
    this.contextTools = [];
    this.contextToolsExpanded = false;
    this.contextItems = [];
    this.contextTotal = 0;
    this.contextHasMore = false;
    this.contextLoadingMore = false;
    this.expandedContextItemId = '';
    this.contextDetailState = 'idle';
    this.contextDetail = undefined;
    this.expandedPartKeys = [];
    this.rawJsonOpen = false;
    this.contextCopyNotice = '';
    this.contextDetailCache.clear();
  }

  private isUnsupportedContextError(err: Error): boolean {
    if (err instanceof RemoteApiError) {
      const apiErr: RemoteApiError = err as RemoteApiError;
      return apiErr.isCapabilityUnsupported() || apiErr.httpStatus === 404 || apiErr.httpStatus === 405;
    }
    return false;
  }

  private formatTokenCount(tokens: number): string {
    if (tokens >= 1000000) {
      return `${(tokens / 1000000).toFixed(2)}M`;
    }
    if (tokens >= 1000) {
      return `${(tokens / 1000).toFixed(1)}k`;
    }
    return `${Math.max(0, Math.round(tokens))}`;
  }

  private contextUsagePercent(): number {
    if (this.contextSummary === undefined || this.contextSummary.tokens.max <= 0) {
      return 0;
    }
    const ratio: number = this.contextSummary.tokens.used / this.contextSummary.tokens.max;
    return Math.max(0, Math.min(100, Math.round(ratio * 100)));
  }

  private contextRoleLabel(role: string): string {
    switch (role) {
      case 'all':
        return '全部';
      case 'user':
        return '用户';
      case 'assistant':
        return '助手';
      case 'tool':
        return '工具';
      case 'system':
        return '系统';
      default:
        return role.length > 0 ? role : '其他';
    }
  }

  private contextRoleColor(role: string): string {
    switch (role) {
      case 'user':
        return this.palette().accentBlue;
      case 'assistant':
        return this.palette().donePurple;
      case 'tool':
        return this.palette().warningAmber;
      case 'system':
        return this.palette().successGreen;
      default:
        return this.palette().statusNeutral;
    }
  }

  private contextItemTitle(item: ContextItemSummary): string {
    if (item.name !== undefined && item.name.length > 0) {
      return item.name;
    }
    if (item.segment !== undefined && item.segment.length > 0) {
      return item.segment;
    }
    if (item.sequence !== undefined) {
      return `条目 #${item.sequence}`;
    }
    return item.id;
  }

  private async loadContextSummary(): Promise<void> {
    const sid: string = this.focus.activeSessionId;
    if (sid.length === 0) {
      this.contextSummaryState = 'idle';
      this.contextSummary = undefined;
      return;
    }
    const host: string | undefined = this.focus.activeHostId || undefined;
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    const request: number = ++this.contextSummaryRequest;
    this.contextSummaryState = 'loading';
    try {
      const summary: ContextSummarySnapshot = await ds.getContextSummary(sid, 'main', host);
      if (request !== this.contextSummaryRequest) {
        return;
      }
      this.contextSummary = summary;
      this.contextSummaryState = 'ready';
    } catch (err) {
      if (request !== this.contextSummaryRequest) {
        return;
      }
      this.contextSummaryState = this.isUnsupportedContextError(err as Error) ? 'unsupported' : 'failed';
    }
  }

  private toggleContextOutline(): void {
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    const next: boolean = !this.contextOutlineOpen;
    this.contextOutlineOpen = next;
    if (next && (this.contextItemsState === 'idle' || this.contextItemsState === 'failed')) {
      void this.loadContextItems(true);
    }
  }

  private selectContextRoleFilter(role: string): void {
    if (this.contextRoleFilter === role) {
      return;
    }
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.contextRoleFilter = role;
    this.expandedContextItemId = '';
    this.contextDetail = undefined;
    this.contextDetailState = 'idle';
    this.rawJsonOpen = false;
    void this.loadContextItems(true);
  }

  private async loadContextItems(reset: boolean): Promise<void> {
    const sid: string = this.focus.activeSessionId;
    if (sid.length === 0) {
      return;
    }
    if (!reset && (this.contextLoadingMore || !this.contextHasMore)) {
      return;
    }
    const host: string | undefined = this.focus.activeHostId || undefined;
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    const request: number = ++this.contextItemsRequest;
    const offset: number = reset ? 0 : this.contextItems.length;
    if (reset) {
      this.contextItemsState = 'loading';
      this.contextLoadingMore = false;
    } else {
      this.contextLoadingMore = true;
    }
    try {
      const page: ContextItemsPage = await ds.listContextItems(sid, {
        agentId: 'main',
        role: this.contextRoleFilter === 'all' ? undefined : this.contextRoleFilter,
        offset: offset,
        limit: CONTEXT_PAGE_LIMIT
      }, host);
      if (request !== this.contextItemsRequest) {
        return;
      }
      this.contextSummary = page.summary;
      this.contextSummaryState = 'ready';
      this.contextTools = page.tools;
      this.contextItems = reset ? page.items : this.contextItems.concat(page.items);
      this.contextTotal = page.total;
      this.contextHasMore = page.hasMore;
      this.contextItemsState = 'ready';
      this.contextLoadingMore = false;
    } catch (err) {
      if (request !== this.contextItemsRequest) {
        return;
      }
      this.contextLoadingMore = false;
      this.contextItemsState = this.isUnsupportedContextError(err as Error) ? 'unsupported' : 'failed';
    }
  }

  private async toggleContextItemDetail(itemId: string): Promise<void> {
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    if (this.expandedContextItemId === itemId) {
      this.expandedContextItemId = '';
      this.contextDetail = undefined;
      this.contextDetailState = 'idle';
      this.expandedPartKeys = [];
      this.rawJsonOpen = false;
      this.contextCopyNotice = '';
      return;
    }
    this.expandedContextItemId = itemId;
    this.expandedPartKeys = [];
    this.rawJsonOpen = false;
    this.contextCopyNotice = '';
    const cached: ContextItemDetail | undefined = this.contextDetailCache.get(itemId);
    if (cached !== undefined) {
      this.contextDetail = cached;
      this.contextDetailState = 'ready';
      return;
    }
    const sid: string = this.focus.activeSessionId;
    if (sid.length === 0) {
      return;
    }
    const host: string | undefined = this.focus.activeHostId || undefined;
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    const request: number = ++this.contextDetailRequest;
    this.contextDetail = undefined;
    this.contextDetailState = 'loading';
    try {
      const detail: ContextItemDetail = await ds.getContextItemDetail(sid, itemId, 'main', host);
      if (request !== this.contextDetailRequest || this.expandedContextItemId !== itemId) {
        return;
      }
      this.contextDetailCache.set(itemId, detail);
      this.contextDetail = detail;
      this.contextDetailState = 'ready';
    } catch (err) {
      if (request !== this.contextDetailRequest || this.expandedContextItemId !== itemId) {
        return;
      }
      this.contextDetailState = this.isUnsupportedContextError(err as Error) ? 'unsupported' : 'failed';
    }
  }

  private partContentOf(part: ContextItemPart): string {
    if (part.text !== undefined && part.text.length > 0) {
      return part.text;
    }
    return part.dataRawJson ?? '';
  }

  private isPartExpanded(key: string): boolean {
    return this.expandedPartKeys.includes(key);
  }

  private togglePartExpanded(key: string): void {
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    if (this.expandedPartKeys.includes(key)) {
      this.expandedPartKeys = this.expandedPartKeys.filter((item: string): boolean => item !== key);
    } else {
      this.expandedPartKeys = this.expandedPartKeys.concat([key]);
    }
  }

  private async copyContextRawJson(rawJson: string): Promise<void> {
    if (rawJson.length === 0) {
      return;
    }
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, rawJson);
      await pasteboard.getSystemPasteboard().setData(data);
      this.contextCopyNotice = '已复制 JSON';
    } catch (_err) {
      this.contextCopyNotice = '复制失败';
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private async loadSnapshot(): Promise<void> {
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    const sid: string = this.focus.activeSessionId;
    const host: string | undefined = this.focus.activeHostId || undefined;
    const request: number = ++this.snapshotRequest;
    try {
      const batch: SessionInfoBatch = new SessionInfoBatch();
      const reads: Promise<void>[] = [
        this.readRuntimeInto(batch, ds, sid, host),
        this.readSummaryInto(batch, ds, sid, host),
        this.readTurnsInto(batch, ds, sid, host)
      ];
      await Promise.all(reads);
      if (request !== this.snapshotRequest) {
        return;
      }
      this.runtime = batch.runtime;
      this.summaries = batch.summary;
      const turns: ConversationTurnState[] = batch.page !== undefined ? batch.page.turns : [];
      this.turnsCount = turns.length;
      let lastId: string = '';
      let lastOrdinal: number = -1;
      let lastNumber: number = -1;
      for (let i: number = 0; i < turns.length; i++) {
        const turn: ConversationTurnState = turns[i];
        if (turn.kind === 'agent' && turn.status === 'ended' && turn.ordinal >= lastOrdinal) {
          lastOrdinal = turn.ordinal;
          lastId = turn.turnId;
          lastNumber = turn.turnNumber ?? -1;
        }
      }
      this.lastTurnId = lastId;
      this.lastTurnNumber = lastNumber;
      const latest = turns.filter((turn: ConversationTurnState): boolean => turn.kind === 'agent')
        .sort((a: ConversationTurnState, b: ConversationTurnState): number => b.ordinal - a.ordinal)[0];
      const idle: boolean = batch.runtime.status !== 'running' && batch.summary.activity === 'idle' &&
        !batch.summary.archived && batch.summary.pendingInteraction === 'none';
      this.ratingTurnId = idle && latest?.status === 'ended' && latest.outcome === 'completed' ? latest.turnId : '';
      this.continueTurnId = '';
      this.fetchState = 'ready';
      if (idle && latest?.status === 'ended' && latest.outcome === 'failed' && latest.endReason !== 'blocked' &&
        await ds.supportsContinueSession(host) && request === this.snapshotRequest) {
        this.continueTurnId = latest.turnId;
      }
    } catch (_err) {
      if (request === this.snapshotRequest) {
        this.fetchState = 'failed';
        this.reportFailure('无法读取会话信息，请确认电脑在线。');
      }
    }
  }

  private async readRuntimeInto(batch: SessionInfoBatch, ds: IRemoteDataSource, sid: string,
    host: string | undefined): Promise<void> {
    batch.runtime = await ds.getAgentRuntimeSnapshot(sid, 'main', host);
  }

  private async readSummaryInto(batch: SessionInfoBatch, ds: IRemoteDataSource, sid: string,
    host: string | undefined): Promise<void> {
    batch.summary = await ds.getSession(sid, undefined, host);
  }

  private async readTurnsInto(batch: SessionInfoBatch, ds: IRemoteDataSource, sid: string,
    host: string | undefined): Promise<void> {
    batch.page = await ds.listAgentTurns(sid, 'main', undefined, undefined, host);
  }

  private async loadSkills(): Promise<void> {
    const request: number = ++this.skillsRequest;
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    this.skillsState = 'loading';
    try {
      const skills: SkillItem[] = await ds.listWorkspaceSkills(
        this.focus.activeWorkspaceId, this.focus.activeHostId || undefined);
      if (request === this.skillsRequest) {
        this.skills = skills;
        this.skillsState = 'ready';
      }
    } catch (_err) {
      if (request === this.skillsRequest) {
        this.skillsState = 'failed';
      }
    }
  }

  private skillKey(skill: SkillItem): string {
    return `${skill.name}:${skill.path}`;
  }

  private async activateSkill(skill: SkillItem): Promise<void> {
    const sessionId: string = this.focus.activeSessionId;
    if (this.isBusy() || sessionId.length === 0) {
      return;
    }
    const request: number = this.skillsRequest;
    const key: string = this.skillKey(skill);
    this.busyKey = `skill:${key}`;
    this.skillMessage = `正在激活 ${skill.name}…`;
    this.skillFailed = false;
    try {
      const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
      const result: ActivateSkillResult = await ds.activateSkill(sessionId, skill.name,
        { path: skill.path }, this.focus.activeHostId || undefined);
      if (request !== this.skillsRequest) {
        return;
      }
      if (result.activated) {
        this.activeSkills = this.activeSkills.concat([key]);
        this.skillMessage = `已将 ${result.skillName} 的技能规范加载到当前会话上下文`;
      } else {
        this.skillFailed = true;
        this.skillMessage = `未能激活 ${skill.name}`;
      }
    } catch (_err) {
      if (request === this.skillsRequest) {
        this.skillFailed = true;
        this.skillMessage = `激活 ${skill.name} 失败，请确认电脑在线后重试`;
      }
    } finally {
      if (request === this.skillsRequest) {
        this.busyKey = '';
      }
    }
  }

  private gitBranch(): string {
    const git: SessionGitSummary | undefined = this.summaries.git;
    if (git === undefined || git.branch === undefined) {
      return '';
    }
    return git.branch;
  }

  private doneTodos(): number {
    let done: number = 0;
    for (let i = 0; i < this.runtime.todos.length; i++) {
      if (this.runtime.todos[i].status === 'done') {
        done += 1;
      }
    }
    return done;
  }

  private isBusy(): boolean {
    return this.busyKey.length > 0;
  }

  private reportSuccess(message: string): void {
    this.actionMessage = message;
    this.actionFailed = false;
  }

  private reportFailure(message: string): void {
    this.actionMessage = message;
    this.actionFailed = true;
  }

  // `RemoteApiError` already models 40931 as a named predicate; reusing it keeps the takeover copy
  // tied to the protocol instead of duplicating the numeric code.
  private isSessionOccupiedError(err: Error): boolean {
    if (err instanceof RemoteApiError) {
      return (err as RemoteApiError).isSessionOccupied();
    }
    return false;
  }

  private async handleTakeover(): Promise<void> {
    if (this.isBusy()) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    this.busyKey = 'takeover';
    this.actionMessage = '正在接管当前会话…';
    this.actionFailed = false;
    try {
      const ok: boolean = await source.source.takeoverSession(source.sessionId, source.hostId);
      if (!DataSourceProvider.isRemoteSourceCurrent(source)) {
        return;
      }
      if (ok) {
        this.reportSuccess('已接管当前会话，可以继续发送消息');
        this.takeoverHint = '';
        this.focus.bumpSessionMutation();
      } else {
        this.reportFailure('接管未生效，请确认电脑端已停止操作');
      }
    } catch (err) {
      if (!DataSourceProvider.isRemoteSourceCurrent(source)) {
        return;
      }
      const occupied: boolean = this.isSessionOccupiedError(err as Error);
      this.takeoverHint = occupied
        ? '电脑端仍持有会话控制权（40931 SESSION_OCCUPIED），请先在电脑端停止操作后重试。'
        : '';
      this.reportFailure(occupied ? '接管被拒绝：会话已被电脑端占用' : '接管失败，请稍后重试');
    } finally {
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.busyKey = '';
      }
    }
  }

  private async handleUndo(): Promise<void> {
    if (this.isBusy() || this.lastTurnId.length === 0) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    const turnId: string = this.lastTurnId;
    this.busyKey = 'undo';
    this.actionMessage = '正在撤回上一轮…';
    this.actionFailed = false;
    try {
      const result: UndoTurnResult = await source.source.undoTurn(source.sessionId,
        { turnId: turnId, agentId: 'main' }, source.hostId);
      if (!DataSourceProvider.isRemoteSourceCurrent(source)) {
        return;
      }
      if (result.removedTurnIds.includes(this.lastTurnId)) {
        this.lastTurnId = '';
        this.lastTurnNumber = -1;
      }
      this.focus.bumpSessionMutation();
      await this.loadSnapshot();
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.reportSuccess('已撤回上一轮');
      }
    } catch (err) {
      if (!DataSourceProvider.isRemoteSourceCurrent(source)) {
        return;
      }
      if (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.SESSION_UPDATED_EXTERNALLY) {
        this.lastTurnId = '';
        this.lastTurnNumber = -1;
        this.focus.bumpSessionMutation();
        await this.loadSnapshot();
        if (DataSourceProvider.isRemoteSourceCurrent(source)) {
          this.reportFailure('会话历史已变更，请确认最新内容后重试');
        }
      } else {
        this.reportFailure(err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.UNDO_NOT_ALLOWED
          ? '此回合不可撤回' : '撤回失败，请确认电脑在线后重试');
      }
    } finally {
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.busyKey = '';
      }
    }
  }

  private async runAction(
    key: string,
    pending: string,
    success: string,
    action: (source: RemoteSourceSnapshot) => Promise<void>
  ): Promise<void> {
    if (this.isBusy()) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    this.busyKey = key;
    this.actionMessage = pending;
    this.actionFailed = false;
    try {
      await action(source);
      if (!DataSourceProvider.isRemoteSourceCurrent(source)) {
        return;
      }
      this.focus.bumpSessionMutation();
      this.reportSuccess(success);
      await this.loadSnapshot();
    } catch (_err) {
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.reportFailure(`${success.replace('已', '')}失败，请确认电脑在线`);
      }
    } finally {
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.busyKey = '';
      }
    }
  }

  @Builder
  private renderMetaRow(label: string, value: string): void {
    Row({ space: KimiSpacing.XS }) {
      Text(label)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .constraintSize({ minWidth: 68 })
      Text(value)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .copyOption(CopyOptions.LocalDevice)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  private renderSectionTitle(title: string, hint: string): void {
    Row({ space: KimiSpacing.XS }) {
      Text(title)
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
      Blank()
      if (hint.length > 0) {
        Text(hint)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
  }

  @Builder
  private renderMetadataCard(): void {
    Column({ space: KimiSpacing.XXS }) {
      Text('会话元数据')
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
        .width('100%')

      this.renderMetaRow('标题', this.focus.activeSessionTitle)
      this.renderMetaRow('Session ID', this.focus.activeSessionId)
      this.renderMetaRow('工作区', `${this.focus.activeWorkspaceName} · ${this.focus.activeWorkspaceId}`)
      this.renderMetaRow('电脑', this.focus.activeDeviceName)
      if (this.runtime.model.length > 0) {
        this.renderMetaRow('模型', this.runtime.model)
      }
      if (this.summaries.cwd.length > 0) {
        this.renderMetaRow('远端目录', this.summaries.cwd)
      }
      if (this.gitBranch().length > 0) {
        this.renderMetaRow('Git 分支', this.gitBranch())
      }
      this.renderMetaRow('回合数', this.lastTurnNumber >= 0
        ? `${this.turnsCount} 轮（最近第 ${this.lastTurnNumber} 轮）` : `${this.turnsCount} 轮`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
    .borderRadius(KimiRadius.MD)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderSkillsCard(): void {
    Column({ space: KimiSpacing.SM }) {
      this.renderSectionTitle('当前工作区 Skills', this.skillsState === 'ready' ? `${this.skills.length} 个` : '')
      Text('激活后会将该技能的指令规范加载到当前会话上下文，供后续回复遵循。')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .width('100%')
      if (this.skillsState === 'loading') {
        LoadingProgress()
          .size({ width: 18, height: 18 })
          .color(this.palette().accentBlue)
      } else if (this.skillsState === 'failed') {
        Text('未能读取 Skills，点按重试')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().accentLink)
          .onClick(() => {
            void this.loadSkills();
          })
      } else if (this.skills.length === 0) {
        Text('当前工作区没有可用的 Skill')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      } else {
        ForEach(this.skills, (skill: SkillItem) => {
          Row({ space: KimiSpacing.SM }) {
            Column({ space: 2 }) {
              Text(skill.name)
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textPrimary)
              Text(skill.description)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Button(this.activeSkills.includes(this.skillKey(skill)) ? '已加载' :
              (this.busyKey === `skill:${this.skillKey(skill)}` ? '加载中…' : '加载到会话'))
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().accentBlue)
              .backgroundColor(this.palette().accentBlueSoft)
              .enabled(!this.isBusy() && !this.activeSkills.includes(this.skillKey(skill)))
              .onClick(() => {
                void this.activateSkill(skill);
              })
          }
          .width('100%')
        }, (skill: SkillItem) => `${this.skillKey(skill)}-${skill.description}-`
          + `${this.activeSkills.includes(this.skillKey(skill))}-${this.busyKey === `skill:${this.skillKey(skill)}`}`)
      }
      if (this.skillMessage.length > 0) {
        Text(this.skillMessage)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.skillFailed ? this.palette().dangerRed : this.palette().textSecondary)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
    .borderRadius(KimiRadius.MD)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  private async continueFailedTurn(): Promise<void> {
    if (this.isBusy() || !this.continueTurnId) {
      return;
    }
    const source = DataSourceProvider.captureRemoteSource();
    const expectedId: string = this.continueTurnId;
    this.busyKey = 'continue';
    this.actionMessage = '正在确认当前回合…';
    this.actionFailed = false;
    try {
      await this.loadSnapshot();
      if (!DataSourceProvider.isRemoteSourceCurrent(source)) {
        return;
      }
      if (this.fetchState !== 'ready' || this.continueTurnId !== expectedId) {
        this.reportFailure('会话状态已变化，请查看最新回合');
        return;
      }
      const accepted = await source.source.continueSession(source.sessionId, source.hostId);
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        if (accepted) {
          this.continueTurnId = '';
          this.reportSuccess('电脑已接受续跑请求');
          this.focus.bumpSessionMutation();
        } else {
          this.reportFailure('电脑未接受续跑请求');
        }
      }
    } catch (_err) {
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.reportFailure('未能确认续跑结果，请查看最新回合');
      }
    } finally {
      if (DataSourceProvider.isRemoteSourceCurrent(source)) { this.busyKey = ''; }
    }
  }

  @Builder
  private renderTakeoverCard(): void {
    Column({ space: KimiSpacing.XS }) {
      this.renderSectionTitle('会话控制权', '40931 时使用')

      Text('当电脑端仍在操作该会话时，发送会被拒绝。接管后由本机继续驱动本轮对话。')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')

      if (this.takeoverHint.length > 0) {
        Text(this.takeoverHint)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().warningAmber)
          .width('100%')
      }

      Row({ space: 6 }) {
        if (this.busyKey === 'takeover') {
          LoadingProgress()
            .width(13)
            .height(13)
            .color(this.palette().primaryOnBrand)
        }
        Text(this.busyKey === 'takeover' ? '接管中…' : '接管当前会话')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primaryOnBrand)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ top: 10, bottom: 10 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().primaryBrand)
      .opacity(this.isBusy() ? 0.55 : 1)
      .enabled(!this.isBusy())
      .onClick(() => {
        void this.handleTakeover();
      })

      Text('诊断：40931 SESSION_OCCUPIED')
        .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
    .borderRadius(KimiRadius.MD)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderTodoCard(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Text('待办进度')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
        Blank()
        Text(`${this.doneTodos()} / ${this.runtime.todos.length} 已完成`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
      .width('100%')

      if (this.runtime.todos.length === 0) {
        Text('当前会话暂无待办项')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      } else {
        Progress({
          value: this.doneTodos(),
          total: this.runtime.todos.length,
          type: ProgressType.Linear
        })
          .width('100%')
          .height(4)
          .color(this.palette().successGreen)
          .backgroundColor(this.palette().surfaceSubtle)

        ForEach(this.runtime.todos, (todo: TodoItemState, index: number) => {
          Row({ space: KimiSpacing.XS }) {
            if (todo.status === 'done') {
              SymbolGlyph($r('sys.symbol.checkmark_circle'))
                .fontSize(12)
                .fontColor([this.palette().successGreen])
                .flexShrink(0)
            } else if (todo.status === 'in_progress') {
              SymbolGlyph($r('sys.symbol.clock'))
                .fontSize(12)
                .fontColor([this.palette().accentBlue])
                .flexShrink(0)
            } else {
              Row()
                .width(10)
                .height(10)
                .borderRadius(5)
                .border({ width: 1.5, color: this.palette().statusNeutral })
                .margin({ left: 1, right: 1 })
                .flexShrink(0)
            }
            Text(todo.title)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
              .fontColor(todo.status === 'done'
                ? this.palette().textTertiary
                : this.palette().textSecondary)
              .decoration({
                type: todo.status === 'done' ? TextDecorationType.LineThrough : TextDecorationType.None
              })
              .layoutWeight(1)
              .maxLines(2)
          }
          .width('100%')
        }, (todo: TodoItemState, index: number) => `${index}-${todo.title}-${todo.status}`)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
    .borderRadius(KimiRadius.MD)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderActionButton(
    label: string,
    hint: string,
    primary: boolean,
    enabled: boolean,
    busy: boolean,
    onTap: () => void
  ): void {
    Column({ space: 1 }) {
      if (busy) {
        LoadingProgress()
          .width(14)
          .height(14)
          .color(primary ? this.palette().primaryOnBrand : this.palette().accentBlue)
      } else {
        Text(label)
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(primary ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(primary ? this.palette().primaryOnBrand : this.palette().textPrimary)
      }
      Text(busy ? '处理中…' : hint)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(primary ? this.palette().primaryOnBrand : this.palette().textTertiary)
        .opacity(primary ? 0.75 : 1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .padding({ top: 8, bottom: 8 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(primary ? this.palette().primaryBrand : this.palette().surfaceCard)
    .opacity(enabled ? 1 : 0.45)
    .enabled(enabled && !this.isBusy())
    .onClick(onTap)
  }

  @Builder
  private renderActionsCard(): void {
    Column({ space: KimiSpacing.XS }) {
      this.renderSectionTitle('会话操作', this.lastTurnNumber >= 0 ? `最近第 ${this.lastTurnNumber} 轮` : '')

      Row({ space: KimiSpacing.XS }) {
        this.renderActionButton('重载配置', '重读电脑端配置、模型与规则', false, true,
          this.busyKey === 'reload', () => {
            void this.runAction('reload', '正在从电脑端重新读取配置…', '已重新读取电脑端配置、可用模型与规则',
              async (source: RemoteSourceSnapshot) => {
                await source.source.reloadSession(source.sessionId, source.hostId);
              });
          })
        this.renderActionButton(this.undoArmed ? '再次点击确认撤销' : '撤销上一轮', '会删除该轮及之后消息', false,
          this.lastTurnId.length > 0, this.busyKey === 'undo', () => {
            if (!this.undoArmed) {
              this.undoArmed = true;
              return;
            }
            this.undoArmed = false;
            void this.handleUndo();
          })
      }
      .width('100%')

      if (this.continueTurnId.length > 0 || this.busyKey === 'continue') {
        Row() {
          this.renderActionButton('继续失败的回合', '从电脑端的中断处继续', true, true,
            this.busyKey === 'continue', () => { void this.continueFailedTurn(); })
        }
        .width('100%')
      }
      if (this.actionMessage.length > 0) {
        Row({ space: 6 }) {
          if (this.isBusy()) {
            LoadingProgress()
              .width(11)
              .height(11)
              .color(this.palette().accentBlue)
          }
          Text(this.actionMessage)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.actionFailed ? this.palette().dangerRed : this.palette().textTertiary)
            .layoutWeight(1)
            .maxLines(3)
        }
        .width('100%')
        .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
    .borderRadius(KimiRadius.MD)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderContextDetailView(): void {
    Column({ space: KimiSpacing.XS }) {
      if (this.contextDetailState === 'loading') {
        Row({ space: 6 }) {
          LoadingProgress()
            .width(12)
            .height(12)
            .color(this.palette().accentBlue)
          Text('正在加载上下文详情…')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().textTertiary)
        }
        .width('100%')
      } else if (this.contextDetailState === 'unsupported') {
        Text('当前电脑版本不支持逐条上下文详情。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
          .fontColor(this.palette().textSecondary)
      } else if (this.contextDetailState === 'failed') {
        Text('加载条目详情失败，请点击重试。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
          .fontColor(this.palette().dangerRed)
      } else if (this.contextDetail !== undefined) {
        ForEach(this.contextDetail.parts, (part: ContextItemPart, idx: number) => {
          Column({ space: 4 }) {
            Row({ space: 6 }) {
              Text(part.name !== undefined && part.name.length > 0 ? `${part.kind} · ${part.name}` : part.kind)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              if (this.partContentOf(part).length > CONTEXT_LONG_TEXT_THRESHOLD) {
                Text(this.isPartExpanded(`${this.expandedContextItemId}:${idx}`) ? '收起' : '展开全文')
                  .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
                  .fontColor(this.palette().accentLink)
                  .onClick(() => {
                    this.togglePartExpanded(`${this.expandedContextItemId}:${idx}`);
                  })
              }
            }
            .width('100%')

            if (this.partContentOf(part).length > 0) {
              Text(this.isPartExpanded(`${this.expandedContextItemId}:${idx}`) ||
                this.partContentOf(part).length <= CONTEXT_LONG_TEXT_THRESHOLD
                ? this.partContentOf(part)
                : `${this.partContentOf(part).substring(0, CONTEXT_LONG_TEXT_THRESHOLD)}…`)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 15))
                .lineHeight(scaleLineHeight(17, this.prefs.appFontScale, 23))
                .fontFamily(part.dataRawJson !== undefined && (part.text === undefined || part.text.length === 0)
                  ? 'HarmonyOS Sans Mono' : 'HarmonyOS Sans')
                .fontColor(this.palette().textPrimary)
                .wordBreak(WordBreak.BREAK_WORD)
                .copyOption(CopyOptions.LocalDevice)
                .width('100%')
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().canvasBg)
        }, (part: ContextItemPart, idx: number) => `${this.expandedContextItemId}-p-${idx}-${part.kind}`)

        if (this.contextDetail.rawJson.length > 0) {
          Row({ space: KimiSpacing.XS }) {
            Text(this.rawJsonOpen ? '收起原始 JSON' : '查看原始 JSON')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
              .fontColor(this.palette().accentLink)
              .onClick(() => {
                HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
                this.rawJsonOpen = !this.rawJsonOpen;
              })
            Text('复制 JSON')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
              .fontColor(this.palette().textSecondary)
              .onClick(() => {
                void this.copyContextRawJson(this.contextDetail!.rawJson);
              })
            if (this.contextCopyNotice.length > 0) {
              Text(this.contextCopyNotice)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
                .fontColor(this.palette().successGreen)
            }
            Blank()
          }
          .width('100%')

          if (this.rawJsonOpen) {
            Text(this.contextDetail.rawJson)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
              .lineHeight(scaleLineHeight(16, this.prefs.appFontScale, 21))
              .fontFamily('HarmonyOS Sans Mono')
              .fontColor(this.palette().textSecondary)
              .wordBreak(WordBreak.BREAK_WORD)
              .copyOption(CopyOptions.LocalDevice)
              .width('100%')
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .borderRadius(KimiRadius.XS)
              .backgroundColor(this.palette().canvasBg)
          }
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 8, right: 8, top: 8, bottom: 8 })
    .borderRadius(KimiRadius.XS)
    .backgroundColor(this.palette().surfaceCard)
  }

  @Builder
  private renderContextOutlineSection(): void {
    Column({ space: KimiSpacing.XS }) {
      Scroll() {
        Row({ space: 6 }) {
          ForEach(CONTEXT_ROLE_FILTERS, (role: string) => {
            Text(this.contextRoleLabel(role))
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
              .fontWeight(this.contextRoleFilter === role ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.contextRoleFilter === role
                ? this.palette().primaryOnBrand
                : this.palette().textSecondary)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(KimiRadius.PILL)
              .backgroundColor(this.contextRoleFilter === role
                ? this.palette().primaryBrand
                : this.palette().surfaceCard)
              .onClick(() => {
                this.selectContextRoleFilter(role);
              })
          }, (role: string) => `ctx-role-${role}`)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      if (this.contextItemsState === 'loading') {
        Row({ space: 6 }) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(this.palette().accentBlue)
          Text('正在读取上下文条目…')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().textTertiary)
        }
        .width('100%')
        .padding({ top: 4, bottom: 4 })
      } else if (this.contextItemsState === 'unsupported') {
        Text('当前电脑版本暂不支持逐条检查，仅可查看汇总。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
          .fontColor(this.palette().textSecondary)
      } else if (this.contextItemsState === 'failed') {
        Row({ space: 8 }) {
          Text('读取上下文条目失败')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().dangerRed)
          Text('重试')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().accentLink)
            .onClick(() => {
              void this.loadContextItems(true);
            })
        }
        .width('100%')
      } else {
        if (this.contextTools.length > 0) {
          Column({ space: 4 }) {
            Row({ space: 6 }) {
              Text(`工具定义（${this.contextTools.length}）`)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textPrimary)
              Blank()
              Text(this.contextToolsExpanded ? '收起' : '展开')
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
                .fontColor(this.palette().accentLink)
            }
            .width('100%')
            .onClick(() => {
              HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
              this.contextToolsExpanded = !this.contextToolsExpanded;
            })

            if (this.contextToolsExpanded) {
              ForEach(this.contextTools, (tool: ContextItemSummary) => {
                Row({ space: 6 }) {
                  Text(this.contextItemTitle(tool))
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
                    .fontColor(this.palette().textSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(`${this.formatTokenCount(tool.tokens)} tok`)
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
                    .fontColor(this.palette().textTertiary)
                }
                .width('100%')
                .padding({ top: 2, bottom: 2 })
              }, (tool: ContextItemSummary) => `ctx-tool-${tool.id}`)
            }
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .borderRadius(KimiRadius.SM)
          .backgroundColor(this.palette().surfaceCard)
        }

        if (this.contextItems.length === 0) {
          Text('当前筛选条件下暂无上下文条目。')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().textTertiary)
            .width('100%')
        } else {
          ForEach(this.contextItems, (item: ContextItemSummary) => {
            Column({ space: 6 }) {
              Column({ space: 3 }) {
                Row({ space: 6 }) {
                  Text(this.contextRoleLabel(item.role))
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.contextRoleColor(item.role))
                  Text(this.contextItemTitle(item))
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette().textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (item.hasMedia) {
                    Text('媒体')
                      .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
                      .fontColor(this.palette().accentBlue)
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .borderRadius(KimiRadius.PILL)
                      .backgroundColor(this.palette().accentBlueSoft)
                  }
                  Text(`${this.formatTokenCount(item.tokens)} tok`)
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
                    .fontColor(this.palette().textTertiary)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (item.preview.length > 0) {
                  Text(item.preview)
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
                    .lineHeight(scaleLineHeight(17, this.prefs.appFontScale, 22))
                    .fontColor(this.palette().textSecondary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(KimiRadius.SM)
              .backgroundColor(this.expandedContextItemId === item.id
                ? this.palette().selectionFill
                : this.palette().surfaceCard)
              .onClick(() => {
                void this.toggleContextItemDetail(item.id);
              })

              if (this.expandedContextItemId === item.id) {
                this.renderContextDetailView()
              }
            }
            .width('100%')
          }, (item: ContextItemSummary) => `ctx-item-${item.id}-${this.expandedContextItemId === item.id}`)

          if (this.contextHasMore) {
            Row({ space: 6 }) {
              if (this.contextLoadingMore) {
                LoadingProgress()
                  .width(12)
                  .height(12)
                  .color(this.palette().accentBlue)
              }
              Text(this.contextLoadingMore
                ? '正在加载更多…'
                : `加载更多（已显示 ${this.contextItems.length} / ${Math.max(this.contextTotal, this.contextItems.length)} 条）`)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().accentLink)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 8, bottom: 8 })
            .borderRadius(KimiRadius.SM)
            .backgroundColor(this.palette().surfaceCard)
            .onClick(() => {
              void this.loadContextItems(false);
            })
          }
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderContextInspectorCard(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Text('上下文构成与逐条检查')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 16))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
        Text('实验室')
          .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
          .fontColor(this.palette().accentBlue)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().accentBlueSoft)
        Blank()
        Text('刷新')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
          .fontColor(this.palette().accentLink)
          .onClick(() => {
            HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
            void this.loadContextSummary();
            if (this.contextOutlineOpen) {
              void this.loadContextItems(true);
            }
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.contextSummaryState === 'loading') {
        Row({ space: 6 }) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(this.palette().accentBlue)
          Text('正在统计上下文 Token 占用…')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().textTertiary)
        }
        .width('100%')
      } else if (this.contextSummaryState === 'unsupported') {
        Text('当前电脑版本暂不支持上下文用量与逐条检查，请升级电脑端 Kimi Code 后重试。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale, 23))
          .fontColor(this.palette().textSecondary)
          .width('100%')
      } else if (this.contextSummaryState === 'failed') {
        Row({ space: 8 }) {
          Text('上下文用量读取失败')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().dangerRed)
          Text('重试')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().accentLink)
            .onClick(() => {
              void this.loadContextSummary();
            })
        }
        .width('100%')
      } else if (this.contextSummary !== undefined) {
        Row({ space: KimiSpacing.XS }) {
          Text(`${this.formatTokenCount(this.contextSummary.tokens.used)} / ${this.formatTokenCount(this.contextSummary.tokens.max)} tokens`)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 16))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textStrong)
          Blank()
          Text(`${this.contextUsagePercent()}%`)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.contextUsagePercent() >= 85
              ? this.palette().warningAmber
              : this.palette().textSecondary)
        }
        .width('100%')

        Row({ space: 2 }) {
          ForEach(this.contextSummary.groups, (group: ContextRoleGroup) => {
            if (group.tokens > 0) {
              Row()
                .height(6)
                .layoutWeight(Math.max(1, group.tokens))
                .borderRadius(3)
                .backgroundColor(this.contextRoleColor(group.role))
            }
          }, (group: ContextRoleGroup) => `ctx-bar-${group.role}-${group.tokens}`)
        }
        .width('100%')
        .height(6)
        .borderRadius(3)
        .backgroundColor(this.palette().progressTrack)

        Column({ space: 4 }) {
          ForEach(this.contextSummary.groups, (group: ContextRoleGroup) => {
            Row({ space: 6 }) {
              Row()
                .width(7)
                .height(7)
                .borderRadius(4)
                .backgroundColor(this.contextRoleColor(group.role))
              Text(this.contextRoleLabel(group.role))
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
                .fontColor(this.palette().textPrimary)
              Text(`${group.count} 条`)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
                .fontColor(this.palette().textTertiary)
              Blank()
              Text(`${this.formatTokenCount(group.tokens)} tok`)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
                .fontColor(this.palette().textSecondary)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }, (group: ContextRoleGroup) => `ctx-grp-${group.role}-${group.count}-${group.tokens}`)
        }
        .width('100%')

        Row() {
          Text(this.contextOutlineOpen ? '收起逐条大纲' : '查看逐条大纲')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentBlue)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 7, bottom: 7 })
        .borderRadius(KimiRadius.SM)
        .backgroundColor(this.palette().accentBlueSoft)
        .onClick(() => {
          this.toggleContextOutline();
        })

        if (this.contextOutlineOpen) {
          this.renderContextOutlineSection()
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
    .borderRadius(KimiRadius.MD)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderBody(): void {
    Scroll() {
      Column({ space: KimiSpacing.SM }) {
        if (this.fetchState !== 'ready') {
          Row({ space: KimiSpacing.XS }) {
            if (this.fetchState === 'loading') {
              LoadingProgress()
                .width(12)
                .height(12)
                .color(this.palette().accentBlue)
            }
            Text(this.fetchState === 'failed' ? '状态读取失败，可点按重试' : '正在同步远端会话状态…')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.fetchState === 'failed'
                ? this.palette().dangerRed
                : this.palette().textTertiary)
              .layoutWeight(1)
            Text('重试')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().accentLink)
              .onClick(() => {
                void this.loadSnapshot();
              })
          }
          .width('100%')
          .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().surfaceSubtle)
        }

        this.renderMetadataCard()
        if (this.prefs.isContextInspectorEnabled()) {
          this.renderContextInspectorCard()
        }
        this.renderActionsCard()
        this.renderSkillsCard()
        if (this.ratingTurnId.length > 0) {
          ForEach([this.ratingTurnId], (turnId: string) => {
            SessionRatingCard({ turnId: turnId, isDark: this.focus.isDarkTheme(), fontScale: this.prefs.appFontScale })
          }, (turnId: string) => `${this.focus.remoteFocusRevision}:${this.focus.activeSessionId}:${turnId}`)
        }
        this.renderTodoCard()
        this.renderTakeoverCard()
      }
      .width('100%')
      .padding({
        left: KimiSpacing.MD,
        right: KimiSpacing.MD,
        top: KimiSpacing.MD,
        bottom: this.bp.bottomSafeAreaVp + KimiSpacing.MD
      })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  build() {
    if (this.useHdsNavDestination) {
      HdsNavDestination() {
        this.renderBody()
      }
      .titleBar(MaterialGate.buildHdsSubpageTitleBarOptions('会话详情', this.palette(), this.focus.materialTier))
      .backgroundColor(this.palette().canvasBg)
      .width('100%')
      .height('100%')
    } else {
      NavDestination() {
        this.renderBody()
      }
      .title('会话详情')
      .backgroundColor(this.palette().canvasBg)
      .padding({ top: this.bp.topSafeAreaVp })
      .width('100%')
      .height('100%')
    }
  }
}
