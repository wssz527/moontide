import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const sdkHome = process.env.DEVECO_SDK_HOME ?? '/Applications/DevEco-Studio.app/Contents/sdk';
const typescript = createRequire(import.meta.url)(join(
  sdkHome, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'
));
const devicesRoot = new URL('../src/main/ets/', import.meta.url);
const designRoot = new URL('../../../commons/core_design/src/main/ets/', import.meta.url);
const networkRoot = new URL('../../../commons/core_network/src/main/ets/', import.meta.url);
const storageRoot = new URL('../../../commons/core_storage/src/main/ets/', import.meta.url);
const shellsRoot = new URL('../../../products/default/src/main/ets/shells/', import.meta.url);

globalThis.ObservedV2 = (target) => target;
globalThis.Trace = () => {};

const harmonyModules = {
  '@kit.ArkTS': 'export const JSON = globalThis.JSON; export const util = {};',
  '@kit.ArkUI': 'export const AppStorageV2 = { connect: (_t, _k, init) => init() }; export const PersistenceV2 = { connect: (_t, _k, init) => init(), save() {} };'
};

const hooks = registerHooks({
  resolve(specifier, context, nextResolve) {
    if (harmonyModules[specifier] !== undefined) {
      return { url: `data:text/javascript,${encodeURIComponent(harmonyModules[specifier])}`, shortCircuit: true };
    }
    if (specifier === '@kimi/core_network') {
      return { url: new URL('models/index.ets', networkRoot).href, shortCircuit: true };
    }
    if ((context.parentURL?.startsWith(devicesRoot.href) ||
      context.parentURL?.startsWith(designRoot.href) ||
      context.parentURL?.startsWith(networkRoot.href) ||
      context.parentURL?.startsWith(storageRoot.href)) &&
      specifier.startsWith('.')) {
      const url = new URL(`${specifier}.ets`, context.parentURL);
      if (existsSync(url)) {
        return { url: url.href, shortCircuit: true };
      }
    }
    return nextResolve(specifier, context);
  },
  load(url, _context, nextLoad) {
    if ((url.startsWith(devicesRoot.href) ||
      url.startsWith(designRoot.href) ||
      url.startsWith(networkRoot.href) ||
      url.startsWith(storageRoot.href)) && url.endsWith('.ets')) {
      const source = typescript.transpileModule(readFileSync(new URL(url), 'utf8'), {
        fileName: fileURLToPath(url).replace(/\.ets$/, '.ts'),
        compilerOptions: {
          module: typescript.ModuleKind.ESNext,
          target: typescript.ScriptTarget.ES2022,
          experimentalDecorators: true
        }
      }).outputText;
      return { format: 'module', source, shortCircuit: true };
    }
    return nextLoad(url, _context);
  }
});

const { RcDevice } = await import(new URL('models/AuthAndDeviceModels.ets', networkRoot));
const { SessionSummary, WorkspaceItem } = await import(new URL('models/WorkspaceAndSessionModels.ets', networkRoot));
const { decodeWsServerFrame } = await import(new URL('transport/LiveWsDecoder.ets', networkRoot));
const { AppPreferencesStore } = await import(new URL('preferences/AppPreferencesStore.ets', storageRoot));
const {
  CHROME_FONT_SCALE_MAX,
  KimiTypography,
  chromeFontScaleFactor,
  scaleChromeFontSize
} = await import(new URL('tokens/DesignTokens.ets', designRoot));
const {
  SIDEBAR_SESSION_PAGE_SIZE,
  SidebarRealtimeTracker,
  applyRealtimeSessionActivityPatch,
  applyRealtimeSessionChange,
  applySessionPageAppend,
  buildCompletedProjectGroups,
  buildCompletedProjectSidebarRows,
  buildCompletedTimeBucketGroups,
  buildProjectGroups,
  buildProjectSidebarRows,
  classifyCompletedTimeBucket,
  composeWorkspaceScopeKey,
  isUuidLike,
  mergeFirstPageRefreshWithTail,
  mergeSessionPages,
  mergeSidebarRows,
  pickFriendlyDeviceName,
  refreshSessionPagesToDepth,
  reorderWorkspaceByIdentity,
  resolveSessionEventHostId,
  resolveSyncedActiveDeviceName,
  sessionListQuery,
  shouldBackfillDeviceName
} = await import(new URL('models/DevicesSidebarModels.ets', devicesRoot));

function makeSession(overrides = {}) {
  const s = new SessionSummary();
  s.id = overrides.id ?? 's-1';
  s.hostId = overrides.hostId ?? '';
  s.workspaceId = overrides.workspaceId ?? 'ws-1';
  s.cwd = overrides.cwd ?? '/repo/a';
  s.title = overrides.title ?? 'Session';
  s.createdAt = overrides.createdAt ?? '';
  s.updatedAt = overrides.updatedAt ?? '2026-11-28T01:00:00Z';
  s.archivedAt = overrides.archivedAt ?? '';
  s.activity = overrides.activity ?? 'idle';
  s.pendingInteraction = overrides.pendingInteraction ?? 'none';
  s.lastTurnOutcome = overrides.lastTurnOutcome;
  s.archived = overrides.archived ?? false;
  s.lastPrompt = overrides.lastPrompt ?? '';
  s.metadataRawJson = overrides.metadataRawJson ?? '';
  s.git = overrides.git;
  return s;
}

function makeWorkspace(overrides = {}) {
  const w = new WorkspaceItem();
  w.id = overrides.id ?? 'ws-1';
  w.hostId = overrides.hostId ?? '';
  w.name = overrides.name ?? 'Project';
  w.root = overrides.root ?? '/repo/a';
  return w;
}

function makeDevice(overrides = {}) {
  const d = new RcDevice();
  d.deviceId = overrides.deviceId ?? '99542969-904f-463f-821c-7c5e88e9b99a';
  d.alias = overrides.alias ?? '';
  return d;
}

test('sessionListQuery configures bounded pageSize and deterministic sort', () => {
  const activeQuery = sessionListQuery('active');
  assert.equal(activeQuery.pageSize, SIDEBAR_SESSION_PAGE_SIZE);
  assert.equal(activeQuery.sort, 'updated_at_desc');
  assert.equal(activeQuery.archived, 'false');

  const doneQuery = sessionListQuery('done');
  assert.equal(doneQuery.pageSize, SIDEBAR_SESSION_PAGE_SIZE);
  assert.equal(doneQuery.archived, 'true');
});

test('mergeSessionPages and applySessionPageAppend dedup by (hostId, sessionId) and support empty page with hasMore', () => {
  const localS1 = makeSession({ id: 'same-id', hostId: '', title: 'Local Old' });
  const sshS1 = makeSession({ id: 'same-id', hostId: 'ssh-1', title: 'SSH Session' });
  const localS1Updated = makeSession({ id: 'same-id', hostId: '', title: 'Local Fresh' });
  const localS2 = makeSession({ id: 's-2', hostId: '', title: 'Page 2' });

  const merged = mergeSessionPages([localS1], [sshS1, localS1Updated, localS2]);
  assert.equal(merged.length, 3);
  assert.equal(merged[0].title, 'Local Fresh');
  assert.equal(merged[1].hostId, 'ssh-1');
  assert.equal(merged[2].id, 's-2');

  // Empty page with hasMore=true and nextPageToken must keep hasMore=true
  const sparse = applySessionPageAppend(merged, [], true, 'cursor-3');
  assert.equal(sparse.sessions.length, 3);
  assert.equal(sparse.addedCount, 0);
  assert.equal(sparse.hasMore, true);
  assert.equal(sparse.nextPageToken, 'cursor-3');

  // Missing token terminates pagination
  const done = applySessionPageAppend(merged, [], true, '');
  assert.equal(done.hasMore, false);
  assert.equal(done.nextPageToken, '');
});

test('composeWorkspaceScopeKey isolates account+device+host+workspace and drag reorder resists realtime updates', () => {
  const scopeA = composeWorkspaceScopeKey('live_relay', 'mainland-cn', 'acc-1', 'dev-1');
  const scopeB = composeWorkspaceScopeKey('live_relay', 'mainland-cn', 'acc-1', 'dev-2');
  assert.notEqual(scopeA, scopeB);

  const workspaces = [
    makeWorkspace({ id: 'ws-shared', hostId: '', name: 'Local Repo', root: '/repo' }),
    makeWorkspace({ id: 'ws-shared', hostId: 'ssh-1', name: 'SSH Repo', root: '/repo' }),
    makeWorkspace({ id: 'ws-running', hostId: '', name: 'Running Repo', root: '/run' }),
    makeWorkspace({ id: 'ws-idle-3', hostId: '', name: 'Third Repo', root: '/three' })
  ];
  const sessions = [
    makeSession({ id: 's-run', hostId: '', workspaceId: 'ws-running', activity: 'turn', updatedAt: '2026-11-28T03:00:00Z' }),
    makeSession({ id: 's-1', hostId: '', workspaceId: 'ws-shared', updatedAt: '2026-11-28T02:30:00Z' }),
    makeSession({ id: 's-2', hostId: 'ssh-1', workspaceId: 'ws-shared', updatedAt: '2026-11-28T02:00:00Z' }),
    makeSession({ id: 's-3', hostId: '', workspaceId: 'ws-idle-3', updatedAt: '2026-11-28T01:00:00Z' })
  ];

  const groups = buildProjectGroups(workspaces, sessions, [], [], scopeA);
  // Running group stays first, local & ssh workspaces with identical raw id have distinct identityKeys
  assert.equal(groups[0].workspaceId, 'ws-running');
  assert.notEqual(groups[1].identityKey, groups[2].identityKey);

  // Drag ws-idle-3 before Local Repo while a realtime update inserts a new idle project in the background
  const movedKey = groups[3].identityKey;
  const followingKeys = [groups[1].identityKey, groups[2].identityKey];
  const realtimeGroups = buildProjectGroups(
    [...workspaces, makeWorkspace({ id: 'ws-rt', hostId: '', name: 'Realtime', root: '/rt' })],
    [...sessions, makeSession({ id: 's-rt', hostId: '', workspaceId: 'ws-rt', updatedAt: '2026-11-28T02:45:00Z' })],
    [],
    [],
    scopeA
  );
  const customOrder = reorderWorkspaceByIdentity(realtimeGroups, [], movedKey, [], followingKeys);
  const resorted = buildProjectGroups(
    [...workspaces, makeWorkspace({ id: 'ws-rt', hostId: '', name: 'Realtime', root: '/rt' })],
    [...sessions, makeSession({ id: 's-rt', hostId: '', workspaceId: 'ws-rt', updatedAt: '2026-11-28T02:45:00Z' })],
    [],
    customOrder,
    scopeA
  );
  // Running project stays pinned at index 0; dragged project lands right before Local Repo
  assert.equal(resorted[0].workspaceId, 'ws-running');
  const idxMoved = resorted.findIndex((g) => g.identityKey === movedKey);
  const idxLocal = resorted.findIndex((g) => g.identityKey === groups[1].identityKey);
  assert.ok(idxMoved > 0 && idxMoved < idxLocal);
});

test('completed project groups default collapsed, count archived sessions accurately, and remember per-project expand state with scope isolation', () => {
  const prefs = new AppPreferencesStore();
  assert.equal(prefs.completedGroupMode, 'project');

  const scopeDev1 = composeWorkspaceScopeKey('live_relay', 'mainland-cn', 'acc-1', 'dev-1');
  const scopeDev2 = composeWorkspaceScopeKey('live_relay', 'mainland-cn', 'acc-1', 'dev-2');
  const workspaces = [
    makeWorkspace({ id: 'ws-a', name: 'Alpha', root: '/repo/alpha' }),
    makeWorkspace({ id: 'ws-b', name: 'Beta', root: '/repo/beta' }),
    makeWorkspace({ id: 'ws-empty', name: 'Empty', root: '/repo/empty' })
  ];
  const sessions = [
    makeSession({ id: 'done-1', workspaceId: 'ws-a', archived: true, updatedAt: '2026-11-28T10:00:00Z' }),
    makeSession({ id: 'done-2', workspaceId: 'ws-a', archived: true, updatedAt: '2026-11-27T10:00:00Z' }),
    makeSession({ id: 'active-ignored', workspaceId: 'ws-a', archived: false, updatedAt: '2026-11-29T10:00:00Z' }),
    makeSession({ id: 'done-3', workspaceId: 'ws-b', archived: true, updatedAt: '2026-11-26T10:00:00Z' })
  ];

  const groupsDev1 = buildCompletedProjectGroups(workspaces, sessions, scopeDev1);
  assert.equal(groupsDev1.length, 2);
  assert.equal(groupsDev1[0].name, 'Alpha');
  assert.equal(groupsDev1[0].sessions.length, 2);
  assert.equal(groupsDev1[1].name, 'Beta');
  assert.equal(groupsDev1[1].sessions.length, 1);

  // Default state: all completed project groups are collapsed
  const collapsedRows = buildCompletedProjectSidebarRows(
    groupsDev1, [], workspaces, prefs.expandedCompletedWorkspaceKeys, '', undefined
  );
  assert.equal(collapsedRows.length, 2);
  assert.equal(collapsedRows[0].kind, 'group_header');
  assert.equal(collapsedRows[0].headerCount, 2);
  assert.equal(collapsedRows[0].headerCollapsed, true);
  assert.equal(collapsedRows[1].kind, 'group_header');
  assert.equal(collapsedRows[1].headerCount, 1);
  assert.equal(collapsedRows[1].headerCollapsed, true);

  // Expand Alpha on dev-1: only Alpha expands, Beta remains collapsed
  const alphaKeyDev1 = groupsDev1[0].identityKey;
  assert.equal(prefs.isCompletedProjectExpanded(alphaKeyDev1), false);
  prefs.toggleCompletedProjectExpanded(alphaKeyDev1);
  assert.equal(prefs.isCompletedProjectExpanded(alphaKeyDev1), true);

  const expandedRows = buildCompletedProjectSidebarRows(
    groupsDev1, [], workspaces, prefs.expandedCompletedWorkspaceKeys, '', undefined
  );
  assert.equal(expandedRows.length, 4);
  assert.equal(expandedRows[0].headerCollapsed, false);
  assert.equal(expandedRows[1].kind, 'session');
  assert.equal(expandedRows[2].kind, 'session');
  assert.equal(expandedRows[3].kind, 'group_header');
  assert.equal(expandedRows[3].headerCollapsed, true);

  // Same workspace on dev-2 uses a different scoped key, so it stays collapsed
  const groupsDev2 = buildCompletedProjectGroups(workspaces, sessions, scopeDev2);
  assert.notEqual(groupsDev2[0].identityKey, alphaKeyDev1);
  assert.equal(prefs.isCompletedProjectExpanded(groupsDev2[0].identityKey), false);
  const dev2Rows = buildCompletedProjectSidebarRows(
    groupsDev2, [], workspaces, prefs.expandedCompletedWorkspaceKeys, '', undefined
  );
  assert.equal(dev2Rows.length, 2);
  assert.equal(dev2Rows[0].headerCollapsed, true);

  // Toggle Alpha back to collapsed
  prefs.toggleCompletedProjectExpanded(alphaKeyDev1);
  assert.equal(prefs.isCompletedProjectExpanded(alphaKeyDev1), false);
});

test('completed time buckets classify local calendar boundaries accurately and omit empty buckets', () => {
  // Wednesday 2026-11-25 14:30 local time (Monday of this week = 2026-11-23)
  const wedNoonMs = new Date(2026, 10, 25, 14, 30, 0, 0).getTime();
  const todayStartIso = new Date(2026, 10, 25, 0, 0, 0, 0).toISOString();
  const yesterdayEndIso = new Date(2026, 10, 24, 23, 59, 59, 999).toISOString();
  const yesterdayStartIso = new Date(2026, 10, 24, 0, 0, 0, 0).toISOString();
  const mondayEndIso = new Date(2026, 10, 23, 23, 59, 59, 999).toISOString();
  const mondayStartIso = new Date(2026, 10, 23, 0, 0, 0, 0).toISOString();
  const prevSundayEndIso = new Date(2026, 10, 22, 23, 59, 59, 999).toISOString();

  assert.equal(classifyCompletedTimeBucket(todayStartIso, wedNoonMs), 'today');
  assert.equal(classifyCompletedTimeBucket(yesterdayEndIso, wedNoonMs), 'yesterday');
  assert.equal(classifyCompletedTimeBucket(yesterdayStartIso, wedNoonMs), 'yesterday');
  assert.equal(classifyCompletedTimeBucket(mondayEndIso, wedNoonMs), 'this_week');
  assert.equal(classifyCompletedTimeBucket(mondayStartIso, wedNoonMs), 'this_week');
  assert.equal(classifyCompletedTimeBucket(prevSundayEndIso, wedNoonMs), 'earlier');
  assert.equal(classifyCompletedTimeBucket('', wedNoonMs), 'earlier');
  assert.equal(classifyCompletedTimeBucket('not-a-date', wedNoonMs), 'earlier');

  // Monday boundary: Sunday stays 'yesterday' while Saturday is 'earlier'
  const monMorningMs = new Date(2026, 10, 30, 9, 0, 0, 0).getTime();
  assert.equal(classifyCompletedTimeBucket(new Date(2026, 10, 29, 22, 0, 0, 0).toISOString(), monMorningMs), 'yesterday');
  assert.equal(classifyCompletedTimeBucket(new Date(2026, 10, 28, 22, 0, 0, 0).toISOString(), monMorningMs), 'earlier');

  // Full 4 buckets ordering & labels
  const workspaces = [makeWorkspace({ id: 'ws-a', name: 'Alpha', root: '/repo/alpha' })];
  const allFour = buildCompletedTimeBucketGroups(
    [
      makeSession({ id: 's-earlier', archived: true, updatedAt: prevSundayEndIso }),
      makeSession({ id: 's-today', archived: true, updatedAt: todayStartIso }),
      makeSession({ id: 's-week', archived: true, updatedAt: mondayStartIso }),
      makeSession({ id: 's-yesterday', archived: true, updatedAt: yesterdayEndIso }),
      makeSession({ id: 's-active', archived: false, updatedAt: todayStartIso })
    ],
    [],
    workspaces,
    '',
    undefined,
    wedNoonMs
  );
  assert.deepEqual(allFour.map((g) => g.key), ['today', 'yesterday', 'this_week', 'earlier']);
  assert.deepEqual(allFour.map((g) => g.label), ['今天', '昨天', '本周', '更早']);
  assert.deepEqual(allFour.map((g) => g.rows.length), [1, 1, 1, 1]);

  // Sparse sessions: empty buckets must not be emitted
  const sparse = buildCompletedTimeBucketGroups(
    [
      makeSession({ id: 's-today', archived: true, updatedAt: todayStartIso }),
      makeSession({ id: 's-earlier', archived: true, updatedAt: prevSundayEndIso })
    ],
    [],
    workspaces,
    '',
    undefined,
    wedNoonMs
  );
  assert.deepEqual(sparse.map((g) => g.key), ['today', 'earlier']);
});

test('A-04 friendly device name backfill overrides empty or UUID names without overwriting user-friendly names', () => {
  const uuid = '99542969-904f-463f-821c-7c5e88e9b99a';
  assert.equal(isUuidLike(uuid), true);
  assert.equal(isUuidLike('Studio-MacBook-Pro.local'), false);

  assert.equal(shouldBackfillDeviceName('', uuid), true);
  assert.equal(shouldBackfillDeviceName(uuid, uuid), true);
  assert.equal(shouldBackfillDeviceName('11111111-2222-3333-4444-555555555555', 'dev-1'), true);
  assert.equal(shouldBackfillDeviceName('工作室 Mac Studio', uuid), false);

  // Alias / displayName / hostname priority and UUID rejection
  assert.equal(pickFriendlyDeviceName(uuid, 'Studio-MacBook-Pro.local'), 'Studio-MacBook-Pro.local');
  assert.equal(pickFriendlyDeviceName(uuid, uuid, '', 'mac-mini.local'), 'mac-mini.local');
  assert.equal(pickFriendlyDeviceName(uuid, '', 'My MacBook', 'mac-mini.local'), 'My MacBook');
  assert.equal(pickFriendlyDeviceName(uuid, uuid, uuid, uuid), '');

  const devices = [makeDevice({ deviceId: uuid, alias: 'Studio-MacBook-Pro.local' })];
  // Empty and raw UUID names are replaced by friendly alias
  assert.equal(resolveSyncedActiveDeviceName('', uuid, devices), 'Studio-MacBook-Pro.local');
  assert.equal(resolveSyncedActiveDeviceName(uuid, uuid, devices), 'Studio-MacBook-Pro.local');
  // Existing friendly name must NOT be overwritten
  assert.equal(resolveSyncedActiveDeviceName('工作室 Mac Studio', uuid, devices), '');
  // Cached fallback alias fills in before device list arrives, unless it is also a UUID
  assert.equal(resolveSyncedActiveDeviceName(uuid, uuid, [], 'Cached Mac'), 'Cached Mac');
  assert.equal(resolveSyncedActiveDeviceName(uuid, uuid, [], uuid), '');
});

test('sidebar settings row drops material suffix, search placeholder is concise, and DevicesSlimProgressBar is removed', () => {
  const panelSrc = readFileSync(new URL('components/DevicesSidebarPanel.ets', devicesRoot), 'utf8');
  const atomsSrc = readFileSync(new URL('components/DevicesUiAtoms.ets', devicesRoot), 'utf8');
  const chromeSrc = readFileSync(new URL('components/SidebarChrome.ets', devicesRoot), 'utf8');

  const indicatorMatch = panelSrc.match(/private settingsIndicator\(\): string \{[\s\S]*?\n  \}/);
  assert.ok(indicatorMatch, 'settingsIndicator method must exist');
  assert.match(indicatorMatch[0], /月之暗面/);
  assert.match(indicatorMatch[0], /月之亮面/);
  assert.doesNotMatch(indicatorMatch[0], /精致光感|柔和光感|关闭光感/);

  assert.match(panelSrc, /placeholder:\s*'搜索标题或分支'/);
  assert.doesNotMatch(panelSrc, /\.fontSize\(\s*9\s*\)/);

  assert.doesNotMatch(atomsSrc, /DevicesSlimProgressBar/);
  assert.doesNotMatch(chromeSrc, /DevicesSlimProgressBar/);
  assert.doesNotMatch(panelSrc, /DevicesSlimProgressBar/);

  // ActiveComputerCard keeps single-line ellipsis on device name
  const cardMatch = chromeSrc.match(/export struct ActiveComputerCard \{[\s\S]*?export struct QuotaCompactCard/);
  assert.ok(cardMatch, 'ActiveComputerCard must exist');
  assert.match(cardMatch[0], /\.maxLines\(1\)/);
  assert.match(cardMatch[0], /TextOverflow\.Ellipsis/);
});

function makePagedSessions(count, startMinute = 100, hostId = '', archived = false) {
  const list = [];
  for (let i = 0; i < count; i++) {
    const num = String(i + 1).padStart(2, '0');
    const ts = new Date(Date.UTC(2026, 10, 30, 10, startMinute - i, 0)).toISOString();
    list.push(makeSession({
      id: `s-${num}`,
      hostId,
      workspaceId: 'ws-1',
      title: `Session ${num}`,
      updatedAt: ts,
      archived,
      archivedAt: archived ? ts : ''
    }));
  }
  return list;
}

test('refreshSessionPagesToDepth preserves 50-item pagination depth and cursor, removes deleted/archived items, deduplicates boundary shifts, and keeps row identity', async () => {
  const initialAll = makePagedSessions(60, 120);
  // Add a same-id SSH session alongside local s-10 to confirm cross-host preservation
  initialAll[9] = makeSession({
    id: 'shared-id',
    hostId: '',
    workspaceId: 'ws-1',
    title: 'Local Shared',
    updatedAt: initialAll[9].updatedAt
  });
  initialAll[10] = makeSession({
    id: 'shared-id',
    hostId: 'ssh-1',
    workspaceId: 'ws-1',
    title: 'SSH Shared',
    updatedAt: initialAll[10].updatedAt
  });

  // User loaded page 1 (25) + page 2 (25) = 50 items
  const loaded50 = initialAll.slice(0, 50);
  const workspaces = [makeWorkspace({ id: 'ws-1', name: 'Main', root: '/repo/a' })];
  const prevGroups = buildProjectGroups(workspaces, loaded50, [], [], 'scope-1');
  const prevRows = buildProjectSidebarRows(prevGroups, [], workspaces, [], '', undefined);
  const trackedRowBefore = prevRows.find((r) => r.key === 'a#s##s-40');
  assert.ok(trackedRowBefore, 'page-2 row s-40 must exist before refresh');

  // Server state after global event: s-05 (page 1) archived, s-30 (page 2) deleted, s-00 created at top,
  // and s-26 shifts into page 1 while transiently also echoed in page 2 (boundary overlap).
  const newTop = makeSession({
    id: 's-00',
    hostId: '',
    workspaceId: 'ws-1',
    title: 'Brand New',
    updatedAt: new Date(Date.UTC(2026, 10, 30, 12, 5, 0)).toISOString()
  });
  const serverActive = [newTop, ...initialAll.filter((s) => s.id !== 's-05' && s.id !== 's-30')];
  const page1 = serverActive.slice(0, 25);
  // Inject overlap duplicate of page1[24] (the shifted boundary item) at the head of page 2
  const page2 = [page1[24], ...serverActive.slice(25, 50)];
  const requestedTokens = [];

  const result = await refreshSessionPagesToDepth(
    () => 2,
    loaded50,
    true,
    'cursor-old-p3',
    {
      fetchFirstPage: async () => ({
        items: page1,
        groups: [],
        total: serverActive.length,
        hasMore: true,
        nextPageToken: 'cursor-p2',
        unavailableHosts: []
      }),
      fetchNextPage: async (token) => {
        requestedTokens.push(token);
        return {
          items: page2,
          groups: [],
          total: serverActive.length,
          hasMore: true,
          nextPageToken: 'cursor-p3-fresh',
          unavailableHosts: []
        };
      },
      reconcilePage: (items) => items,
      isCancelled: () => false
    }
  );

  assert.ok(result);
  assert.equal(result.preservedTailOnPartialFailure, false);
  assert.equal(result.loadedPages, 2);
  assert.equal(result.items.length, 50, 'pagination depth must remain 50 instead of truncating to 25');
  assert.equal(result.hasMore, true);
  assert.equal(result.nextPageToken, 'cursor-p3-fresh');
  assert.deepEqual(requestedTokens, ['cursor-p2']);

  // Deleted/archived items from page 1 & page 2 are gone, new item is present, boundary duplicate is deduped
  const keys = result.items.map((s) => `${s.hostId}#${s.id}`);
  assert.equal(new Set(keys).size, result.items.length, 'no duplicate (hostId, id) across pages');
  assert.equal(keys[0], '#s-00');
  assert.equal(keys.includes('#s-05'), false);
  assert.equal(keys.includes('#s-30'), false);
  assert.equal(keys.includes('#shared-id'), true);
  assert.equal(keys.includes('ssh-1#shared-id'), true);

  // In-place row reconciliation keeps existing page-2 SidebarListRow instance alive for scroll stability
  const nextGroups = buildProjectGroups(workspaces, result.items, [], [], 'scope-1');
  const nextRows = mergeSidebarRows(prevRows, buildProjectSidebarRows(nextGroups, [], workspaces, [], '', undefined));
  const trackedRowAfter = nextRows.find((r) => r.key === 'a#s##s-40');
  assert.equal(trackedRowAfter, trackedRowBefore, 'page-2 row instance must be reused in place');
});

test('refreshSessionPagesToDepth handles dynamic depth growth, page-2 failure fallback without truncating 50 to 25, archived depth, and batch-archive shrink', async () => {
  const all80 = makePagedSessions(80, 160);
  let targetPages = 2;

  // 1) Dynamic targetPages grows 2 -> 3 mid-refresh (concurrent loadMore completes)
  const grown = await refreshSessionPagesToDepth(
    () => targetPages,
    all80.slice(0, 50),
    true,
    'old-50',
    {
      fetchFirstPage: async () => {
        targetPages = 3;
        return { items: all80.slice(0, 25), groups: [], total: 80, hasMore: true, nextPageToken: '25', unavailableHosts: [] };
      },
      fetchNextPage: async (token) => {
        const offset = Number(token);
        const end = offset + 25;
        return {
          items: all80.slice(offset, end),
          groups: [],
          total: 80,
          hasMore: end < 80,
          nextPageToken: end < 80 ? String(end) : '',
          unavailableHosts: []
        };
      },
      reconcilePage: (items) => items,
      isCancelled: () => false
    }
  );
  assert.equal(grown.items.length, 75);
  assert.equal(grown.loadedPages, 3);
  assert.equal(grown.nextPageToken, '75');

  // 2) Page-2 network failure falls back to prefix+tail merge without shrinking 50 -> 25,
  // drops silently archived item in page-1 window (s-03), drops realtime-deleted page-2 item (s-35),
  // deduplicates shifted s-26, and protects locally-bumped page-2 item (s-40).
  const loaded50 = all80.slice(0, 50).map((s) => makeSession(s));
  // Simulate s-40 having a newer local timestamp from a realtime meta update
  loaded50[39].updatedAt = new Date(Date.UTC(2026, 10, 30, 12, 55, 0)).toISOString();
  const page1AfterChanges = [
    ...all80.slice(0, 2),
    ...all80.slice(3, 26) // s-03 removed, s-26 moved into page 1
  ];
  const fallback = await refreshSessionPagesToDepth(
    () => 2,
    loaded50,
    true,
    'cursor-p3-prev',
    {
      fetchFirstPage: async () => ({
        items: page1AfterChanges,
        groups: [],
        total: 79,
        hasMore: true,
        nextPageToken: 'cursor-p2',
        unavailableHosts: []
      }),
      fetchNextPage: async () => {
        throw new Error('HTTP 504 on page 2');
      },
      reconcilePage: (items) => items,
      isCancelled: () => false
    },
    (item) => item.id === 's-35',
    (item) => item.id === 's-40'
  );
  assert.equal(fallback.preservedTailOnPartialFailure, true);
  assert.equal(fallback.loadedPages, 2);
  assert.equal(fallback.hasMore, true);
  assert.equal(fallback.nextPageToken, 'cursor-p3-prev');
  assert.equal(fallback.items.length, 48, '50 minus s-03 (prefix archived) and s-35 (realtime deleted), s-26 deduped');
  assert.equal(fallback.items.some((s) => s.id === 's-03'), false);
  assert.equal(fallback.items.some((s) => s.id === 's-35'), false);
  assert.equal(fallback.items.filter((s) => s.id === 's-26').length, 1);
  assert.equal(fallback.items.some((s) => s.id === 's-40'), true, 'locally bumped page-2 session must not be dropped');

  // 3) Server shrinks below page 1 (batch archived -> hasMore=false): collapses cleanly to server truth
  const shrunk = mergeFirstPageRefreshWithTail(
    loaded50,
    all80.slice(0, 12),
    false,
    '',
    true,
    'cursor-p3-prev',
    2
  );
  assert.equal(shrunk.items.length, 12);
  assert.equal(shrunk.hasMore, false);
  assert.equal(shrunk.nextPageToken, '');
  assert.equal(shrunk.loadedPages, 1);

  // 4) Archived (done) tab also preserves 2-page depth (50 -> 50) while removing restored/deleted items
  const archived60 = makePagedSessions(60, 120, '', true);
  const archivedAfterRestore = archived60.filter((s) => s.id !== 's-04' && s.id !== 's-33');
  const doneRefresh = await refreshSessionPagesToDepth(
    () => 2,
    archived60.slice(0, 50),
    true,
    'arch-50',
    {
      fetchFirstPage: async () => ({
        items: archivedAfterRestore.slice(0, 25),
        groups: [],
        total: archivedAfterRestore.length,
        hasMore: true,
        nextPageToken: '25',
        unavailableHosts: []
      }),
      fetchNextPage: async (token) => {
        const offset = Number(token);
        return {
          items: archivedAfterRestore.slice(offset, offset + 25),
          groups: [],
          total: archivedAfterRestore.length,
          hasMore: offset + 25 < archivedAfterRestore.length,
          nextPageToken: offset + 25 < archivedAfterRestore.length ? String(offset + 25) : '',
          unavailableHosts: []
        };
      },
      reconcilePage: (items) => items,
      isCancelled: () => false
    }
  );
  assert.equal(doneRefresh.items.length, 50);
  assert.equal(doneRefresh.loadedPages, 2);
  assert.equal(doneRefresh.items.some((s) => s.id === 's-04'), false);
  assert.equal(doneRefresh.items.some((s) => s.id === 's-33'), false);
});

test('legacy updateKind meta decoded by LiveWsDecoder never clobbers running/background activity, pending approval/question, archived state, or missing partial fields', () => {
  const runningApproval = makeSession({
    id: 'sess-run',
    hostId: '',
    title: 'Original Title',
    lastPrompt: 'Original Prompt',
    activity: 'turn',
    pendingInteraction: 'approval',
    lastTurnOutcome: 'completed',
    updatedAt: '2026-11-30T10:00:00Z'
  });
  const bgQuestion = makeSession({
    id: 'sess-bg',
    hostId: 'ssh-1',
    title: 'BG Title',
    lastPrompt: 'BG Prompt',
    activity: 'background',
    pendingInteraction: 'question',
    updatedAt: '2026-11-30T10:00:00Z'
  });
  const archivedSession = makeSession({
    id: 'sess-done',
    hostId: '',
    title: 'Archived Old',
    lastPrompt: 'Done Prompt',
    activity: 'idle',
    pendingInteraction: 'none',
    archived: true,
    archivedAt: '2026-11-30T09:00:00Z',
    updatedAt: '2026-11-30T09:00:00Z'
  });

  // 1) Official LiveWsDecoder: session.meta.updated with ONLY title (missing last_prompt, activity, pending_interaction, archived)
  const titleOnlyFrame = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:05:00Z',
    payload: {
      type: 'session.meta.updated',
      session_id: 'sess-run',
      patch: { title: 'Renamed Live' }
    }
  }));
  assert.equal(titleOnlyFrame?.type, 'session');
  assert.equal(titleOnlyFrame?.updateKind, 'meta');
  assert.equal(titleOnlyFrame?.titleChanged, true);
  assert.equal(titleOnlyFrame?.lastPromptChanged, false);
  assert.equal(titleOnlyFrame?.session.activity, 'idle');
  assert.equal(titleOnlyFrame?.session.pendingInteraction, 'none');

  let state = applyRealtimeSessionChange(
    [runningApproval, bgQuestion],
    [archivedSession],
    titleOnlyFrame.change,
    titleOnlyFrame.session,
    true,
    {
      updateKind: titleOnlyFrame.updateKind,
      titleChanged: titleOnlyFrame.titleChanged,
      lastPromptChanged: titleOnlyFrame.lastPromptChanged,
      eventCreatedAt: titleOnlyFrame.eventCreatedAt,
      sourceHostId: ''
    }
  );
  assert.equal(state.changed, true);
  assert.equal(runningApproval.title, 'Renamed Live');
  assert.equal(runningApproval.lastPrompt, 'Original Prompt');
  assert.equal(runningApproval.activity, 'turn', 'meta update must NOT clobber running turn');
  assert.equal(runningApproval.pendingInteraction, 'approval', 'meta update must NOT clobber pending approval');
  assert.equal(runningApproval.lastTurnOutcome, 'completed');

  // 2) Official LiveWsDecoder: session.meta.updated with ONLY last_prompt on SSH background+question session
  const promptOnlyFrame = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:06:00Z',
    payload: {
      type: 'session.meta.updated',
      session_id: 'sess-bg',
      patch: { last_prompt: 'Updated Prompt' }
    }
  }));
  assert.equal(promptOnlyFrame?.titleChanged, false);
  assert.equal(promptOnlyFrame?.lastPromptChanged, true);

  state = applyRealtimeSessionChange(
    state.active,
    state.archived,
    promptOnlyFrame.change,
    promptOnlyFrame.session,
    true,
    {
      updateKind: promptOnlyFrame.updateKind,
      titleChanged: promptOnlyFrame.titleChanged,
      lastPromptChanged: promptOnlyFrame.lastPromptChanged,
      eventCreatedAt: promptOnlyFrame.eventCreatedAt,
      sourceHostId: 'ssh-1'
    }
  );
  assert.equal(state.changed, true);
  assert.equal(bgQuestion.title, 'BG Title', 'missing title must NOT overwrite existing title');
  assert.equal(bgQuestion.lastPrompt, 'Updated Prompt');
  assert.equal(bgQuestion.activity, 'background', 'meta update must NOT clobber background activity');
  assert.equal(bgQuestion.pendingInteraction, 'question', 'meta update must NOT clobber pending question');

  // 3) Official LiveWsDecoder: session.meta.updated with NEITHER title NOR last_prompt (e.g. custom patch)
  const emptyMetaFrame = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:07:00Z',
    payload: {
      type: 'session.meta.updated',
      session_id: 'sess-run',
      patch: { custom_flag: true }
    }
  }));
  assert.equal(emptyMetaFrame?.titleChanged, false);
  assert.equal(emptyMetaFrame?.lastPromptChanged, false);

  state = applyRealtimeSessionChange(
    state.active,
    state.archived,
    emptyMetaFrame.change,
    emptyMetaFrame.session,
    true,
    {
      updateKind: emptyMetaFrame.updateKind,
      titleChanged: emptyMetaFrame.titleChanged,
      lastPromptChanged: emptyMetaFrame.lastPromptChanged,
      eventCreatedAt: emptyMetaFrame.eventCreatedAt,
      sourceHostId: ''
    }
  );
  assert.equal(state.changed, false);
  assert.equal(runningApproval.title, 'Renamed Live');
  assert.equal(runningApproval.lastPrompt, 'Original Prompt');
  assert.equal(runningApproval.activity, 'turn');
  assert.equal(runningApproval.pendingInteraction, 'approval');
  assert.equal(runningApproval.updatedAt, '2026-11-30T10:05:00Z', 'no-op meta must not bump updatedAt');

  // 4) Direct caller passing updateKind: 'meta' without titleChanged/lastPromptChanged booleans
  const directPartial = makeSession({
    id: 'sess-run',
    hostId: '',
    title: '',
    lastPrompt: 'Direct Prompt',
    activity: 'idle',
    pendingInteraction: 'none',
    updatedAt: '2026-11-30T10:08:00Z'
  });
  state = applyRealtimeSessionChange(
    state.active,
    state.archived,
    'updated',
    directPartial,
    true,
    { updateKind: 'meta' }
  );
  assert.equal(runningApproval.title, 'Renamed Live');
  assert.equal(runningApproval.lastPrompt, 'Direct Prompt');
  assert.equal(runningApproval.activity, 'turn');
  assert.equal(runningApproval.pendingInteraction, 'approval');

  // 5) session.meta.updated on archived session preserves archived=true and archivedAt
  const archivedRenameFrame = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:09:00Z',
    payload: {
      type: 'session.meta.updated',
      session_id: 'sess-done',
      patch: { title: 'Archived Renamed' }
    }
  }));
  state = applyRealtimeSessionChange(
    state.active,
    state.archived,
    archivedRenameFrame.change,
    archivedRenameFrame.session,
    true,
    {
      updateKind: archivedRenameFrame.updateKind,
      titleChanged: archivedRenameFrame.titleChanged,
      lastPromptChanged: archivedRenameFrame.lastPromptChanged,
      eventCreatedAt: archivedRenameFrame.eventCreatedAt,
      sourceHostId: ''
    }
  );
  assert.equal(state.archived.length, 1);
  assert.equal(archivedSession.title, 'Archived Renamed');
  assert.equal(archivedSession.archived, true, 'meta update must NOT unarchive an archived session');
  assert.equal(archivedSession.archivedAt, '2026-11-30T09:00:00Z');

  // 6) Unknown session meta event is ignored (not inserted as partial stub)
  const unknownMeta = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:10:00Z',
    payload: {
      type: 'session.meta.updated',
      session_id: 'unknown-id',
      patch: { title: 'Ghost' }
    }
  }));
  const beforeLen = state.active.length;
  state = applyRealtimeSessionChange(
    state.active,
    state.archived,
    unknownMeta.change,
    unknownMeta.session,
    true,
    {
      updateKind: unknownMeta.updateKind,
      titleChanged: unknownMeta.titleChanged,
      lastPromptChanged: unknownMeta.lastPromptChanged,
      sourceHostId: ''
    }
  );
  assert.equal(state.changed, false);
  assert.equal(state.active.length, beforeLen);

  // 7) Official LiveWsDecoder: event.session.work_changed (updateKind: 'work') preserves title/lastPrompt/archived
  const workFrame = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:11:00Z',
    payload: {
      type: 'event.session.work_changed',
      session_id: 'sess-run',
      busy: true,
      main_turn_active: false,
      pending_interaction: 'question',
      last_turn_reason: 'completed'
    }
  }));
  assert.equal(workFrame?.updateKind, 'work');
  state = applyRealtimeSessionChange(
    state.active,
    state.archived,
    workFrame.change,
    workFrame.session,
    true,
    { updateKind: workFrame.updateKind, eventCreatedAt: workFrame.eventCreatedAt, sourceHostId: '' }
  );
  assert.equal(runningApproval.activity, 'background');
  assert.equal(runningApproval.pendingInteraction, 'question');
  assert.equal(runningApproval.title, 'Renamed Live');
  assert.equal(runningApproval.lastPrompt, 'Direct Prompt');
});

test('strict host isolation across applyRealtimeSessionChange, applyRealtimeSessionActivityPatch, and SidebarRealtimeTracker', () => {
  assert.equal(resolveSessionEventHostId('', ''), '');
  assert.equal(resolveSessionEventHostId('ssh-1', ''), 'ssh-1');
  assert.equal(resolveSessionEventHostId('', 'ssh-1'), 'ssh-1');
  assert.equal(resolveSessionEventHostId('ssh-1', 'ssh-1'), 'ssh-1');
  assert.equal(resolveSessionEventHostId('ssh-2', 'ssh-1'), undefined);

  const localSess = makeSession({
    id: 'same-id',
    hostId: '',
    title: 'Local Running',
    activity: 'turn',
    pendingInteraction: 'approval',
    updatedAt: '2026-11-30T10:00:00Z'
  });
  const sshSess = makeSession({
    id: 'same-id',
    hostId: 'ssh-1',
    title: 'SSH Idle',
    activity: 'idle',
    pendingInteraction: 'none',
    updatedAt: '2026-11-30T10:00:00Z'
  });

  // Patching SSH host must NOT affect local host and vice versa
  assert.equal(applyRealtimeSessionActivityPatch([localSess, sshSess], 'same-id', 'turn', 'question', undefined, 'ssh-1'), true);
  assert.equal(sshSess.activity, 'turn');
  assert.equal(sshSess.pendingInteraction, 'question');
  assert.equal(localSess.activity, 'turn');
  assert.equal(localSess.pendingInteraction, 'approval');

  assert.equal(applyRealtimeSessionActivityPatch([localSess, sshSess], 'same-id', 'idle', 'none', 'completed', ''), true);
  assert.equal(localSess.activity, 'idle');
  assert.equal(localSess.pendingInteraction, 'none');
  assert.equal(sshSess.activity, 'turn', 'local idle patch must not clobber ssh-1 running');
  assert.equal(sshSess.pendingInteraction, 'question', 'local clear patch must not clobber ssh-1 pending');

  // Deleting local same-id must NOT delete ssh-1 same-id
  const afterLocalDelete = applyRealtimeSessionChange(
    [localSess, sshSess],
    [],
    'deleted',
    makeSession({ id: 'same-id', hostId: '' }),
    false,
    { sourceHostId: '' }
  );
  assert.equal(afterLocalDelete.active.length, 1);
  assert.equal(afterLocalDelete.active[0].hostId, 'ssh-1');

  // Cross-host mismatch (sourceHostId ssh-1 carrying hostId ssh-2) is rejected
  const crossHostRejected = applyRealtimeSessionChange(
    [sshSess],
    [],
    'deleted',
    makeSession({ id: 'same-id', hostId: 'ssh-2' }),
    false,
    { sourceHostId: 'ssh-1' }
  );
  assert.equal(crossHostRejected.changed, false);
  assert.equal(crossHostRejected.active.length, 1);

  // SidebarRealtimeTracker never falls back from ssh-1 to empty local host stamp
  const tracker = new SidebarRealtimeTracker();
  tracker.recordSessionEvent('deleted', makeSession({ id: 'same-id', hostId: '' }), {
    eventCreatedAt: '2026-11-30T10:05:00Z',
    sourceHostId: ''
  });
  tracker.recordActivityPatch('same-id', 'ssh-1', '2026-11-30T10:05:00Z', 'turn', 'approval');

  const restItems = [
    makeSession({ id: 'same-id', hostId: '', title: 'Local REST', updatedAt: '2026-11-30T10:00:00Z' }),
    makeSession({ id: 'same-id', hostId: 'ssh-1', title: 'SSH REST', activity: 'idle', pendingInteraction: 'none', updatedAt: '2026-11-30T10:00:00Z' })
  ];
  const reconciled = tracker.reconcileActive(restItems, 0);
  assert.equal(reconciled.length, 1, 'only local host same-id is deleted; ssh-1 survives');
  assert.equal(reconciled[0].hostId, 'ssh-1');
  assert.equal(reconciled[0].activity, 'turn');
  assert.equal(reconciled[0].pendingInteraction, 'approval');

  // Clearing ssh-1 on reconnect leaves local host stamps intact
  tracker.clearHost('ssh-1');
  const afterClear = tracker.reconcileActive([
    makeSession({ id: 'same-id', hostId: '', updatedAt: '2026-11-30T10:00:00Z' }),
    makeSession({ id: 'same-id', hostId: 'ssh-1', activity: 'idle', pendingInteraction: 'none', updatedAt: '2026-11-30T10:00:00Z' })
  ], 0);
  assert.equal(afterClear.length, 1);
  assert.equal(afterClear[0].hostId, 'ssh-1');
  assert.equal(afterClear[0].activity, 'idle', 'post-reconnect REST applies after ssh-1 stamp clear');
});

test('SidebarRealtimeTracker and mergeSessionPages resist stale REST without letting legacy meta poison running/pending or stale fields win over fresh REST', () => {
  const tracker = new SidebarRealtimeTracker();

  // Case 1: Legacy meta arrives DURING REST -> updates title, does NOT clobber REST running/approval
  const seqBeforeRest1 = tracker.getSeq();
  const metaFrame = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:05:00Z',
    payload: {
      type: 'session.meta.updated',
      session_id: 's-1',
      patch: { title: 'Live Renamed' }
    }
  }));
  tracker.recordSessionEvent(metaFrame.change, metaFrame.session, {
    updateKind: metaFrame.updateKind,
    titleChanged: metaFrame.titleChanged,
    lastPromptChanged: metaFrame.lastPromptChanged,
    eventCreatedAt: metaFrame.eventCreatedAt,
    sourceHostId: ''
  });
  const restRunning = makeSession({
    id: 's-1',
    hostId: '',
    title: 'Stale REST Title',
    lastPrompt: 'Keep REST Prompt',
    activity: 'turn',
    pendingInteraction: 'approval',
    updatedAt: '2026-11-30T10:00:00Z'
  });
  const out1 = tracker.reconcileActive([restRunning], seqBeforeRest1);
  assert.equal(out1[0].title, 'Live Renamed');
  assert.equal(out1[0].lastPrompt, 'Keep REST Prompt');
  assert.equal(out1[0].activity, 'turn', 'meta stamp must NOT clobber REST turn');
  assert.equal(out1[0].pendingInteraction, 'approval', 'meta stamp must NOT clobber REST approval');

  // Case 2: Per-field sequence isolation: old turn.started (seq 1) must NOT overwrite fresh REST idle (started at seq 1)
  // even when an in-flight meta update (seq 2) arrives during REST!
  const tracker2 = new SidebarRealtimeTracker();
  tracker2.recordActivityPatch('s-2', '', '2026-11-30T10:01:00Z', 'turn', 'approval');
  const seqAtRestStart = tracker2.getSeq();
  tracker2.recordSessionEvent('updated', makeSession({ id: 's-2', title: 'Fresh Meta', updatedAt: '2026-11-30T10:06:00Z' }), {
    updateKind: 'meta',
    titleChanged: true,
    lastPromptChanged: false,
    eventCreatedAt: '2026-11-30T10:06:00Z',
    sourceHostId: ''
  });
  const freshRestIdle = makeSession({
    id: 's-2',
    title: 'Old Title',
    activity: 'idle',
    pendingInteraction: 'none',
    updatedAt: '2026-11-30T10:05:00Z'
  });
  const out2 = tracker2.reconcileActive([freshRestIdle], seqAtRestStart);
  assert.equal(out2[0].title, 'Fresh Meta', 'in-flight meta title wins');
  assert.equal(out2[0].activity, 'idle', 'older activity stamp must NOT overwrite newer REST idle');
  assert.equal(out2[0].pendingInteraction, 'none', 'older pending stamp must NOT overwrite newer REST none');

  // Case 3: Stale REST launched AFTER WS events (seq <= startSeq) but carrying older updatedAt cannot revert live state or resurrect deleted/archived sessions
  const tracker3 = new SidebarRealtimeTracker();
  tracker3.recordSessionEvent('updated', makeSession({ id: 's-live', title: 'Live Title', updatedAt: '2026-11-30T10:05:00Z' }), {
    updateKind: 'meta',
    titleChanged: true,
    lastPromptChanged: false,
    eventCreatedAt: '2026-11-30T10:05:00Z'
  });
  tracker3.recordActivityPatch('s-live', '', '2026-11-30T10:04:00Z', 'turn', 'approval');
  tracker3.recordSessionEvent('archived', makeSession({ id: 's-arch' }), { eventCreatedAt: '2026-11-30T10:05:00Z' });
  tracker3.recordSessionEvent('deleted', makeSession({ id: 's-del' }), { eventCreatedAt: '2026-11-30T10:05:00Z' });
  const seqAfterEvents = tracker3.getSeq();

  const staleRestBatch = [
    makeSession({ id: 's-live', title: 'Old Title', activity: 'idle', pendingInteraction: 'none', updatedAt: '2026-11-30T10:00:00Z' }),
    makeSession({ id: 's-arch', title: 'Should Be Archived', updatedAt: '2026-11-30T10:05:00Z' }),
    makeSession({ id: 's-del', title: 'Should Be Deleted', updatedAt: '2026-11-30T10:05:00Z' })
  ];
  const out3 = tracker3.reconcileActive(staleRestBatch, seqAfterEvents);
  assert.equal(out3.length, 1);
  assert.equal(out3[0].id, 's-live');
  assert.equal(out3[0].title, 'Live Title');
  assert.equal(out3[0].activity, 'turn');
  assert.equal(out3[0].pendingInteraction, 'approval');

  // Case 4: mergeSessionPages does not let a strictly older duplicate overwrite fresher fields, only backfills missing metadata
  const fresher = makeSession({
    id: 's-dup',
    hostId: '',
    title: 'Fresh Title',
    activity: 'turn',
    pendingInteraction: 'approval',
    updatedAt: '2026-11-30T10:05:00Z'
  });
  const staleDup = makeSession({
    id: 's-dup',
    hostId: '',
    title: 'Stale Title',
    activity: 'idle',
    pendingInteraction: 'none',
    git: { branch: 'feat/fix' },
    updatedAt: '2026-11-30T10:00:00Z'
  });
  const merged = mergeSessionPages([fresher], [staleDup]);
  assert.equal(merged.length, 1);
  assert.equal(merged[0].title, 'Fresh Title');
  assert.equal(merged[0].activity, 'turn');
  assert.equal(merged[0].pendingInteraction, 'approval');
  assert.equal(merged[0].updatedAt, '2026-11-30T10:05:00Z');
  assert.equal(merged[0].git?.branch, 'feat/fix');
});

test('event.session.work_changed decoded by LiveWsDecoder respects activityReported/pendingInteractionReported when optional fields are omitted', () => {
  const existing = makeSession({
    id: 's-work',
    hostId: '',
    title: '审批中任务',
    activity: 'turn',
    pendingInteraction: 'approval',
    updatedAt: '2026-11-30T10:00:00Z'
  });
  const tracker = new SidebarRealtimeTracker();
  tracker.recordActivityPatch('s-work', '', '2026-11-30T10:00:00Z', 'turn', 'approval');

  // 1) work_changed with busy=true and omitted pending_interaction must NOT wipe 'approval'
  const omittedPendingFrame = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:01:00Z',
    payload: {
      type: 'event.session.work_changed',
      session_id: 's-work',
      busy: true
    }
  }));
  assert.ok(omittedPendingFrame && omittedPendingFrame.type === 'session');
  assert.equal(omittedPendingFrame.updateKind, 'work');
  assert.equal(omittedPendingFrame.session.activityReported, true);
  assert.equal(omittedPendingFrame.session.pendingInteractionReported, false);

  const afterOmittedPending = applyRealtimeSessionChange(
    [existing],
    [],
    omittedPendingFrame.change,
    omittedPendingFrame.session,
    false,
    {
      updateKind: omittedPendingFrame.updateKind,
      eventCreatedAt: omittedPendingFrame.eventCreatedAt,
      sourceHostId: ''
    }
  );
  assert.equal(afterOmittedPending.active[0].activity, 'turn');
  assert.equal(afterOmittedPending.active[0].pendingInteraction, 'approval');

  const seqBeforePartialWork = tracker.getSeq();
  tracker.recordSessionEvent(omittedPendingFrame.change, omittedPendingFrame.session, {
    updateKind: omittedPendingFrame.updateKind,
    eventCreatedAt: omittedPendingFrame.eventCreatedAt,
    sourceHostId: ''
  });
  // Reconciling a REST snapshot that still shows approval must NOT be clobbered to 'none'
  const restWithApproval = makeSession({
    id: 's-work',
    activity: 'turn',
    pendingInteraction: 'approval',
    updatedAt: '2026-11-30T10:00:00Z'
  });
  const reconciledPartial = tracker.reconcileActive([restWithApproval], seqBeforePartialWork);
  assert.equal(reconciledPartial[0].pendingInteraction, 'approval');

  // 2) work_changed with omitted busy and explicit pending_interaction='question' must NOT clobber activity='turn'
  const omittedBusyFrame = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:02:00Z',
    payload: {
      type: 'event.session.work_changed',
      session_id: 's-work',
      pending_interaction: 'question'
    }
  }));
  assert.ok(omittedBusyFrame && omittedBusyFrame.type === 'session');
  assert.equal(omittedBusyFrame.session.activityReported, false);
  assert.equal(omittedBusyFrame.session.pendingInteractionReported, true);

  const afterOmittedBusy = applyRealtimeSessionChange(
    afterOmittedPending.active,
    [],
    omittedBusyFrame.change,
    omittedBusyFrame.session,
    false,
    {
      updateKind: omittedBusyFrame.updateKind,
      eventCreatedAt: omittedBusyFrame.eventCreatedAt,
      sourceHostId: ''
    }
  );
  assert.equal(afterOmittedBusy.active[0].activity, 'turn');
  assert.equal(afterOmittedBusy.active[0].pendingInteraction, 'question');

  // 3) work_changed with explicit pending_interaction='none' and busy=false DOES clear approval/question and go idle
  const explicitClearFrame = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-30T10:03:00Z',
    payload: {
      type: 'event.session.work_changed',
      session_id: 's-work',
      busy: false,
      pending_interaction: 'none',
      last_turn_reason: 'completed'
    }
  }));
  assert.ok(explicitClearFrame && explicitClearFrame.type === 'session');
  assert.equal(explicitClearFrame.session.activityReported, true);
  assert.equal(explicitClearFrame.session.pendingInteractionReported, true);

  const afterClear = applyRealtimeSessionChange(
    afterOmittedBusy.active,
    [],
    explicitClearFrame.change,
    explicitClearFrame.session,
    false,
    {
      updateKind: explicitClearFrame.updateKind,
      eventCreatedAt: explicitClearFrame.eventCreatedAt,
      sourceHostId: ''
    }
  );
  assert.equal(afterClear.active[0].activity, 'idle');
  assert.equal(afterClear.active[0].pendingInteraction, 'none');
  assert.equal(afterClear.active[0].lastTurnOutcome, 'completed');
});

test('D8 dual-shell chrome font scaling reuses scaleChromeFontSize capped at 1.10 and sidebar panel wires depth-preserving refresh + host isolation', () => {
  // Verify D8 cap = 1.10 across all four AppFontScaleKey values
  assert.equal(CHROME_FONT_SCALE_MAX, 1.10);
  assert.equal(chromeFontScaleFactor('small'), 0.9);
  assert.equal(chromeFontScaleFactor('standard'), 1);
  assert.equal(chromeFontScaleFactor('large'), 1.10);
  assert.equal(chromeFontScaleFactor('xlarge'), 1.10);
  assert.ok(Math.abs(scaleChromeFontSize(KimiTypography.TITLE_SM, 'xlarge') - 16.5) < 1e-9);
  assert.ok(Math.abs(scaleChromeFontSize(KimiTypography.CAPTION, 'xlarge') - 13.2) < 1e-9);
  assert.ok(Math.abs(scaleChromeFontSize(KimiTypography.MICRO, 'xlarge') - 12.1) < 1e-9);

  const phoneShellSrc = readFileSync(new URL('PhoneSingleShell.ets', shellsRoot), 'utf8');
  const splitShellSrc = readFileSync(new URL('SplitBenchShell.ets', shellsRoot), 'utf8');
  const shellChromeSrc = readFileSync(new URL('ShellChrome.ets', shellsRoot), 'utf8');
  const panelSrc = readFileSync(new URL('components/DevicesSidebarPanel.ets', devicesRoot), 'utf8');
  const rowSrc = readFileSync(new URL('components/SessionRowItem.ets', devicesRoot), 'utf8');

  // Shared ShellChrome session title row uses scaleChromeFontSize
  assert.match(shellChromeSrc, /import[\s\S]*scaleChromeFontSize[\s\S]*from '@kimi\/core_design'/);
  assert.match(shellChromeSrc, /Text\(shellSessionTitle\(options\.focus\)\)[\s\S]*?\.fontSize\(scaleChromeFontSize\(KimiTypography\.TITLE_SM, options\.prefs\.appFontScale\)\)/);

  // PhoneSingleShell top bar delegates session title to ShellChrome & changes pill uses scaleChromeFontSize
  assert.match(phoneShellSrc, /import[\s\S]*scaleChromeFontSize[\s\S]*from '@kimi\/core_design'/);
  const phoneHeaderMatch = phoneShellSrc.match(/private renderSingleLayerHeader\(\): void \{[\s\S]*?\n  \}/);
  assert.ok(phoneHeaderMatch, 'PhoneSingleShell.renderSingleLayerHeader must exist');
  assert.match(phoneHeaderMatch[0], /buildShellSessionTitleRow\(/);
  assert.match(phoneHeaderMatch[0], /Text\(this\.resolveChangesLabel\(\)\)[\s\S]*?\.fontSize\(scaleChromeFontSize\(KimiTypography\.MICRO, this\.prefs\.appFontScale\)\)/);
  assert.doesNotMatch(phoneHeaderMatch[0], /\.fontSize\(KimiTypography\.(TITLE_SM|CAPTION|MICRO)\)/);

  // SplitBenchShell top command bar delegates session title to ShellChrome & pills use scaleChromeFontSize
  assert.match(splitShellSrc, /import[\s\S]*scaleChromeFontSize[\s\S]*from '@kimi\/core_design'/);
  assert.match(splitShellSrc, /@Local private prefs: AppPreferencesStore = getAppPreferencesStore\(\);/);
  const splitBarMatch = splitShellSrc.match(/private renderTopCommandBar\(\): void \{[\s\S]*?\n  \}/);
  assert.ok(splitBarMatch, 'SplitBenchShell.renderTopCommandBar must exist');
  assert.match(splitBarMatch[0], /buildShellSessionTitleRow\(/);
  assert.match(splitBarMatch[0], /Text\(this\.workspaceToggleLabel\(\)\)[\s\S]*?\.fontSize\(scaleChromeFontSize\(KimiTypography\.CAPTION, this\.prefs\.appFontScale\)\)/);
  assert.match(splitBarMatch[0], /Text\('侧边提问'\)[\s\S]*?\.fontSize\(scaleChromeFontSize\(KimiTypography\.CAPTION, this\.prefs\.appFontScale\)\)/);
  assert.doesNotMatch(splitBarMatch[0], /\.fontSize\(KimiTypography\.(TITLE_SM|CAPTION|MICRO)\)/);

  // DevicesSidebarPanel wires depth-preserving refresh, SidebarRealtimeTracker, sourceHostId, and updateKind/titleChanged/lastPromptChanged
  assert.match(panelSrc, /refreshSessionPagesToDepth\(/);
  assert.match(panelSrc, /SidebarRealtimeTracker/);
  assert.match(panelSrc, /onFrame\(frame: WsServerFrame, sourceHostId\?: string\)/);
  assert.match(panelSrc, /updateKind: ev\.updateKind/);
  assert.match(panelSrc, /titleChanged: ev\.titleChanged/);
  assert.match(panelSrc, /lastPromptChanged: ev\.lastPromptChanged/);
  assert.doesNotMatch(panelSrc, /applyActiveFirstPage/);
  assert.doesNotMatch(panelSrc, /lookupRealtimeStamp/);

  // SessionRowItem active highlight checks hostId
  assert.match(rowSrc, /this\.focus\.activeHostId\.trim\(\) === this\.session\(\)\.hostId\.trim\(\)/);
});

hooks.deregister();

test('complete realtime session omission clears pending badges across direct and late sidebar updates', () => {
  const id = 's-full-clear';
  const olderTime = '2026-11-30T10:00:00Z';
  const now = '2026-11-30T10:03:00Z';
  const frame = decodeWsServerFrame(JSON.stringify({
    type: 'session', change: 'updated', event_created_at: now,
    session: { id, workspace_id: 'ws', cwd: '/workspace', title: 'Session', created_at: olderTime,
      updated_at: now, activity: 'turn' }
  }));
  assert.equal(frame.session.pendingInteractionReported, true);
  const options = { updateKind: frame.updateKind, eventCreatedAt: frame.eventCreatedAt, sourceHostId: '' };
  for (const pendingInteraction of ['approval', 'question']) {
    const existing = makeSession({ id, title: 'Session', activity: 'turn', pendingInteraction, updatedAt: olderTime });
    const tracker = new SidebarRealtimeTracker();
    tracker.recordActivityPatch(id, '', olderTime, 'turn', pendingInteraction);
    const restStartedAt = tracker.getSeq();
    tracker.recordSessionEvent(frame.change, frame.session, options);
    assert.equal(tracker.reconcileActive([existing], restStartedAt)[0].pendingInteraction, 'none');
    const updated = applyRealtimeSessionChange([existing], [], frame.change, frame.session, false, options);
    assert.equal(updated.active[0].pendingInteraction, 'none');
    assert.equal(updated.active[0].activity, 'turn');
  }
});
