import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceProvider,
  DeviceListResponse,
  GlobalSearchHit,
  GlobalSearchResponse,
  HostBrowseEntry,
  HostBrowseResult,
  HostHomeResult,
  IRemoteDataSource,
  OAuthUsageResult,
  OAuthUserInfoResult,
  PendingInteractionKind,
  UsageWindowMetric,
  RcDevice,
  RelayRegion,
  RemoteApiError,
  RemoteSourceSnapshot,
  SessionActivity,
  SessionListQuery,
  SessionListResponse,
  SessionSummary,
  SettingsSectionAnchor,
  SshHostItem,
  TurnOutcome,
  WorkspaceFocusStore,
  WorkspaceItem,
  WsAgentFrame,
  WsEventListener,
  WsInteractionFrame,
  WsServerFrame,
  WsSessionGlobalEvent,
  WsTurnFrame,
  getWorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore, saveAppPreferences } from '@kimi/core_storage';
import {
  applyRealtimeSessionActivityPatch,
  applyRealtimeSessionChange,
  applySessionPageAppend,
  buildCompletedProjectGroups,
  buildCompletedProjectSidebarRows,
  buildCompletedTimeBucketGroups,
  buildProjectGroups,
  buildProjectSidebarRows,
  buildSessionTargetOptions,
  canMoveWorkspace,
  CompletedGroupMode,
  CompletedTimeBucketGroup,
  composeWorkspaceIdentityKey,
  composeWorkspaceScopeKey,
  containsId,
  describePlatform,
  DeviceTone,
  findDeviceById,
  isSessionPinned,
  isSessionRunning,
  matchesSessionIdentity,
  mergeCompletedTimeBucketGroups,
  mergeSessionPages,
  mergeSidebarRows,
  moveWorkspaceInOrder,
  nextPinnedWorkspaceIds,
  pickFriendlyDeviceName,
  ProjectSessionGroup,
  RealtimeSessionChangeOptions,
  RealtimeSessionListsResult,
  refreshSessionPagesToDepth,
  reorderWorkspaceByIdentity,
  resolveDeviceTone,
  resolveSessionEventHostId,
  SessionFilterTab,
  SessionTargetOption,
  sessionListQuery,
  shouldBackfillDeviceName,
  SIDEBAR_SESSION_PAGE_SIZE,
  SidebarListRow,
  SidebarPageAppendResult,
  SidebarRealtimeTracker,
  SidebarSessionRefreshResult,
  SidebarSheetSlot,
  workspaceNameFor,
  withPinnedSession,
  withoutPinnedSession
} from '../models/DevicesSidebarModels';
import {
  ActiveComputerCard,
  CompletedGroupModeBar,
  LocalDirectAccountCard,
  QuotaCompactCard,
  SessionFilterBar,
  SettingsEntryRow,
  SidebarEmptyHint,
  SidebarSearchField,
  SleepingHealthBanner
} from './SidebarChrome';
import { requestRelayLogin, syncActiveDeviceFriendlyName } from '../models/RelayAccountConnection';
import {
  CompletedTimeBucketHeader,
  ProjectGroupHeader,
  PinnedMarkerRow,
  SessionRowItem,
  SwipeArchiveAction
} from './SessionRowItem';
import {
  DevicesSidebarCache,
  DevicesSidebarSnapshot,
  devicesSidebarSourceTargetKey,
  getDevicesSidebarCache
} from '../models/DevicesSidebarCache';
import { DeviceHallSheet } from './DeviceHallSheet';
import { HostDirectoryPickerPanel } from './HostDirectoryPickerPanel';
import { CustomSessionDirectorySelection, NewSessionPanel } from './NewSessionPanel';
import { RenameInputSheet } from './DevicesDialogSheets';
import { WorkspaceSortSheet } from './WorkspaceSortSheet';

const SEARCH_DEBOUNCE_MS: number = 220;
// 多个 @Monitor 常常在同一批远端事件里连续触发；把它们的刷新压进同一个窗口，只打一轮请求。
const RELOAD_COALESCE_MS: number = 260;
// 抽屉开合要跑弹簧缩放与模糊合成，落定前不发起新的网络刷新，避免回包重绘压在动画帧上。
const DRAWER_SETTLE_MS: number = 520;
const SIDEBAR_CACHE_FRESH_MS: number = 5000;
// 弹层整卡上限：视口 90% 再扣掉半模态自带的圆角/拖动条余量。
const SHEET_PANEL_MAX_RATIO: number = 0.90;
const SHEET_PANEL_CHROME_VP: number = 24;
// 设备大厅/新建会话的面板内容预留：标题、输入框、底部操作栏与 padding 由这些常量从上限里扣。
const HALL_SCROLL_RESERVE_VP: number = 104;
const NEW_SESSION_SCROLL_RESERVE_VP: number = 176;
const DIRECTORY_PICKER_SCROLL_RESERVE_VP: number = 252;

function isWindowsDrivePrefix(rawPath: string): boolean {
  if (rawPath.length < 2) {
    return false;
  }
  const ch: string = rawPath.charAt(0);
  const isLetter: boolean = (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z');
  return isLetter && rawPath.charAt(1) === ':';
}

function normalizeRemoteDirectoryPath(rawPath: string): string {
  const trimmed: string = rawPath.trim();
  if (trimmed.length <= 1) {
    return trimmed;
  }
  if (isWindowsDrivePrefix(trimmed) && trimmed.length === 3 &&
    (trimmed.charAt(2) === '\\' || trimmed.charAt(2) === '/')) {
    return trimmed;
  }
  return trimmed.replace(/[\\/]+$/, '');
}

function joinRemoteDirectoryPath(basePath: string, folderName: string): string {
  const cleanName: string = folderName.trim().replace(/^[\\/]+|[\\/]+$/g, '');
  const trimmedBase: string = basePath.trim();
  if (trimmedBase.length === 0) {
    return cleanName;
  }
  const useBackslash: boolean = isWindowsDrivePrefix(trimmedBase) ||
    (trimmedBase.indexOf('\\') >= 0 && trimmedBase.indexOf('/') < 0);
  const sep: string = useBackslash ? '\\' : '/';
  if (trimmedBase === '/' || (isWindowsDrivePrefix(trimmedBase) && trimmedBase.length === 3 &&
    (trimmedBase.charAt(2) === '\\' || trimmedBase.charAt(2) === '/'))) {
    return `${trimmedBase}${cleanName}`;
  }
  const strippedBase: string = trimmedBase.replace(/[\\/]+$/, '');
  return `${strippedBase}${sep}${cleanName}`;
}

function leafRemoteDirectoryName(rawPath: string): string {
  const normalized: string = normalizeRemoteDirectoryPath(rawPath);
  if (normalized.length === 0 || normalized === '/') {
    return normalized.length > 0 ? normalized : 'workspace';
  }
  const parts: string[] = normalized.split(/[\\/]+/);
  for (let i: number = parts.length - 1; i >= 0; i--) {
    if (parts[i].length > 0) {
      return parts[i];
    }
  }
  return normalized;
}

class SidebarRealtimeWsListener implements WsEventListener {
  private readonly handler: (frame: WsServerFrame, sourceHostId?: string) => void;
  private readonly reconnectHandler: (sourceHostId?: string) => void;

  constructor(
    handler: (frame: WsServerFrame, sourceHostId?: string) => void,
    reconnectHandler: (sourceHostId?: string) => void
  ) {
    this.handler = handler;
    this.reconnectHandler = reconnectHandler;
  }

  onFrame(frame: WsServerFrame, sourceHostId?: string): void {
    this.handler(frame, sourceHostId);
  }

  onConnectionReady(_generation: number, reconnected: boolean, sourceHostId?: string): void {
    if (reconnected) {
      this.reconnectHandler(sourceHostId);
    }
  }
}

@ComponentV2
export struct DevicesSidebarPanel {
  @Param compactMode: boolean = false;
  @Param topInsetVp: number = 0;
  @Param bottomInsetVp: number = 0;
  @Param onSessionSelected?: () => void = undefined;
  @Param onOpenSettings?: (section: SettingsSectionAnchor) => void = undefined;
  @Param onOpenRoute?: (routeName: string) => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();

  @Local private devices: RcDevice[] = [];
  @Local private sshHosts: SshHostItem[] = [];
  @Local private workspaces: WorkspaceItem[] = [];
  @Local private activeSessions: SessionSummary[] = [];
  @Local private archivedSessions: SessionSummary[] = [];

  @Local private rows: SidebarListRow[] = [];
  @Local private completedTimeGroups: CompletedTimeBucketGroup[] = [];
  @Local private projectGroups: ProjectSessionGroup[] = [];
  @Local private collapsedWorkspaceIds: string[] = [];

  @Local private filterTab: SessionFilterTab = 'active';
  @Local private searchText: string = '';
  @Local private appliedQuery: string = '';
  @Local private remoteMatchIds: string[] | undefined = undefined;
  @Local private searchScopeNote: string = '';

  @Local private planLabel: string = '';
  @Local private quotaStatusHint: string = '套餐额度';
  @Local private ratio5h: number = 0;
  @Local private ratio7d: number = 0;
  @Local private quotaLoading: boolean = false;
  @Local private quotaUnavailable: boolean = true;

  @Local private loading: boolean = true;
  @Local private archivedLoading: boolean = false;
  @Local private activeHasMore: boolean = false;
  @Local private activeLoadingMore: boolean = false;
  @Local private activeLoadMoreError: string = '';
  @Local private activeLoadMoreEmptyHint: boolean = false;
  @Local private archivedHasMore: boolean = false;
  @Local private archivedLoadingMore: boolean = false;
  @Local private archivedLoadMoreError: string = '';
  @Local private archivedLoadMoreEmptyHint: boolean = false;
  @Local private actionBusy: boolean = false;
  @Local private probeBusy: boolean = false;
  @Local private noticeText: string = '';

  @Local private sheetOpen: boolean = false;
  @Local private sheetSlot: SidebarSheetSlot = 'none';
  private sheetOpenGen: number = 0;
  private sheetAppearedGen: number = 0;
  @Local private newSessionView: 'form' | 'directory_picker' = 'form';
  @Local private newSessionDraftTitle: string = '';
  @Local private newSessionBusy: boolean = false;
  @Local private newSessionError: string = '';
  @Local private customDirectory?: CustomSessionDirectorySelection = undefined;
  @Local private pickerHostId: string = '';
  @Local private pickerHostLabel: string = '';
  @Local private pickerCurrentPath: string = '';
  @Local private pickerParentPath: string = '';
  @Local private pickerHomePath: string = '';
  @Local private pickerRecentRoots: string[] = [];
  @Local private pickerEntries: HostBrowseEntry[] = [];
  @Local private pickerLoading: boolean = false;
  @Local private pickerCreatingFolder: boolean = false;
  @Local private pickerError: string = '';
  @Local private pickerRegisterWorkspace: boolean = true;
  @Local private fallbackHomeCwd: string = '';
  @Local private fallbackRecentRoots: string[] = [];

  @Local private renameSessionId: string = '';
  @Local private renameHostId: string = '';
  @Local private renameInitialValue: string = '';
  @Local private renameBusy: boolean = false;
  @Local private renameError: string = '';

  private searchTimer: number = -1;
  private searchSeq: number = 0;
  private disposed: boolean = false;
  private loadToken: number = 0;
  private quotaToken: number = 0;
  private monitorSuppressed: boolean = false;
  private lastDismissedSlot: SidebarSheetSlot = 'none';
  // 关闭大厅时会连着收到「主动关闭」和「sheet 已消失」两次调用，只让前者发起刷新。
  private hallCloseRefreshRequested: boolean = false;
  private emptySession: SessionSummary = new SessionSummary();
  private reloadTimer: number = -1;
  private pendingQuotaReload: boolean = false;
  private pendingFullReload: boolean = false;
  private pendingSessionsReload: boolean = false;
  private pendingHostsReload: boolean = false;
  private pendingWorkspacesReload: boolean = false;
  private drawerMotionAt: number = 0;
  private homeProbeSeq: number = 0;
  private readonly sidebarWsListener: WsEventListener = new SidebarRealtimeWsListener(
    (frame: WsServerFrame, sourceHostId?: string): void => {
      this.onRealtimeWsFrame(frame, sourceHostId);
    },
    (sourceHostId?: string): void => {
      if (!this.disposed && !this.isSignedOut() && this.canQueryTarget()) {
        this.realtimeTracker.clearHost(sourceHostId);
        this.pendingSessionsReload = true;
        this.scheduleReload();
      }
    }
  );
  // 归档请求按 generation 记账：archivedToken 表示「本代已发起」，archivedLoadedToken 只在成功后记录。
  // 请求失败必须把它退回 -1，否则重切页签会误以为已经加载过而不再重试。
  private archivedToken: number = -1;
  private archivedLoadedToken: number = -1;
  private activeNextPageToken: string = '';
  private activeLoadedPages: number = 1;
  private activeLoadMoreSeq: number = 0;
  private archivedNextPageToken: string = '';
  private archivedLoadedPages: number = 1;
  private archivedLoadMoreSeq: number = 0;
  // 各切片各自的单调版本号：迟到的全量结果不能覆盖更晚发起的局部刷新结果。
  private devicesSeq: number = 0;
  private hostsSeq: number = 0;
  private workspacesSeq: number = 0;
  private sessionsSeq: number = 0;
  private archivedSeq: number = 0;
  private readonly realtimeTracker: SidebarRealtimeTracker = new SidebarRealtimeTracker();
  private pickerRequestSeq: number = 0;
  private cachedTargetKey: string = '';
  private createdSessions: SessionSummary[] = [];
  private createdSessionsSource?: RemoteSourceSnapshot;

  aboutToAppear(): void {
    this.disposed = false;
    DataSourceProvider.getActiveDataSource().addWsListener(this.sidebarWsListener);
    if (this.focus.deviceHallOpen) {
      this.openSheet('device_hall');
    }
    this.cachedTargetKey = this.sidebarCacheKey();
    const fresh: boolean = this.hydrateSidebarCache();
    syncActiveDeviceFriendlyName(this.devices);
    if (fresh) {
      return;
    }
    // 自绘侧栏在抽屉打开时才挂载：首轮加载同样排进静默窗，别和开合动画抢帧。
    if (this.focus.drawerOpen) {
      this.drawerMotionAt = Date.now();
      this.pendingFullReload = true;
      this.pendingQuotaReload = true;
      this.scheduleReload();
      return;
    }
    void this.reloadAll();
    void this.loadQuota();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    DataSourceProvider.getActiveDataSource().removeWsListener(this.sidebarWsListener);
    if (this.searchTimer !== -1) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
    if (this.reloadTimer !== -1) {
      clearTimeout(this.reloadTimer);
      this.reloadTimer = -1;
    }
    this.searchSeq += 1;
    this.loadToken = this.loadToken + 1;
    this.quotaToken = this.quotaToken + 1;
    this.homeProbeSeq += 1;
    this.pickerRequestSeq += 1;
  }

  private sidebarCacheKey(): string {
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
    return devicesSidebarSourceTargetKey(source, this.focus.activeLocalOrigin);
  }

  // 持久化项目身份只绑定「账号/模式/区域 + 设备 + 主机 + 工作区」，不包含易变的 sourceRevision 或当前活动 SSH 主机。
  private workspaceScopeKey(): string {
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
    return composeWorkspaceScopeKey(
      source.mode,
      source.region,
      source.accountId,
      source.deviceId,
      this.focus.activeLocalOrigin
    );
  }

  private hydrateSidebarCache(): boolean {
    if (this.isSignedOut()) {
      return false;
    }
    const cache: DevicesSidebarCache = getDevicesSidebarCache();
    const key: string = this.sidebarCacheKey();
    const snapshot: DevicesSidebarSnapshot | undefined = cache.get(key);
    if (snapshot === undefined) {
      return false;
    }
    this.devices = snapshot.devices.slice();
    syncActiveDeviceFriendlyName(this.devices);
    this.sshHosts = snapshot.sshHosts.slice();
    this.workspaces = snapshot.workspaces.slice();
    this.setActiveSessions(this.mergeCreatedSessions(snapshot.activeSessions));
    this.archivedSessions = snapshot.archivedSessions.slice();
    this.activeHasMore = snapshot.activeHasMore;
    this.activeNextPageToken = snapshot.activeNextPageToken;
    this.activeLoadedPages = snapshot.activeLoadedPages !== undefined && snapshot.activeLoadedPages > 0
      ? Math.floor(snapshot.activeLoadedPages)
      : Math.max(1, Math.ceil(snapshot.activeSessions.length / SIDEBAR_SESSION_PAGE_SIZE));
    this.archivedHasMore = snapshot.archivedHasMore;
    this.archivedNextPageToken = snapshot.archivedNextPageToken;
    this.archivedLoadedPages = snapshot.archivedLoadedPages !== undefined && snapshot.archivedLoadedPages > 0
      ? Math.floor(snapshot.archivedLoadedPages)
      : Math.max(1, Math.ceil(snapshot.archivedSessions.length / SIDEBAR_SESSION_PAGE_SIZE));
    this.planLabel = snapshot.quota.planLabel;
    this.quotaStatusHint = snapshot.quota.quotaStatusHint;
    this.ratio5h = snapshot.quota.ratio5h;
    this.ratio7d = snapshot.quota.ratio7d;
    this.quotaUnavailable = snapshot.quota.quotaUnavailable;
    this.quotaLoading = false;
    this.filterTab = snapshot.filterTab;
    this.collapsedWorkspaceIds = snapshot.collapsedWorkspaceIds.slice();
    this.loading = false;
    this.refreshRows();
    return cache.isFresh(key, SIDEBAR_CACHE_FRESH_MS);
  }

  private saveSidebarCache(preserveTimestamp: boolean = false): void {
    if (this.disposed || this.isSignedOut()) {
      return;
    }
    const cache: DevicesSidebarCache = getDevicesSidebarCache();
    const key: string = this.sidebarCacheKey();
    const existing: DevicesSidebarSnapshot | undefined = preserveTimestamp ? cache.get(key) : undefined;
    cache.set(key, {
      devices: this.devices.slice(),
      sshHosts: this.sshHosts.slice(),
      workspaces: this.workspaces.slice(),
      activeSessions: this.activeSessions.slice(),
      archivedSessions: this.archivedSessions.slice(),
      activeHasMore: this.activeHasMore,
      activeNextPageToken: this.activeNextPageToken,
      activeLoadedPages: this.activeLoadedPages,
      archivedHasMore: this.archivedHasMore,
      archivedNextPageToken: this.archivedNextPageToken,
      archivedLoadedPages: this.archivedLoadedPages,
      quota: {
        planLabel: this.planLabel,
        quotaStatusHint: this.quotaStatusHint,
        ratio5h: this.ratio5h,
        ratio7d: this.ratio7d,
        quotaUnavailable: this.quotaUnavailable
      },
      filterTab: this.filterTab,
      collapsedWorkspaceIds: this.collapsedWorkspaceIds.slice(),
      cachedAtMs: existing !== undefined ? existing.cachedAtMs : Date.now()
    });
  }

  @Monitor('focus.lastScenarioEventSeq')
  onScenarioEvent(): void {
    if (this.monitorSuppressed) {
      return;
    }
    // 场景切换等于换数据源：旧 generation 作废，账号与目标维度的快照一起清空。
    getDevicesSidebarCache().clearAll();
    this.cachedTargetKey = '';
    this.loadToken = this.loadToken + 1;
    this.quotaToken = this.quotaToken + 1;
    this.devicesSeq = this.devicesSeq + 1;
    this.hostsSeq = this.hostsSeq + 1;
    this.workspacesSeq = this.workspacesSeq + 1;
    this.sessionsSeq = this.sessionsSeq + 1;
    this.resetTargetScopedState(true);
    this.pendingQuotaReload = true;
    this.requestFullReload();
  }

  @Monitor('focus.lastSessionMutationSeq')
  onSessionMutation(): void {
    if (this.monitorSuppressed) {
      return;
    }
    this.pendingSessionsReload = true;
    this.scheduleReload();
  }

  private onRealtimeWsFrame(frame: WsServerFrame, sourceHostId?: string): void {
    if (this.disposed || this.isSignedOut() || !this.canQueryTarget()) {
      return;
    }
    const channelHostId: string = (sourceHostId ?? '').trim();
    if (frame.type === 'agent') {
      const agentFrame: WsAgentFrame = frame;
      if (agentFrame.agentId !== 'main' || agentFrame.status === undefined) {
        return;
      }
      const nextActivity: SessionActivity = agentFrame.status === 'running' ? 'turn' : 'idle';
      const nextPending: PendingInteractionKind | undefined = agentFrame.status === 'running' ? undefined : 'none';
      this.realtimeTracker.recordActivityPatch(
        agentFrame.sessionId,
        channelHostId,
        agentFrame.eventCreatedAt,
        nextActivity,
        nextPending,
        undefined,
        true
      );
      const changed: boolean = applyRealtimeSessionActivityPatch(
        this.activeSessions,
        agentFrame.sessionId,
        nextActivity,
        nextPending,
        undefined,
        channelHostId
      );
      if (changed) {
        this.setActiveSessions(this.activeSessions);
        this.refreshRows();
        this.saveSidebarCache();
      }
      return;
    }
    if (frame.type === 'turn.started' || frame.type === 'turn.ended') {
      const turnFrame: WsTurnFrame = frame;
      if (turnFrame.agentId !== 'main' || turnFrame.turn.kind !== 'agent') {
        return;
      }
      if (turnFrame.type === 'turn.started' && turnFrame.turn.status !== 'running') {
        return;
      }
      const nextActivity: SessionActivity = turnFrame.type === 'turn.started' ? 'turn' : 'idle';
      const nextPending: PendingInteractionKind | undefined = turnFrame.type === 'turn.started' ? undefined : 'none';
      const nextOutcome: TurnOutcome | undefined = turnFrame.type === 'turn.ended' ? turnFrame.turn.outcome : undefined;
      this.realtimeTracker.recordActivityPatch(
        turnFrame.sessionId,
        channelHostId,
        turnFrame.eventCreatedAt,
        nextActivity,
        nextPending,
        nextOutcome,
        true
      );
      const changed: boolean = applyRealtimeSessionActivityPatch(
        this.activeSessions,
        turnFrame.sessionId,
        nextActivity,
        nextPending,
        nextOutcome,
        channelHostId
      );
      if (changed) {
        this.setActiveSessions(this.activeSessions);
        this.refreshRows();
        this.saveSidebarCache();
      }
      return;
    }
    if (frame.type === 'interaction') {
      const interactionFrame: WsInteractionFrame = frame;
      if (interactionFrame.interaction.kind !== 'approval' && interactionFrame.interaction.kind !== 'question') {
        return;
      }
      const pendingKind: PendingInteractionKind = interactionFrame.interaction.status === 'pending'
        ? interactionFrame.interaction.kind
        : 'none';
      this.realtimeTracker.recordActivityPatch(
        interactionFrame.sessionId,
        channelHostId,
        interactionFrame.eventCreatedAt,
        undefined,
        pendingKind,
        undefined,
        true
      );
      if (applyRealtimeSessionActivityPatch(
        this.activeSessions,
        interactionFrame.sessionId,
        undefined,
        pendingKind,
        undefined,
        channelHostId
      )) {
        this.setActiveSessions(this.activeSessions);
        this.refreshRows();
        this.saveSidebarCache();
      }
      return;
    }
    if (frame.type !== 'session') {
      return;
    }
    const ev: WsSessionGlobalEvent = frame;
    const incoming: SessionSummary = ev.session;
    if (incoming.id.trim().length === 0) {
      return;
    }
    const effectiveHostId: string | undefined = resolveSessionEventHostId(incoming.hostId, sourceHostId);
    if (effectiveHostId === undefined) {
      return;
    }
    const options: RealtimeSessionChangeOptions = {
      updateKind: ev.updateKind,
      titleChanged: ev.titleChanged,
      lastPromptChanged: ev.lastPromptChanged,
      eventCreatedAt: ev.eventCreatedAt,
      sourceHostId: sourceHostId
    };
    this.realtimeTracker.recordSessionEvent(ev.change, incoming, options);
    const removesActive: boolean = ev.change === 'archived' || ev.change === 'deleted' ||
      (ev.change === 'updated' && ev.updateKind === undefined && incoming.archived);
    if (removesActive) {
      this.createdSessions = this.createdSessions.filter((created: SessionSummary): boolean =>
        !matchesSessionIdentity(created, incoming.id, effectiveHostId));
    }
    const archivedReady: boolean = this.archivedLoadedToken >= 0;
    const updated: RealtimeSessionListsResult = applyRealtimeSessionChange(
      this.activeSessions,
      this.archivedSessions,
      ev.change,
      incoming,
      archivedReady,
      options
    );
    if (!updated.changed) {
      return;
    }
    this.setActiveSessions(updated.active);
    this.archivedSessions = updated.archived;
    const matchesFocused: boolean = this.focus.activeSessionId === incoming.id &&
      this.focus.activeHostId.trim() === effectiveHostId;
    if (removesActive && matchesFocused) {
      this.moveFocusOffArchivedSession(incoming.id, effectiveHostId);
    } else if (matchesFocused) {
      const shouldSyncTitle: boolean = ev.updateKind === 'meta'
        ? (ev.titleChanged === true || (ev.titleChanged === undefined && incoming.title.trim().length > 0))
        : (ev.updateKind !== 'work' && incoming.title.trim().length > 0);
      if (shouldSyncTitle) {
        this.focus.activeSessionTitle = incoming.title;
      }
    }
    this.refreshRows();
    this.saveSidebarCache();
  }

  @Monitor('focus.lastWorkspaceMutationSeq', 'focus.lastHostMutationSeq')
  onCatalogMutation(monitor: IMonitor): void {
    if (this.monitorSuppressed) {
      return;
    }
    if (monitor.dirty.includes('focus.lastWorkspaceMutationSeq')) {
      this.pendingWorkspacesReload = true;
    }
    if (monitor.dirty.includes('focus.lastHostMutationSeq')) {
      this.pendingHostsReload = true;
    }
    this.scheduleReload();
  }

  @Monitor('focus.activeDeviceId', 'focus.activeHostId')
  onActiveTargetChanged(): void {
    const nextKey: string = this.sidebarCacheKey();
    if (nextKey === this.cachedTargetKey && !this.loading) {
      return;
    }
    this.cachedTargetKey = nextKey;
    this.loadToken = this.loadToken + 1;
    this.workspacesSeq = this.workspacesSeq + 1;
    this.sessionsSeq = this.sessionsSeq + 1;
    this.pendingQuotaReload = true;
    const fresh: boolean = this.hydrateSidebarCache();
    syncActiveDeviceFriendlyName(this.devices);
    if (fresh) {
      return;
    }
    if (getDevicesSidebarCache().get(nextKey) === undefined) {
      this.resetTargetScopedState(false);
    }
    this.requestFullReload();
  }

  @Monitor('focus.remoteAccessState')
  onAccessStateChanged(): void {
    getDevicesSidebarCache().clearAll();
    this.cachedTargetKey = '';
    this.loadToken = this.loadToken + 1;
    this.quotaToken = this.quotaToken + 1;
    this.workspacesSeq = this.workspacesSeq + 1;
    this.sessionsSeq = this.sessionsSeq + 1;
    this.resetTargetScopedState(true);
    this.pendingQuotaReload = true;
    this.requestFullReload();
  }

  @Monitor('focus.drawerOpen', 'focus.appInForeground', 'focus.connectionHealth')
  onVisibilityOrHealthChanged(monitor: IMonitor): void {
    if (monitor.dirty.includes('focus.drawerOpen')) {
      this.drawerMotionAt = Date.now();
    }
    const canRefresh: boolean = !this.disposed && !this.isSignedOut() && this.canQueryTarget();
    const shouldReloadSessions: boolean =
      (monitor.dirty.includes('focus.drawerOpen') && this.focus.drawerOpen) ||
      (monitor.dirty.includes('focus.appInForeground') && this.focus.appInForeground) ||
      (monitor.dirty.includes('focus.connectionHealth') && this.focus.connectionHealth === ConnectionHealthState.ONLINE);
    if (shouldReloadSessions && canRefresh) {
      this.pendingSessionsReload = true;
      this.scheduleReload();
      return;
    }
    if (monitor.dirty.includes('focus.drawerOpen') && this.reloadTimer !== -1) {
      this.scheduleReload();
    }
  }

  @Monitor(
    'prefs.pinnedSessionIds',
    'prefs.pinnedWorkspaceIds',
    'prefs.customWorkspaceOrder',
    'prefs.completedGroupMode',
    'prefs.expandedCompletedWorkspaceKeys'
  )
  onPinnedChanged(): void {
    this.refreshRows();
  }

  @Monitor('focus.deviceHallOpen')
  onDeviceHallFlagChanged(): void {
    if (this.focus.deviceHallOpen && (!this.sheetOpen || this.sheetSlot !== 'device_hall')) {
      this.openSheet('device_hall');
      return;
    }
    if (!this.focus.deviceHallOpen && this.sheetOpen && this.sheetSlot === 'device_hall') {
      this.closeActiveSheet();
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private dataSource(): IRemoteDataSource {
    return DataSourceProvider.getActiveDataSource();
  }

  private isLocalDirect(): boolean {
    return !this.focus.isDemoMode &&
      (this.focus.activeDataSourceMode === 'live_local' || this.dataSource().getMode() === 'live_local');
  }

  private isSignedOut(): boolean {
    return !this.isLocalDirect() && this.focus.remoteAccessState === 'signed_out';
  }

  private hasLiveTarget(): boolean {
    return this.focus.remoteAccessState === 'target_selected';
  }

  // 示例演示电脑同样要拉取会话与工作区；只有「真实远程但未选电脑」才跳过业务请求。
  private canQueryTarget(): boolean {
    return this.focus.isDemoMode || this.focus.remoteAccessState === 'demo' || this.hasLiveTarget();
  }

  // 目标/账号/数据源变化时把目标维度快照清空并回到加载态；同一目标只是休眠（504）时不会走这里，
  // 那种情况下原先的「保留缓存 + 顶部横幅说明」仍然成立。
  private resetTargetScopedState(clearAccountScoped: boolean): void {
    this.workspaces = [];
    this.sshHosts = [];
    this.fallbackHomeCwd = '';
    this.fallbackRecentRoots = [];
    this.homeProbeSeq = this.homeProbeSeq + 1;
    this.discardCreatedSessionsIfStale();
    this.setActiveSessions(this.createdSessions.slice());
    this.archivedSessions = [];
    this.activeHasMore = false;
    this.activeNextPageToken = '';
    this.activeLoadedPages = 1;
    this.activeLoadingMore = false;
    this.activeLoadMoreError = '';
    this.activeLoadMoreEmptyHint = false;
    this.activeLoadMoreSeq += 1;
    this.archivedHasMore = false;
    this.archivedNextPageToken = '';
    this.archivedLoadedPages = 1;
    this.archivedLoadingMore = false;
    this.archivedLoadMoreError = '';
    this.archivedLoadMoreEmptyHint = false;
    this.archivedLoadMoreSeq += 1;
    this.remoteMatchIds = undefined;
    this.searchScopeNote = '';
    this.searchSeq = this.searchSeq + 1;
    this.archivedToken = -1;
    this.archivedLoadedToken = -1;
    this.archivedSeq = this.archivedSeq + 1;
    this.realtimeTracker.clear();
    this.archivedLoading = false;
    this.loading = true;
    if (clearAccountScoped) {
      this.devices = [];
    }
    this.refreshRows();
  }

  private requestFullReload(): void {
    this.pendingFullReload = true;
    this.pendingSessionsReload = false;
    this.pendingHostsReload = false;
    this.pendingWorkspacesReload = false;
    this.scheduleReload();
  }

  private scheduleReload(): void {
    if (this.disposed) {
      return;
    }
    if (this.reloadTimer !== -1) {
      clearTimeout(this.reloadTimer);
      this.reloadTimer = -1;
    }
    this.reloadTimer = setTimeout(() => {
      this.reloadTimer = -1;
      void this.runScheduledReload();
    }, this.reloadDelayMs());
  }

  private reloadDelayMs(): number {
    const sinceDrawer: number = Date.now() - this.drawerMotionAt;
    const drawerSettle: number = DRAWER_SETTLE_MS - sinceDrawer;
    return drawerSettle > RELOAD_COALESCE_MS ? drawerSettle : RELOAD_COALESCE_MS;
  }

  private async runScheduledReload(): Promise<void> {
    const full: boolean = this.pendingFullReload;
    const sessionsOnly: boolean = this.pendingSessionsReload;
    const hosts: boolean = this.pendingHostsReload;
    const workspaces: boolean = this.pendingWorkspacesReload;
    const withQuota: boolean = this.pendingQuotaReload;
    this.pendingFullReload = false;
    this.pendingSessionsReload = false;
    this.pendingHostsReload = false;
    this.pendingWorkspacesReload = false;
    this.pendingQuotaReload = false;

    // 同一轮次里的独立请求全部并发启动：既不再互相排队，也不会让后一条请求落进抽屉动画窗。
    const tasks: Promise<void>[] = [];
    if (full) {
      tasks.push(this.reloadAll());
    } else {
      if (sessionsOnly) {
        tasks.push(this.reloadSessionsOnly());
      }
      if (workspaces) {
        tasks.push(this.reloadWorkspacesOnly());
      }
      if (hosts) {
        tasks.push(this.reloadHostsOnly());
      }
    }
    if (withQuota) {
      tasks.push(this.loadQuota());
    }
    if (tasks.length > 0) {
      await Promise.all(tasks);
    }
  }

  private async reloadSessionsOnly(): Promise<void> {
    if (this.disposed || this.isSignedOut() || !this.canQueryTarget()) {
      return;
    }
    const token: number = this.loadToken;
    const fetched: SidebarSessionRefreshResult | undefined = await this.fetchActiveSessions(token);
    if (this.disposed || token !== this.loadToken) {
      return;
    }
    if (fetched !== undefined) {
      this.applyActiveRefresh(fetched);
      this.refreshRows();
      this.saveSidebarCache();
    }
    if (this.filterTab === 'done') {
      void this.loadArchivedSessions(token);
    }
  }

  private applyActiveRefresh(fetched: SidebarSessionRefreshResult): void {
    this.activeLoadMoreSeq += 1;
    this.activeLoadingMore = false;
    this.activeLoadMoreError = '';
    this.activeLoadMoreEmptyHint = false;
    this.activeHasMore = fetched.hasMore;
    this.activeNextPageToken = fetched.nextPageToken;
    this.activeLoadedPages = Math.max(1, fetched.loadedPages);
    this.setActiveSessions(this.mergeCreatedSessions(fetched.items));
  }

  private async reloadAll(): Promise<void> {
    if (this.disposed) {
      return;
    }
    this.loadToken = this.loadToken + 1;
    const token: number = this.loadToken;

    if (this.isSignedOut()) {
      this.devices = [];
      this.sshHosts = [];
      this.workspaces = [];
      this.setActiveSessions([]);
      this.archivedSessions = [];
      this.activeHasMore = false;
      this.activeNextPageToken = '';
      this.activeLoadedPages = 1;
      this.activeLoadingMore = false;
      this.activeLoadMoreError = '';
      this.activeLoadMoreEmptyHint = false;
      this.archivedHasMore = false;
      this.archivedNextPageToken = '';
      this.archivedLoadedPages = 1;
      this.archivedLoadingMore = false;
      this.archivedLoadMoreError = '';
      this.archivedLoadMoreEmptyHint = false;
      this.archivedToken = -1;
      this.archivedLoadedToken = -1;
      this.archivedLoading = false;
      this.realtimeTracker.clear();
      this.loading = false;
      this.refreshRows();
      return;
    }

    // 设备、SSH 主机、工作区与进行中会话并发发起；工作区与会话先落定即立刻刷新列表，不等慢速 SSH/设备查询。
    const devicesTask: Promise<RcDevice[] | undefined> = this.fetchDevices();
    const hostsTask: Promise<SshHostItem[] | undefined> = this.fetchSshHosts();
    const workspacesTask: Promise<WorkspaceItem[] | undefined> = this.fetchWorkspaces();
    const sessionsTask: Promise<SidebarSessionRefreshResult | undefined> = this.fetchActiveSessions(token);

    const workspaces: WorkspaceItem[] | undefined = await workspacesTask;
    const sessionsPage: SidebarSessionRefreshResult | undefined = await sessionsTask;
    if (this.disposed || token !== this.loadToken) {
      return;
    }
    if (workspaces !== undefined) {
      this.workspaces = workspaces;
    }
    if (sessionsPage !== undefined) {
      this.applyActiveRefresh(sessionsPage);
    }
    this.loading = false;
    this.refreshRows();
    this.saveSidebarCache();
    if (this.workspaces.length === 0 && this.canQueryTarget() && this.fallbackHomeCwd.length === 0) {
      this.probeLocalHostHome();
    }
    if (this.filterTab === 'done' && this.canQueryTarget()
      && this.archivedLoadedToken !== token && this.archivedToken !== token) {
      void this.loadArchivedSessions(token);
    }

    const devices: RcDevice[] | undefined = await devicesTask;
    const hosts: SshHostItem[] | undefined = await hostsTask;
    if (this.disposed || token !== this.loadToken) {
      return;
    }
    if (devices !== undefined) {
      this.devices = devices;
      syncActiveDeviceFriendlyName(this.devices);
    }
    if (hosts !== undefined) {
      this.sshHosts = hosts;
    }
    this.saveSidebarCache();
  }

  private async reloadHostsOnly(): Promise<void> {
    if (this.disposed || this.isSignedOut()) {
      return;
    }
    const token: number = this.loadToken;
    const hosts: SshHostItem[] | undefined = await this.fetchSshHosts();
    if (hosts === undefined || this.disposed || token !== this.loadToken) {
      return;
    }
    this.sshHosts = hosts;
    this.saveSidebarCache();
  }

  private async reloadWorkspacesOnly(): Promise<void> {
    if (this.disposed || this.isSignedOut() || !this.canQueryTarget()) {
      return;
    }
    const token: number = this.loadToken;
    const workspaces: WorkspaceItem[] | undefined = await this.fetchWorkspaces();
    if (workspaces === undefined || this.disposed || token !== this.loadToken) {
      return;
    }
    this.workspaces = workspaces;
    this.refreshRows();
    this.saveSidebarCache();
  }

  private async fetchDevices(): Promise<RcDevice[] | undefined> {
    const seq: number = this.devicesSeq + 1;
    this.devicesSeq = seq;
    const ds: IRemoteDataSource = this.dataSource();
    if (ds.getMode() === 'live_local') {
      return [];
    }
    try {
      const response: DeviceListResponse = await ds.listDevices();
      if (seq !== this.devicesSeq) {
        return undefined;
      }
      return response.devices;
    } catch (_err) {
      // 504 期间保留缓存设备行，由顶部横幅统一说明。
      return undefined;
    }
  }

  private async fetchSshHosts(): Promise<SshHostItem[] | undefined> {
    const seq: number = this.hostsSeq + 1;
    this.hostsSeq = seq;
    try {
      const hosts: SshHostItem[] = await this.dataSource().listSshHosts();
      if (seq !== this.hostsSeq) {
        return undefined;
      }
      return hosts;
    } catch (_err) {
      // 读取失败时保留上一次 SSH 主机列表。
      return undefined;
    }
  }

  private async fetchWorkspaces(): Promise<WorkspaceItem[] | undefined> {
    const seq: number = this.workspacesSeq + 1;
    this.workspacesSeq = seq;
    if (!this.canQueryTarget()) {
      return [];
    }
    try {
      const workspaces: WorkspaceItem[] = await this.dataSource().listWorkspaces(true);
      if (seq !== this.workspacesSeq) {
        return undefined;
      }
      return workspaces;
    } catch (_err) {
      // 工作区名称回退到会话 cwd。
      return undefined;
    }
  }

  private async fetchActiveSessions(token: number): Promise<SidebarSessionRefreshResult | undefined> {
    const seq: number = this.sessionsSeq + 1;
    this.sessionsSeq = seq;
    const startRealtimeSeq: number = this.realtimeTracker.getSeq();
    if (!this.canQueryTarget()) {
      return {
        items: [],
        hasMore: false,
        nextPageToken: '',
        loadedPages: 1,
        preservedTailOnPartialFailure: false
      };
    }
    const ds: IRemoteDataSource = this.dataSource();
    const query: SessionListQuery = sessionListQuery('active');
    try {
      return await refreshSessionPagesToDepth(
        (): number => Math.max(1, this.activeLoadedPages),
        this.activeSessions,
        this.activeHasMore,
        this.activeNextPageToken,
        {
          fetchFirstPage: (): Promise<SessionListResponse> => ds.listSessions(query),
          fetchNextPage: (pageToken: string): Promise<SessionListResponse> => ds.loadMoreSessions(query, pageToken),
          reconcilePage: (items: SessionSummary[]): SessionSummary[] =>
            this.realtimeTracker.reconcileActive(items, startRealtimeSeq),
          isCancelled: (): boolean => this.disposed || token !== this.loadToken || seq !== this.sessionsSeq
        },
        (item: SessionSummary): boolean => this.realtimeTracker.isFilteredOutForTab(item, 'active', startRealtimeSeq),
        (item: SessionSummary): boolean => this.realtimeTracker.hasRealtimeStamp(item)
      );
    } catch (_err) {
      // 保留缓存会话；504 时顶部横幅解释列表为何是旧的。
      return undefined;
    }
  }

  private async loadMoreActiveSessions(): Promise<void> {
    if (this.disposed || !this.canQueryTarget() || this.activeLoadingMore ||
      !this.activeHasMore || this.activeNextPageToken.length === 0) {
      return;
    }
    const token: number = this.loadToken;
    const seq: number = this.sessionsSeq;
    const moreSeq: number = this.activeLoadMoreSeq + 1;
    this.activeLoadMoreSeq = moreSeq;
    const startRealtimeSeq: number = this.realtimeTracker.getSeq();
    const pageToken: string = this.activeNextPageToken;
    const prevRowCount: number = this.rows.length;
    this.activeLoadingMore = true;
    this.activeLoadMoreError = '';
    this.activeLoadMoreEmptyHint = false;
    try {
      const response: SessionListResponse = await this.dataSource().loadMoreSessions(
        sessionListQuery('active'),
        pageToken
      );
      if (this.disposed || token !== this.loadToken || seq !== this.sessionsSeq ||
        moreSeq !== this.activeLoadMoreSeq || !this.canQueryTarget()) {
        return;
      }
      const reconciled: SessionSummary[] = this.realtimeTracker.reconcileActive(response.items, startRealtimeSeq);
      const appended: SidebarPageAppendResult = applySessionPageAppend(
        this.activeSessions,
        reconciled,
        response.hasMore,
        response.nextPageToken
      );
      this.activeHasMore = appended.hasMore;
      this.activeNextPageToken = appended.nextPageToken;
      this.activeLoadedPages = Math.max(1, this.activeLoadedPages) + 1;
      this.setActiveSessions(this.mergeCreatedSessions(appended.sessions));
      this.refreshRows();
      if (appended.hasMore && (appended.addedCount === 0 || this.rows.length === prevRowCount)) {
        this.activeLoadMoreEmptyHint = true;
      }
      this.saveSidebarCache();
    } catch (_err) {
      if (token === this.loadToken && seq === this.sessionsSeq && moreSeq === this.activeLoadMoreSeq) {
        this.activeLoadMoreError = '加载更多失败，请重试';
      }
    } finally {
      if (token === this.loadToken && moreSeq === this.activeLoadMoreSeq) {
        this.activeLoadingMore = false;
      }
    }
  }

  private async loadArchivedSessions(token: number): Promise<void> {
    if (this.disposed || !this.canQueryTarget()) {
      // 没有有效目标就不发请求，也不能留下「正在同步会话…」。
      if (token === this.loadToken) {
        this.archivedLoading = false;
      }
      return;
    }
    const seq: number = this.archivedSeq + 1;
    this.archivedSeq = seq;
    this.archivedLoadMoreSeq += 1;
    const startRealtimeSeq: number = this.realtimeTracker.getSeq();
    this.archivedToken = token;
    this.archivedLoading = true;
    this.archivedLoadingMore = false;
    this.archivedLoadMoreError = '';
    this.archivedLoadMoreEmptyHint = false;
    const ds: IRemoteDataSource = this.dataSource();
    const query: SessionListQuery = sessionListQuery('done');
    try {
      const refreshed: SidebarSessionRefreshResult | undefined = await refreshSessionPagesToDepth(
        (): number => Math.max(1, this.archivedLoadedPages),
        this.archivedSessions,
        this.archivedHasMore,
        this.archivedNextPageToken,
        {
          fetchFirstPage: (): Promise<SessionListResponse> => ds.listSessions(query),
          fetchNextPage: (pageToken: string): Promise<SessionListResponse> => ds.loadMoreSessions(query, pageToken),
          reconcilePage: (items: SessionSummary[]): SessionSummary[] =>
            this.realtimeTracker.reconcileArchived(items, startRealtimeSeq),
          isCancelled: (): boolean => token !== this.loadToken || seq !== this.archivedSeq || this.disposed
        },
        (item: SessionSummary): boolean => this.realtimeTracker.isFilteredOutForTab(item, 'done', startRealtimeSeq),
        (item: SessionSummary): boolean => this.realtimeTracker.hasRealtimeStamp(item)
      );
      if (refreshed === undefined || token !== this.loadToken || seq !== this.archivedSeq || this.disposed) {
        return;
      }
      this.archivedSessions = refreshed.items;
      this.archivedHasMore = refreshed.hasMore;
      this.archivedNextPageToken = refreshed.nextPageToken;
      this.archivedLoadedPages = Math.max(1, refreshed.loadedPages);
      this.archivedLoadedToken = token;
      if (this.filterTab === 'done') {
        this.refreshRows();
      }
      this.saveSidebarCache();
    } catch (_err) {
      // 失败退回未发起状态，重切页签或下一次事件可以重试；已加载的数据不受影响。
      if (token === this.loadToken && seq === this.archivedSeq) {
        this.archivedToken = -1;
      }
    } finally {
      // 只有当前 generation 与最新归档序列号才能清标志，避免旧请求抹掉新一轮 loading。
      if (token === this.loadToken && seq === this.archivedSeq) {
        this.archivedLoading = false;
      }
    }
  }

  private async loadMoreArchivedSessions(): Promise<void> {
    if (this.disposed || !this.canQueryTarget() || this.archivedLoadingMore ||
      !this.archivedHasMore || this.archivedNextPageToken.length === 0) {
      return;
    }
    const token: number = this.loadToken;
    const seq: number = this.archivedSeq;
    const moreSeq: number = this.archivedLoadMoreSeq + 1;
    this.archivedLoadMoreSeq = moreSeq;
    const startRealtimeSeq: number = this.realtimeTracker.getSeq();
    const pageToken: string = this.archivedNextPageToken;
    const prevRowCount: number = this.visibleSessionRowCount();
    this.archivedLoadingMore = true;
    this.archivedLoadMoreError = '';
    this.archivedLoadMoreEmptyHint = false;
    try {
      const response: SessionListResponse = await this.dataSource().loadMoreSessions(
        sessionListQuery('done'),
        pageToken
      );
      if (this.disposed || token !== this.loadToken || seq !== this.archivedSeq ||
        moreSeq !== this.archivedLoadMoreSeq || !this.canQueryTarget()) {
        return;
      }
      const reconciled: SessionSummary[] = this.realtimeTracker.reconcileArchived(response.items, startRealtimeSeq);
      const appended: SidebarPageAppendResult = applySessionPageAppend(
        this.archivedSessions,
        reconciled,
        response.hasMore,
        response.nextPageToken
      );
      this.archivedHasMore = appended.hasMore;
      this.archivedNextPageToken = appended.nextPageToken;
      this.archivedLoadedPages = Math.max(1, this.archivedLoadedPages) + 1;
      this.archivedSessions = appended.sessions;
      if (this.filterTab === 'done') {
        this.refreshRows();
        if (appended.hasMore && (appended.addedCount === 0 || this.visibleSessionRowCount() === prevRowCount)) {
          this.archivedLoadMoreEmptyHint = true;
        }
      }
      this.saveSidebarCache();
    } catch (_err) {
      if (token === this.loadToken && seq === this.archivedSeq && moreSeq === this.archivedLoadMoreSeq) {
        this.archivedLoadMoreError = '加载更多失败，请重试';
      }
    } finally {
      if (token === this.loadToken && moreSeq === this.archivedLoadMoreSeq) {
        this.archivedLoadingMore = false;
      }
    }
  }

  private currentTabHasMore(): boolean {
    return this.filterTab === 'done' ? this.archivedHasMore : this.activeHasMore;
  }

  private currentTabLoadingMore(): boolean {
    return this.filterTab === 'done' ? this.archivedLoadingMore : this.activeLoadingMore;
  }

  private currentTabLoadMoreError(): string {
    return this.filterTab === 'done' ? this.archivedLoadMoreError : this.activeLoadMoreError;
  }

  private currentTabLoadMoreEmptyHint(): boolean {
    return this.filterTab === 'done' ? this.archivedLoadMoreEmptyHint : this.activeLoadMoreEmptyHint;
  }

  private loadMoreCurrentTab(): void {
    if (this.filterTab === 'done') {
      void this.loadMoreArchivedSessions();
      return;
    }
    void this.loadMoreActiveSessions();
  }

  private async loadQuota(): Promise<void> {
    if (this.disposed) {
      return;
    }
    this.quotaToken = this.quotaToken + 1;
    const token: number = this.quotaToken;
    const demoMode: boolean = this.focus.isDemoMode || this.focus.remoteAccessState === 'demo';
    if (this.isSignedOut() && !demoMode) {
      this.planLabel = '';
      this.quotaStatusHint = '登录后查看套餐额度';
      this.quotaLoading = false;
      this.quotaUnavailable = true;
      this.ratio5h = 0;
      this.ratio7d = 0;
      return;
    }
    if (!demoMode && !this.hasLiveTarget()) {
      this.planLabel = '';
      this.quotaStatusHint = '选择电脑后读取额度';
      this.quotaLoading = false;
      this.quotaUnavailable = true;
      this.ratio5h = 0;
      this.ratio7d = 0;
      return;
    }
    this.quotaLoading = true;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
    const ds: IRemoteDataSource = source.source;
    let usageOk: boolean = false;
    let usageRatio5h: number = 0;
    let usageRatio7d: number = 0;

    try {
      const usage: OAuthUsageResult = await ds.getOAuthUsage(undefined, '');
      if (this.disposed || token !== this.quotaToken || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      if (usage.kind === 'ok' && usage.quota !== undefined) {
        const window5h: UsageWindowMetric | undefined = usage.quota.usages.limit5h;
        const window7d: UsageWindowMetric | undefined = usage.quota.usages.limit7d;
        usageRatio5h = window5h !== undefined ? window5h.usedRatio : 0;
        usageRatio7d = window7d !== undefined ? window7d.usedRatio : 0;
        usageOk = true;
      }
    } catch (_err) {
      if (this.disposed || token !== this.quotaToken || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      usageOk = false;
    }

    let level: string = '';
    try {
      const info: OAuthUserInfoResult = await ds.getOAuthUserInfo(undefined, '');
      if (this.disposed || token !== this.quotaToken || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      if (info.kind === 'ok' && info.userInfo !== undefined) {
        level = info.userInfo.userLevelName;
      }
    } catch (_err) {
      // 套餐等级读取失败时保持空徽标，绝不回填 Pro 一类的假值。
    }

    if (this.disposed || token !== this.quotaToken || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }
    const localDirect: boolean = !demoMode && (source.mode === 'live_local' || this.isLocalDirect());
    this.ratio5h = usageOk ? usageRatio5h : 0;
    this.ratio7d = usageOk ? usageRatio7d : 0;
    this.planLabel = level.length > 0 ? level : (demoMode ? '演示' : (localDirect && usageOk ? '本机直连' : ''));
    this.quotaStatusHint = demoMode ? '示例演示额度' : (localDirect ? '本机直连 · 套餐额度' : '套餐额度');
    this.quotaLoading = false;
    this.quotaUnavailable = !usageOk;
    this.saveSidebarCache();
  }

  private discardCreatedSessionsIfStale(): void {
    const source: RemoteSourceSnapshot | undefined = this.createdSessionsSource;
    if (source !== undefined && !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      this.createdSessions = [];
      this.createdSessionsSource = undefined;
    }
  }

  private mergeCreatedSessions(sessions: SessionSummary[]): SessionSummary[] {
    this.discardCreatedSessionsIfStale();
    const visible: SessionSummary[] = sessions.slice();
    const currentSeq: number = this.realtimeTracker.getSeq();
    this.createdSessions = this.createdSessions.filter((created: SessionSummary): boolean => {
      if (this.realtimeTracker.isFilteredOutForTab(created, 'active', currentSeq)) {
        return false;
      }
      const current: SessionSummary | undefined = sessions.find((candidate: SessionSummary): boolean =>
        matchesSessionIdentity(candidate, created.id, created.hostId));
      if (current === undefined) {
        visible.unshift(created);
        return true;
      }
      if (current.title.trim().length > 0) {
        return false;
      }
      current.title = created.title;
      return true;
    });
    return visible;
  }

  private setActiveSessions(sessions: SessionSummary[]): void {
    this.activeSessions = sessions;
    if (this.focus.isDemoMode || this.focus.remoteAccessState === 'demo') {
      this.focus.hasRunningSession = sessions.some(isSessionRunning);
    }
  }

  private isCompletedTimeMode(): boolean {
    return this.filterTab === 'done' && this.prefs.completedGroupMode === 'time';
  }

  private isCurrentListEmpty(): boolean {
    return this.isCompletedTimeMode() ? this.completedTimeGroups.length === 0 : this.rows.length === 0;
  }

  private visibleSessionRowCount(): number {
    if (this.isCompletedTimeMode()) {
      let count: number = 0;
      for (let i: number = 0; i < this.completedTimeGroups.length; i++) {
        count += this.completedTimeGroups[i].rows.length;
      }
      return count;
    }
    return this.rows.length;
  }

  private refreshRows(): void {
    const remoteIds: string[] | undefined = this.remoteMatchIds;
    const query: string = remoteIds !== undefined ? '' : this.appliedQuery;
    const scopeKey: string = this.workspaceScopeKey();
    if (this.filterTab === 'done') {
      if (this.prefs.completedGroupMode === 'time') {
        const nextBuckets: CompletedTimeBucketGroup[] = buildCompletedTimeBucketGroups(
          this.archivedSessions,
          this.prefs.pinnedSessionIds,
          this.workspaces,
          query,
          remoteIds
        );
        this.completedTimeGroups = mergeCompletedTimeBucketGroups(this.completedTimeGroups, nextBuckets);
        this.rows = [];
        return;
      }
      this.completedTimeGroups = [];
      const completedGroups: ProjectSessionGroup[] = buildCompletedProjectGroups(
        this.workspaces,
        this.archivedSessions,
        scopeKey
      );
      this.rows = mergeSidebarRows(this.rows, buildCompletedProjectSidebarRows(
        completedGroups,
        this.prefs.pinnedSessionIds,
        this.workspaces,
        this.prefs.expandedCompletedWorkspaceKeys,
        query,
        remoteIds
      ));
      return;
    }
    this.completedTimeGroups = [];
    const previous: Map<string, ProjectSessionGroup> = new Map<string, ProjectSessionGroup>();
    this.projectGroups.forEach((group: ProjectSessionGroup): void => {
      previous.set(group.identityKey, group);
    });
    this.projectGroups = buildProjectGroups(
      this.workspaces,
      this.activeSessions,
      this.prefs.pinnedWorkspaceIds,
      this.prefs.customWorkspaceOrder,
      scopeKey
    ).map((group: ProjectSessionGroup): ProjectSessionGroup => {
      const existing: ProjectSessionGroup | undefined = previous.get(group.identityKey);
      if (existing === undefined) {
        return group;
      }
      existing.workspaceId = group.workspaceId;
      existing.name = group.name;
      existing.hostId = group.hostId;
      existing.runningCount = group.runningCount;
      existing.pinned = group.pinned;
      existing.sessions = group.sessions;
      existing.tier = group.tier;
      existing.priority = group.priority;
      existing.latestUpdatedAt = group.latestUpdatedAt;
      return existing;
    });
    this.rows = mergeSidebarRows(this.rows, buildProjectSidebarRows(
      this.projectGroups,
      this.prefs.pinnedSessionIds,
      this.workspaces,
      this.collapsedWorkspaceIds,
      query,
      remoteIds
    ));
  }

  private canMoveProject(identityKey: string, distance: number): boolean {
    const index: number = this.projectGroups.findIndex((group: ProjectSessionGroup) =>
      group.identityKey === identityKey || group.workspaceId === identityKey
    );
    return canMoveWorkspace(this.projectGroups, index, distance);
  }

  private moveProject(identityKey: string, distance: number): void {
    const next: string[] = moveWorkspaceInOrder(
      this.projectGroups,
      this.prefs.customWorkspaceOrder,
      identityKey,
      distance
    );
    if (next !== this.prefs.customWorkspaceOrder) {
      this.prefs.setCustomWorkspaceOrder(next);
      this.refreshRows();
    }
  }

  private reorderProjectByIdentity(
    movedIdentityKey: string,
    precedingIdentityKeys: string[],
    followingIdentityKeys: string[]
  ): void {
    const next: string[] = reorderWorkspaceByIdentity(
      this.projectGroups,
      this.prefs.customWorkspaceOrder,
      movedIdentityKey,
      precedingIdentityKeys,
      followingIdentityKeys
    );
    if (next !== this.prefs.customWorkspaceOrder) {
      this.prefs.setCustomWorkspaceOrder(next);
      this.refreshRows();
    }
  }

  private toggleProjectPin(identityKey: string, rawWorkspaceId: string, hostId: string): void {
    this.prefs.pinnedWorkspaceIds = nextPinnedWorkspaceIds(
      this.prefs.pinnedWorkspaceIds,
      identityKey,
      rawWorkspaceId,
      hostId
    );
    saveAppPreferences();
    this.refreshRows();
  }

  private sessionOf(row: SidebarListRow): SessionSummary {
    return row.session !== undefined ? row.session : this.emptySession;
  }

  private activeDevice(): RcDevice | undefined {
    return findDeviceById(this.devices, this.focus.activeDeviceId);
  }

  private activeDeviceTone(): DeviceTone {
    if (this.isSignedOut()) {
      return 'offline';
    }
    if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
      return 'sleeping';
    }
    const device: RcDevice | undefined = this.activeDevice();
    if (device === undefined) {
      return this.focus.connectionHealth === ConnectionHealthState.ONLINE ? 'online' : 'offline';
    }
    return resolveDeviceTone(device);
  }

  private activeDeviceTitle(): string {
    if (this.isSignedOut()) {
      return '未登录远程账号';
    }
    if (this.isLocalDirect()) {
      const name: string = this.focus.activeDeviceName.trim();
      if (name.length > 0 && name !== 'local-direct-host') {
        return name;
      }
      return '本机直连主机';
    }
    if (this.focus.remoteAccessState === 'select_device') {
      return this.focus.activeDeviceName.length > 0 ? this.focus.activeDeviceName : '选择一台电脑';
    }
    if (shouldBackfillDeviceName(this.focus.activeDeviceName, this.focus.activeDeviceId)) {
      const matched: RcDevice | undefined = this.activeDevice();
      if (matched !== undefined) {
        const friendly: string = pickFriendlyDeviceName(matched.deviceId, matched.alias);
        if (friendly.length > 0) {
          return friendly;
        }
      }
      if (this.prefs.lastLiveDeviceId === this.focus.activeDeviceId) {
        const cached: string = pickFriendlyDeviceName(this.focus.activeDeviceId, this.prefs.lastLiveDeviceAlias);
        if (cached.length > 0) {
          return cached;
        }
      }
    }
    return this.focus.activeDeviceName;
  }

  private activeHostSubtitle(): string {
    if (this.isSignedOut()) {
      return '登录后可发现并切换你的电脑';
    }
    if (this.isLocalDirect()) {
      if (this.focus.activeHostId.length > 0) {
        const name: string = this.focus.activeHostName;
        return name.length > 0 ? `SSH ${name} · 本机直连` : 'SSH 代理主机 · 本机直连';
      }
      const origin: string = this.focus.activeLocalOrigin.trim();
      if (this.focus.connectionHealth === ConnectionHealthState.ONLINE) {
        return origin.length > 0 ? `本机直连已连接 · ${origin}` : '本机直连已连接';
      }
      return origin.length > 0 ? `本机直连 · ${origin}` : '本机直连';
    }
    if (this.focus.activeHostId.length > 0) {
      const name: string = this.focus.activeHostName;
      return name.length > 0 ? `SSH ${name}` : 'SSH 代理主机';
    }
    const device: RcDevice | undefined = this.activeDevice();
    if (device !== undefined) {
      return `本机 ${describePlatform(device.platform)}`;
    }
    if (this.focus.remoteAccessState === 'select_device') {
      return '点击进入设备大厅';
    }
    // 设备列表尚未返回时沿用总线上由 selectTarget 写入的真实来源描述。
    return this.focus.activeHostName.length > 0 ? this.focus.activeHostName : '当前控制主机';
  }

  private isSleeping(): boolean {
    return !this.isSignedOut() && this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING;
  }

  private settingsIndicator(): string {
    return this.focus.isDarkTheme() ? '月之暗面' : '月之亮面';
  }

  private showNotice(text: string): void {
    this.noticeText = text;
  }

  private openCloudAccountLogin(): void {
    const region: RelayRegion = this.dataSource().getRegion();
    requestRelayLogin(region, '', 'add_account');
    this.focus.openAuthLoginSheet(region);
  }

  private openSettings(section: SettingsSectionAnchor): void {
    if (this.onOpenSettings !== undefined) {
      this.onOpenSettings(section);
      return;
    }
    this.focus.requestOpenSettings(section);
  }

  private openSheet(slot: SidebarSheetSlot): void {
    this.sheetOpenGen += 1;
    this.sheetSlot = slot;
    this.sheetOpen = true;
  }

  private closeActiveSheet(): void {
    this.sheetOpen = false;
  }

  private openDeviceHall(): void {
    this.openSheet('device_hall');
    this.focus.openDeviceHall();
  }

  private closeDeviceHall(): void {
    this.lastDismissedSlot = 'device_hall';
    this.hallCloseRefreshRequested = true;
    this.closeActiveSheet();
    this.focus.closeDeviceHall();
    // 弹层收起动画期间不抢帧：把刷新排进合并窗口（必须带 pending 标志，否则调度会被空转丢弃）。
    this.requestFullReload();
  }

  private probeLocalHostHome(): void {
    if (this.disposed || !this.canQueryTarget()) {
      return;
    }
    const seq: number = this.homeProbeSeq + 1;
    this.homeProbeSeq = seq;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
    void source.source.getHostHome('').then((res: HostHomeResult): void => {
      if (this.disposed || seq !== this.homeProbeSeq || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      if (res.home.trim().length > 0) {
        this.fallbackHomeCwd = res.home.trim();
      }
      if (res.recentRoots.length > 0) {
        this.fallbackRecentRoots = res.recentRoots.slice();
      }
    }).catch((): void => {});
  }

  private openNewSession(): void {
    this.newSessionError = '';
    this.newSessionView = 'form';
    this.newSessionDraftTitle = '';
    this.customDirectory = undefined;
    this.pickerError = '';
    this.pickerLoading = false;
    this.pickerCreatingFolder = false;
    this.pickerEntries = [];
    this.pickerRequestSeq += 1;
    if (this.canQueryTarget() && this.fallbackHomeCwd.length === 0) {
      this.probeLocalHostHome();
    }
    this.openSheet('new_session');
  }

  private findRegisteredWorkspace(pathText: string, hostId: string): WorkspaceItem | undefined {
    const target: string = normalizeRemoteDirectoryPath(pathText);
    if (target.length === 0) {
      return undefined;
    }
    for (let i: number = 0; i < this.workspaces.length; i++) {
      const ws: WorkspaceItem = this.workspaces[i];
      if (ws.hostId !== hostId) {
        continue;
      }
      if (normalizeRemoteDirectoryPath(ws.root) === target) {
        return ws;
      }
    }
    return undefined;
  }

  private isDirectoryRegisteredWorkspace(pathText: string, hostId: string): boolean {
    return this.findRegisteredWorkspace(pathText, hostId) !== undefined;
  }

  private openDirectoryPicker(hostId: string, hostLabel: string, initialPath: string): void {
    this.pickerHostId = hostId;
    this.pickerHostLabel = hostLabel.trim().length > 0 ? hostLabel.trim() : this.activeDeviceTitle();
    this.pickerCurrentPath = initialPath.trim();
    this.pickerParentPath = '';
    this.pickerHomePath = '';
    this.pickerRecentRoots = [];
    this.pickerEntries = [];
    this.pickerError = '';
    this.pickerLoading = true;
    this.pickerCreatingFolder = false;
    this.pickerRegisterWorkspace = this.customDirectory !== undefined && this.customDirectory.hostId === hostId
      ? this.customDirectory.registerAsWorkspace
      : true;
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.newSessionView = 'directory_picker';
    });
    void this.initializeDirectoryPicker(hostId, initialPath.trim());
  }

  private async initializeDirectoryPicker(hostId: string, initialPath: string): Promise<void> {
    const seq: number = this.pickerRequestSeq + 1;
    this.pickerRequestSeq = seq;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, hostId);
    let homePath: string = '';
    let recentRoots: string[] = [];
    try {
      const homeRes: HostHomeResult = await source.source.getHostHome(source.hostId);
      if (this.disposed || seq !== this.pickerRequestSeq || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      homePath = homeRes.home.trim();
      recentRoots = homeRes.recentRoots.slice();
      this.pickerHomePath = homePath;
      this.pickerRecentRoots = recentRoots;
      if (hostId.length === 0) {
        if (homePath.length > 0) {
          this.fallbackHomeCwd = homePath;
        }
        if (recentRoots.length > 0) {
          this.fallbackRecentRoots = recentRoots.slice();
        }
      }
    } catch (_err) {
      if (this.disposed || seq !== this.pickerRequestSeq || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
    }
    const targetPath: string = initialPath.length > 0 ? initialPath : homePath;
    await this.loadPickerDirectory(targetPath, source, seq);
  }

  private async browsePickerDirectory(targetPath: string): Promise<void> {
    const seq: number = this.pickerRequestSeq + 1;
    this.pickerRequestSeq = seq;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, this.pickerHostId);
    await this.loadPickerDirectory(targetPath.trim(), source, seq);
  }

  private async loadPickerDirectory(targetPath: string, source: RemoteSourceSnapshot, seq: number): Promise<void> {
    this.pickerLoading = true;
    this.pickerError = '';
    try {
      const res: HostBrowseResult = await source.source.browseHostDirectories(
        targetPath.length > 0 ? targetPath : undefined,
        source.hostId
      );
      if (this.disposed || seq !== this.pickerRequestSeq || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      this.pickerCurrentPath = res.path.trim().length > 0 ? res.path.trim() : targetPath;
      this.pickerParentPath = res.parent.trim();
      this.pickerEntries = res.entries.slice();
      this.pickerError = '';
    } catch (err) {
      if (this.disposed || seq !== this.pickerRequestSeq || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      if (err instanceof RemoteApiError && err.httpStatus >= 502) {
        this.pickerError = '目标电脑休眠或暂不可达，请唤醒电脑后重试。';
      } else if (err instanceof RemoteApiError && err.message.trim().length > 0) {
        this.pickerError = err.message.trim();
      } else if (source.hostId.length > 0) {
        this.pickerError = '无法浏览该 SSH 主机目录，请确认主机在线且路径存在。';
      } else {
        this.pickerError = '无法读取该目录，请确认路径存在且有访问权限。';
      }
    } finally {
      if (!this.disposed && seq === this.pickerRequestSeq) {
        this.pickerLoading = false;
      }
    }
  }

  private async createPickerFolder(folderName: string): Promise<void> {
    if (this.pickerCreatingFolder || this.pickerCurrentPath.trim().length === 0) {
      return;
    }
    const targetPath: string = joinRemoteDirectoryPath(this.pickerCurrentPath, folderName);
    const seq: number = this.pickerRequestSeq + 1;
    this.pickerRequestSeq = seq;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, this.pickerHostId);
    this.pickerCreatingFolder = true;
    this.pickerError = '';
    let createdPath: string = '';
    try {
      createdPath = await source.source.createHostDirectory(targetPath, source.hostId);
    } catch (err) {
      if (this.disposed || seq !== this.pickerRequestSeq || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      if (err instanceof RemoteApiError && err.message.trim().length > 0) {
        this.pickerError = err.message.trim();
      } else {
        this.pickerError = '新建文件夹失败，请检查目录权限或名称后重试。';
      }
      this.pickerCreatingFolder = false;
      return;
    }
    if (this.disposed || seq !== this.pickerRequestSeq || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }
    this.pickerCreatingFolder = false;
    const enterPath: string = createdPath.trim().length > 0 ? createdPath.trim() : targetPath;
    await this.loadPickerDirectory(enterPath, source, seq);
  }

  private confirmPickerDirectory(selectedPath: string, registerAsWorkspace: boolean): void {
    const cleanPath: string = selectedPath.trim();
    if (cleanPath.length === 0) {
      return;
    }
    this.customDirectory = {
      path: cleanPath,
      hostId: this.pickerHostId,
      hostLabel: this.pickerHostLabel,
      registerAsWorkspace: registerAsWorkspace,
      alreadyRegisteredWorkspace: this.isDirectoryRegisteredWorkspace(cleanPath, this.pickerHostId)
    };
    this.newSessionError = '';
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.newSessionView = 'form';
    });
  }

  private dismissActiveSheet(): void {
    const dismissed: SidebarSheetSlot = this.sheetSlot;
    this.lastDismissedSlot = dismissed;
    if (dismissed === 'device_hall') {
      this.focus.closeDeviceHall();
    }
    if (dismissed === 'new_session') {
      this.pickerRequestSeq += 1;
    }
    this.closeActiveSheet();
  }

  private onActiveSheetDisappeared(): void {
    // 只有当前关闭的弹层真正离场且未被新弹层顶替时，才清空内容槽位与暂存视图状态，
    // 避免退场动画同帧把内容掏空闪出白板。
    if (!this.sheetOpen || this.sheetAppearedGen === this.sheetOpenGen) {
      const disappearedSlot: SidebarSheetSlot = this.sheetSlot;
      this.sheetOpen = false;
      this.sheetSlot = 'none';
      if (disappearedSlot === 'device_hall' || this.lastDismissedSlot === 'device_hall') {
        this.focus.closeDeviceHall();
      }
      if (disappearedSlot === 'new_session') {
        this.pickerRequestSeq += 1;
        this.newSessionView = 'form';
        this.customDirectory = undefined;
      }
    }
    if (this.lastDismissedSlot === 'device_hall') {
      this.lastDismissedSlot = 'none';
      // 主动关闭已经在 closeDeviceHall 里排过刷新，这里只兜住手柄/返回键收起的路径。
      if (!this.hallCloseRefreshRequested) {
        this.requestFullReload();
      }
    }
    this.hallCloseRefreshRequested = false;
  }

  private usesCenteredSheet(): boolean {
    return this.bp.isWideSplitLayout || this.bp.widthVp >= 840 ||
      (this.bp.widthVp >= 600 && this.bp.heightVp <= 680);
  }

  private activeSheetHeight(): SheetSize | Length {
    // 高度交给内容决定：只有几行内容时不再顶着 88% 视口留出一大块空白，
    // 长内容由各面板内部的 maxContentHeightVp 上限兜住（整卡仍不超过 90% 视口）。
    return SheetSize.FIT_CONTENT;
  }

  private sheetPanelCapVp(): number {
    // 整卡上限严格取视口 90% 内：先按 90% 封顶，再扣半模态自带的圆角/拖动条余量，
    // 短横窗（heightVp 很小）也不会因为兜底下限而突破预算。
    const budget: number = Math.floor(this.bp.heightVp * SHEET_PANEL_MAX_RATIO);
    const cap: number = budget - SHEET_PANEL_CHROME_VP;
    return cap > 0 ? cap : budget;
  }

  private sheetScrollCapVp(reserveVp: number): number {
    // 滚动区只拿剩余空间；固定部件比上限还高时让预留弹性收缩到一半，绝不写死大于剩余空间的下限。
    const panelCap: number = this.sheetPanelCapVp();
    const elasticReserve: number = Math.min(reserveVp, Math.floor(panelCap / 2));
    const cap: number = panelCap - elasticReserve;
    return cap > 0 ? cap : panelCap;
  }

  private activeSheetType(): SheetType {
    // Phones get a thumb-reachable bottom sheet; wide or short viewports use a centered card so the
    // sheet never covers the whole workbench.
    return this.sheetSlot !== 'workspace_sort' && this.usesCenteredSheet() ? SheetType.CENTER : SheetType.BOTTOM;
  }

  private scheduleSearch(value: string): void {
    this.searchText = value;
    if (this.searchTimer !== -1) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
    if (value.trim().length === 0) {
      this.searchSeq += 1;
      this.appliedQuery = '';
      this.remoteMatchIds = undefined;
      this.searchScopeNote = '';
      this.refreshRows();
      return;
    }
    this.searchTimer = setTimeout(() => {
      this.searchTimer = -1;
      this.appliedQuery = this.searchText;
      // 先用本地过滤立即出结果，再用服务端全文检索收敛（含命中片段与索引状态）。
      this.remoteMatchIds = undefined;
      this.refreshRows();
      void this.runRemoteSearch(this.searchText);
    }, SEARCH_DEBOUNCE_MS);
  }

  private async runRemoteSearch(query: string): Promise<void> {
    const keyword: string = query.trim();
    if (keyword.length === 0) {
      return;
    }
    if (this.isSignedOut() || !this.canQueryTarget()) {
      this.searchScopeNote = '未连接电脑，仅按已缓存标题与提示本地过滤。';
      this.refreshRows();
      return;
    }
    this.searchSeq += 1;
    const seq: number = this.searchSeq;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, this.focus.activeHostId);
    try {
      const response: GlobalSearchResponse = await source.source.globalSearch({
        query: keyword,
        mode: 'terms',
        op: 'AND',
        sort: 'score',
        pageSize: 50
      }, source.hostId);
      if (this.disposed || seq !== this.searchSeq || keyword !== this.appliedQuery.trim() ||
        !DataSourceProvider.isRemoteSourceCurrent(source, false) || source.hostId !== this.focus.activeHostId) {
        return;
      }
      const ids: string[] = [];
      for (let i = 0; i < response.items.length; i++) {
        const hit: GlobalSearchHit = response.items[i];
        if (ids.indexOf(hit.sessionId) < 0) {
          ids.push(hit.sessionId);
        }
      }
      this.remoteMatchIds = ids;
      this.searchScopeNote = this.describeSearchScope(response);
      this.refreshRows();
    } catch (_err) {
      if (this.disposed || seq !== this.searchSeq || !DataSourceProvider.isRemoteSourceCurrent(source, false) ||
        source.hostId !== this.focus.activeHostId) {
        return;
      }
      // 检索不可用时退回本地标题/提示过滤，并明确告知只做了本地匹配。
      this.remoteMatchIds = undefined;
      this.searchScopeNote = this.isSleeping()
        ? '电脑休眠中，仅按已缓存标题与提示本地过滤。'
        : '全文检索暂不可用，已按本地标题与提示过滤。';
      this.refreshRows();
    }
  }

  private describeSearchScope(response: GlobalSearchResponse): string {
    const indexState = response.indexState;
    if (indexState.state === 'building') {
      return `全文索引构建中（${indexState.indexedSessions}/${indexState.totalSessions} 个会话），结果可能不完整。`;
    }
    if (response.incomplete !== undefined) {
      return '检索结果已截断，可缩小关键词范围。';
    }
    return '';
  }

  private async probeHealth(): Promise<void> {
    if (this.probeBusy || this.isSignedOut()) {
      return;
    }
    this.probeBusy = true;
    const ds: IRemoteDataSource = this.dataSource();
    try {
      const healthy: boolean = await ds.checkHealth();
      this.showNotice(healthy ? '探活成功，电脑已恢复在线。' : '电脑仍无响应，请确认已开机并接入网络。');
    } catch (_err) {
      this.showNotice('探活失败：目标电脑休眠或网络不可达（HTTP 504）。');
    } finally {
      this.probeBusy = false;
    }
    await this.reloadAll();
    await this.loadQuota();
  }

  private openSession(session: SessionSummary): void {
    let workspaceName: string = session.cwd;
    for (let i = 0; i < this.workspaces.length; i++) {
      if (this.workspaces[i].id === session.workspaceId) {
        workspaceName = this.workspaces[i].name.length > 0
          ? this.workspaces[i].name
          : this.workspaces[i].root;
        break;
      }
    }
    // SSH 会话必须把 hostId 一起交给总线，否则请求会落回本机并报 40401。
    this.focus.selectSession(
      session.workspaceId,
      workspaceName,
      session.id,
      session.title,
      session.hostId
    );
    this.prefs.lastSelectedSessionId = session.id;
    this.prefs.lastSelectedDeviceId = this.focus.activeDeviceId;
    if (!this.disposed && this.onSessionSelected !== undefined) {
      this.onSessionSelected();
    }
  }

  private async archiveSession(session: SessionSummary): Promise<void> {
    if (this.actionBusy || session.id.length === 0) {
      return;
    }
    this.actionBusy = true;
    this.monitorSuppressed = true;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(session.id, session.hostId ?? '');
    let archived: boolean = false;
    try {
      archived = await source.source.archiveSession(session.id, source.hostId);
    } catch (_err) {
      archived = false;
    } finally {
      this.monitorSuppressed = false;
      this.actionBusy = false;
    }
    if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }
    if (!archived) {
      this.showNotice('归档失败，请确认电脑在线后重试');
      return;
    }
    this.createdSessions = this.createdSessions.filter((created: SessionSummary): boolean =>
      !matchesSessionIdentity(created, session.id, source.hostId));
    const archiveOpts: RealtimeSessionChangeOptions = {
      eventCreatedAt: session.updatedAt,
      sourceHostId: source.hostId
    };
    this.realtimeTracker.recordSessionEvent('archived', session, archiveOpts);
    const archivedResult: RealtimeSessionListsResult = applyRealtimeSessionChange(
      this.activeSessions,
      this.archivedSessions,
      'archived',
      session,
      this.archivedLoadedToken >= 0,
      archiveOpts
    );
    if (archivedResult.changed) {
      this.setActiveSessions(archivedResult.active);
      this.archivedSessions = archivedResult.archived;
      this.refreshRows();
      this.saveSidebarCache();
    }
    if (this.focus.activeSessionId === session.id && this.focus.activeHostId.trim() === source.hostId.trim()) {
      this.moveFocusOffArchivedSession(session.id, source.hostId);
    }
    this.showNotice('会话已归档，可在「已完成」中恢复');
    await this.reloadAll();
  }

  private async restoreSession(session: SessionSummary): Promise<void> {
    if (this.actionBusy || session.id.length === 0) {
      return;
    }
    this.actionBusy = true;
    this.monitorSuppressed = true;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(session.id, session.hostId ?? '');
    let restored: boolean = false;
    let restoredSummary: SessionSummary | undefined = undefined;
    try {
      const summary: SessionSummary = await source.source.restoreSession(session.id, source.hostId);
      restored = summary.id.length > 0;
      if (restored) {
        restoredSummary = summary;
      }
    } catch (_err) {
      restored = false;
    } finally {
      this.monitorSuppressed = false;
      this.actionBusy = false;
    }
    if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }
    if (!restored) {
      this.showNotice('恢复失败，请确认电脑在线后重试');
      return;
    }
    if (restoredSummary !== undefined) {
      const restoreOpts: RealtimeSessionChangeOptions = {
        eventCreatedAt: restoredSummary.updatedAt || session.updatedAt,
        sourceHostId: source.hostId
      };
      this.realtimeTracker.recordSessionEvent('restored', restoredSummary, restoreOpts);
      const restoredResult: RealtimeSessionListsResult = applyRealtimeSessionChange(
        this.activeSessions,
        this.archivedSessions,
        'restored',
        restoredSummary,
        this.archivedLoadedToken >= 0,
        restoreOpts
      );
      if (restoredResult.changed) {
        this.setActiveSessions(restoredResult.active);
        this.archivedSessions = restoredResult.archived;
        this.refreshRows();
        this.saveSidebarCache();
      }
    }
    this.showNotice('会话已恢复为进行中');
    await this.reloadAll();
  }

  private moveFocusOffArchivedSession(archivedSessionId: string, archivedHostId: string = ''): void {
    for (let i = 0; i < this.activeSessions.length; i++) {
      const candidate: SessionSummary = this.activeSessions[i];
      if (matchesSessionIdentity(candidate, archivedSessionId, archivedHostId) || candidate.archived) {
        continue;
      }
      this.focus.selectSession(
        candidate.workspaceId,
        workspaceNameFor(this.workspaces, candidate.workspaceId),
        candidate.id,
        candidate.title,
        candidate.hostId
      );
      this.prefs.lastSelectedSessionId = candidate.id;
      return;
    }
    // Nothing else is left to focus: clear the selection instead of keeping a dangling id.
    this.focus.activeSessionId = '';
    this.focus.activeSessionTitle = '';
    this.prefs.lastSelectedSessionId = '';
  }

  private async generateTitle(session: SessionSummary): Promise<void> {
    if (this.actionBusy || session.id.length === 0) {
      return;
    }
    this.actionBusy = true;
    this.monitorSuppressed = true;
    try {
      const title: string = await this.dataSource().generateSessionTitle(session.id, {
        source: 'user_prompts'
      }, session.hostId);
      if (title.length > 0 && title !== session.title) {
        await this.dataSource().updateSessionProfile(session.id, { title: title }, session.hostId);
        session.title = title;
        if (this.focus.activeSessionId === session.id && this.focus.activeHostId.trim() === session.hostId.trim()) {
          this.focus.activeSessionTitle = title;
        }
        this.showNotice(`已生成标题「${title}」`);
      } else {
        this.showNotice('当前会话暂无足够上下文，标题保持不变');
      }
    } catch (_err) {
      this.showNotice('生成标题失败，请稍后重试');
    } finally {
      this.monitorSuppressed = false;
      this.actionBusy = false;
    }
    await this.reloadAll();
  }

  private togglePin(session: SessionSummary): void {
    if (isSessionPinned(this.prefs.pinnedSessionIds, session.id)) {
      this.prefs.pinnedSessionIds = withoutPinnedSession(this.prefs.pinnedSessionIds, session.id);
      this.showNotice('已取消置顶');
    } else {
      this.prefs.pinnedSessionIds = withPinnedSession(this.prefs.pinnedSessionIds, session.id);
      this.showNotice('已置顶该会话');
    }
    this.refreshRows();
  }

  private openRename(session: SessionSummary): void {
    this.renameSessionId = session.id;
    this.renameHostId = session.hostId;
    this.renameInitialValue = session.title;
    this.renameError = '';
    this.renameBusy = false;
    this.openSheet('rename_session');
  }

  private async confirmRename(value: string): Promise<void> {
    if (value.length === 0 || this.renameBusy || this.renameSessionId.length === 0) {
      return;
    }
    this.renameBusy = true;
    this.renameError = '';
    this.monitorSuppressed = true;
    try {
      await this.dataSource().updateSessionProfile(this.renameSessionId, {
        title: value
      }, this.renameHostId);
      if (this.focus.activeSessionId === this.renameSessionId &&
        this.focus.activeHostId.trim() === this.renameHostId.trim()) {
        this.focus.activeSessionTitle = value;
      }
      this.showNotice(`会话已重命名为「${value}」`);
    } catch (_err) {
      this.renameError = '保存失败，请确认电脑在线后重试。';
      this.renameBusy = false;
      this.monitorSuppressed = false;
      return;
    }
    this.renameBusy = false;
    this.monitorSuppressed = false;
    this.closeActiveSheet();
    await this.reloadAll();
  }

  private toggleWorkspace(workspaceId: string): void {
    if (this.filterTab === 'done') {
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
        this.prefs.toggleCompletedProjectExpanded(workspaceId);
        this.refreshRows();
      });
      return;
    }
    let next: string[];
    if (containsId(this.collapsedWorkspaceIds, workspaceId)) {
      next = [];
      for (let i = 0; i < this.collapsedWorkspaceIds.length; i++) {
        if (this.collapsedWorkspaceIds[i] !== workspaceId) {
          next.push(this.collapsedWorkspaceIds[i]);
        }
      }
    } else {
      next = this.collapsedWorkspaceIds.slice();
      next.push(workspaceId);
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.collapsedWorkspaceIds = next;
      this.refreshRows();
    });
    this.saveSidebarCache(true);
  }

  private switchCompletedGroupMode(mode: CompletedGroupMode): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.prefs.setCompletedGroupMode(mode);
      this.refreshRows();
    });
  }

  private switchTab(tab: SessionFilterTab): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.filterTab = tab;
      this.refreshRows();
    });
    this.saveSidebarCache(true);
    // 只有「本代已成功加载」才跳过；上一代失败或在途的请求都会允许重试。
    if (tab === 'done' && this.canQueryTarget()
      && this.archivedLoadedToken !== this.loadToken && this.archivedToken !== this.loadToken) {
      void this.loadArchivedSessions(this.loadToken);
    }
  }

  private async createSessionFromCustomDirectory(title: string,
    selection: CustomSessionDirectorySelection): Promise<void> {
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, selection.hostId);
    this.newSessionBusy = true;
    this.newSessionError = '';
    const cleanTitle: string = title.trim();
    const cleanPath: string = selection.path.trim();
    let resolvedWorkspaceId: string = '';
    let created: SessionSummary | undefined = undefined;
    try {
      const existing: WorkspaceItem | undefined = this.findRegisteredWorkspace(cleanPath, source.hostId);
      if (existing !== undefined) {
        resolvedWorkspaceId = existing.id;
      } else if (selection.registerAsWorkspace) {
        const registered: WorkspaceItem = await source.source.registerWorkspace({
          root: cleanPath,
          name: leafRemoteDirectoryName(cleanPath)
        }, source.hostId);
        if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source)) {
          return;
        }
        resolvedWorkspaceId = registered.id;
        if (registered.id.length > 0 && !this.workspaces.some((ws: WorkspaceItem) => ws.id === registered.id)) {
          this.workspaces = [registered].concat(this.workspaces);
        }
        this.focus.lastWorkspaceMutationSeq = this.focus.lastWorkspaceMutationSeq + 1;
      }
      created = await source.source.createSession({
        title: cleanTitle.length > 0 ? cleanTitle : undefined,
        cwd: cleanPath,
        workspaceId: resolvedWorkspaceId.length > 0 ? resolvedWorkspaceId : undefined
      }, source.hostId);
    } catch (err) {
      if (!this.disposed && DataSourceProvider.isRemoteSourceCurrent(source)) {
        if (err instanceof RemoteApiError && err.httpStatus >= 502) {
          this.newSessionError = '创建失败：目标电脑休眠或暂不可达，请先唤醒电脑。';
        } else if (err instanceof RemoteApiError && err.message.trim().length > 0) {
          this.newSessionError = `创建失败：${err.message.trim()}`;
        } else if (source.hostId.length > 0) {
          this.newSessionError = '创建失败：无法连接该 SSH 主机或远端目录不可用。';
        } else {
          this.newSessionError = '创建失败：请确认电脑在线且所选目录可用。';
        }
      }
      return;
    } finally {
      this.newSessionBusy = false;
    }
    this.finishCreatedSession(title, source, created);
  }

  private async createSession(title: string, target: SessionTargetOption): Promise<void> {
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, target.hostId);
    this.newSessionBusy = true;
    this.newSessionError = '';
    const cleanTitle: string = title.trim();
    let resolvedCwd: string = target.cwd.trim();
    const cleanWorkspaceId: string = target.workspaceId.trim();
    let created: SessionSummary | undefined = undefined;
    try {
      if (resolvedCwd.length === 0 && cleanWorkspaceId.length === 0) {
        const home: HostHomeResult = await source.source.getHostHome(source.hostId);
        resolvedCwd = home.home.trim();
      }
      created = await source.source.createSession({
        title: cleanTitle.length > 0 ? cleanTitle : undefined,
        cwd: resolvedCwd.length > 0 ? resolvedCwd : undefined,
        workspaceId: cleanWorkspaceId.length > 0 ? cleanWorkspaceId : undefined
      }, source.hostId);
    } catch (err) {
      if (!this.disposed && DataSourceProvider.isRemoteSourceCurrent(source)) {
        if (err instanceof RemoteApiError && err.httpStatus >= 502) {
          this.newSessionError = '创建失败：目标电脑休眠或暂不可达，请先唤醒电脑。';
        } else if (source.hostId.length > 0) {
          this.newSessionError = '创建失败：无法连接该 SSH 主机或远端目录不可用。';
        } else {
          this.newSessionError = '创建失败：请确认电脑在线且工作区目录可用。';
        }
      }
      return;
    } finally {
      this.newSessionBusy = false;
    }
    this.finishCreatedSession(title, source, created);
  }

  private finishCreatedSession(title: string, source: RemoteSourceSnapshot,
    created: SessionSummary | undefined): void {
    if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source)) {
      return;
    }
    if (created === undefined || created.id.length === 0) {
      this.newSessionError = '未能确认新会话，请刷新会话列表后重试。';
      return;
    }
    created.title = created.title.trim().length > 0 ? created.title : (title.trim() || '新会话');
    created.hostId = source.hostId;
    this.discardCreatedSessionsIfStale();
    this.createdSessionsSource = source;
    this.createdSessions.push(created);
    this.setActiveSessions(mergeSessionPages([created], this.activeSessions));
    const workspaceId: string = created.workspaceId;
    const workspaceKey: string = composeWorkspaceIdentityKey(this.workspaceScopeKey(), created.hostId, workspaceId);
    this.collapsedWorkspaceIds = this.collapsedWorkspaceIds.filter((id: string): boolean =>
      id !== workspaceId && id !== workspaceKey
    );
    this.scheduleSearch('');
    const message: string = `已创建会话「${created.title}」`;
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (_err) {
      this.showNotice(message);
    }
    this.closeActiveSheet();
    if (this.filterTab !== 'active') {
      this.filterTab = 'active';
    }
    this.refreshRows();
    this.saveSidebarCache();
    this.openSession(created);
    void this.reloadAll();
  }

  private listLoading(): boolean {
    return this.loading || (this.filterTab === 'done' && this.archivedLoading);
  }

  private emptyHintTitle(): string {
    if (this.isSignedOut()) {
      return '尚未登录远程账号';
    }
    if (this.focus.remoteAccessState === 'select_device') {
      return '尚未选择电脑';
    }
    if (this.searchText.trim().length > 0) {
      return '没有匹配的会话';
    }
    if (this.filterTab === 'done') {
      return '还没有已归档的会话';
    }
    return '还没有会话';
  }

  private emptyHintDescription(): string {
    if (this.isSignedOut()) {
      return '登录后即可发现你在电脑端配对的电脑，并继续已有会话。';
    }
    if (this.focus.remoteAccessState === 'select_device') {
      return '在设备大厅选择一台在线电脑，会话列表会按项目自动分组。';
    }
    if (this.searchText.trim().length > 0) {
      return '试试更换关键词，标题、首条提示或分支名都会被检索。';
    }
    if (this.filterTab === 'done') {
      return '在「进行中」左滑会话或从「···」菜单选择「归档」，即可在这里找回。';
    }
    return '新建一个会话即可在远端电脑上开始执行任务。';
  }

  private emptyHintAction(): string {
    if (this.isSignedOut()) {
      return '登录 Kimi 账号';
    }
    if (this.focus.remoteAccessState === 'select_device') {
      return '打开设备大厅';
    }
    if (this.searchText.trim().length > 0) {
      return '清空搜索';
    }
    return this.filterTab === 'active' ? '新建会话' : '';
  }

  private onEmptyHintAction(): void {
    if (this.isSignedOut()) {
      this.openCloudAccountLogin();
      return;
    }
    if (this.focus.remoteAccessState === 'select_device') {
      this.openDeviceHall();
      return;
    }
    if (this.searchText.trim().length > 0) {
      this.scheduleSearch('');
      return;
    }
    if (this.filterTab === 'active') {
      this.openNewSession();
    }
  }

  @Builder
  private renderTopSection(): void {
    Column({ space: KimiSpacing.XS }) {
      ActiveComputerCard({
        deviceName: this.activeDeviceTitle(),
        hostSubtitle: this.activeHostSubtitle(),
        tone: this.activeDeviceTone(),
        health: this.focus.connectionHealth,
        isDark: this.focus.isDarkTheme(),
        fontScale: this.prefs.appFontScale,
        onTap: () => {
          this.openDeviceHall();
        }
      })

      if (this.isSleeping()) {
        SleepingHealthBanner({
          isDark: this.focus.isDarkTheme(),
          busy: this.probeBusy,
          fontScale: this.prefs.appFontScale,
          onProbe: () => {
            void this.probeHealth();
          }
        })
      }

      Row({ space: KimiSpacing.XS }) {
        Button() {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(13)
              .fontColor([this.palette().primaryOnBrand])
              .flexShrink(0)
            Text('新建会话')
              .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .lineHeight(scaleChromeLineHeight(16, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primaryOnBrand)
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
        }
        .constraintSize({ minHeight: 36 })
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .borderRadius(KimiRadius.PILL)
        .backgroundColor(this.palette().primaryBrand)
        .enabled(this.canQueryTarget())
        .opacity(this.canQueryTarget() ? 1 : 0.45)
        .flexShrink(0)
        .onClick(() => {
          if (!this.canQueryTarget()) {
            this.openDeviceHall();
            return;
          }
          this.openNewSession();
        })

        SidebarSearchField({
          text: this.searchText,
          placeholder: '搜索标题或分支',
          isDark: this.focus.isDarkTheme(),
          fontScale: this.prefs.appFontScale,
          onTextChanged: (value: string) => {
            this.scheduleSearch(value);
          }
        })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.XS })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderNewSessionSheet(): void {
    if (this.newSessionView === 'directory_picker') {
      HostDirectoryPickerPanel({
        hostLabel: this.pickerHostLabel,
        currentPath: this.pickerCurrentPath,
        parentPath: this.pickerParentPath,
        homePath: this.pickerHomePath,
        recentRoots: this.pickerRecentRoots,
        entries: this.pickerEntries,
        loading: this.pickerLoading,
        creatingFolder: this.pickerCreatingFolder,
        errorMessage: this.pickerError,
        registerAsWorkspace: this.pickerRegisterWorkspace,
        alreadyRegisteredWorkspace: this.isDirectoryRegisteredWorkspace(this.pickerCurrentPath, this.pickerHostId),
        isDark: this.focus.isDarkTheme(),
        fontScale: this.prefs.appFontScale,
        maxPanelHeightVp: this.sheetPanelCapVp(),
        maxContentHeightVp: this.sheetScrollCapVp(DIRECTORY_PICKER_SCROLL_RESERVE_VP),
        onBack: () => {
          this.pickerRequestSeq += 1;
          this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
            this.newSessionView = 'form';
          });
        },
        onNavigate: (path: string) => {
          void this.browsePickerDirectory(path);
        },
        onCreateFolder: (folderName: string) => {
          void this.createPickerFolder(folderName);
        },
        onToggleRegisterWorkspace: (checked: boolean) => {
          this.pickerRegisterWorkspace = checked;
        },
        onConfirmDirectory: (path: string, registerAsWorkspace: boolean) => {
          this.confirmPickerDirectory(path, registerAsWorkspace);
        }
      })
    } else {
      NewSessionPanel({
        targets: buildSessionTargetOptions(
          this.workspaces,
          this.sshHosts,
          this.activeSessions,
          this.fallbackHomeCwd,
          this.fallbackRecentRoots
        ),
        maxPanelHeightVp: this.sheetPanelCapVp(),
        maxContentHeightVp: this.sheetScrollCapVp(NEW_SESSION_SCROLL_RESERVE_VP),
        isDark: this.focus.isDarkTheme(),
        fontScale: this.prefs.appFontScale,
        busy: this.newSessionBusy,
        errorText: this.newSessionError,
        hostName: this.activeDeviceTitle(),
        initialTitle: this.newSessionDraftTitle,
        customDirectory: this.customDirectory,
        onTitleChanged: (value: string) => {
          this.newSessionDraftTitle = value;
        },
        onBrowseDirectory: (hostId: string, hostLabel: string, initialPath: string) => {
          this.openDirectoryPicker(hostId, hostLabel, initialPath);
        },
        onClearCustomDirectory: () => {
          this.customDirectory = undefined;
        },
        onCancel: () => {
          this.pickerRequestSeq += 1;
          this.closeActiveSheet();
        },
        onCreate: (title: string, target: SessionTargetOption) => {
          void this.createSession(title, target);
        },
        onCreateCustomDirectory: (title: string, selection: CustomSessionDirectorySelection) => {
          void this.createSessionFromCustomDirectory(title, selection);
        }
      })
    }
  }

  @Builder
  private renderRenameSheet(): void {
    RenameInputSheet({
      title: '重命名会话',
      initialValue: this.renameInitialValue,
      placeholder: '例如 Phase 3 视觉定稿',
      confirmLabel: '保存',
      isDark: this.focus.isDarkTheme(),
      fontScale: this.prefs.appFontScale,
      busy: this.renameBusy,
      errorText: this.renameError,
      onCancel: () => {
        this.closeActiveSheet();
      },
      onConfirm: (value: string) => {
        void this.confirmRename(value);
      }
    })
  }

  @Builder
  private renderWorkspaceSortSheet(): void {
    WorkspaceSortSheet({
      groups: this.projectGroups,
      isDark: this.focus.isDarkTheme(),
      fontScale: this.prefs.appFontScale,
      maxListHeightVp: this.sheetScrollCapVp(132),
      canReset: this.prefs.customWorkspaceOrder.length > 0,
      onTogglePin: (identityKey: string, workspaceId: string, hostId: string) => {
        this.toggleProjectPin(identityKey, workspaceId, hostId);
      },
      onReorder: (
        movedIdentityKey: string,
        precedingIdentityKeys: string[],
        followingIdentityKeys: string[]
      ) => {
        this.reorderProjectByIdentity(movedIdentityKey, precedingIdentityKeys, followingIdentityKeys);
      },
      onReset: () => {
        this.prefs.setCustomWorkspaceOrder([]);
        this.refreshRows();
      },
      onClose: () => {
        this.closeActiveSheet();
      }
    })
  }

  @Builder
  private renderDeviceHallSheet(): void {
    DeviceHallSheet({
      maxPanelHeightVp: this.sheetPanelCapVp(),
      maxContentHeightVp: this.sheetScrollCapVp(HALL_SCROLL_RESERVE_VP),
      onClose: () => {
        this.closeDeviceHall();
      },
      onOpenRoute: this.onOpenRoute
    })
  }

  @Builder
  private renderActiveSheet(): void {
    if (this.sheetSlot === 'device_hall') {
      this.renderDeviceHallSheet()
    } else if (this.sheetSlot === 'new_session') {
      this.renderNewSessionSheet()
    } else if (this.sheetSlot === 'rename_session') {
      this.renderRenameSheet()
    } else if (this.sheetSlot === 'workspace_sort') {
      this.renderWorkspaceSortSheet()
    } else {
      Column()
        .width(0)
        .height(0)
    }
  }

  @Builder
  private renderSwipeEnd(row: SidebarListRow): void {
    Row() {
      SwipeArchiveAction({
        restoring: this.sessionOf(row).archived,
        isDark: this.focus.isDarkTheme(),
        fontScale: this.prefs.appFontScale,
        onTap: () => {
          const session: SessionSummary = this.sessionOf(row);
          if (session.archived) {
            void this.restoreSession(session);
            return;
          }
          void this.archiveSession(session);
        }
      })
    }
    .height('100%')
  }

  @Builder
  private renderSessionRow(row: SidebarListRow): void {
    // 行对象由 mergeSidebarRows 原地对账，选中态/置顶/主题都交给组件从 @Trace 源读取，
    // 这样稳定键复用节点时不会把上一轮的布尔快照留在界面上。
    SessionRowItem({
      row: row,
      focus: this.focus,
      prefs: this.prefs,
      showWorkspace: this.isCompletedTimeMode(),
      onOpen: () => {
        this.openSession(this.sessionOf(row));
      },
      onToggleArchive: () => {
        const session: SessionSummary = this.sessionOf(row);
        if (session.archived) {
          void this.restoreSession(session);
          return;
        }
        void this.archiveSession(session);
      },
      onRename: () => {
        this.openRename(this.sessionOf(row));
      },
      onGenerateTitle: () => {
        void this.generateTitle(this.sessionOf(row));
      },
      onTogglePin: () => {
        this.togglePin(this.sessionOf(row));
      }
    })
  }

  @Builder
  private renderCompletedTimeHeader(group: CompletedTimeBucketGroup): void {
    CompletedTimeBucketHeader({
      label: group.label,
      count: group.rows.length,
      isDark: this.focus.isDarkTheme(),
      fontScale: this.prefs.appFontScale
    })
  }

  @Builder
  private renderLoadMoreFooter(): void {
    Column({ space: 4 }) {
      if (this.currentTabLoadingMore()) {
        Row({ space: KimiSpacing.XS }) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(this.palette().accentPrimary)
          Text('正在加载更多会话…')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
        }
        .width('100%')
        .constraintSize({ minHeight: 40 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      } else {
        if (this.currentTabLoadMoreError().length > 0) {
          Text(this.currentTabLoadMoreError())
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().warningAmber)
            .textAlign(TextAlign.Center)
            .width('100%')
        } else if (this.currentTabLoadMoreEmptyHint()) {
          Text('本页无新增可见会话，可继续加载更多')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .textAlign(TextAlign.Center)
            .width('100%')
        }
        if (this.currentTabHasMore()) {
          Button(this.currentTabLoadMoreError().length > 0 ? '重试加载更多' : '加载更多')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .backgroundColor(this.palette().surfaceSubtle)
            .constraintSize({ minHeight: 40 })
            .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 8, bottom: 8 })
            .width('100%')
            .accessibilityText('加载更多会话')
            .onClick((): void => {
              this.loadMoreCurrentTab();
            })
        }
      }
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.XS, bottom: KimiSpacing.SM })
  }

  @Builder
  private renderMiddleSection(): void {
    Column() {
      Row({ space: KimiSpacing.XXS }) {
        SessionFilterBar({
          activeTab: this.filterTab,
          isDark: this.focus.isDarkTheme(),
          fontScale: this.prefs.appFontScale,
          onTabChanged: (tab: SessionFilterTab) => {
            this.switchTab(tab);
          }
        })
          .layoutWeight(1)

        if (this.filterTab === 'active' && this.projectGroups.length > 0) {
          Button('排序')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .backgroundColor(this.palette().surfaceSubtle)
            .constraintSize({ minHeight: 36 })
            .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 6, bottom: 6 })
            .accessibilityText('管理项目排序')
            .flexShrink(0)
            .onClick(() => {
              this.openSheet('workspace_sort');
            })
        }
      }
      .width('100%')
      .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS, bottom: KimiSpacing.XS })
      .alignItems(VerticalAlign.Center)

      if (this.filterTab === 'done') {
        CompletedGroupModeBar({
          mode: this.prefs.completedGroupMode,
          isDark: this.focus.isDarkTheme(),
          fontScale: this.prefs.appFontScale,
          onModeChanged: (mode: CompletedGroupMode) => {
            this.switchCompletedGroupMode(mode);
          }
        })
      }

      if (this.searchScopeNote.length > 0) {
        Text(this.searchScopeNote)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(2)
          .width('100%')
          .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 2, bottom: 4 })
      }

      if (this.isCurrentListEmpty()) {
        Column({ space: KimiSpacing.XS }) {
          SidebarEmptyHint({
            title: this.listLoading() ? '正在同步会话…' : this.emptyHintTitle(),
            description: this.listLoading() ? '正在向远端电脑拉取工作区会话索引。' : this.emptyHintDescription(),
            actionLabel: this.listLoading() ? '' : this.emptyHintAction(),
            isDark: this.focus.isDarkTheme(),
            fontScale: this.prefs.appFontScale,
            onAction: () => {
              this.onEmptyHintAction();
            }
          })
          if (!this.listLoading() &&
            (this.currentTabHasMore() || this.currentTabLoadingMore() || this.currentTabLoadMoreError().length > 0)) {
            this.renderLoadMoreFooter()
          }
        }
        .width('100%')
        .layoutWeight(1)
      } else if (this.isCompletedTimeMode()) {
        List({ space: 1 }) {
          ForEach(this.completedTimeGroups, (group: CompletedTimeBucketGroup) => {
            ListItemGroup({
              header: (): void => {
                this.renderCompletedTimeHeader(group);
              },
              space: 1
            }) {
              ForEach(group.rows, (row: SidebarListRow) => {
                ListItem() {
                  this.renderSessionRow(row)
                }
                .width('100%')
                .swipeAction({
                  end: (): void => {
                    this.renderSwipeEnd(row);
                  },
                  edgeEffect: SwipeEdgeEffect.Spring
                })
              }, (row: SidebarListRow) => row.key)
            }
          }, (group: CompletedTimeBucketGroup) => `d#tb#${group.key}`)

          if (this.currentTabHasMore() || this.currentTabLoadingMore() || this.currentTabLoadMoreError().length > 0) {
            ListItem() {
              this.renderLoadMoreFooter()
            }
            .width('100%')
          }
        }
        .sticky(StickyStyle.Header)
        .width('100%')
        .layoutWeight(1)
        .clip(true)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .cachedCount(8)
      } else {
        // layoutWeight(1) + clip(true) 把滚动区限制在筛选栏与底部额度卡之间，
        // 否则 height('100%') 会向下溢出并造成透明覆盖、最后一项无法滚动点选。
        List({ space: 1 }) {
          // 键只由稳定 id（含页签作用域）决定；行对象按键原地对账并全部做成 @Trace，
          // 因此复用节点时标题、计数、折叠态与选中态都会跟着刷新，而整表不重建。
          Repeat<SidebarListRow>(this.rows)
            .each((repeatItem: RepeatItem<SidebarListRow>) => {
              if (repeatItem.item.kind === 'pinned_header') {
                ListItem() {
                  PinnedMarkerRow({ row: repeatItem.item, focus: this.focus, fontScale: this.prefs.appFontScale })
                }
                .width('100%')
              } else if (repeatItem.item.kind === 'group_header') {
                ListItem() {
                  ProjectGroupHeader({
                    row: repeatItem.item,
                    focus: this.focus,
                    fontScale: this.prefs.appFontScale,
                    showActions: this.filterTab === 'active',
                    canMoveUp: this.filterTab === 'active' && this.canMoveProject(repeatItem.item.workspaceKey, -1),
                    canMoveDown: this.filterTab === 'active' && this.canMoveProject(repeatItem.item.workspaceKey, 1),
                    onToggle: () => {
                      this.toggleWorkspace(repeatItem.item.workspaceKey);
                    },
                    onTogglePin: () => {
                      this.toggleProjectPin(
                        repeatItem.item.workspaceKey,
                        repeatItem.item.workspaceId,
                        repeatItem.item.headerHostId
                      );
                    },
                    onMove: (distance: number) => {
                      this.moveProject(repeatItem.item.workspaceKey, distance);
                    },
                    onManageOrder: () => {
                      this.openSheet('workspace_sort');
                    }
                  })
                }
                .width('100%')
              } else {
                ListItem() {
                  this.renderSessionRow(repeatItem.item)
                }
                .width('100%')
                .swipeAction({
                  end: (): void => {
                    this.renderSwipeEnd(repeatItem.item);
                  },
                  edgeEffect: SwipeEdgeEffect.Spring
                })
              }
            })
            .key((row: SidebarListRow) => row.key)
            .virtualScroll({ totalCount: this.rows.length, reusable: false })

          if (this.currentTabHasMore() || this.currentTabLoadingMore() || this.currentTabLoadMoreError().length > 0) {
            ListItem() {
              this.renderLoadMoreFooter()
            }
            .width('100%')
          }
        }
        .width('100%')
        .layoutWeight(1)
        .clip(true)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .cachedCount(8)
      }
    }
    .width('100%')
    .layoutWeight(1)
    .clip(true)
    .padding({ left: KimiSpacing.XXS, right: KimiSpacing.XXS, top: KimiSpacing.XS })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderBottomSection(): void {
    Column() {
      Row()
        .width('100%')
        .height(1)
        .backgroundColor(this.palette().borderHairline)

      Column({ space: 2 }) {
        if (this.isLocalDirect() && this.quotaUnavailable && !this.quotaLoading) {
          LocalDirectAccountCard({
            connected: this.focus.connectionHealth === ConnectionHealthState.ONLINE,
            isDark: this.focus.isDarkTheme(),
            fontScale: this.prefs.appFontScale,
            onTap: () => {
              this.openCloudAccountLogin();
            }
          })
        } else {
          QuotaCompactCard({
            planLabel: this.planLabel,
            statusHint: this.quotaStatusHint,
            ratio5h: this.ratio5h,
            ratio7d: this.ratio7d,
            loading: this.quotaLoading,
            unavailable: this.quotaUnavailable,
            isDark: this.focus.isDarkTheme(),
            fontScale: this.prefs.appFontScale,
            onTap: () => {
              this.openSettings('account');
            }
          })
        }

        SettingsEntryRow({
          indicatorLabel: this.settingsIndicator(),
          isDark: this.focus.isDarkTheme(),
          fontScale: this.prefs.appFontScale,
          onTap: () => {
            this.openSettings('');
          },
          onTapAppearance: () => {
            this.openSettings('appearance');
          }
        })
      }
      .width('100%')
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.XS })
    }
    .width('100%')
    .padding({ bottom: this.bottomInsetVp })
    .backgroundColor(this.palette().sidebarBg)
  }

  build() {
    Column() {
      this.renderTopSection()

      this.renderMiddleSection()

      if (this.noticeText.length > 0) {
        Row({ space: KimiSpacing.XXS }) {
          Text(this.noticeText)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(13)
              .fontColor([this.palette().textTertiary])
          }
          .width(36)
          .height(36)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .accessibilityText('关闭提示')
          .flexShrink(0)
          .onClick(() => {
            this.noticeText = '';
          })
        }
        .width('100%')
        .padding({ left: KimiSpacing.SM, right: KimiSpacing.XXS, top: 4, bottom: 4 })
        .alignItems(VerticalAlign.Center)
        .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
      }

      this.renderBottomSection()
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topInsetVp })
    .backgroundColor(this.palette().sidebarBg)
    .bindSheet(this.sheetOpen, this.renderActiveSheet(), {
      height: this.activeSheetHeight(),
      preferType: this.activeSheetType(),
      dragBar: this.sheetSlot === 'new_session' || this.sheetSlot === 'workspace_sort',
      showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      onAppear: () => {
        this.sheetAppearedGen = this.sheetOpenGen;
      },
      onWillDismiss: (action: DismissSheetAction) => {
        this.dismissActiveSheet();
        action.dismiss();
      },
      onDisappear: () => {
        this.onActiveSheetDisappeared();
      }
    })
  }
}
