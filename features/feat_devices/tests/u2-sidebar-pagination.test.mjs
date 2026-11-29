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
const networkRoot = new URL('../../../commons/core_network/src/main/ets/', import.meta.url);
const storageRoot = new URL('../../../commons/core_storage/src/main/ets/', import.meta.url);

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
const { AppPreferencesStore } = await import(new URL('preferences/AppPreferencesStore.ets', storageRoot));
const {
  SIDEBAR_SESSION_PAGE_SIZE,
  applySessionPageAppend,
  buildCompletedProjectGroups,
  buildCompletedProjectSidebarRows,
  buildCompletedTimeBucketGroups,
  buildProjectGroups,
  classifyCompletedTimeBucket,
  composeWorkspaceScopeKey,
  isUuidLike,
  mergeSessionPages,
  pickFriendlyDeviceName,
  reorderWorkspaceByIdentity,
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
  s.updatedAt = overrides.updatedAt ?? '2026-11-28T01:00:00Z';
  s.archivedAt = overrides.archivedAt ?? '';
  s.activity = overrides.activity ?? 'idle';
  s.archived = overrides.archived ?? false;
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

hooks.deregister();
