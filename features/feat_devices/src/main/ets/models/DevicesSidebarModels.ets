import {
  ConnectionHealthState,
  DevicePlatform,
  PendingInteractionKind,
  RcDevice,
  RelayRegion,
  SessionActivity,
  SessionGlobalChange,
  SessionListQuery,
  SessionListResponse,
  SessionSummary,
  SshHostItem,
  SshHostStatus,
  TurnOutcome,
  WorkspaceItem
} from '@kimi/core_network';

export type DeviceTone = 'online' | 'sleeping' | 'deactivated' | 'offline';

export type SessionFilterTab = 'active' | 'done';

export type CompletedGroupMode = 'project' | 'time';

export type CompletedTimeBucketKey = 'today' | 'yesterday' | 'this_week' | 'earlier';

export type SidebarSheetSlot = 'none' | 'device_hall' | 'new_session' | 'rename_session' | 'workspace_sort';

export type SidebarRowKind = 'pinned_header' | 'group_header' | 'session';

const UUID_PATTERN: RegExp = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const COMPLETED_TIME_BUCKET_ORDER: CompletedTimeBucketKey[] = ['today', 'yesterday', 'this_week', 'earlier'];

// 行对象按键原地对账（见 mergeSidebarRows）：列表用稳定键复用节点时，只有把可变字段做成
// @Trace 观察项，节点才能在不重建的前提下显示出新的标题、计数、折叠态与选中态。
@ObservedV2
export class SidebarListRow {
  kind: SidebarRowKind = 'session';
  key: string = '';
  @Trace session: SessionSummary | undefined = undefined;
  @Trace workspaceName: string = '';
  @Trace workspaceId: string = '';
  @Trace workspaceKey: string = '';
  @Trace headerName: string = '';
  @Trace headerCount: number = 0;
  @Trace headerRunningCount: number = 0;
  @Trace headerPinned: boolean = false;
  @Trace headerCollapsed: boolean = false;
  @Trace headerIsSsh: boolean = false;
  @Trace headerHostId: string = '';
}

enum WorkspaceSortTier {
  PinnedActive,
  Active,
  PinnedIdle,
  Idle
}

@ObservedV2
export class ProjectSessionGroup {
  identityKey: string = '';
  workspaceId: string = '';
  @Trace name: string = '';
  @Trace hostId: string = '';
  @Trace runningCount: number = 0;
  @Trace pinned: boolean = false;
  @Trace sessions: SessionSummary[] = [];
  @Trace tier: WorkspaceSortTier = WorkspaceSortTier.Idle;
  priority: number = 0;
  latestUpdatedAt: number = 0;
}

@ObservedV2
export class CompletedTimeBucketGroup {
  key: CompletedTimeBucketKey = 'earlier';
  @Trace label: string = '';
  @Trace rows: SidebarListRow[] = [];
}

export const SIDEBAR_SESSION_PAGE_SIZE: number = 25;

export function composeWorkspaceScopeKey(
  mode: string,
  region: string,
  accountId: string,
  deviceId: string,
  localOrigin: string = ''
): string {
  const normalizedMode: string = mode.trim();
  const normalizedRegion: string = region.trim();
  const normalizedAccount: string = accountId.trim();
  const normalizedDevice: string = normalizedMode === 'live_local'
    ? (localOrigin.trim().length > 0 ? localOrigin.trim() : deviceId.trim())
    : deviceId.trim();
  return `${normalizedMode}|${normalizedRegion}|${normalizedAccount}|${normalizedDevice}`;
}

export function composeWorkspaceIdentityKey(scopeKey: string, hostId: string, rawWorkspaceId: string): string {
  const scope: string = scopeKey.trim();
  const host: string = hostId.trim();
  const ws: string = rawWorkspaceId.trim();
  return `${scope}#h:${host}#w:${ws}`;
}

export function composeSessionIdentityKey(hostId: string, sessionId: string): string {
  return `${hostId.trim()}#${sessionId.trim()}`;
}

export function isWorkspaceGroupMovable(group: ProjectSessionGroup): boolean {
  return group.tier !== WorkspaceSortTier.Active;
}

export function nextPinnedWorkspaceIds(
  pinnedIds: string[],
  identityKey: string,
  legacyRawWorkspaceId: string,
  hostId: string
): string[] {
  const key: string = identityKey.trim();
  const legacy: string = hostId.trim().length === 0 ? legacyRawWorkspaceId.trim() : '';
  const currentlyPinned: boolean = (key.length > 0 && pinnedIds.indexOf(key) >= 0) ||
    (legacy.length > 0 && pinnedIds.indexOf(legacy) >= 0);
  const filtered: string[] = pinnedIds.filter((id: string): boolean =>
    id !== key && (legacy.length === 0 || id !== legacy)
  );
  if (currentlyPinned) {
    return filtered;
  }
  if (key.length > 0) {
    filtered.push(key);
  }
  return filtered;
}

const DEMO_DEVICE_IDS: string[] = ['demo-macbook-pro-m4', 'demo-studio-m2-ultra'];
const ACTIVE_SCOPE: string = 'a';
const DONE_SCOPE: string = 'd';

export function relayRegionLabel(region: RelayRegion): string {
  return region === 'global' ? '海外' : '国内';
}

export function relayRegionHost(region: RelayRegion): string {
  return region === 'global' ? 'code-rc.kimi.ai' : 'code-rc.kimi.com';
}

export function isDemoRelayDeviceId(deviceId: string): boolean {
  const trimmed: string = deviceId.trim();
  if (trimmed.length === 0) {
    return true;
  }
  return DEMO_DEVICE_IDS.indexOf(trimmed) >= 0 || trimmed.startsWith('demo-');
}

export function resolveDeviceTone(device: RcDevice): DeviceTone {
  if (device.status === 'deactivated') {
    return 'deactivated';
  }
  if (device.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
    return 'sleeping';
  }
  if (device.status === 'online' && device.connectionHealth === ConnectionHealthState.ONLINE) {
    return 'online';
  }
  return 'offline';
}

export function describeDeviceTone(tone: DeviceTone): string {
  if (tone === 'online') {
    return '在线 · 通道已加密';
  }
  if (tone === 'sleeping') {
    return 'HTTP 504 · 电脑休眠或合盖';
  }
  if (tone === 'deactivated') {
    return '已下线 · 需在电脑端重新配对';
  }
  return '离线 · 等待下一次探活';
}

export function describePlatform(platform: DevicePlatform): string {
  if (platform === 'darwin') {
    return 'macOS';
  }
  if (platform === 'win32') {
    return 'Windows';
  }
  if (platform === 'linux') {
    return 'Linux';
  }
  return '未知平台';
}

export function describeSshStatus(status: SshHostStatus): string {
  if (status === 'ready') {
    return '已连接';
  }
  if (status === 'connecting') {
    return '连接中';
  }
  if (status === 'disconnected') {
    return '已断开';
  }
  return '待连接';
}

export function isSshStatusHealthy(status: SshHostStatus): boolean {
  return status === 'ready';
}

export function findDemoDevice(devices: RcDevice[]): RcDevice | undefined {
  for (let i = 0; i < devices.length; i++) {
    if (devices[i].isDemoDevice && devices[i].deviceId === 'demo-macbook-pro-m4') {
      return devices[i];
    }
  }
  for (let i = 0; i < devices.length; i++) {
    if (devices[i].isDemoDevice) {
      return devices[i];
    }
  }
  return undefined;
}

export function findDeviceById(devices: RcDevice[], deviceId: string): RcDevice | undefined {
  for (let i = 0; i < devices.length; i++) {
    if (devices[i].deviceId === deviceId) {
      return devices[i];
    }
  }
  return undefined;
}

export function isUuidLike(value: string): boolean {
  const trimmed: string = value.trim();
  if (trimmed.length === 0) {
    return false;
  }
  return UUID_PATTERN.test(trimmed);
}

export function shouldBackfillDeviceName(currentName: string, activeDeviceId: string): boolean {
  const trimmedName: string = currentName.trim();
  const trimmedId: string = activeDeviceId.trim();
  if (trimmedId.length === 0) {
    return false;
  }
  return trimmedName.length === 0 || trimmedName === trimmedId || isUuidLike(trimmedName);
}

export function pickFriendlyDeviceName(
  deviceId: string,
  alias: string = '',
  displayName: string = '',
  hostname: string = ''
): string {
  const trimmedId: string = deviceId.trim();
  const candidates: string[] = [alias, displayName, hostname];
  for (let i: number = 0; i < candidates.length; i++) {
    const candidate: string = candidates[i].trim();
    if (candidate.length === 0) {
      continue;
    }
    if (trimmedId.length > 0 && candidate === trimmedId) {
      continue;
    }
    if (isUuidLike(candidate)) {
      continue;
    }
    return candidate;
  }
  return '';
}

export function resolveSyncedActiveDeviceName(
  currentName: string,
  activeDeviceId: string,
  devices: RcDevice[],
  fallbackAlias: string = ''
): string {
  if (!shouldBackfillDeviceName(currentName, activeDeviceId)) {
    return '';
  }
  const matched: RcDevice | undefined = findDeviceById(devices, activeDeviceId);
  if (matched !== undefined) {
    const friendly: string = pickFriendlyDeviceName(matched.deviceId, matched.alias);
    if (friendly.length > 0) {
      return friendly;
    }
  }
  return pickFriendlyDeviceName(activeDeviceId, fallbackAlias);
}

export function hostDevicesOnly(devices: RcDevice[]): RcDevice[] {
  return devices.filter((device: RcDevice) => !device.isDemoDevice && !isDemoRelayDeviceId(device.deviceId));
}

// 设备/主机行同样按 id 原地对账：保持 @ObservedV2 实例身份，行组件才能在不重建时读到新状态。
export function mergeDevices(previous: RcDevice[], next: RcDevice[]): RcDevice[] {
  if (previous.length === 0) {
    return next;
  }
  const byId: Map<string, RcDevice> = new Map<string, RcDevice>();
  for (let i = 0; i < previous.length; i++) {
    byId.set(previous[i].deviceId, previous[i]);
  }
  const merged: RcDevice[] = [];
  for (let i = 0; i < next.length; i++) {
    const fresh: RcDevice = next[i];
    const existing: RcDevice | undefined = byId.get(fresh.deviceId);
    if (existing === undefined) {
      merged.push(fresh);
      continue;
    }
    existing.alias = fresh.alias;
    existing.clientVersion = fresh.clientVersion;
    existing.platform = fresh.platform;
    existing.status = fresh.status;
    existing.localBaseUrl = fresh.localBaseUrl;
    existing.createdAt = fresh.createdAt;
    existing.updatedAt = fresh.updatedAt;
    existing.lastRemoteAccessAt = fresh.lastRemoteAccessAt;
    existing.connectionHealth = fresh.connectionHealth;
    existing.isDemoDevice = fresh.isDemoDevice;
    merged.push(existing);
  }
  return merged;
}

export function mergeSshHosts(previous: SshHostItem[], next: SshHostItem[]): SshHostItem[] {
  if (previous.length === 0) {
    return next;
  }
  const byId: Map<string, SshHostItem> = new Map<string, SshHostItem>();
  for (let i = 0; i < previous.length; i++) {
    byId.set(previous[i].id, previous[i]);
  }
  const merged: SshHostItem[] = [];
  for (let i = 0; i < next.length; i++) {
    const fresh: SshHostItem = next[i];
    const existing: SshHostItem | undefined = byId.get(fresh.id);
    if (existing === undefined) {
      merged.push(fresh);
      continue;
    }
    existing.host = fresh.host;
    existing.identityFile = fresh.identityFile;
    existing.remoteBin = fresh.remoteBin;
    existing.name = fresh.name;
    existing.enabled = fresh.enabled;
    existing.status = fresh.status;
    existing.remoteVersion = fresh.remoteVersion;
    existing.connectError = fresh.connectError;
    existing.connectFailure = fresh.connectFailure;
    merged.push(existing);
  }
  return merged;
}

export function countOnlineDevices(devices: RcDevice[]): number {
  let count: number = 0;
  for (let i = 0; i < devices.length; i++) {
    if (resolveDeviceTone(devices[i]) === 'online') {
      count = count + 1;
    }
  }
  return count;
}

function normalizeWorkspaceRoot(pathText: string): string {
  const trimmed: string = pathText.trim().replace(/\/+$/, '');
  return trimmed.length === 0 && pathText.trim().startsWith('/') ? '/' : trimmed;
}

export function cleanSessionDisplayTitle(raw: string): string {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return '';
  }
  const stripped: string = trimmed.replace(/^(?:\[redacted\]\s*)+/i, '').trim();
  return stripped.length > 0 ? stripped : trimmed;
}

export function workspaceNameFor(workspaces: WorkspaceItem[], workspaceId: string, fallbackCwd: string = ''): string {
  for (let i = 0; i < workspaces.length; i++) {
    if (workspaces[i].id === workspaceId) {
      const name: string = workspaces[i].name;
      return name.length > 0 ? name : workspaces[i].root;
    }
  }
  const normCwd: string = normalizeWorkspaceRoot(fallbackCwd);
  if (normCwd.length > 0) {
    for (let i = 0; i < workspaces.length; i++) {
      if (normalizeWorkspaceRoot(workspaces[i].root) === normCwd) {
        const name: string = workspaces[i].name;
        return name.length > 0 ? name : workspaces[i].root;
      }
    }
    return directoryLeafLabel(normCwd);
  }
  if (workspaceId.startsWith('wm_')) {
    return '桌面会话';
  }
  return workspaceId;
}

// Both tabs rely on the real `archived` flag and drop prompt-less drafts, so one remote session
// never shows up twice as "empty draft + real conversation".
export function sessionListQuery(tab: SessionFilterTab, pageSize: number = SIDEBAR_SESSION_PAGE_SIZE): SessionListQuery {
  if (tab === 'done') {
    return {
      archived: 'true',
      includeArchive: true,
      hasPrompt: true,
      includeHosts: true,
      includeGit: true,
      sort: 'updated_at_desc',
      pageSize: pageSize
    };
  }
  return {
    archived: 'false',
    includeArchive: false,
    hasPrompt: true,
    includeHosts: true,
    includeGit: true,
    sort: 'updated_at_desc',
    pageSize: pageSize
  };
}

export interface SidebarPageAppendResult {
  sessions: SessionSummary[];
  addedCount: number;
  hasMore: boolean;
  nextPageToken: string;
}

export interface SidebarSessionRefreshResult {
  items: SessionSummary[];
  hasMore: boolean;
  nextPageToken: string;
  loadedPages: number;
  preservedTailOnPartialFailure: boolean;
}

export interface SessionPageFetchCallbacks {
  fetchFirstPage: () => Promise<SessionListResponse>;
  fetchNextPage: (pageToken: string) => Promise<SessionListResponse>;
  reconcilePage: (items: SessionSummary[]) => SessionSummary[];
  isCancelled: () => boolean;
}

export function mergeSessionPages(
  existing: SessionSummary[],
  incoming: SessionSummary[]
): SessionSummary[] {
  const indexByKey: Map<string, number> = new Map<string, number>();
  const merged: SessionSummary[] = [];
  for (let i: number = 0; i < existing.length; i++) {
    const item: SessionSummary = existing[i];
    const key: string = composeSessionIdentityKey(item.hostId, item.id);
    if (!indexByKey.has(key)) {
      indexByKey.set(key, merged.length);
      merged.push(item);
    } else {
      const idx: number = indexByKey.get(key) ?? 0;
      mergeSessionSummaryInto(merged[idx], item);
    }
  }
  for (let i: number = 0; i < incoming.length; i++) {
    const item: SessionSummary = incoming[i];
    const key: string = composeSessionIdentityKey(item.hostId, item.id);
    const existingIdx: number | undefined = indexByKey.get(key);
    if (existingIdx !== undefined) {
      mergeSessionSummaryInto(merged[existingIdx], item);
    } else {
      indexByKey.set(key, merged.length);
      merged.push(item);
    }
  }
  return merged;
}

export function applySessionPageAppend(
  existing: SessionSummary[],
  pageItems: SessionSummary[],
  responseHasMore: boolean,
  responseNextPageToken?: string
): SidebarPageAppendResult {
  const prevKeys: Set<string> = new Set<string>();
  for (let i: number = 0; i < existing.length; i++) {
    prevKeys.add(composeSessionIdentityKey(existing[i].hostId, existing[i].id));
  }
  const merged: SessionSummary[] = mergeSessionPages(existing, pageItems);
  let addedCount: number = 0;
  for (let i: number = 0; i < merged.length; i++) {
    const key: string = composeSessionIdentityKey(merged[i].hostId, merged[i].id);
    if (!prevKeys.has(key)) {
      addedCount += 1;
    }
  }
  const nextToken: string = (responseNextPageToken ?? '').trim();
  const hasMore: boolean = responseHasMore && nextToken.length > 0;
  return {
    sessions: merged,
    addedCount: addedCount,
    hasMore: hasMore,
    nextPageToken: hasMore ? nextToken : ''
  };
}

export function mergeFirstPageRefreshWithTail(
  existing: SessionSummary[],
  refreshedPrefix: SessionSummary[],
  prefixHasMore: boolean,
  prefixNextToken: string | undefined,
  existingHasMore: boolean,
  existingNextToken: string,
  existingLoadedPages: number,
  shouldDropExisting?: (item: SessionSummary) => boolean,
  isProtectedExisting?: (item: SessionSummary) => boolean
): SidebarSessionRefreshResult {
  const normalizedPrefix: SessionSummary[] = mergeSessionPages([], refreshedPrefix);
  const cleanPrefixToken: string = (prefixNextToken ?? '').trim();
  const hasPrefixMore: boolean = prefixHasMore && cleanPrefixToken.length > 0;
  if (!hasPrefixMore) {
    return {
      items: normalizedPrefix,
      hasMore: false,
      nextPageToken: '',
      loadedPages: 1,
      preservedTailOnPartialFailure: false
    };
  }
  const targetPages: number = Math.max(1, Math.floor(existingLoadedPages));
  if (targetPages <= 1 && existing.length <= normalizedPrefix.length) {
    return {
      items: normalizedPrefix,
      hasMore: hasPrefixMore,
      nextPageToken: cleanPrefixToken,
      loadedPages: 1,
      preservedTailOnPartialFailure: false
    };
  }
  const prefixKeys: Set<string> = new Set<string>();
  let prefixMinTimeMs: number = 0;
  for (let i: number = 0; i < normalizedPrefix.length; i++) {
    const item: SessionSummary = normalizedPrefix[i];
    prefixKeys.add(composeSessionIdentityKey(item.hostId, item.id));
    const ts: number = parseSessionTimestampMs(item.updatedAt);
    if (ts > 0 && (prefixMinTimeMs === 0 || ts < prefixMinTimeMs)) {
      prefixMinTimeMs = ts;
    }
  }
  const survivingExisting: SessionSummary[] = [];
  for (let i: number = 0; i < existing.length; i++) {
    const item: SessionSummary = existing[i];
    if (shouldDropExisting !== undefined && shouldDropExisting(item)) {
      continue;
    }
    const key: string = composeSessionIdentityKey(item.hostId, item.id);
    if (!prefixKeys.has(key) && prefixMinTimeMs > 0) {
      const itemTimeMs: number = parseSessionTimestampMs(item.updatedAt);
      const protectedItem: boolean = isProtectedExisting !== undefined && isProtectedExisting(item);
      if (itemTimeMs > prefixMinTimeMs && !protectedItem) {
        continue;
      }
    }
    survivingExisting.push(item);
  }
  const merged: SessionSummary[] = mergeSessionPages(normalizedPrefix, survivingExisting);
  const cleanExistingToken: string = existingNextToken.trim();
  const keepExistingMore: boolean = existingHasMore && cleanExistingToken.length > 0;
  return {
    items: merged,
    hasMore: keepExistingMore,
    nextPageToken: keepExistingMore ? cleanExistingToken : '',
    loadedPages: targetPages,
    preservedTailOnPartialFailure: true
  };
}

export async function refreshSessionPagesToDepth(
  resolveTargetPages: () => number,
  existing: SessionSummary[],
  existingHasMore: boolean,
  existingNextPageToken: string,
  callbacks: SessionPageFetchCallbacks,
  shouldDropExistingOnFallback?: (item: SessionSummary) => boolean,
  isProtectedExistingOnFallback?: (item: SessionSummary) => boolean
): Promise<SidebarSessionRefreshResult | undefined> {
  const firstResponse: SessionListResponse = await callbacks.fetchFirstPage();
  if (callbacks.isCancelled()) {
    return undefined;
  }
  const firstReconciled: SessionSummary[] = callbacks.reconcilePage(firstResponse.items);
  let merged: SessionSummary[] = mergeSessionPages([], firstReconciled);
  let nextToken: string = (firstResponse.nextPageToken ?? '').trim();
  let hasMore: boolean = firstResponse.hasMore && nextToken.length > 0;
  let pagesFetched: number = 1;
  const seenTokens: Set<string> = new Set<string>();

  while (pagesFetched < Math.max(1, Math.floor(resolveTargetPages())) &&
    hasMore && nextToken.length > 0 && !seenTokens.has(nextToken)) {
    seenTokens.add(nextToken);
    try {
      const nextResponse: SessionListResponse = await callbacks.fetchNextPage(nextToken);
      if (callbacks.isCancelled()) {
        return undefined;
      }
      const nextReconciled: SessionSummary[] = callbacks.reconcilePage(nextResponse.items);
      const appended: SidebarPageAppendResult = applySessionPageAppend(
        merged,
        nextReconciled,
        nextResponse.hasMore,
        nextResponse.nextPageToken
      );
      merged = appended.sessions;
      hasMore = appended.hasMore;
      nextToken = appended.nextPageToken;
      pagesFetched += 1;
    } catch (_err) {
      if (callbacks.isCancelled()) {
        return undefined;
      }
      return mergeFirstPageRefreshWithTail(
        existing,
        merged,
        hasMore,
        nextToken,
        existingHasMore,
        existingNextPageToken,
        Math.max(pagesFetched, Math.floor(resolveTargetPages())),
        shouldDropExistingOnFallback,
        isProtectedExistingOnFallback
      );
    }
  }

  return {
    items: merged,
    hasMore: hasMore,
    nextPageToken: hasMore ? nextToken : '',
    loadedPages: pagesFetched,
    preservedTailOnPartialFailure: false
  };
}

export function sessionMatchesQuery(session: SessionSummary, query: string): boolean {
  const keyword: string = query.trim().toLowerCase();
  if (keyword.length === 0) {
    return true;
  }
  const title: string = session.title.toLowerCase();
  const prompt: string = session.lastPrompt.toLowerCase();
  const branch: string = session.git !== undefined && session.git.branch !== undefined
    ? session.git.branch.toLowerCase()
    : '';
  return title.includes(keyword) || prompt.includes(keyword) || branch.includes(keyword);
}

// 服务端全文检索只返回命中会话 ID，用它收敛列表；本地标题/提示过滤继续作为兜底
// （索引构建中、离线 504 或检索失败时侧栏仍有即时结果）。
export function filterSessionsByIds(sessions: SessionSummary[], ids: string[]): SessionSummary[] {
  const result: SessionSummary[] = [];
  for (let i = 0; i < sessions.length; i++) {
    if (ids.indexOf(sessions[i].id) >= 0) {
      result.push(sessions[i]);
    }
  }
  return result;
}

export function isSessionPinned(pinnedIds: string[], sessionId: string): boolean {
  for (let i = 0; i < pinnedIds.length; i++) {
    if (pinnedIds[i] === sessionId) {
      return true;
    }
  }
  return false;
}

export function withPinnedSession(pinnedIds: string[], sessionId: string): string[] {
  if (isSessionPinned(pinnedIds, sessionId)) {
    return pinnedIds;
  }
  const next: string[] = pinnedIds.slice();
  next.push(sessionId);
  return next;
}

export function withoutPinnedSession(pinnedIds: string[], sessionId: string): string[] {
  const next: string[] = [];
  for (let i = 0; i < pinnedIds.length; i++) {
    if (pinnedIds[i] !== sessionId) {
      next.push(pinnedIds[i]);
    }
  }
  return next;
}

export function containsId(ids: string[], target: string): boolean {
  for (let i = 0; i < ids.length; i++) {
    if (ids[i] === target) {
      return true;
    }
  }
  return false;
}

export function sortSessionsByRecency(items: SessionSummary[]): SessionSummary[] {
  return items.slice().sort(compareSessionRecency);
}

export function isSessionRunning(session: SessionSummary): boolean {
  return !session.archived && (session.activity === 'turn' || session.activity === 'background');
}

function sessionPriority(session: SessionSummary): number {
  if (session.pendingInteraction === 'approval' || session.pendingInteraction === 'question') {
    return 2;
  }
  return isSessionRunning(session) ? 1 : 0;
}

function compareSessionRecency(left: SessionSummary, right: SessionSummary): number {
  if (left.updatedAt !== right.updatedAt) {
    return left.updatedAt < right.updatedAt ? 1 : -1;
  }
  return left.id.localeCompare(right.id);
}

function compareActiveSessions(left: SessionSummary, right: SessionSummary): number {
  return sessionPriority(right) - sessionPriority(left) || compareSessionRecency(left, right);
}

export function orderSessionsForList(sessions: SessionSummary[], pinnedIds: string[]): SessionSummary[] {
  const ordered: SessionSummary[] = sortSessionsByRecency(sessions);
  const pinned: SessionSummary[] = [];
  const rest: SessionSummary[] = [];
  for (let i = 0; i < ordered.length; i++) {
    if (isSessionPinned(pinnedIds, ordered[i].id)) {
      pinned.push(ordered[i]);
    } else {
      rest.push(ordered[i]);
    }
  }
  return pinned.concat(rest);
}

export function branchLabel(session: SessionSummary): string {
  if (session.git !== undefined && session.git.branch !== undefined && session.git.branch.length > 0) {
    return session.git.branch;
  }
  if (session.cwd.length > 0) {
    return session.cwd;
  }
  return '未绑定工作目录';
}

export function sessionSubtitle(session: SessionSummary, workspaceName: string): string {
  if (session.git !== undefined && session.git.branch !== undefined && session.git.branch.length > 0) {
    return `${workspaceName} · ${session.git.branch}`;
  }
  return workspaceName;
}

export function resolveActivityLabel(session: SessionSummary): string {
  if (session.archived) {
    return '';
  }
  if (session.pendingInteraction === 'approval') {
    return '待审批';
  }
  if (session.pendingInteraction === 'question') {
    return '待回答';
  }
  if (session.activity === 'turn') {
    return '执行中';
  }
  if (session.activity === 'background') {
    return '后台任务';
  }
  return '';
}

export function sessionFilterLabel(tab: SessionFilterTab): string {
  return tab === 'done' ? '已完成' : '进行中';
}

export function completedGroupModeLabel(mode: CompletedGroupMode): string {
  return mode === 'time' ? '按时间' : '按项目';
}

export function completedTimeBucketLabel(key: CompletedTimeBucketKey): string {
  if (key === 'today') {
    return '今天';
  }
  if (key === 'yesterday') {
    return '昨天';
  }
  if (key === 'this_week') {
    return '本周';
  }
  return '更早';
}

export function classifyCompletedTimeBucket(isoText: string, nowMs: number = Date.now()): CompletedTimeBucketKey {
  const trimmed: string = isoText.trim();
  if (trimmed.length === 0) {
    return 'earlier';
  }
  const parsedMs: number = Date.parse(trimmed);
  if (Number.isNaN(parsedMs)) {
    return 'earlier';
  }
  const now: Date = new Date(nowMs);
  const todayStartMs: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  if (parsedMs >= todayStartMs) {
    return 'today';
  }
  const yesterdayStartMs: number = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1).getTime();
  if (parsedMs >= yesterdayStartMs) {
    return 'yesterday';
  }
  const daysSinceMonday: number = (now.getDay() + 6) % 7;
  const weekStartMs: number = new Date(now.getFullYear(), now.getMonth(), now.getDate() - daysSinceMonday).getTime();
  if (parsedMs >= weekStartMs) {
    return 'this_week';
  }
  return 'earlier';
}

export function buildCompletedProjectGroups(
  workspaces: WorkspaceItem[],
  sessions: SessionSummary[],
  scopeKey: string = ''
): ProjectSessionGroup[] {
  const wsById: Map<string, WorkspaceItem> = new Map<string, WorkspaceItem>();
  const wsByRoot: Map<string, WorkspaceItem> = new Map<string, WorkspaceItem>();
  for (let i: number = 0; i < workspaces.length; i++) {
    const ws: WorkspaceItem = workspaces[i];
    wsById.set(`${ws.hostId}#${ws.id}`, ws);
    const normRoot: string = normalizeWorkspaceRoot(ws.root);
    if (normRoot.length > 0 && !wsByRoot.has(`${ws.hostId}#${normRoot}`)) {
      wsByRoot.set(`${ws.hostId}#${normRoot}`, ws);
    }
  }

  const byKey: Map<string, ProjectSessionGroup> = new Map<string, ProjectSessionGroup>();
  for (let i: number = 0; i < sessions.length; i++) {
    const session: SessionSummary = sessions[i];
    if (!session.archived) {
      continue;
    }
    const normCwd: string = normalizeWorkspaceRoot(session.cwd);
    let matchedWs: WorkspaceItem | undefined = wsById.get(`${session.hostId}#${session.workspaceId}`);
    if (matchedWs === undefined && normCwd.length > 0) {
      matchedWs = wsByRoot.get(`${session.hostId}#${normCwd}`);
    }
    const groupWorkspaceId: string = matchedWs !== undefined
      ? matchedWs.id
      : (normCwd.length > 0 && session.workspaceId.startsWith('wm_')
        ? `cwd:${session.hostId}:${normCwd}`
        : session.workspaceId);
    const identityKey: string = composeWorkspaceIdentityKey(scopeKey, session.hostId, groupWorkspaceId);
    let group: ProjectSessionGroup | undefined = byKey.get(identityKey);
    if (group === undefined) {
      group = new ProjectSessionGroup();
      group.workspaceId = groupWorkspaceId;
      group.hostId = session.hostId;
      group.identityKey = identityKey;
      group.name = matchedWs !== undefined
        ? (matchedWs.name.length > 0 ? matchedWs.name : matchedWs.root)
        : (normCwd.length > 0
          ? directoryLeafLabel(normCwd)
          : (session.workspaceId.startsWith('wm_') ? '桌面会话' : session.workspaceId));
      byKey.set(identityKey, group);
    }
    group.sessions.push(session);
    const ts: string = session.updatedAt.trim().length > 0 ? session.updatedAt : session.archivedAt;
    group.latestUpdatedAt = Math.max(group.latestUpdatedAt, Date.parse(ts) || 0);
  }

  const groups: ProjectSessionGroup[] = Array.from(byKey.values());
  return groups.sort((left: ProjectSessionGroup, right: ProjectSessionGroup): number => {
    if (right.latestUpdatedAt !== left.latestUpdatedAt) {
      return right.latestUpdatedAt - left.latestUpdatedAt;
    }
    const byName: number = left.name.localeCompare(right.name);
    return byName !== 0 ? byName : left.identityKey.localeCompare(right.identityKey);
  });
}

export function buildCompletedProjectSidebarRows(
  groups: ProjectSessionGroup[],
  pinnedIds: string[],
  workspaces: WorkspaceItem[],
  expandedProjectKeys: string[],
  query: string,
  remoteMatchIds: string[] | undefined
): SidebarListRow[] {
  const rows: SidebarListRow[] = [];
  const remoteMatches: Set<string> | undefined = remoteMatchIds === undefined
    ? undefined : new Set<string>(remoteMatchIds);
  const hasActiveSearch: boolean = query.trim().length > 0 || remoteMatches !== undefined;
  for (let i: number = 0; i < groups.length; i++) {
    const group: ProjectSessionGroup = groups[i];
    const matched: SessionSummary[] = [];
    for (let j: number = 0; j < group.sessions.length; j++) {
      const session: SessionSummary = group.sessions[j];
      if (!(remoteMatches !== undefined ? remoteMatches.has(session.id) : sessionMatchesQuery(session, query))) {
        continue;
      }
      matched.push(session);
    }
    if (matched.length === 0) {
      continue;
    }
    const ordered: SessionSummary[] = orderSessionsForList(matched, pinnedIds);
    const header: SidebarListRow = new SidebarListRow();
    header.kind = 'group_header';
    header.key = `${DONE_SCOPE}#g#${group.identityKey}`;
    header.workspaceId = group.workspaceId;
    header.workspaceKey = group.identityKey;
    header.headerName = group.name;
    header.headerCount = ordered.length;
    header.headerRunningCount = 0;
    header.headerPinned = false;
    header.headerCollapsed = hasActiveSearch ? false : !containsId(expandedProjectKeys, group.identityKey);
    header.headerIsSsh = group.hostId.length > 0;
    header.headerHostId = group.hostId;
    rows.push(header);
    if (!header.headerCollapsed) {
      for (let j: number = 0; j < ordered.length; j++) {
        rows.push(buildSessionRow(DONE_SCOPE, ordered[j], workspaces));
      }
    }
  }
  return rows;
}

export function buildCompletedTimeBucketGroups(
  sessions: SessionSummary[],
  pinnedIds: string[],
  workspaces: WorkspaceItem[],
  query: string,
  remoteMatchIds: string[] | undefined,
  nowMs: number = Date.now()
): CompletedTimeBucketGroup[] {
  const remoteMatches: Set<string> | undefined = remoteMatchIds === undefined
    ? undefined : new Set<string>(remoteMatchIds);
  const buckets: Map<CompletedTimeBucketKey, SessionSummary[]> = new Map<CompletedTimeBucketKey, SessionSummary[]>();
  for (let i: number = 0; i < COMPLETED_TIME_BUCKET_ORDER.length; i++) {
    buckets.set(COMPLETED_TIME_BUCKET_ORDER[i], []);
  }
  for (let i: number = 0; i < sessions.length; i++) {
    const session: SessionSummary = sessions[i];
    if (!session.archived) {
      continue;
    }
    if (!(remoteMatches !== undefined ? remoteMatches.has(session.id) : sessionMatchesQuery(session, query))) {
      continue;
    }
    const ts: string = session.updatedAt.trim().length > 0 ? session.updatedAt : session.archivedAt;
    const bucketKey: CompletedTimeBucketKey = classifyCompletedTimeBucket(ts, nowMs);
    const list: SessionSummary[] | undefined = buckets.get(bucketKey);
    if (list !== undefined) {
      list.push(session);
    }
  }

  const groups: CompletedTimeBucketGroup[] = [];
  for (let i: number = 0; i < COMPLETED_TIME_BUCKET_ORDER.length; i++) {
    const key: CompletedTimeBucketKey = COMPLETED_TIME_BUCKET_ORDER[i];
    const items: SessionSummary[] = buckets.get(key) ?? [];
    if (items.length === 0) {
      continue;
    }
    const ordered: SessionSummary[] = orderSessionsForList(items, pinnedIds);
    const group: CompletedTimeBucketGroup = new CompletedTimeBucketGroup();
    group.key = key;
    group.label = completedTimeBucketLabel(key);
    group.rows = ordered.map((session: SessionSummary): SidebarListRow =>
      buildSessionRow(DONE_SCOPE, session, workspaces)
    );
    groups.push(group);
  }
  return groups;
}

export function mergeCompletedTimeBucketGroups(
  previous: CompletedTimeBucketGroup[],
  next: CompletedTimeBucketGroup[]
): CompletedTimeBucketGroup[] {
  if (previous.length === 0) {
    return next;
  }
  const byKey: Map<CompletedTimeBucketKey, CompletedTimeBucketGroup> =
    new Map<CompletedTimeBucketKey, CompletedTimeBucketGroup>();
  for (let i: number = 0; i < previous.length; i++) {
    byKey.set(previous[i].key, previous[i]);
  }
  const merged: CompletedTimeBucketGroup[] = [];
  for (let i: number = 0; i < next.length; i++) {
    const fresh: CompletedTimeBucketGroup = next[i];
    const existing: CompletedTimeBucketGroup | undefined = byKey.get(fresh.key);
    if (existing === undefined) {
      merged.push(fresh);
      continue;
    }
    existing.label = fresh.label;
    existing.rows = mergeSidebarRows(existing.rows, fresh.rows);
    merged.push(existing);
  }
  return merged;
}

export function buildArchivedSessions(
  sessions: SessionSummary[],
  pinnedIds: string[],
  query: string
): SessionSummary[] {
  const matched: SessionSummary[] = [];
  for (let i: number = 0; i < sessions.length; i++) {
    const session: SessionSummary = sessions[i];
    if (!session.archived) {
      continue;
    }
    if (!sessionMatchesQuery(session, query)) {
      continue;
    }
    matched.push(session);
  }
  return orderSessionsForList(matched, pinnedIds);
}

export function buildProjectGroups(
  workspaces: WorkspaceItem[],
  sessions: SessionSummary[],
  pinnedWorkspaceIds: string[],
  customWorkspaceOrder: string[],
  scopeKey: string = ''
): ProjectSessionGroup[] {
  const byId: Map<string, ProjectSessionGroup> = new Map<string, ProjectSessionGroup>();
  const byRoot: Map<string, ProjectSessionGroup> = new Map<string, ProjectSessionGroup>();
  for (let i = 0; i < workspaces.length; i++) {
    const ws: WorkspaceItem = workspaces[i];
    const group: ProjectSessionGroup = new ProjectSessionGroup();
    group.workspaceId = ws.id;
    group.name = ws.name.length > 0 ? ws.name : ws.root;
    group.hostId = ws.hostId;
    group.identityKey = composeWorkspaceIdentityKey(scopeKey, ws.hostId, ws.id);
    byId.set(`${ws.hostId}#${ws.id}`, group);
    const normRoot: string = normalizeWorkspaceRoot(ws.root);
    if (normRoot.length > 0 && !byRoot.has(`${ws.hostId}#${normRoot}`)) {
      byRoot.set(`${ws.hostId}#${normRoot}`, group);
    }
  }

  for (let i = 0; i < sessions.length; i++) {
    const session: SessionSummary = sessions[i];
    if (session.archived) {
      continue;
    }
    const normCwd: string = normalizeWorkspaceRoot(session.cwd);
    let group: ProjectSessionGroup | undefined = byId.get(`${session.hostId}#${session.workspaceId}`);
    if (group === undefined && normCwd.length > 0) {
      group = byRoot.get(`${session.hostId}#${normCwd}`);
    }
    if (group === undefined) {
      const groupKey: string = normCwd.length > 0 && session.workspaceId.startsWith('wm_')
        ? `cwd:${session.hostId}:${normCwd}`
        : session.workspaceId;
      group = byId.get(`${session.hostId}#${groupKey}`);
      if (group === undefined) {
        group = new ProjectSessionGroup();
        group.workspaceId = groupKey;
        group.hostId = session.hostId;
        group.identityKey = composeWorkspaceIdentityKey(scopeKey, session.hostId, groupKey);
        group.name = normCwd.length > 0
          ? directoryLeafLabel(normCwd)
          : (session.workspaceId.startsWith('wm_') ? '桌面会话' : session.workspaceId);
        byId.set(`${session.hostId}#${groupKey}`, group);
        if (normCwd.length > 0) {
          byRoot.set(`${session.hostId}#${normCwd}`, group);
        }
      }
    }
    if (group.hostId.length === 0 && session.hostId.length > 0) {
      group.hostId = session.hostId;
      group.identityKey = composeWorkspaceIdentityKey(scopeKey, group.hostId, group.workspaceId);
    }
    group.sessions.push(session);
    if (isSessionRunning(session)) {
      group.runningCount++;
    }
    group.priority = Math.max(group.priority, sessionPriority(session));
    group.latestUpdatedAt = Math.max(group.latestUpdatedAt, Date.parse(session.updatedAt) || 0);
  }

  const groups: ProjectSessionGroup[] = Array.from(byId.values());
  const pinRanks: Map<string, number> = workspaceRanks(pinnedWorkspaceIds);
  const customRanks: Map<string, number> = workspaceRanks(customWorkspaceOrder);
  for (let i = 0; i < groups.length; i++) {
    const group: ProjectSessionGroup = groups[i];
    group.pinned = resolveWorkspaceRank(group, pinRanks) < Number.MAX_SAFE_INTEGER;
    if (group.priority > 0) {
      group.tier = group.pinned ? WorkspaceSortTier.PinnedActive : WorkspaceSortTier.Active;
    } else {
      group.tier = group.pinned ? WorkspaceSortTier.PinnedIdle : WorkspaceSortTier.Idle;
    }
    group.sessions.sort(compareActiveSessions);
  }

  return groups.sort((left: ProjectSessionGroup, right: ProjectSessionGroup) => {
    if (left.tier !== right.tier) {
      return left.tier - right.tier;
    }
    if (left.tier !== WorkspaceSortTier.Active) {
      const manualDifference: number = compareWorkspaceRanks(left, right, customRanks);
      if (manualDifference !== 0) {
        return manualDifference;
      }
    }
    if (left.pinned) {
      const pinDifference: number = compareWorkspaceRanks(left, right, pinRanks);
      if (pinDifference !== 0) {
        return pinDifference;
      }
    }
    return right.priority - left.priority || right.latestUpdatedAt - left.latestUpdatedAt ||
      left.identityKey.localeCompare(right.identityKey);
  });
}

function workspaceRanks(ids: string[]): Map<string, number> {
  const ranks: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < ids.length; i++) {
    ranks.set(ids[i], i);
  }
  return ranks;
}

function resolveWorkspaceRank(group: ProjectSessionGroup, ranks: Map<string, number>): number {
  const compound: number | undefined = ranks.get(group.identityKey);
  if (compound !== undefined) {
    return compound;
  }
  if (group.hostId.length === 0) {
    const legacy: number | undefined = ranks.get(group.workspaceId);
    if (legacy !== undefined) {
      return legacy;
    }
  }
  return Number.MAX_SAFE_INTEGER;
}

function compareWorkspaceRanks(
  left: ProjectSessionGroup, right: ProjectSessionGroup, ranks: Map<string, number>
): number {
  return resolveWorkspaceRank(left, ranks) - resolveWorkspaceRank(right, ranks);
}

export function canMoveWorkspace(groups: ProjectSessionGroup[], index: number, distance: number): boolean {
  const nextIndex: number = index + distance;
  return index >= 0 && index < groups.length && nextIndex >= 0 && nextIndex < groups.length &&
    groups[index].tier !== WorkspaceSortTier.Active && groups[index].tier === groups[nextIndex].tier;
}

export function moveWorkspaceInOrder(
  groups: ProjectSessionGroup[], customWorkspaceOrder: string[], identityKey: string, distance: number
): string[] {
  const index: number = groups.findIndex((group: ProjectSessionGroup) =>
    group.identityKey === identityKey || group.workspaceId === identityKey
  );
  if (!canMoveWorkspace(groups, index, distance)) {
    return customWorkspaceOrder;
  }
  const next: string[] = groups.map((group: ProjectSessionGroup) => group.identityKey);
  const moved: string = next[index];
  next[index] = next[index + distance];
  next[index + distance] = moved;
  const visibleIds: Set<string> = new Set<string>(next);
  for (let i: number = 0; i < groups.length; i++) {
    if (groups[i].hostId.length === 0) {
      visibleIds.add(groups[i].workspaceId);
    }
  }
  return next.concat(customWorkspaceOrder.filter((id: string) => !visibleIds.has(id)));
}

export function reorderWorkspaceByIdentity(
  groups: ProjectSessionGroup[],
  customWorkspaceOrder: string[],
  movedIdentityKey: string,
  precedingIdentityKeys: string[],
  followingIdentityKeys: string[]
): string[] {
  const moved: ProjectSessionGroup | undefined = groups.find(
    (group: ProjectSessionGroup): boolean => group.identityKey === movedIdentityKey
  );
  if (moved === undefined || moved.tier === WorkspaceSortTier.Active) {
    return customWorkspaceOrder;
  }
  const tierKeys: string[] = [];
  for (let i: number = 0; i < groups.length; i++) {
    const group: ProjectSessionGroup = groups[i];
    if (group.tier === moved.tier && group.identityKey !== movedIdentityKey) {
      tierKeys.push(group.identityKey);
    }
  }
  if (tierKeys.length === 0) {
    return customWorkspaceOrder;
  }
  let insertAt: number = -1;
  for (let i: number = precedingIdentityKeys.length - 1; i >= 0; i--) {
    const idx: number = tierKeys.indexOf(precedingIdentityKeys[i]);
    if (idx >= 0) {
      insertAt = idx + 1;
      break;
    }
  }
  if (insertAt < 0) {
    for (let i: number = 0; i < followingIdentityKeys.length; i++) {
      const idx: number = tierKeys.indexOf(followingIdentityKeys[i]);
      if (idx >= 0) {
        insertAt = idx;
        break;
      }
    }
  }
  if (insertAt < 0) {
    insertAt = tierKeys.length;
  }
  const reorderedTier: string[] = tierKeys.slice();
  reorderedTier.splice(insertAt, 0, movedIdentityKey);

  const currentTier: string[] = [];
  for (let i: number = 0; i < groups.length; i++) {
    if (groups[i].tier === moved.tier) {
      currentTier.push(groups[i].identityKey);
    }
  }
  let changed: boolean = currentTier.length !== reorderedTier.length;
  if (!changed) {
    for (let i: number = 0; i < currentTier.length; i++) {
      if (currentTier[i] !== reorderedTier[i]) {
        changed = true;
        break;
      }
    }
  }
  if (!changed) {
    return customWorkspaceOrder;
  }

  const nextVisible: string[] = [];
  let tierCursor: number = 0;
  for (let i: number = 0; i < groups.length; i++) {
    const group: ProjectSessionGroup = groups[i];
    if (group.tier === moved.tier) {
      nextVisible.push(reorderedTier[tierCursor]);
      tierCursor += 1;
    } else {
      nextVisible.push(group.identityKey);
    }
  }
  const replacedSet: Set<string> = new Set<string>(nextVisible);
  for (let i: number = 0; i < groups.length; i++) {
    if (groups[i].hostId.length === 0) {
      replacedSet.add(groups[i].workspaceId);
    }
  }
  return nextVisible.concat(customWorkspaceOrder.filter((id: string): boolean => !replacedSet.has(id)));
}

export function buildSidebarRows(
  sessions: SessionSummary[],
  pinnedIds: string[],
  workspaces: WorkspaceItem[]
): SidebarListRow[] {
  const rows: SidebarListRow[] = [];
  const pinnedRows: SessionSummary[] = [];
  const restRows: SessionSummary[] = [];
  for (let i = 0; i < sessions.length; i++) {
    if (isSessionPinned(pinnedIds, sessions[i].id)) {
      pinnedRows.push(sessions[i]);
    } else {
      restRows.push(sessions[i]);
    }
  }

  if (pinnedRows.length > 0) {
    const header: SidebarListRow = new SidebarListRow();
    header.kind = 'pinned_header';
    header.key = 'd#pinned';
    header.headerCount = pinnedRows.length;
    rows.push(header);
    for (let i = 0; i < pinnedRows.length; i++) {
      rows.push(buildSessionRow(DONE_SCOPE, pinnedRows[i], workspaces));
    }
  }
  for (let i = 0; i < restRows.length; i++) {
    rows.push(buildSessionRow(DONE_SCOPE, restRows[i], workspaces));
  }
  return rows;
}

// 「进行中」把置顶会话单列在顶部，其余按所属项目（workspace）折叠分组，层级贴近 Kimi Code 原生侧栏。
export function buildProjectSidebarRows(
  groups: ProjectSessionGroup[],
  pinnedIds: string[],
  workspaces: WorkspaceItem[],
  collapsedIds: string[],
  query: string,
  remoteMatchIds: string[] | undefined
): SidebarListRow[] {
  const rows: SidebarListRow[] = [];
  const pinnedSessions: SessionSummary[] = [];
  const groupsRows: SidebarListRow[] = [];
  const pinnedSet: Set<string> = new Set<string>(pinnedIds);
  const remoteMatches: Set<string> | undefined = remoteMatchIds === undefined
    ? undefined : new Set<string>(remoteMatchIds);
  for (let i = 0; i < groups.length; i++) {
    const group: ProjectSessionGroup = groups[i];
    const groupSessions: SessionSummary[] = [];
    for (let j = 0; j < group.sessions.length; j++) {
      const session: SessionSummary = group.sessions[j];
      if (!(remoteMatches !== undefined ? remoteMatches.has(session.id) : sessionMatchesQuery(session, query))) {
        continue;
      }
      if (pinnedSet.has(session.id)) {
        pinnedSessions.push(session);
      } else {
        groupSessions.push(session);
      }
    }
    if (groupSessions.length === 0) {
      continue;
    }

    const header: SidebarListRow = new SidebarListRow();
    header.kind = 'group_header';
    header.key = `a#g#${group.identityKey}`;
    header.workspaceId = group.workspaceId;
    header.workspaceKey = group.identityKey;
    header.headerName = group.name;
    header.headerCount = groupSessions.length;
    header.headerRunningCount = group.runningCount;
    header.headerPinned = group.pinned;
    header.headerCollapsed = containsId(collapsedIds, group.identityKey);
    header.headerIsSsh = group.hostId.length > 0;
    header.headerHostId = group.hostId;
    groupsRows.push(header);
    if (!header.headerCollapsed) {
      for (let j = 0; j < groupSessions.length; j++) {
        groupsRows.push(buildSessionRow(ACTIVE_SCOPE, groupSessions[j], workspaces));
      }
    }
  }

  if (pinnedSessions.length > 0) {
    const header: SidebarListRow = new SidebarListRow();
    header.kind = 'pinned_header';
    header.key = 'a#pinned';
    header.headerCount = pinnedSessions.length;
    rows.push(header);
    pinnedSessions.sort(compareActiveSessions);
    for (let i = 0; i < pinnedSessions.length; i++) {
      rows.push(buildSessionRow(ACTIVE_SCOPE, pinnedSessions[i], workspaces));
    }
  }
  return rows.concat(groupsRows);
}

function buildSessionRow(
  scope: string,
  session: SessionSummary,
  workspaces: WorkspaceItem[]
): SidebarListRow {
  const row: SidebarListRow = new SidebarListRow();
  row.kind = 'session';
  row.session = session;
  // scope 区分页签，hostId + id 区分不同主机上的同名会话，避免跨主机分页合并时键碰撞。
  row.key = `${scope}#s#${session.hostId}#${session.id}`;
  row.workspaceName = workspaceNameFor(workspaces, session.workspaceId, session.cwd);
  row.workspaceId = session.workspaceId;
  return row;
}

// 按键复用旧行对象并写入新一轮字段：稳定键 + 可观察字段，列表节点只更新数据、不重建，
// 也不会把上一轮的标题/计数/折叠态留在屏幕上。
export function mergeSidebarRows(previous: SidebarListRow[], next: SidebarListRow[]): SidebarListRow[] {
  if (previous.length === 0) {
    return next;
  }
  const indexByKey: Map<string, SidebarListRow> = new Map<string, SidebarListRow>();
  for (let i = 0; i < previous.length; i++) {
    indexByKey.set(previous[i].key, previous[i]);
  }
  const merged: SidebarListRow[] = [];
  for (let i = 0; i < next.length; i++) {
    const fresh: SidebarListRow = next[i];
    const existing: SidebarListRow | undefined = indexByKey.get(fresh.key);
    if (existing === undefined) {
      merged.push(fresh);
      continue;
    }
    existing.session = fresh.session;
    existing.workspaceName = fresh.workspaceName;
    existing.workspaceId = fresh.workspaceId;
    existing.workspaceKey = fresh.workspaceKey;
    existing.headerName = fresh.headerName;
    existing.headerCount = fresh.headerCount;
    existing.headerRunningCount = fresh.headerRunningCount;
    existing.headerPinned = fresh.headerPinned;
    existing.headerCollapsed = fresh.headerCollapsed;
    existing.headerIsSsh = fresh.headerIsSsh;
    existing.headerHostId = fresh.headerHostId;
    merged.push(existing);
  }
  return merged;
}

function directoryLeafLabel(pathText: string): string {
  const trimmed: string = pathText.trim().replace(/\/+$/, '');
  if (trimmed.length === 0) {
    return pathText;
  }
  const slash: number = trimmed.lastIndexOf('/');
  return slash >= 0 && slash + 1 < trimmed.length ? trimmed.substring(slash + 1) : trimmed;
}

export function buildSessionTargetOptions(
  workspaces: WorkspaceItem[],
  sshHosts: SshHostItem[],
  sessions: SessionSummary[] = [],
  fallbackHomeCwd: string = '',
  recentRoots: string[] = []
): SessionTargetOption[] {
  const options: SessionTargetOption[] = [];
  const seenWorkspaceIds: Set<string> = new Set<string>();
  const seenLocalCwds: Set<string> = new Set<string>();
  for (let i = 0; i < workspaces.length; i++) {
    const ws: WorkspaceItem = workspaces[i];
    if (ws.hostId.length > 0) {
      continue;
    }
    if (ws.id.length > 0) {
      seenWorkspaceIds.add(ws.id);
    }
    if (ws.root.length > 0) {
      seenLocalCwds.add(ws.root);
    }
    options.push({
      key: `ws:${ws.id}`,
      label: ws.name.length > 0 ? ws.name : ws.root,
      detail: ws.root,
      workspaceId: ws.id,
      cwd: ws.root,
      hostId: ''
    });
  }
  for (let i = 0; i < sessions.length; i++) {
    const s: SessionSummary = sessions[i];
    if (s.hostId.length > 0) {
      continue;
    }
    const wsId: string = s.workspaceId.trim();
    const isDesktopContainerId: boolean = wsId.startsWith('wm_');
    const effectiveWsId: string = isDesktopContainerId ? '' : wsId;
    const cwd: string = s.cwd.trim();
    if (effectiveWsId.length === 0 && cwd.length === 0) {
      continue;
    }
    if ((effectiveWsId.length > 0 && seenWorkspaceIds.has(effectiveWsId)) ||
      (cwd.length > 0 && seenLocalCwds.has(cwd))) {
      continue;
    }
    if (effectiveWsId.length > 0) {
      seenWorkspaceIds.add(effectiveWsId);
    }
    if (cwd.length > 0) {
      seenLocalCwds.add(cwd);
    }
    options.push({
      key: effectiveWsId.length > 0 ? `ws:${effectiveWsId}` : `cwd:${cwd}`,
      label: cwd.length > 0 ? directoryLeafLabel(cwd) : effectiveWsId,
      detail: cwd.length > 0 ? cwd : effectiveWsId,
      workspaceId: effectiveWsId,
      cwd: cwd,
      hostId: ''
    });
  }
  for (let i = 0; i < recentRoots.length; i++) {
    const root: string = recentRoots[i].trim();
    if (root.length === 0 || seenLocalCwds.has(root)) {
      continue;
    }
    seenLocalCwds.add(root);
    options.push({
      key: `recent:${root}`,
      label: directoryLeafLabel(root),
      detail: root,
      workspaceId: '',
      cwd: root,
      hostId: ''
    });
  }
  const homeTrimmed: string = fallbackHomeCwd.trim();
  if (options.length === 0 && homeTrimmed.length > 0 && !seenLocalCwds.has(homeTrimmed)) {
    seenLocalCwds.add(homeTrimmed);
    options.push({
      key: 'home:local',
      label: '受控电脑主目录 (~)',
      detail: homeTrimmed,
      workspaceId: '',
      cwd: homeTrimmed,
      hostId: ''
    });
  }
  for (let i = 0; i < sshHosts.length; i++) {
    const host: SshHostItem = sshHosts[i];
    let workspaceId: string = '';
    let cwd: string = '';
    for (let j = 0; j < workspaces.length; j++) {
      if (workspaces[j].hostId === host.id) {
        workspaceId = workspaces[j].id;
        cwd = workspaces[j].root;
        break;
      }
    }
    if (workspaceId.length === 0 && cwd.length === 0) {
      for (let j = 0; j < sessions.length; j++) {
        if (sessions[j].hostId === host.id && (sessions[j].workspaceId.length > 0 || sessions[j].cwd.length > 0)) {
          workspaceId = sessions[j].workspaceId;
          cwd = sessions[j].cwd;
          break;
        }
      }
    }
    options.push({
      key: `ssh:${host.id}`,
      label: `${host.name.length > 0 ? host.name : host.host} (SSH)`,
      detail: cwd.length > 0 ? `${host.host} · ${cwd}` : host.host,
      workspaceId: workspaceId,
      cwd: cwd,
      hostId: host.id
    });
  }
  return options;
}

export interface SessionTargetOption {
  key: string;
  label: string;
  detail: string;
  workspaceId: string;
  cwd: string;
  hostId: string;
}

export type SessionUpdateKind = 'meta' | 'work';

export interface RealtimeSessionChangeOptions {
  updateKind?: SessionUpdateKind;
  titleChanged?: boolean;
  lastPromptChanged?: boolean;
  eventCreatedAt?: string;
  sourceHostId?: string;
}

export interface RealtimeSessionListsResult {
  active: SessionSummary[];
  archived: SessionSummary[];
  changed: boolean;
}

export interface RealtimeSessionStamp {
  lifecycleSeq: number;
  lifecycleTimeMs: number;
  removed?: boolean;
  archived?: boolean;
  archivedAt?: string;
  activitySeq: number;
  activityTimeMs: number;
  activity?: SessionActivity;
  activityMainTurnOnly: boolean;
  pendingSeq: number;
  pendingTimeMs: number;
  pendingInteraction?: PendingInteractionKind;
  outcomeSeq: number;
  outcomeTimeMs: number;
  lastTurnOutcome?: TurnOutcome;
  titleSeq: number;
  titleTimeMs: number;
  title?: string;
  lastPromptSeq: number;
  lastPromptTimeMs: number;
  lastPrompt?: string;
  updatedAtSeq: number;
  updatedAtTimeMs: number;
  updatedAt?: string;
}

const REALTIME_STAMP_LIMIT: number = 512;

export function parseSessionTimestampMs(raw: string): number {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return 0;
  }
  if (/^\d+$/.test(trimmed)) {
    return Number(trimmed);
  }
  const parsed: number = Date.parse(trimmed);
  return Number.isNaN(parsed) ? 0 : parsed;
}

export function resolveSessionEventHostId(incomingHostId: string, sourceHostId?: string): string | undefined {
  const normalizedIncoming: string = incomingHostId.trim();
  const normalizedSource: string = (sourceHostId ?? '').trim();
  if (normalizedSource.length > 0 && normalizedIncoming.length > 0 && normalizedIncoming !== normalizedSource) {
    return undefined;
  }
  return normalizedIncoming.length > 0 ? normalizedIncoming : normalizedSource;
}

export function matchesSessionIdentity(item: SessionSummary, sessionId: string, hostId: string): boolean {
  return item.id.trim() === sessionId.trim() && item.hostId.trim() === hostId.trim();
}

function cloneSessionSummary(source: SessionSummary, overrideHostId?: string): SessionSummary {
  const copy: SessionSummary = new SessionSummary();
  copy.id = source.id;
  copy.workspaceId = source.workspaceId;
  copy.cwd = source.cwd;
  copy.title = source.title;
  copy.createdAt = source.createdAt;
  copy.updatedAt = source.updatedAt;
  copy.activity = source.activity;
  copy.pendingInteraction = source.pendingInteraction;
  copy.activityReported = source.activityReported;
  copy.pendingInteractionReported = source.pendingInteractionReported;
  copy.lastTurnOutcome = source.lastTurnOutcome;
  copy.archived = source.archived;
  copy.archivedAt = source.archivedAt;
  copy.lastPrompt = source.lastPrompt;
  copy.metadataRawJson = source.metadataRawJson;
  copy.git = source.git;
  copy.hostId = overrideHostId !== undefined ? overrideHostId.trim() : source.hostId.trim();
  return copy;
}

function shouldAdvanceTimestamp(currentIso: string, incomingIso: string): boolean {
  if (incomingIso.length === 0) {
    return false;
  }
  if (currentIso.length === 0) {
    return true;
  }
  const currentMs: number = parseSessionTimestampMs(currentIso);
  const incomingMs: number = parseSessionTimestampMs(incomingIso);
  return currentMs === 0 || incomingMs === 0 || incomingMs >= currentMs;
}

function mergeSessionSummaryInto(
  target: SessionSummary,
  incoming: SessionSummary,
  options?: RealtimeSessionChangeOptions
): boolean {
  const updateKind: SessionUpdateKind | undefined = options?.updateKind;
  let changed: boolean = false;

  if (updateKind === 'meta') {
    let appliedMetaField: boolean = false;
    if (incoming.workspaceId.length > 0 && target.workspaceId !== incoming.workspaceId) {
      target.workspaceId = incoming.workspaceId;
      changed = true;
      appliedMetaField = true;
    }
    if (incoming.cwd.length > 0 && target.cwd !== incoming.cwd) {
      target.cwd = incoming.cwd;
      changed = true;
      appliedMetaField = true;
    }
    if (incoming.createdAt.length > 0 && target.createdAt !== incoming.createdAt) {
      target.createdAt = incoming.createdAt;
      changed = true;
      appliedMetaField = true;
    }
    const applyTitle: boolean = options?.titleChanged === true ||
      (options?.titleChanged === undefined && incoming.title.trim().length > 0);
    if (applyTitle) {
      appliedMetaField = true;
      if (target.title !== incoming.title) {
        target.title = incoming.title;
        changed = true;
      }
    }
    const applyLastPrompt: boolean = options?.lastPromptChanged === true ||
      (options?.lastPromptChanged === undefined && incoming.lastPrompt.length > 0);
    if (applyLastPrompt) {
      appliedMetaField = true;
      if (target.lastPrompt !== incoming.lastPrompt) {
        target.lastPrompt = incoming.lastPrompt;
        changed = true;
      }
    }
    if (incoming.metadataRawJson.length > 0 && target.metadataRawJson !== incoming.metadataRawJson) {
      target.metadataRawJson = incoming.metadataRawJson;
      changed = true;
      appliedMetaField = true;
    }
    if (incoming.git !== undefined && target.git !== incoming.git) {
      target.git = incoming.git;
      changed = true;
      appliedMetaField = true;
    }
    if (appliedMetaField && shouldAdvanceTimestamp(target.updatedAt, incoming.updatedAt) &&
      target.updatedAt !== incoming.updatedAt) {
      target.updatedAt = incoming.updatedAt;
      changed = true;
    }
    return changed;
  }

  if (updateKind === 'work') {
    let appliedWorkField: boolean = false;
    if (incoming.activityReported !== false) {
      appliedWorkField = true;
      if (target.activity !== incoming.activity) {
        target.activity = incoming.activity;
        changed = true;
      }
    }
    if (incoming.pendingInteractionReported !== false) {
      appliedWorkField = true;
      if (target.pendingInteraction !== incoming.pendingInteraction) {
        target.pendingInteraction = incoming.pendingInteraction;
        changed = true;
      }
    }
    if (incoming.lastTurnOutcome !== undefined) {
      appliedWorkField = true;
      if (target.lastTurnOutcome !== incoming.lastTurnOutcome) {
        target.lastTurnOutcome = incoming.lastTurnOutcome;
        changed = true;
      }
    }
    if (appliedWorkField && shouldAdvanceTimestamp(target.updatedAt, incoming.updatedAt) &&
      target.updatedAt !== incoming.updatedAt) {
      target.updatedAt = incoming.updatedAt;
      changed = true;
    }
    return changed;
  }

  const targetTimeMs: number = parseSessionTimestampMs(target.updatedAt);
  const incomingTimeMs: number = parseSessionTimestampMs(incoming.updatedAt);
  const incomingIsOlder: boolean = incomingTimeMs > 0 && targetTimeMs > 0 && incomingTimeMs < targetTimeMs;
  if (incomingIsOlder) {
    if (target.workspaceId.length === 0 && incoming.workspaceId.length > 0) {
      target.workspaceId = incoming.workspaceId;
      changed = true;
    }
    if (target.cwd.length === 0 && incoming.cwd.length > 0) {
      target.cwd = incoming.cwd;
      changed = true;
    }
    if (target.title.length === 0 && incoming.title.trim().length > 0) {
      target.title = incoming.title;
      changed = true;
    }
    if (target.createdAt.length === 0 && incoming.createdAt.length > 0) {
      target.createdAt = incoming.createdAt;
      changed = true;
    }
    if (target.lastPrompt.length === 0 && incoming.lastPrompt.length > 0) {
      target.lastPrompt = incoming.lastPrompt;
      changed = true;
    }
    if (target.metadataRawJson.length === 0 && incoming.metadataRawJson.length > 0) {
      target.metadataRawJson = incoming.metadataRawJson;
      changed = true;
    }
    if (target.git === undefined && incoming.git !== undefined) {
      target.git = incoming.git;
      changed = true;
    }
    if (target.lastTurnOutcome === undefined && incoming.lastTurnOutcome !== undefined) {
      target.lastTurnOutcome = incoming.lastTurnOutcome;
      changed = true;
    }
    return changed;
  }

  if (incoming.workspaceId.length > 0 && target.workspaceId !== incoming.workspaceId) {
    target.workspaceId = incoming.workspaceId;
    changed = true;
  }
  if (incoming.cwd.length > 0 && target.cwd !== incoming.cwd) {
    target.cwd = incoming.cwd;
    changed = true;
  }
  if ((incoming.title.trim().length > 0 || target.title.length === 0) && target.title !== incoming.title) {
    target.title = incoming.title;
    changed = true;
  }
  if (incoming.createdAt.length > 0 && target.createdAt !== incoming.createdAt) {
    target.createdAt = incoming.createdAt;
    changed = true;
  }
  if (incoming.updatedAt.length > 0 && target.updatedAt !== incoming.updatedAt) {
    target.updatedAt = incoming.updatedAt;
    changed = true;
  }
  if (incoming.activityReported !== false && target.activity !== incoming.activity) {
    target.activity = incoming.activity;
    changed = true;
  }
  if (incoming.pendingInteractionReported !== false && target.pendingInteraction !== incoming.pendingInteraction) {
    target.pendingInteraction = incoming.pendingInteraction;
    changed = true;
  }
  if (incoming.lastTurnOutcome !== undefined && target.lastTurnOutcome !== incoming.lastTurnOutcome) {
    target.lastTurnOutcome = incoming.lastTurnOutcome;
    changed = true;
  }
  if (target.archived !== incoming.archived) {
    target.archived = incoming.archived;
    changed = true;
  }
  if ((incoming.archivedAt.length > 0 || !incoming.archived) && target.archivedAt !== incoming.archivedAt) {
    target.archivedAt = incoming.archivedAt;
    changed = true;
  }
  if (incoming.lastPrompt.length > 0 && target.lastPrompt !== incoming.lastPrompt) {
    target.lastPrompt = incoming.lastPrompt;
    changed = true;
  }
  if (incoming.metadataRawJson.length > 0 && target.metadataRawJson !== incoming.metadataRawJson) {
    target.metadataRawJson = incoming.metadataRawJson;
    changed = true;
  }
  if (incoming.git !== undefined && target.git !== incoming.git) {
    target.git = incoming.git;
    changed = true;
  }
  return changed;
}

export function applyRealtimeSessionChange(
  active: SessionSummary[],
  archived: SessionSummary[],
  change: SessionGlobalChange,
  incoming: SessionSummary,
  archivedLoaded: boolean,
  options?: RealtimeSessionChangeOptions
): RealtimeSessionListsResult {
  const trimmedId: string = incoming.id.trim();
  if (trimmedId.length === 0) {
    return { active: active, archived: archived, changed: false };
  }
  const effectiveHostId: string | undefined = resolveSessionEventHostId(incoming.hostId, options?.sourceHostId);
  if (effectiveHostId === undefined) {
    return { active: active, archived: archived, changed: false };
  }
  const activeIdx: number = active.findIndex((item: SessionSummary): boolean =>
    matchesSessionIdentity(item, trimmedId, effectiveHostId));
  const archivedIdx: number = archived.findIndex((item: SessionSummary): boolean =>
    matchesSessionIdentity(item, trimmedId, effectiveHostId));

  if (change === 'deleted') {
    if (activeIdx < 0 && archivedIdx < 0) {
      return { active: active, archived: archived, changed: false };
    }
    const nextActive: SessionSummary[] = activeIdx >= 0
      ? active.filter((_: SessionSummary, idx: number): boolean => idx !== activeIdx)
      : active;
    const nextArchived: SessionSummary[] = archivedIdx >= 0
      ? archived.filter((_: SessionSummary, idx: number): boolean => idx !== archivedIdx)
      : archived;
    return { active: nextActive, archived: nextArchived, changed: true };
  }

  const updateKind: SessionUpdateKind | undefined = options?.updateKind;
  const eventCreatedAt: string = (options?.eventCreatedAt ?? '').trim();
  const updatedTriggersArchive: boolean = change === 'updated' && updateKind === undefined && incoming.archived &&
    (activeIdx < 0 || shouldAdvanceTimestamp(active[activeIdx].updatedAt, incoming.updatedAt));

  if (change === 'archived' || updatedTriggersArchive) {
    const base: SessionSummary = activeIdx >= 0
      ? active[activeIdx]
      : (archivedIdx >= 0 ? archived[archivedIdx] : cloneSessionSummary(incoming, effectiveHostId));
    if (activeIdx >= 0 || archivedIdx >= 0) {
      mergeSessionSummaryInto(base, incoming);
    }
    base.archived = true;
    base.activity = 'idle';
    base.pendingInteraction = 'none';
    if (base.archivedAt.length === 0 && eventCreatedAt.length > 0) {
      base.archivedAt = eventCreatedAt;
    }
    const nextActive: SessionSummary[] = activeIdx >= 0
      ? active.filter((_: SessionSummary, idx: number): boolean => idx !== activeIdx)
      : active;
    let nextArchived: SessionSummary[] = archived;
    if (archivedLoaded) {
      const filtered: SessionSummary[] = archivedIdx >= 0
        ? archived.filter((_: SessionSummary, idx: number): boolean => idx !== archivedIdx)
        : archived;
      nextArchived = [base].concat(filtered);
    }
    return { active: nextActive, archived: nextArchived, changed: activeIdx >= 0 || archivedLoaded };
  }

  if (change === 'created' || change === 'restored') {
    const base: SessionSummary = activeIdx >= 0
      ? active[activeIdx]
      : (archivedIdx >= 0 ? archived[archivedIdx] : cloneSessionSummary(incoming, effectiveHostId));
    if (activeIdx >= 0 || archivedIdx >= 0) {
      mergeSessionSummaryInto(base, incoming);
    }
    base.archived = false;
    base.archivedAt = '';
    const nextArchived: SessionSummary[] = archivedIdx >= 0
      ? archived.filter((_: SessionSummary, idx: number): boolean => idx !== archivedIdx)
      : archived;
    const withoutExisting: SessionSummary[] = activeIdx >= 0
      ? active.filter((_: SessionSummary, idx: number): boolean => idx !== activeIdx)
      : active;
    const nextActive: SessionSummary[] = [base].concat(withoutExisting);
    return { active: nextActive, archived: nextArchived, changed: true };
  }

  if (activeIdx >= 0) {
    const mutated: boolean = mergeSessionSummaryInto(active[activeIdx], incoming, options);
    return { active: active, archived: archived, changed: mutated };
  }
  if (archivedIdx >= 0) {
    const mutated: boolean = mergeSessionSummaryInto(archived[archivedIdx], incoming, options);
    return { active: active, archived: archived, changed: mutated };
  }
  if (updateKind === 'meta' || updateKind === 'work') {
    return { active: active, archived: archived, changed: false };
  }
  if (incoming.workspaceId.length > 0 || incoming.cwd.length > 0) {
    const inserted: SessionSummary = cloneSessionSummary(incoming, effectiveHostId);
    inserted.archived = false;
    return { active: [inserted].concat(active), archived: archived, changed: true };
  }
  return { active: active, archived: archived, changed: false };
}

export function applyRealtimeSessionActivityPatch(
  active: SessionSummary[],
  sessionId: string,
  nextActivity?: SessionActivity,
  nextPending?: PendingInteractionKind,
  lastTurnOutcome?: TurnOutcome,
  hostId: string = ''
): boolean {
  const trimmedId: string = sessionId.trim();
  const normalizedHostId: string = hostId.trim();
  if (trimmedId.length === 0) {
    return false;
  }
  let changed: boolean = false;
  for (let i: number = 0; i < active.length; i++) {
    const item: SessionSummary = active[i];
    if (!matchesSessionIdentity(item, trimmedId, normalizedHostId)) {
      continue;
    }
    if (nextActivity !== undefined) {
      // Do not clobber 'background' when main turn idles; only transition turn <-> idle or promote idle -> turn.
      const shouldApply: boolean = nextActivity === 'turn'
        ? item.activity === 'idle'
        : (nextActivity === 'idle' ? item.activity === 'turn' : item.activity !== nextActivity);
      if (shouldApply && item.activity !== nextActivity) {
        item.activity = nextActivity;
        changed = true;
      }
    }
    if (nextPending !== undefined && item.pendingInteraction !== nextPending) {
      item.pendingInteraction = nextPending;
      changed = true;
    }
    if (lastTurnOutcome !== undefined && item.lastTurnOutcome !== lastTurnOutcome) {
      item.lastTurnOutcome = lastTurnOutcome;
      changed = true;
    }
  }
  return changed;
}

function createEmptyRealtimeStamp(): RealtimeSessionStamp {
  return {
    lifecycleSeq: 0,
    lifecycleTimeMs: 0,
    activitySeq: 0,
    activityTimeMs: 0,
    activityMainTurnOnly: false,
    pendingSeq: 0,
    pendingTimeMs: 0,
    outcomeSeq: 0,
    outcomeTimeMs: 0,
    titleSeq: 0,
    titleTimeMs: 0,
    lastPromptSeq: 0,
    lastPromptTimeMs: 0,
    updatedAtSeq: 0,
    updatedAtTimeMs: 0
  };
}

function canAdvanceFieldTime(prevTimeMs: number, incomingTimeMs: number): boolean {
  return incomingTimeMs === 0 || prevTimeMs === 0 || incomingTimeMs >= prevTimeMs;
}

function doesFieldStampWin(
  fieldSeq: number,
  fieldTimeMs: number,
  startRealtimeSeq: number,
  restTimeMs: number,
  allowEqualTime: boolean = false
): boolean {
  if (fieldSeq <= 0) {
    return false;
  }
  if (fieldSeq > startRealtimeSeq) {
    return true;
  }
  if (fieldTimeMs <= 0 || restTimeMs <= 0) {
    return false;
  }
  return allowEqualTime ? fieldTimeMs >= restTimeMs : fieldTimeMs > restTimeMs;
}

export class SidebarRealtimeTracker {
  private seq: number = 0;
  private readonly stamps: Map<string, RealtimeSessionStamp> = new Map<string, RealtimeSessionStamp>();

  getSeq(): number {
    return this.seq;
  }

  clear(): void {
    this.stamps.clear();
  }

  clearHost(hostId?: string): void {
    if (hostId === undefined) {
      this.stamps.clear();
      return;
    }
    const prefix: string = `${hostId.trim()}#`;
    const toRemove: string[] = [];
    this.stamps.forEach((_: RealtimeSessionStamp, key: string): void => {
      if (key.startsWith(prefix)) {
        toRemove.push(key);
      }
    });
    for (let i: number = 0; i < toRemove.length; i++) {
      this.stamps.delete(toRemove[i]);
    }
  }

  private getOrCreateStamp(key: string): RealtimeSessionStamp {
    const existing: RealtimeSessionStamp | undefined = this.stamps.get(key);
    const stamp: RealtimeSessionStamp = existing !== undefined ? existing : createEmptyRealtimeStamp();
    this.stamps.delete(key);
    this.stamps.set(key, stamp);
    if (this.stamps.size > REALTIME_STAMP_LIMIT) {
      const oldest = this.stamps.keys().next();
      if (!oldest.done) {
        this.stamps.delete(oldest.value);
      }
    }
    return stamp;
  }

  private lookupStrict(item: SessionSummary): RealtimeSessionStamp | undefined {
    if (this.stamps.size === 0 || item.id.trim().length === 0) {
      return undefined;
    }
    return this.stamps.get(composeSessionIdentityKey(item.hostId, item.id));
  }

  recordActivityPatch(
    sessionId: string,
    hostId: string,
    eventCreatedAt: string,
    nextActivity?: SessionActivity,
    nextPending?: PendingInteractionKind,
    lastTurnOutcome?: TurnOutcome,
    mainTurnOnly: boolean = true
  ): void {
    const trimmedId: string = sessionId.trim();
    if (trimmedId.length === 0) {
      return;
    }
    const key: string = composeSessionIdentityKey(hostId, trimmedId);
    const stamp: RealtimeSessionStamp = this.getOrCreateStamp(key);
    const timeMs: number = parseSessionTimestampMs(eventCreatedAt);
    this.seq += 1;

    if (nextActivity !== undefined && canAdvanceFieldTime(stamp.activityTimeMs, timeMs)) {
      const keepBackground: boolean = mainTurnOnly && nextActivity === 'idle' && stamp.activity === 'background';
      if (!keepBackground) {
        stamp.activity = nextActivity;
        stamp.activitySeq = this.seq;
        stamp.activityTimeMs = timeMs > 0 ? timeMs : stamp.activityTimeMs;
        stamp.activityMainTurnOnly = mainTurnOnly;
      }
    }
    if (nextPending !== undefined && canAdvanceFieldTime(stamp.pendingTimeMs, timeMs)) {
      stamp.pendingInteraction = nextPending;
      stamp.pendingSeq = this.seq;
      stamp.pendingTimeMs = timeMs > 0 ? timeMs : stamp.pendingTimeMs;
    }
    if (lastTurnOutcome !== undefined && canAdvanceFieldTime(stamp.outcomeTimeMs, timeMs)) {
      stamp.lastTurnOutcome = lastTurnOutcome;
      stamp.outcomeSeq = this.seq;
      stamp.outcomeTimeMs = timeMs > 0 ? timeMs : stamp.outcomeTimeMs;
    }
  }

  recordSessionEvent(
    change: SessionGlobalChange,
    incoming: SessionSummary,
    options?: RealtimeSessionChangeOptions
  ): void {
    const trimmedId: string = incoming.id.trim();
    if (trimmedId.length === 0) {
      return;
    }
    const effectiveHostId: string | undefined = resolveSessionEventHostId(incoming.hostId, options?.sourceHostId);
    if (effectiveHostId === undefined) {
      return;
    }
    const key: string = composeSessionIdentityKey(effectiveHostId, trimmedId);
    const stamp: RealtimeSessionStamp = this.getOrCreateStamp(key);
    const eventCreatedAt: string = (options?.eventCreatedAt ?? '').trim();
    const timeMs: number = parseSessionTimestampMs(eventCreatedAt || incoming.updatedAt || incoming.archivedAt);
    const updateKind: SessionUpdateKind | undefined = options?.updateKind;
    this.seq += 1;

    if (change === 'deleted') {
      if (canAdvanceFieldTime(stamp.lifecycleTimeMs, timeMs)) {
        stamp.lifecycleSeq = this.seq;
        stamp.lifecycleTimeMs = timeMs > 0 ? timeMs : stamp.lifecycleTimeMs;
        stamp.removed = true;
        stamp.archived = false;
      }
      return;
    }

    if (change === 'archived' || (change === 'updated' && updateKind === undefined && incoming.archived)) {
      if (canAdvanceFieldTime(stamp.lifecycleTimeMs, timeMs)) {
        stamp.lifecycleSeq = this.seq;
        stamp.lifecycleTimeMs = timeMs > 0 ? timeMs : stamp.lifecycleTimeMs;
        stamp.removed = false;
        stamp.archived = true;
        const archivedAt: string = incoming.archivedAt || eventCreatedAt;
        if (archivedAt.length > 0) {
          stamp.archivedAt = archivedAt;
        }
      }
      if (canAdvanceFieldTime(stamp.activityTimeMs, timeMs)) {
        stamp.activity = 'idle';
        stamp.activitySeq = this.seq;
        stamp.activityTimeMs = timeMs > 0 ? timeMs : stamp.activityTimeMs;
        stamp.activityMainTurnOnly = false;
      }
      if (canAdvanceFieldTime(stamp.pendingTimeMs, timeMs)) {
        stamp.pendingInteraction = 'none';
        stamp.pendingSeq = this.seq;
        stamp.pendingTimeMs = timeMs > 0 ? timeMs : stamp.pendingTimeMs;
      }
      if (incoming.title.trim().length > 0 && canAdvanceFieldTime(stamp.titleTimeMs, timeMs)) {
        stamp.title = incoming.title;
        stamp.titleSeq = this.seq;
        stamp.titleTimeMs = timeMs > 0 ? timeMs : stamp.titleTimeMs;
      }
      return;
    }

    if (change === 'created' || change === 'restored') {
      if (canAdvanceFieldTime(stamp.lifecycleTimeMs, timeMs)) {
        stamp.lifecycleSeq = this.seq;
        stamp.lifecycleTimeMs = timeMs > 0 ? timeMs : stamp.lifecycleTimeMs;
        stamp.removed = false;
        stamp.archived = false;
        stamp.archivedAt = '';
      }
      const hasFullWorkPayload: boolean = change === 'created' ||
        incoming.activityReported === true ||
        incoming.pendingInteractionReported === true ||
        incoming.activity !== 'idle' ||
        incoming.pendingInteraction !== 'none' ||
        incoming.createdAt.length > 0 ||
        incoming.cwd.length > 0;
      if (hasFullWorkPayload) {
        if (incoming.activityReported !== false && canAdvanceFieldTime(stamp.activityTimeMs, timeMs)) {
          stamp.activity = incoming.activity;
          stamp.activitySeq = this.seq;
          stamp.activityTimeMs = timeMs > 0 ? timeMs : stamp.activityTimeMs;
          stamp.activityMainTurnOnly = false;
        }
        if (incoming.pendingInteractionReported !== false && canAdvanceFieldTime(stamp.pendingTimeMs, timeMs)) {
          stamp.pendingInteraction = incoming.pendingInteraction;
          stamp.pendingSeq = this.seq;
          stamp.pendingTimeMs = timeMs > 0 ? timeMs : stamp.pendingTimeMs;
        }
        if (incoming.lastTurnOutcome !== undefined && canAdvanceFieldTime(stamp.outcomeTimeMs, timeMs)) {
          stamp.lastTurnOutcome = incoming.lastTurnOutcome;
          stamp.outcomeSeq = this.seq;
          stamp.outcomeTimeMs = timeMs > 0 ? timeMs : stamp.outcomeTimeMs;
        }
      }
      if (incoming.title.trim().length > 0 && canAdvanceFieldTime(stamp.titleTimeMs, timeMs)) {
        stamp.title = incoming.title;
        stamp.titleSeq = this.seq;
        stamp.titleTimeMs = timeMs > 0 ? timeMs : stamp.titleTimeMs;
      }
      if (incoming.lastPrompt.length > 0 && canAdvanceFieldTime(stamp.lastPromptTimeMs, timeMs)) {
        stamp.lastPrompt = incoming.lastPrompt;
        stamp.lastPromptSeq = this.seq;
        stamp.lastPromptTimeMs = timeMs > 0 ? timeMs : stamp.lastPromptTimeMs;
      }
      if (incoming.updatedAt.length > 0 && canAdvanceFieldTime(stamp.updatedAtTimeMs, timeMs)) {
        stamp.updatedAt = incoming.updatedAt;
        stamp.updatedAtSeq = this.seq;
        stamp.updatedAtTimeMs = parseSessionTimestampMs(incoming.updatedAt) || timeMs;
      }
      return;
    }

    if (updateKind === 'meta') {
      let metaStamped: boolean = false;
      const applyTitle: boolean = options?.titleChanged === true ||
        (options?.titleChanged === undefined && incoming.title.trim().length > 0);
      if (applyTitle && canAdvanceFieldTime(stamp.titleTimeMs, timeMs)) {
        stamp.title = incoming.title;
        stamp.titleSeq = this.seq;
        stamp.titleTimeMs = timeMs > 0 ? timeMs : stamp.titleTimeMs;
        metaStamped = true;
      }
      const applyLastPrompt: boolean = options?.lastPromptChanged === true ||
        (options?.lastPromptChanged === undefined && incoming.lastPrompt.length > 0);
      if (applyLastPrompt && canAdvanceFieldTime(stamp.lastPromptTimeMs, timeMs)) {
        stamp.lastPrompt = incoming.lastPrompt;
        stamp.lastPromptSeq = this.seq;
        stamp.lastPromptTimeMs = timeMs > 0 ? timeMs : stamp.lastPromptTimeMs;
        metaStamped = true;
      }
      if (metaStamped && incoming.updatedAt.length > 0 && canAdvanceFieldTime(stamp.updatedAtTimeMs, timeMs)) {
        stamp.updatedAt = incoming.updatedAt;
        stamp.updatedAtSeq = this.seq;
        stamp.updatedAtTimeMs = parseSessionTimestampMs(incoming.updatedAt) || timeMs;
      }
      return;
    }

    if (updateKind === 'work') {
      let workStamped: boolean = false;
      if (incoming.activityReported !== false && canAdvanceFieldTime(stamp.activityTimeMs, timeMs)) {
        stamp.activity = incoming.activity;
        stamp.activitySeq = this.seq;
        stamp.activityTimeMs = timeMs > 0 ? timeMs : stamp.activityTimeMs;
        stamp.activityMainTurnOnly = false;
        workStamped = true;
      }
      if (incoming.pendingInteractionReported !== false && canAdvanceFieldTime(stamp.pendingTimeMs, timeMs)) {
        stamp.pendingInteraction = incoming.pendingInteraction;
        stamp.pendingSeq = this.seq;
        stamp.pendingTimeMs = timeMs > 0 ? timeMs : stamp.pendingTimeMs;
        workStamped = true;
      }
      if (incoming.lastTurnOutcome !== undefined && canAdvanceFieldTime(stamp.outcomeTimeMs, timeMs)) {
        stamp.lastTurnOutcome = incoming.lastTurnOutcome;
        stamp.outcomeSeq = this.seq;
        stamp.outcomeTimeMs = timeMs > 0 ? timeMs : stamp.outcomeTimeMs;
        workStamped = true;
      }
      if (workStamped && incoming.updatedAt.length > 0 && canAdvanceFieldTime(stamp.updatedAtTimeMs, timeMs)) {
        stamp.updatedAt = incoming.updatedAt;
        stamp.updatedAtSeq = this.seq;
        stamp.updatedAtTimeMs = parseSessionTimestampMs(incoming.updatedAt) || timeMs;
      }
      return;
    }

    if (canAdvanceFieldTime(stamp.lifecycleTimeMs, timeMs)) {
      stamp.lifecycleSeq = this.seq;
      stamp.lifecycleTimeMs = timeMs > 0 ? timeMs : stamp.lifecycleTimeMs;
      stamp.removed = false;
      stamp.archived = false;
    }
    if (incoming.activityReported !== false && canAdvanceFieldTime(stamp.activityTimeMs, timeMs)) {
      stamp.activity = incoming.activity;
      stamp.activitySeq = this.seq;
      stamp.activityTimeMs = timeMs > 0 ? timeMs : stamp.activityTimeMs;
      stamp.activityMainTurnOnly = false;
    }
    if (incoming.pendingInteractionReported !== false && canAdvanceFieldTime(stamp.pendingTimeMs, timeMs)) {
      stamp.pendingInteraction = incoming.pendingInteraction;
      stamp.pendingSeq = this.seq;
      stamp.pendingTimeMs = timeMs > 0 ? timeMs : stamp.pendingTimeMs;
    }
    if (incoming.lastTurnOutcome !== undefined && canAdvanceFieldTime(stamp.outcomeTimeMs, timeMs)) {
      stamp.lastTurnOutcome = incoming.lastTurnOutcome;
      stamp.outcomeSeq = this.seq;
      stamp.outcomeTimeMs = timeMs > 0 ? timeMs : stamp.outcomeTimeMs;
    }
    if (incoming.title.trim().length > 0 && canAdvanceFieldTime(stamp.titleTimeMs, timeMs)) {
      stamp.title = incoming.title;
      stamp.titleSeq = this.seq;
      stamp.titleTimeMs = timeMs > 0 ? timeMs : stamp.titleTimeMs;
    }
    if (incoming.lastPrompt.length > 0 && canAdvanceFieldTime(stamp.lastPromptTimeMs, timeMs)) {
      stamp.lastPrompt = incoming.lastPrompt;
      stamp.lastPromptSeq = this.seq;
      stamp.lastPromptTimeMs = timeMs > 0 ? timeMs : stamp.lastPromptTimeMs;
    }
    if (incoming.updatedAt.length > 0 && canAdvanceFieldTime(stamp.updatedAtTimeMs, timeMs)) {
      stamp.updatedAt = incoming.updatedAt;
      stamp.updatedAtSeq = this.seq;
      stamp.updatedAtTimeMs = parseSessionTimestampMs(incoming.updatedAt) || timeMs;
    }
  }

  hasRealtimeStamp(item: SessionSummary): boolean {
    return this.lookupStrict(item) !== undefined;
  }

  isFilteredOutForTab(item: SessionSummary, tab: SessionFilterTab, startRealtimeSeq: number): boolean {
    const stamp: RealtimeSessionStamp | undefined = this.lookupStrict(item);
    if (stamp === undefined || stamp.lifecycleSeq <= 0) {
      return false;
    }
    const restTimeMs: number = tab === 'done'
      ? Math.max(parseSessionTimestampMs(item.updatedAt), parseSessionTimestampMs(item.archivedAt))
      : parseSessionTimestampMs(item.updatedAt);
    if (stamp.removed === true &&
      doesFieldStampWin(stamp.lifecycleSeq, stamp.lifecycleTimeMs, startRealtimeSeq, restTimeMs, true)) {
      return true;
    }
    if (!doesFieldStampWin(stamp.lifecycleSeq, stamp.lifecycleTimeMs, startRealtimeSeq, restTimeMs, true)) {
      return false;
    }
    return tab === 'done' ? stamp.archived === false : stamp.archived === true;
  }

  reconcileActive(items: SessionSummary[], startRealtimeSeq: number): SessionSummary[] {
    if (this.stamps.size === 0) {
      return items;
    }
    const reconciled: SessionSummary[] = [];
    for (let i: number = 0; i < items.length; i++) {
      const item: SessionSummary = items[i];
      const stamp: RealtimeSessionStamp | undefined = this.lookupStrict(item);
      if (stamp === undefined) {
        reconciled.push(item);
        continue;
      }
      const restTimeMs: number = parseSessionTimestampMs(item.updatedAt);
      if (stamp.removed === true &&
        doesFieldStampWin(stamp.lifecycleSeq, stamp.lifecycleTimeMs, startRealtimeSeq, restTimeMs, true)) {
        continue;
      }
      if (stamp.archived === true &&
        doesFieldStampWin(stamp.lifecycleSeq, stamp.lifecycleTimeMs, startRealtimeSeq, restTimeMs, true)) {
        continue;
      }
      if (stamp.activity !== undefined &&
        doesFieldStampWin(stamp.activitySeq, stamp.activityTimeMs, startRealtimeSeq, restTimeMs, false)) {
        if (stamp.activityMainTurnOnly) {
          const shouldApply: boolean = stamp.activity === 'turn'
            ? item.activity === 'idle'
            : (stamp.activity === 'idle' ? item.activity === 'turn' : item.activity !== stamp.activity);
          if (shouldApply) {
            item.activity = stamp.activity;
          }
        } else {
          item.activity = stamp.activity;
        }
      }
      if (stamp.pendingInteraction !== undefined &&
        doesFieldStampWin(stamp.pendingSeq, stamp.pendingTimeMs, startRealtimeSeq, restTimeMs, false)) {
        item.pendingInteraction = stamp.pendingInteraction;
      }
      if (stamp.lastTurnOutcome !== undefined &&
        doesFieldStampWin(stamp.outcomeSeq, stamp.outcomeTimeMs, startRealtimeSeq, restTimeMs, false)) {
        item.lastTurnOutcome = stamp.lastTurnOutcome;
      }
      if (stamp.title !== undefined &&
        doesFieldStampWin(stamp.titleSeq, stamp.titleTimeMs, startRealtimeSeq, restTimeMs, true)) {
        item.title = stamp.title;
      }
      if (stamp.lastPrompt !== undefined &&
        doesFieldStampWin(stamp.lastPromptSeq, stamp.lastPromptTimeMs, startRealtimeSeq, restTimeMs, true)) {
        item.lastPrompt = stamp.lastPrompt;
      }
      if (stamp.updatedAt !== undefined && stamp.updatedAt.length > 0 &&
        doesFieldStampWin(stamp.updatedAtSeq, stamp.updatedAtTimeMs, startRealtimeSeq, restTimeMs, false) &&
        shouldAdvanceTimestamp(item.updatedAt, stamp.updatedAt)) {
        item.updatedAt = stamp.updatedAt;
      }
      reconciled.push(item);
    }
    return reconciled;
  }

  reconcileArchived(items: SessionSummary[], startRealtimeSeq: number): SessionSummary[] {
    if (this.stamps.size === 0) {
      return items;
    }
    const reconciled: SessionSummary[] = [];
    for (let i: number = 0; i < items.length; i++) {
      const item: SessionSummary = items[i];
      const stamp: RealtimeSessionStamp | undefined = this.lookupStrict(item);
      if (stamp === undefined) {
        reconciled.push(item);
        continue;
      }
      const restTimeMs: number = Math.max(
        parseSessionTimestampMs(item.updatedAt),
        parseSessionTimestampMs(item.archivedAt)
      );
      if (stamp.removed === true &&
        doesFieldStampWin(stamp.lifecycleSeq, stamp.lifecycleTimeMs, startRealtimeSeq, restTimeMs, true)) {
        continue;
      }
      if (stamp.archived === false &&
        doesFieldStampWin(stamp.lifecycleSeq, stamp.lifecycleTimeMs, startRealtimeSeq, restTimeMs, true)) {
        continue;
      }
      if (stamp.archived === true && stamp.archivedAt !== undefined && stamp.archivedAt.length > 0 &&
        item.archivedAt.length === 0 &&
        doesFieldStampWin(stamp.lifecycleSeq, stamp.lifecycleTimeMs, startRealtimeSeq, restTimeMs, true)) {
        item.archivedAt = stamp.archivedAt;
      }
      if (stamp.title !== undefined &&
        doesFieldStampWin(stamp.titleSeq, stamp.titleTimeMs, startRealtimeSeq, restTimeMs, true)) {
        item.title = stamp.title;
      }
      if (stamp.lastPrompt !== undefined &&
        doesFieldStampWin(stamp.lastPromptSeq, stamp.lastPromptTimeMs, startRealtimeSeq, restTimeMs, true)) {
        item.lastPrompt = stamp.lastPrompt;
      }
      if (stamp.updatedAt !== undefined && stamp.updatedAt.length > 0 &&
        doesFieldStampWin(stamp.updatedAtSeq, stamp.updatedAtTimeMs, startRealtimeSeq, restTimeMs, false) &&
        shouldAdvanceTimestamp(item.updatedAt, stamp.updatedAt)) {
        item.updatedAt = stamp.updatedAt;
      }
      reconciled.push(item);
    }
    return reconciled;
  }
}

export function formatRelativeTime(isoText: string): string {
  if (isoText.length === 0) {
    return '未知时间';
  }
  const parsed: number = Date.parse(isoText);
  if (Number.isNaN(parsed)) {
    return isoText;
  }
  const diffMs: number = Date.now() - parsed;
  if (diffMs < 60000) {
    return '刚刚';
  }
  const minutes: number = Math.floor(diffMs / 60000);
  if (minutes < 60) {
    return `${minutes} 分钟前`;
  }
  const hours: number = Math.floor(minutes / 60);
  if (hours < 24) {
    return `${hours} 小时前`;
  }
  const days: number = Math.floor(hours / 24);
  if (days < 30) {
    return `${days} 天前`;
  }
  return isoText.length >= 10 ? isoText.substring(5, 10) : isoText;
}
