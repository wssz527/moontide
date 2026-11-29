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
const sourceRoot = new URL('../src/main/ets/', import.meta.url);
const storageRoot = new URL('../../core_storage/src/main/ets/', import.meta.url);
const designRoot = new URL('../../core_design/', import.meta.url);
const designSourceRoot = new URL('src/main/ets/', designRoot);

const stores = new Map();
const savedStoreKeys = [];
const materialPlatform = {
  api: 26,
  hds: true,
  ui: true,
  hdsTypes: ['immersive'],
  immersive: true
};
globalThis.testDeviceInfo = {
  get sdkApiVersion() { return materialPlatform.api; },
  apiAvailable: () => materialPlatform.api >= 26
};
globalThis.testHdsMaterial = {
  getSystemMaterialTypes: () => materialPlatform.hdsTypes,
  MaterialType: { ADAPTIVE: 'adaptive' },
  MaterialLevel: { ADAPTIVE: 'adaptive' }
};
globalThis.testUiMaterial = {
  ImmersiveStyle: { THIN: 'thin' },
  ImmersiveMaterial: class {
    constructor(options) { this.options = options; }
  },
  isImmersiveMaterialSupported: () => materialPlatform.immersive
};
globalThis.canIUse = (capability) => capability === 'SystemCapability.ArkUI.ArkUI.Full'
  ? materialPlatform.ui : materialPlatform.hds;
globalThis.BlurStyle = { COMPONENT_THIN: 'thin' };
globalThis.ThemeColorMode = { DARK: 'dark', LIGHT: 'light' };
globalThis.testArkStorage = {
  connect: (_type, key, init) => {
    if (!stores.has(key)) {
      stores.set(key, init());
    }
    return stores.get(key);
  },
  save: (key) => savedStoreKeys.push(key)
};

let respond = () => ({ statusCode: 200, toString: () => JSON.stringify({ code: 0, data: {} }) });
globalThis.testRcp = {
  Request: class {
    constructor(url, method, headers, body) {
      this.url = url;
      this.method = method;
      this.headers = headers;
      this.body = body;
    }
  },
  MultipartForm: class {
    constructor(fields) {
      this.fields = fields;
    }
  },
  createSession: () => ({ fetch: async (request) => respond(request), close() {} })
};

globalThis.testWebSocket = {
  createWebSocket() {
    const events = new Map();
    return {
      on: (event, listener) => events.set(event, listener),
      off: (event) => events.delete(event),
      connect: async () => {},
      send: async () => {},
      close: async () => {}
    };
  }
};

const harmonyModules = {
  '@kit.CoreFileKit': 'export const fileIo = {}; export const picker = {};',
  '@kit.ArkTS': 'export const JSON = globalThis.JSON; export const util = {}; export const url = { URL: { parseURL: (value) => new URL(value) } };',
  '@kit.ArkUI': 'export const AppStorageV2 = globalThis.testArkStorage; export const PersistenceV2 = globalThis.testArkStorage; export const uiMaterial = globalThis.testUiMaterial;',
  '@kit.BasicServicesKit': 'export const deviceInfo = globalThis.testDeviceInfo;',
  '@kit.UIDesignKit': 'export const hdsMaterial = globalThis.testHdsMaterial;',
  '@kit.NetworkKit': 'export const webSocket = globalThis.testWebSocket;',
  '@kit.PerformanceAnalysisKit': 'export const hilog = { warn() {}, info() {}, error() {} };',
  '@kit.RemoteCommunicationKit': 'export const rcp = globalThis.testRcp;'
};

globalThis.ObservedV2 = (target) => target;
globalThis.Trace = () => {};

const hooks = registerHooks({
  resolve(specifier, context, nextResolve) {
    const moduleSource = harmonyModules[specifier];
    if (moduleSource !== undefined) {
      return { url: `data:text/javascript,${encodeURIComponent(moduleSource)}`, shortCircuit: true };
    }
    if (specifier.startsWith('.') && [sourceRoot, storageRoot, designSourceRoot]
      .some((root) => context.parentURL?.startsWith(root.href))) {
      const url = new URL(`${specifier}.ets`, context.parentURL);
      if (existsSync(url)) {
        return { url: url.href, shortCircuit: true };
      }
    }
    return nextResolve(specifier, context);
  },
  load(url, context, nextLoad) {
    if (url.endsWith('.ets') && [sourceRoot, storageRoot, designSourceRoot].some((root) => url.startsWith(root.href))) {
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
    return nextLoad(url, context);
  }
});

const { resolveThinkingSpec } = await import(new URL('models/SettingsAndCatalogModels.ets', sourceRoot));
const {
  ConversationTurnState,
  TurnItemState,
  filterSideChatVisibleTurns,
  hasForkBoundaryItem
} = await import(new URL('models/ConversationModels.ets', sourceRoot));
const { withSessionListPageToken } = await import(new URL('models/WorkspaceAndSessionModels.ets', sourceRoot));
const { ConnectionHealthState } = await import(new URL('models/ProtocolEnvelope.ets', sourceRoot));
const {
  MOCK_SLOW_TASK_SYNC_DELAY_MS,
  MockDebugScenario
} = await import(new URL('datasource/MockDebugScenario.ets', sourceRoot));
const { MockRemoteDataSource } = await import(new URL('datasource/MockRemoteDataSource.ets', sourceRoot));
const { LiveRemoteDataSource } = await import(new URL('datasource/LiveRemoteDataSource.ets', sourceRoot));
const { DataSourceProvider } = await import(new URL('datasource/DataSourceProvider.ets', sourceRoot));
const {
  DEMO_DEVICE_ID,
  DEMO_SESSION_ID,
  DEMO_SLEEPING_DEVICE_ID,
  DEMO_SSH_HOST_ID,
  DEMO_WORKSPACE_ID
} = await import(new URL('datasource/MockSeedData.ets', sourceRoot));
const { getWorkspaceFocusStore, WorkspaceFocusStore } = await import(new URL('store/WorkspaceFocusStore.ets', sourceRoot));
const { buildSideChatScopeKey, SideChatDraftStore } = await import(new URL('store/SideChatDraftStore.ets', sourceRoot));
const endpoints = await import(new URL('config/AppEndpoints.ets', storageRoot));
const legal = await import(new URL('legal/LegalPolicies.ets', storageRoot));
const { APP_PREFERENCES_KEY, AppPreferencesStore, getAppPreferencesStore } = await import(
  new URL('preferences/AppPreferencesStore.ets', storageRoot)
);
const font = await import(new URL('tokens/DesignTokens.ets', designSourceRoot));
const { FloatingSurfaceModifier, MaterialGate, MaterialTier, SystemControlMaterialModifier } = await import(
  new URL('material/MaterialGate.ets', designSourceRoot)
);

function makeModel(overrides = {}) {
  return {
    provider: 'test',
    model: 'test-model',
    maxContextSize: 128000,
    capabilities: [],
    supportEfforts: [],
    ...overrides
  };
}

function jsonResponse(body, statusCode = 200) {
  return {
    statusCode,
    headers: {},
    toString: () => JSON.stringify(body)
  };
}

async function createConnectedLive() {
  const live = new LiveRemoteDataSource();
  live.configureMode('live_local', 'mainland-cn', 'http://127.0.0.1:5494');
  respond = () => jsonResponse({
    code: 0,
    data: { server_version: '2.8.0', capabilities: { websocket: false } }
  });
  await live.selectTarget('device', '');
  return live;
}

test('resolveThinkingSpec follows verified desktop capability, toggle, always-on, and median default rules', () => {
  assert.deepEqual(resolveThinkingSpec(undefined), {
    efforts: ['off'],
    defaultEffort: 'off',
    canDisable: false
  });

  // supportEfforts alone does not prove thinking support
  assert.deepEqual(resolveThinkingSpec(makeModel({
    capabilities: ['tools'],
    supportEfforts: ['low', 'medium', 'high', 'xhigh'],
    defaultEffort: 'high'
  })), {
    efforts: ['off'],
    defaultEffort: 'off',
    canDisable: false
  });

  // always-on without list => only on
  assert.deepEqual(resolveThinkingSpec(makeModel({
    capabilities: ['always_thinking'],
    supportEfforts: []
  })), {
    efforts: ['on'],
    defaultEffort: 'on',
    canDisable: false
  });

  // always-on with list and missing defaultEffort => median of raw supportEfforts, preserving medium/xhigh
  assert.deepEqual(resolveThinkingSpec(makeModel({
    capabilities: ['always_thinking', 'thinking'],
    supportEfforts: ['low', 'medium', 'high', 'xhigh', 'max']
  })), {
    efforts: ['low', 'medium', 'high', 'xhigh', 'max'],
    defaultEffort: 'high',
    canDisable: false
  });

  // always-on excludes off even if present in supportEfforts/defaultEffort
  assert.deepEqual(resolveThinkingSpec(makeModel({
    capabilities: ['always_thinking'],
    supportEfforts: ['off', 'low', 'medium', 'high'],
    defaultEffort: 'off'
  })), {
    efforts: ['low', 'medium', 'high'],
    defaultEffort: 'medium',
    canDisable: false
  });

  // toggle without list via thinking capability or adaptiveThinking === true => off/on
  assert.deepEqual(resolveThinkingSpec(makeModel({
    capabilities: ['thinking'],
    supportEfforts: []
  })), {
    efforts: ['off', 'on'],
    defaultEffort: 'on',
    canDisable: true
  });

  assert.deepEqual(resolveThinkingSpec(makeModel({
    capabilities: [],
    adaptiveThinking: true,
    supportEfforts: []
  })), {
    efforts: ['off', 'on'],
    defaultEffort: 'on',
    canDisable: true
  });

  // toggle with list omitting off => still allows off, and default uses raw supportEfforts[Math.floor(len/2)]
  assert.deepEqual(resolveThinkingSpec(makeModel({
    capabilities: ['thinking'],
    supportEfforts: ['low', 'medium', 'high', 'xhigh']
  })), {
    efforts: ['off', 'low', 'medium', 'high', 'xhigh'],
    defaultEffort: 'high',
    canDisable: true
  });

  // explicit medium and xhigh defaults are preserved verbatim
  assert.deepEqual(resolveThinkingSpec(makeModel({
    capabilities: ['thinking'],
    supportEfforts: ['low', 'medium', 'high'],
    defaultEffort: 'medium'
  })), {
    efforts: ['off', 'low', 'medium', 'high'],
    defaultEffort: 'medium',
    canDisable: true
  });

  assert.deepEqual(resolveThinkingSpec(makeModel({
    adaptiveThinking: true,
    supportEfforts: ['low', 'medium', 'high', 'xhigh'],
    defaultEffort: 'xhigh'
  })), {
    efforts: ['off', 'low', 'medium', 'high', 'xhigh'],
    defaultEffort: 'xhigh',
    canDisable: true
  });
});

test('Mock and Live getThinkingSpec resolve specs through IRemoteDataSource contract', async () => {
  const mock = new MockRemoteDataSource();
  const models = await mock.listModels();
  assert.ok(models.length > 0);
  for (const model of models) {
    assert.deepEqual(await mock.getThinkingSpec(model.model), resolveThinkingSpec(model), model.model);
  }
  assert.deepEqual(await mock.getThinkingSpec('non-existent-model'), {
    efforts: ['off'],
    defaultEffort: 'off',
    canDisable: false
  });
  mock.suspendDemo();

  const live = await createConnectedLive();
  let requestedUrl = '';
  respond = (request) => {
    requestedUrl = request.url;
    return jsonResponse({
      code: 0,
      data: {
        models: [
          {
            provider: 'kimi',
            model: 'kimi-x',
            max_context_size: 200000,
            capabilities: ['always_thinking'],
            support_efforts: ['low', 'medium', 'xhigh']
          }
        ]
      }
    });
  };
  const liveSpec = await live.getThinkingSpec('kimi-x');
  assert.match(requestedUrl, /\/api\/v1\/models$/);
  assert.deepEqual(liveSpec, {
    efforts: ['low', 'medium', 'xhigh'],
    defaultEffort: 'medium',
    canDisable: false
  });
  live.dispose();
});

test('Mock session pagination slices accurately, propagates query fields, and does not wrap out-of-range tokens', async () => {
  const baseQuery = {
    workspaceId: DEMO_WORKSPACE_ID,
    archived: 'all',
    includeGit: true,
    pageSize: 2,
    sort: 'updated_at_desc'
  };
  const nextQuery = withSessionListPageToken(baseQuery, '2');
  assert.equal(nextQuery.workspaceId, DEMO_WORKSPACE_ID);
  assert.equal(nextQuery.archived, 'all');
  assert.equal(nextQuery.includeGit, true);
  assert.equal(nextQuery.pageSize, 2);
  assert.equal(nextQuery.pageToken, '2');

  const mock = new MockRemoteDataSource();
  const query = { sort: 'updated_at_desc' };
  const pageQuery = { ...query, pageSize: 2 };
  const all = await mock.listSessions(query);
  assert.ok(all.total > pageQuery.pageSize);
  assert.equal(all.items.length, all.total);
  assert.equal(all.hasMore, false);
  assert.equal(all.nextPageToken, undefined);

  const combinedIds = [];
  let page = await mock.listSessions(pageQuery);
  for (let offset = 0; offset < all.total; offset += pageQuery.pageSize) {
    const end = Math.min(offset + pageQuery.pageSize, all.total);
    const hasMore = end < all.total;
    assert.equal(page.total, all.total);
    assert.equal(page.items.length, end - offset);
    assert.equal(page.hasMore, hasMore);
    assert.equal(page.nextPageToken, hasMore ? `${end}` : undefined);
    combinedIds.push(...page.items.map((s) => s.id));
    if (hasMore) {
      page = await mock.loadMoreSessions(pageQuery, page.nextPageToken);
    }
  }
  assert.equal(new Set(combinedIds).size, all.total);
  assert.deepEqual(combinedIds, all.items.map((s) => s.id));

  for (const offset of [all.total, all.total + pageQuery.pageSize]) {
    const beyond = await mock.loadMoreSessions(pageQuery, `${offset}`);
    assert.deepEqual(beyond.items, []);
    assert.equal(beyond.total, all.total);
    assert.equal(beyond.hasMore, false);
    assert.equal(beyond.nextPageToken, undefined);
  }
  mock.suspendDemo();

  const live = await createConnectedLive();
  let requestedUrl = '';
  respond = (request) => {
    requestedUrl = request.url;
    return jsonResponse({ code: 0, data: { items: [], groups: [], total: 0, has_more: false } });
  };
  await live.loadMoreSessions({ pageSize: 20, archived: 'false' }, 'tok-page-2');
  assert.match(requestedUrl, /page_token=tok-page-2/);
  assert.match(requestedUrl, /page_size=20/);
  live.dispose();
});

test('filterSideChatVisibleTurns removes history through the last boundary and preserves later compaction', async () => {
  const boundaryTurn = new ConversationTurnState();
  boundaryTurn.turnId = 't-boundary';
  boundaryTurn.kind = 'system';
  const boundaryItem = new TurnItemState();
  boundaryItem.itemId = 'i-boundary';
  boundaryItem.type = 'system';
  boundaryItem.systemKind = 'fork_boundary';
  boundaryTurn.items = [boundaryItem];

  const mixedTurn = new ConversationTurnState();
  mixedTurn.turnId = 't-mixed';
  mixedTurn.kind = 'agent';
  const compactItem = new TurnItemState();
  compactItem.itemId = 'i-compact';
  compactItem.type = 'system';
  compactItem.systemKind = 'compaction';
  compactItem.compactionSummary = '已压缩前 12 条上下文';
  const userItem = new TurnItemState();
  userItem.itemId = 'i-user';
  userItem.type = 'user_message';
  userItem.text = '当前改动有哪些风险？';
  mixedTurn.items = [boundaryItem, compactItem, userItem];

  const input = [boundaryTurn, mixedTurn];
  const visible = filterSideChatVisibleTurns(input);

  // Pure boundary turn is dropped; compaction + user message stay visible
  assert.equal(visible.length, 1);
  assert.equal(visible[0].turnId, 't-mixed');
  assert.deepEqual(visible[0].items.map((item) => item.itemId), ['i-compact', 'i-user']);

  // Input turns and items were not mutated
  assert.equal(boundaryTurn.items.length, 1);
  assert.equal(boundaryTurn.items[0].systemKind, 'fork_boundary');
  assert.equal(mixedTurn.items.length, 3);
  assert.equal(mixedTurn.items[0].systemKind, 'fork_boundary');

  // Mock startSideChatBtw seeds fork_boundary; listSideChatVisibleTurns starts empty while listAgentTurns keeps raw turns
  const mock = new MockRemoteDataSource();
  const btw = await mock.startSideChatBtw(DEMO_SESSION_ID);
  const initialVisible = await mock.listSideChatVisibleTurns(DEMO_SESSION_ID, btw.agentId);
  assert.deepEqual(initialVisible.turns, []);
  assert.equal(initialVisible.hasMore, false);

  const rawBtwTurns = await mock.listAgentTurns(DEMO_SESSION_ID, btw.agentId);
  assert.equal(rawBtwTurns.turns.length, 1);
  assert.equal(rawBtwTurns.turns[0].items.length, 1);
  assert.equal(rawBtwTurns.turns[0].items[0].type, 'system');
  assert.equal(rawBtwTurns.turns[0].items[0].systemKind, 'fork_boundary');
  assert.equal(rawBtwTurns.turns[0].items[0].forkSource, 'btw');

  await mock.submitPrompt(DEMO_SESSION_ID, {
    agentId: btw.agentId,
    content: [{ type: 'text', text: '总结当前改动' }]
  });
  const afterAskVisible = await mock.listSideChatVisibleTurns(DEMO_SESSION_ID, btw.agentId);
  assert.equal(afterAskVisible.turns.length, 1);
  assert.deepEqual(afterAskVisible.turns[0].items.map((item) => item.type), ['user_message', 'assistant_message']);

  // Main session (including forked session with fork_boundary) and subagent turns are never filtered by listAgentTurns
  const forked = await mock.forkSession(DEMO_SESSION_ID, { title: '分叉测试' });
  const mainForkTurns = await mock.listAgentTurns(forked.id, 'main');
  assert.equal(
    mainForkTurns.turns.some((turn) => turn.items.some((item) => item.systemKind === 'fork_boundary')),
    true
  );
  const subagentTurns = await mock.listAgentTurns(DEMO_SESSION_ID, 'agent-linter-sub-01');
  assert.ok(subagentTurns.turns.length > 0);
  mock.suspendDemo();
});

test('Mock task snapshots cover ready, ready_empty, disconnected, unsupported, and controllable SLOW_TASK_SYNC', async (t) => {
  assert.equal(MOCK_SLOW_TASK_SYNC_DELAY_MS, 1200);
  const focus = getWorkspaceFocusStore();
  focus.clearRemoteFocus();
  focus.isDemoMode = true;
  focus.selectTarget(DEMO_DEVICE_ID, 'Demo MacBook Pro', '', '本机 macOS');
  focus.selectSession(DEMO_WORKSPACE_ID, 'kimi-code-harmony', DEMO_SESSION_ID, 'Demo', '');

  const mock = new MockRemoteDataSource();
  const scenarios = mock.listAvailableScenarios();
  assert.equal(scenarios.some((item) => item.scenario === MockDebugScenario.SLOW_TASK_SYNC), true);

  // Healthy default Mock => ready for populated session, ready_empty for empty-task session
  const healthyReady = await mock.getSessionTasksSnapshot(DEMO_SESSION_ID);
  assert.equal(healthyReady.state, 'ready');
  assert.equal(healthyReady.listenerConfirmed, true);
  assert.ok(healthyReady.tasks.length > 0);

  const emptySession = await mock.createSession({ workspaceId: DEMO_WORKSPACE_ID, title: '空任务会话' });
  const healthyEmpty = await mock.getSessionTasksSnapshot(emptySession.id);
  assert.equal(healthyEmpty.state, 'ready_empty');
  assert.equal(healthyEmpty.listenerConfirmed, true);
  assert.deepEqual(healthyEmpty.tasks, []);

  // Controlled SLOW_TASK_SYNC using mocked timers: syncing (listenerConfirmed=false) -> ready / ready_empty after 1200ms
  t.mock.timers.enable({ apis: ['setTimeout', 'setInterval'] });
  const wsFrames = [];
  const listener = { onFrame: (frame) => wsFrames.push(frame) };
  mock.addWsListener(listener);

  await mock.applyScenario(MockDebugScenario.SLOW_TASK_SYNC);
  const duringDemo = await mock.getSessionTasksSnapshot(DEMO_SESSION_ID);
  assert.equal(duringDemo.state, 'syncing');
  assert.equal(duringDemo.listenerConfirmed, false);
  assert.deepEqual(duringDemo.tasks, []);

  await mock.subscribeSession(DEMO_SESSION_ID, ['main']);
  assert.equal(wsFrames.some((f) => f.type === 'task.list' && f.sessionId === DEMO_SESSION_ID), false);

  const duringEmpty = await mock.getSessionTasksSnapshot(emptySession.id);
  assert.equal(duringEmpty.state, 'syncing');
  assert.equal(duringEmpty.listenerConfirmed, false);
  assert.deepEqual(duringEmpty.tasks, []);

  t.mock.timers.tick(MOCK_SLOW_TASK_SYNC_DELAY_MS - 1);
  assert.equal((await mock.getSessionTasksSnapshot(DEMO_SESSION_ID)).state, 'syncing');
  assert.equal((await mock.getSessionTasksSnapshot(emptySession.id)).state, 'syncing');

  t.mock.timers.tick(1);
  assert.equal(wsFrames.some((f) => f.type === 'task.list' && f.sessionId === DEMO_SESSION_ID), true);
  assert.equal(wsFrames.some((f) => f.type === 'task.list' && f.sessionId === emptySession.id), true);

  const afterDemo = await mock.getSessionTasksSnapshot(DEMO_SESSION_ID);
  assert.equal(afterDemo.state, 'ready');
  assert.equal(afterDemo.listenerConfirmed, true);
  assert.ok(afterDemo.tasks.length > 0);

  const afterEmpty = await mock.getSessionTasksSnapshot(emptySession.id);
  assert.equal(afterEmpty.state, 'ready_empty');
  assert.equal(afterEmpty.listenerConfirmed, true);
  assert.deepEqual(afterEmpty.tasks, []);

  // Switching scenario mid-sync cancels pending timer cleanly and transitions to disconnected
  wsFrames.length = 0;
  await mock.applyScenario(MockDebugScenario.SLOW_TASK_SYNC);
  assert.equal((await mock.getSessionTasksSnapshot(DEMO_SESSION_ID)).state, 'syncing');
  t.mock.timers.tick(500);
  await mock.applyScenario(MockDebugScenario.HOST_SLEEPING_504);
  t.mock.timers.tick(MOCK_SLOW_TASK_SYNC_DELAY_MS);
  assert.equal(wsFrames.some((f) => f.type === 'task.list'), false);

  const disconnectedSnap = await mock.getSessionTasksSnapshot(DEMO_SESSION_ID);
  assert.equal(disconnectedSnap.state, 'disconnected');
  assert.equal(disconnectedSnap.listenerConfirmed, false);
  assert.deepEqual(disconnectedSnap.tasks, []);

  // Unsupported state when tasks capability is disabled
  await mock.applyScenario(MockDebugScenario.NORMAL_STREAMING);
  mock.getCapabilities().tasks = false;
  const unsupportedSnap = await mock.getSessionTasksSnapshot(DEMO_SESSION_ID);
  assert.equal(unsupportedSnap.state, 'unsupported');
  assert.equal(unsupportedSnap.listenerConfirmed, false);
  assert.deepEqual(unsupportedSnap.tasks, []);

  mock.removeWsListener(listener);
  mock.suspendDemo();
  t.mock.timers.reset();
});

test('Live tasks stay disconnected and read-only without a selected target, even when HTTP is online', async (t) => {
  const live = new LiveRemoteDataSource();
  t.after(() => live.dispose());
  live.configureMode('live_local', 'mainland-cn', 'http://127.0.0.1:5494');
  live.connectionHealth = ConnectionHealthState.ONLINE;

  assert.deepEqual(await live.getSessionTasksSnapshot('sess-1'), {
    state: 'disconnected', listenerConfirmed: false, tasks: []
  });
  const channel = live.getRealtimeChannelReadiness('device-a', '');
  assert.equal(channel.state, 'disconnected');
  assert.equal(channel.canWrite, false);
});

test('Per-host realtime channel readiness includes diagnostic reason and WorkspaceFocusStore tracks realtimeChannelRevision', async () => {
  const focus = getWorkspaceFocusStore();
  focus.clearRemoteFocus();
  focus.isDemoMode = true;
  const startRevision = focus.realtimeChannelRevision;

  const mock = new MockRemoteDataSource();
  const mainReady = mock.getRealtimeChannelReadiness(DEMO_DEVICE_ID, '');
  assert.equal(mainReady.state, 'ready');
  assert.equal(mainReady.canWrite, true);
  assert.equal(mainReady.reason, undefined);

  const sshReady = mock.getRealtimeChannelReadiness(DEMO_DEVICE_ID, DEMO_SSH_HOST_ID);
  assert.equal(sshReady.state, 'ready');
  assert.equal(sshReady.canWrite, true);

  const unknownHost = mock.getRealtimeChannelReadiness(DEMO_DEVICE_ID, 'ssh-missing');
  assert.equal(unknownHost.state, 'disconnected');
  assert.equal(unknownHost.canWrite, false);
  assert.ok((unknownHost.reason ?? '').length > 0);

  const otherDevice = mock.getRealtimeChannelReadiness(DEMO_SLEEPING_DEVICE_ID, '');
  assert.equal(otherDevice.state, 'disconnected');
  assert.equal(otherDevice.canWrite, false);
  assert.ok((otherDevice.reason ?? '').length > 0);

  await mock.applyScenario(MockDebugScenario.HOST_SLEEPING_504);
  assert.ok(focus.realtimeChannelRevision > startRevision);
  const sleepingReadiness = mock.getRealtimeChannelReadiness(DEMO_DEVICE_ID, '');
  assert.equal(sleepingReadiness.state, 'disconnected');
  assert.equal(sleepingReadiness.canWrite, false);
  assert.ok((sleepingReadiness.reason ?? '').length > 0);

  const beforeManualBump = focus.realtimeChannelRevision;
  focus.bumpRealtimeChannelRevision();
  assert.equal(focus.realtimeChannelRevision, beforeManualBump + 1);

  const live = new LiveRemoteDataSource();
  live.configureMode('live_local', 'mainland-cn', 'http://127.0.0.1:5494');
  const liveReadiness = live.getRealtimeChannelReadiness('dev-1', 'ssh-1');
  assert.equal(liveReadiness.state, 'disconnected');
  assert.equal(liveReadiness.canWrite, false);
  assert.ok((liveReadiness.reason ?? '').length > 0);

  // Switchable hub delegates P1 methods to active data source
  await DataSourceProvider.switchToDemoMode();
  const hub = DataSourceProvider.getActiveDataSource();
  assert.equal(hub.getRealtimeChannelReadiness(DEMO_DEVICE_ID, '').canWrite, true);
  assert.deepEqual((await hub.getThinkingSpec('kimi-k2.5-code')).efforts, ['off', 'low', 'high']);
  const pagedViaHub = await hub.loadMoreSessions({ pageSize: 2, sort: 'updated_at_desc' }, '2');
  assert.equal(pagedViaHub.items.length, 2);
  assert.equal(pagedViaHub.hasMore, true);
  const btwViaHub = await hub.startSideChatBtw(DEMO_SESSION_ID);
  assert.deepEqual((await hub.listSideChatVisibleTurns(DEMO_SESSION_ID, btwViaHub.agentId)).turns, []);
  assert.equal((await hub.getSessionTasksSnapshot(DEMO_SESSION_ID)).state, 'ready');

  mock.suspendDemo();
  DataSourceProvider.getDemoDataSource().suspendDemo();
  live.dispose();
});

test('WorkspaceFocusStore remembers active workspace tab per device+host+session and defaults to tasks', () => {
  const focus = getWorkspaceFocusStore();
  focus.clearRemoteFocus();
  assert.equal(focus.activeWorkspaceTab, 'tasks');

  focus.selectTarget('dev-1', 'Dev 1', '', '本机');
  focus.selectSession('ws-1', 'WS 1', 'sess-a', 'Session A', '');
  assert.equal(focus.activeWorkspaceTab, 'tasks');

  focus.setActiveWorkspaceTab('files');
  assert.equal(focus.activeWorkspaceTab, 'files');

  focus.selectSession('ws-1', 'WS 1', 'sess-b', 'Session B', '');
  assert.equal(focus.activeWorkspaceTab, 'tasks');
  focus.openWorkspaceDiff('src/app.ets');
  assert.equal(focus.activeWorkspaceTab, 'diff');

  // Same session ID on a different SSH host has independent tab memory
  focus.selectSession('ws-ssh', 'WS SSH', 'sess-a', 'Session A SSH', 'ssh-1');
  assert.equal(focus.activeWorkspaceTab, 'tasks');
  focus.setActiveWorkspaceTab('diff');

  // Returning to original sessions restores their remembered tabs
  focus.selectSession('ws-1', 'WS 1', 'sess-a', 'Session A', '');
  assert.equal(focus.activeWorkspaceTab, 'files');
  focus.selectSession('ws-1', 'WS 1', 'sess-b', 'Session B', '');
  assert.equal(focus.activeWorkspaceTab, 'diff');
  focus.selectSession('ws-ssh', 'WS SSH', 'sess-a', 'Session A SSH', 'ssh-1');
  assert.equal(focus.activeWorkspaceTab, 'diff');

  // clearRemoteFocus resets active tab and clears session tab memory
  focus.clearRemoteFocus();
  assert.equal(focus.activeWorkspaceTab, 'tasks');
  assert.equal(focus.getRememberedWorkspaceTab('sess-a', '', 'dev-1'), 'tasks');
});

test('SearchableGroupedList keeps public API, uses ComponentV2 children without parameterized @Builder, and obeys strict ArkTS', () => {
  const indexText = readFileSync(new URL('Index.ets', designRoot), 'utf8');
  assert.match(indexText, /GroupedSearchListGroup/);
  assert.match(indexText, /GroupedSearchListItem/);
  assert.match(indexText, /SearchableGroupedList/);

  const componentText = readFileSync(
    new URL('src/main/ets/components/SearchableGroupedList.ets', designRoot),
    'utf8'
  );
  assert.match(componentText, /export interface GroupedSearchListItem/);
  assert.match(componentText, /export interface GroupedSearchListGroup/);
  assert.match(componentText, /export struct SearchableGroupedList/);
  assert.match(componentText, /struct SearchableGroupHeaderRow/);
  assert.match(componentText, /struct SearchableGroupItemRow/);
  assert.equal(/@Builder\b/.test(componentText), false);
  assert.equal(/\b(any|unknown)\b/.test(componentText), false);
  assert.equal(/\b(Column|Row)\s*\{/.test(componentText), false);
});

function sideChatItem(itemId, type, systemKind) {
  return Object.assign(new TurnItemState(), { itemId, type, systemKind });
}

function sideChatTurn(turnId, items) {
  return Object.assign(new ConversationTurnState(), { turnId, items });
}

function sideChatDraft(overrides = {}) {
  return {
    mode: 'live_relay', region: 'mainland-cn', deviceId: 'device', hostId: '', sessionId: 'session',
    btwAgentId: 'btw', items: [], draft: '', quotedText: '', quotedSource: '', generating: false,
    hasCachedContent: false, lastBoundarySeen: false, updatedAtMs: 0, ...overrides
  };
}

function draftKey({ mode, region, deviceId, hostId, sessionId }) {
  return buildSideChatScopeKey(mode, region, deviceId, hostId, sessionId);
}

test('side chat history cuts a mixed turn at its last marker and keeps following metadata and system items', () => {
  const boundary = sideChatItem('boundary', 'system', 'fork_boundary');
  const inherited = sideChatItem('inherited', 'assistant_message');
  const reply = sideChatItem('reply', 'assistant_message');
  const compaction = sideChatItem('compaction', 'system', 'compaction');
  const mixed = sideChatTurn('mixed', [inherited, boundary, inherited, boundary, reply]);
  mixed.ordinal = 7;
  mixed.status = 'completed';
  const page = [sideChatTurn('parent', [inherited]), mixed,
    sideChatTurn('system', [compaction]), sideChatTurn('running', [])];
  assert.equal(hasForkBoundaryItem(page), true);
  const visible = filterSideChatVisibleTurns(page);
  assert.deepEqual(visible.map((turn) => turn.turnId), ['mixed', 'system', 'running']);
  assert.deepEqual(visible.map((turn) => turn.items), [[reply], [compaction], []]);
  assert.equal(visible[0].ordinal, 7);
  assert.equal(visible[0].status, 'completed');
  assert.notEqual(visible[0], mixed);
  assert.equal(mixed.items.length, 5);
  assert.equal(hasForkBoundaryItem(visible), false);
});

test('side chat history omits a boundary turn with no suffix, including when it is the final turn', () => {
  const marker = sideChatItem('marker', 'system', 'fork_boundary');
  const first = sideChatTurn('first', [sideChatItem('parent', 'assistant_message'), marker]);
  assert.deepEqual(filterSideChatVisibleTurns([first]), []);
  const next = sideChatTurn('next', [sideChatItem('reply', 'user_message')]);
  assert.deepEqual(filterSideChatVisibleTurns([first, next]).map((turn) => turn.turnId), ['next']);
});

test('side chat history keeps boundary-free pages, including empty turns and non-system items', () => {
  const page = [sideChatTurn('empty', []), sideChatTurn('visible', [
    sideChatItem('assistant', 'assistant_message', 'fork_boundary'),
    sideChatItem('compaction', 'system', 'compaction')
  ])];
  assert.equal(hasForkBoundaryItem(page), false);
  assert.equal(hasForkBoundaryItem([]), false);
  assert.deepEqual(filterSideChatVisibleTurns(page), page);
  assert.notEqual(filterSideChatVisibleTurns(page)[1].items, page[1].items);
  assert.deepEqual(filterSideChatVisibleTurns([]), []);
});

test('side chat draft keys isolate all five target components and preserve exact opaque IDs', () => {
  const entries = [sideChatDraft(), sideChatDraft({ mode: 'mock_demo' }), sideChatDraft({ region: 'global' }),
    sideChatDraft({ deviceId: 'other' }), sideChatDraft({ hostId: 'ssh' }), sideChatDraft({ sessionId: 'other' })];
  const store = new SideChatDraftStore();
  const keys = entries.map(draftKey);
  assert.equal(new Set(keys).size, entries.length);
  assert.equal(buildSideChatScopeKey(' LIVE_RELAY ', 'MAINLAND-CN', 'device', '', 'session'), keys[0]);
  assert.notEqual(draftKey(sideChatDraft({ deviceId: 'a::b', hostId: 'c' })),
    draftKey(sideChatDraft({ deviceId: 'a', hostId: 'b::c' })));
  assert.notEqual(draftKey(sideChatDraft({ deviceId: 'Device' })), keys[0]);
  entries.forEach((entry, index) => store.upsert({ ...entry, draft: `draft ${index}` }));
  assert.deepEqual(keys.map((key) => store.get(key).draft), entries.map((_, index) => `draft ${index}`));
});

test('side chat draft setters update summaries, retain target metadata and leave other scopes untouched', () => {
  const store = new SideChatDraftStore();
  const entry = sideChatDraft({ quotedText: 'selected text', quotedSource: 'main', lastBoundarySeen: true });
  const key = draftKey(entry);
  store.setGenerating(key, true);
  store.setItems(key, [sideChatItem('missing', 'assistant_message')]);
  assert.equal(store.get(key), undefined);
  store.upsert(entry);
  assert.equal(store.hasCachedContent(key), true);
  assert.ok(store.get(key).updatedAtMs > 0);
  assert.equal(entry.updatedAtMs, 0);
  store.upsert({ ...entry, quotedText: '', quotedSource: '' });
  assert.equal(store.hasCachedContent(key), false);
  const reply = sideChatItem('reply', 'assistant_message');
  const items = [reply];
  store.setItems(key, items);
  store.setGenerating(key, true);
  items.length = 0;
  const draft = store.get(key);
  assert.deepEqual(draft.items, [reply]);
  assert.equal(draft.btwAgentId, 'btw');
  assert.equal(draft.lastBoundarySeen, true);
  assert.equal(store.isGenerating(key), true);
  assert.equal(store.hasCachedContent(key), true);
  draft.items.length = 0;
  assert.deepEqual(store.get(key).items, [reply]);
  store.setItems(key, []);
  store.setGenerating(key, false);
  assert.equal(store.hasCachedContent(key), false);
  assert.equal(store.isGenerating(key), false);
  assert.equal(store.isGenerating(draftKey(sideChatDraft({ hostId: 'other' }))), false);
  store.clear(key);
  assert.equal(store.get(key), undefined);
});

test('side chat draft store consumes each active close target once and can clear remaining drafts', () => {
  const store = new SideChatDraftStore();
  const relay = sideChatDraft({ btwAgentId: 'relay-agent' });
  const ssh = sideChatDraft({ hostId: 'ssh', btwAgentId: 'ssh-agent', generating: true });
  const pending = sideChatDraft({ sessionId: 'pending', btwAgentId: '', draft: 'pending draft' });
  for (const entry of [relay, ssh, pending]) {
    store.upsert(entry);
  }
  assert.deepEqual(store.takeAllActiveForClose(), [
    { mode: 'live_relay', region: 'mainland-cn', deviceId: 'device', hostId: '', sessionId: 'session',
      btwAgentId: 'relay-agent' },
    { mode: 'live_relay', region: 'mainland-cn', deviceId: 'device', hostId: 'ssh', sessionId: 'session',
      btwAgentId: 'ssh-agent' }
  ]);
  assert.equal(store.get(draftKey(relay)), undefined);
  assert.equal(store.get(draftKey(ssh)), undefined);
  assert.deepEqual(store.takeAllActiveForClose(), []);
  assert.equal(store.get(draftKey(pending)).draft, 'pending draft');
  store.clearAll();
  assert.equal(store.get(draftKey(pending)), undefined);
});

test('workspace focus reads side chat indicators only for the active scope and retains them on hide', () => {
  const focus = new WorkspaceFocusStore();
  focus.selectTarget('device', 'Device');
  focus.selectSession('project', 'Project', 'session', 'Session');
  const entry = sideChatDraft({ draft: 'hello', generating: true });
  assert.equal(focus.getActiveSideChatScopeKey(), draftKey(entry));
  focus.sideChatDrafts.upsert(entry);
  focus.openSideChatModal();
  focus.closeSideChatModal();
  assert.equal(focus.activeSideChatHasContent, true);
  assert.equal(focus.activeSideChatGenerating, true);
  focus.activeRelayRegion = 'global';
  assert.equal(focus.activeSideChatHasContent, false);
  assert.equal(focus.activeSideChatGenerating, false);
  focus.activeRelayRegion = 'mainland-cn';
  focus.sideChatDrafts.setGenerating(draftKey(entry), false);
  assert.equal(focus.activeSideChatGenerating, false);
  focus.sideChatDrafts.clear(draftKey(entry));
  assert.equal(focus.activeSideChatHasContent, false);
});

test('reading and chrome fonts and line heights scale in all four tiers with an exact 1.10 chrome cap', () => {
  assert.equal(font.CHROME_FONT_SCALE_MAX, 1.10);
  for (const [scale, reading, chrome] of [
    ['small', 0.9, 0.9], ['standard', 1, 1], ['large', 1.12, 1.10], ['xlarge', 1.24, 1.10]
  ]) {
    assert.equal(font.fontScaleFactor(scale), reading);
    assert.equal(font.chromeFontScaleFactor(scale), chrome);
    assert.equal(font.scaleFontSize(15.5, scale), 15.5 * reading);
    assert.equal(font.scaleLineHeight(20.5, scale), 20.5 * reading);
    assert.equal(font.scaleChromeFontSize(15.5, scale), 15.5 * chrome);
    assert.equal(font.scaleChromeLineHeight(20.5, scale), 20.5 * chrome);
  }
  assert.equal(font.scaleFontSize(20, 'xlarge', 22), 22);
  assert.equal(font.scaleLineHeight(20, 'xlarge', 22), 22);
});

test('Moontide endpoints default off, validate HTTPS URLs and do not enable old custom manifests', () => {
  for (const [value, enabled] of [
    [endpoints.SITE_ORIGIN, endpoints.isSiteOriginEnabled],
    [endpoints.PRIVACY_POLICY_URL, endpoints.isPrivacyPolicyUrlEnabled],
    [endpoints.USER_AGREEMENT_URL, endpoints.isUserAgreementUrlEnabled],
    [endpoints.FEEDBACK_API_URL, endpoints.isFeedbackApiEnabled],
    [endpoints.UPDATE_MANIFEST_URL, endpoints.isUpdateManifestUrlEnabled]
  ]) {
    assert.equal(value, '');
    assert.equal(enabled(), false);
  }
  assert.equal(endpoints.isEndpointEnabled(' https://example.invalid/v1/feedback '), true);
  for (const value of ['', ' ', 'http://example.invalid', '/privacy', 'https:///terms', 'https://bad port',
    'https://user:password@example.invalid/terms', 'https://example.invalid:abc']) {
    assert.equal(endpoints.isEndpointEnabled(value), false, value);
  }
  assert.equal(endpoints.resolveEffectiveUpdateManifestUrl(), '');
  assert.equal(endpoints.resolveEffectiveUpdateManifestUrl('https://example.invalid/manifest.json'), '');
});

test('legal documents identify Moontide independently and describe the updated local feedback path', () => {
  assert.equal(legal.CURRENT_PRIVACY_POLICY_VERSION, '2026-11-29-v2');
  for (const sections of [legal.USER_AGREEMENT_SECTIONS, legal.PRIVACY_POLICY_SECTIONS]) {
    const text = sections.map(({ body }) => body).join('\n');
    assert.match(text, /月引是独立开发的第三方 HarmonyOS 客户端，可连接 Kimi Code 远程服务。/);
    assert.match(text, /月引与 Kimi、月之暗面（Moonshot AI）没有隶属、授权或合作关系。/);
    assert.match(text, /设置 → 关于与反馈 → 协议与隐私/);
    assert.match(text, /设置 → 关于与反馈 → 问题反馈」导出本机诊断报告。在线反馈通道开通后，也可直接在应用内提交反馈/);
    assert.doesNotMatch(text, /设置 → 关于 →|邮箱|内测群|[\w.+-]+@[\w.-]+\.[a-z]{2,}/i);
  }
  assert.match(legal.PRIVACY_SUMMARY_POINTS.join('\n'), /设置 → 关于与反馈 → 协议与隐私/);
  const systemCapabilities = legal.PRIVACY_POLICY_SECTIONS.find(({ title }) => title === '按需使用的系统能力');
  assert.match(systemCapabilities.body, /通知可在设置中关闭；实况窗随系统能力与权益按需启用/);
  assert.match(systemCapabilities.body, /智感握姿.*可在对话习惯设置中关闭/);
});

test('preferences normalize legacy flags on connect and require fresh consent for the new privacy version', () => {
  const defaults = new AppPreferencesStore();
  assert.equal(defaults.labContextInspectorEnabled, true);
  assert.equal(defaults.labSessionMentionsEnabled, true);
  assert.equal(defaults.liveViewEnabled, true);
  defaults.labContextInspectorEnabled = false;
  defaults.labSessionMentionsEnabled = false;
  defaults.materialTier = 'NONE';
  defaults.liveViewEnabled = false;
  defaults.privacyAgreedVersion = '2026-11-27-v1';
  const original = stores.get(APP_PREFERENCES_KEY);
  stores.set(APP_PREFERENCES_KEY, defaults);
  try {
    assert.equal(defaults.isContextInspectorEnabled(), true);
    assert.equal(defaults.isSessionMentionsEnabled(), true);
    assert.equal(getAppPreferencesStore(), defaults);
    assert.equal(defaults.labContextInspectorEnabled, true);
    assert.equal(defaults.labSessionMentionsEnabled, true);
    assert.equal(defaults.isMaterialFollowSystem(), true);
    assert.equal(defaults.materialTier, 'EXQUISITE');
    assert.equal(defaults.liveViewEnabled, false);
    assert.equal(defaults.hasAgreedPrivacyPolicy(), false);
    defaults.agreePrivacyPolicy();
    assert.equal(defaults.hasAgreedPrivacyPolicy(), true);
    assert.equal(defaults.privacyAgreedVersion, '2026-11-29-v2');
  } finally {
    if (original === undefined) {
      stores.delete(APP_PREFERENCES_KEY);
    } else {
      stores.set(APP_PREFERENCES_KEY, original);
    }
  }
});

test('recent skills persist in use order with a limit of five distinct exact IDs', () => {
  const prefs = new AppPreferencesStore();
  const savedCount = savedStoreKeys.length;
  for (const skillId of ['a', 'b', 'c', 'd', 'e', 'f', 'c', ' ']) {
    prefs.recordRecentSkill(skillId);
  }
  assert.deepEqual(prefs.getRecentSkillIds(), ['c', 'f', 'e', 'd', 'b']);
  prefs.getRecentSkillIds().pop();
  assert.deepEqual(prefs.getRecentSkillIds(), ['c', 'f', 'e', 'd', 'b']);
  assert.deepEqual(savedStoreKeys.slice(savedCount), Array(7).fill(APP_PREFERENCES_KEY));
});

test('completed session preferences remember expanded projects independently of grouping mode', () => {
  const prefs = new AppPreferencesStore();
  const savedCount = savedStoreKeys.length;
  assert.equal(prefs.completedGroupMode, 'project');
  assert.equal(prefs.isCompletedProjectExpanded('project-a'), false);
  prefs.toggleCompletedProjectExpanded('project-a');
  prefs.setCompletedProjectExpanded('project-b', true);
  prefs.setCompletedProjectExpanded('project-b', true);
  prefs.setCompletedGroupMode('time');
  assert.equal(prefs.completedGroupMode, 'time');
  prefs.setCompletedGroupMode('project');
  assert.equal(prefs.isCompletedProjectExpanded('project-a'), true);
  assert.equal(prefs.isCompletedProjectExpanded('project-b'), true);
  prefs.setCompletedProjectExpanded('project-a', false);
  prefs.toggleCompletedProjectExpanded('project-b');
  assert.deepEqual(prefs.expandedCompletedWorkspaceKeys, []);
  assert.deepEqual(savedStoreKeys.slice(savedCount), Array(6).fill(APP_PREFERENCES_KEY));
});

test('material resolvers ignore every legacy tier and use platform capabilities', () => {
  const original = { ...materialPlatform };
  try {
    for (const tier of [undefined, ...Object.values(MaterialTier)]) {
      materialPlatform.api = 26;
      assert.deepEqual(MaterialGate.resolveHdsMaterialParams(tier), { materialType: 'adaptive', materialLevel: 'adaptive' });
      assert.deepEqual(MaterialGate.resolveImmersiveMaterial(tier, true).options,
        { style: 'thin', applyShadow: true, interactive: true });
      assert.equal(MaterialGate.resolveFallbackBlurStyle(tier), 'thin');
      materialPlatform.api = 23;
      assert.deepEqual(MaterialGate.resolveHdsMaterialParams(tier), { materialType: 'adaptive', materialLevel: 'adaptive' });
      assert.equal(MaterialGate.resolveImmersiveMaterial(tier), undefined);
      materialPlatform.api = 22;
      assert.equal(MaterialGate.resolveHdsMaterialParams(tier), undefined);
      assert.equal(MaterialGate.resolveImmersiveMaterial(tier), undefined);
      assert.equal(MaterialGate.resolveFallbackBlurStyle(tier), 'thin');
    }
    materialPlatform.api = 26;
    materialPlatform.hds = false;
    materialPlatform.immersive = false;
    assert.equal(MaterialGate.resolveHdsMaterialParams(), undefined);
    assert.equal(MaterialGate.resolveImmersiveMaterial(), undefined);
    materialPlatform.hds = true;
    materialPlatform.hdsTypes = [];
    materialPlatform.immersive = true;
    materialPlatform.ui = false;
    assert.equal(MaterialGate.resolveHdsMaterialParams(), undefined);
    assert.equal(MaterialGate.resolveImmersiveMaterial(), undefined);
  } finally {
    Object.assign(materialPlatform, original);
  }
});

test('legacy material arguments leave floating and system-control modifier output unchanged', () => {
  const attributes = (Modifier, tier) => {
    const calls = [];
    const target = new Proxy({}, { get: (_object, method) => (...args) => calls.push([method, ...args]) });
    new Modifier(tier).applyNormalAttribute(target);
    return calls;
  };
  for (const tier of Object.values(MaterialTier)) {
    assert.deepEqual(attributes(FloatingSurfaceModifier, tier), attributes(FloatingSurfaceModifier, undefined));
    assert.deepEqual(attributes(SystemControlMaterialModifier, tier), attributes(SystemControlMaterialModifier, undefined));
  }
});

test('QuotaUsageCard exports pure helpers, obeys strict ArkTS and tiered font scaling, and is reused by SidebarChrome', async () => {
  const designIndex = readFileSync(new URL('Index.ets', designRoot), 'utf8');
  for (const symbol of [
    'QuotaUsageCard',
    'QuotaUsageMeterLine',
    'QuotaBarTone',
    'clampQuotaRatio',
    'formatQuotaPercent',
    'resolveQuotaBarTone'
  ]) {
    assert.match(designIndex, new RegExp(`\\b${symbol}\\b`));
  }

  const designManifest = JSON.parse(readFileSync(new URL('oh-package.json5', designRoot), 'utf8'));
  assert.deepEqual(designManifest.dependencies, {});

  const cardText = readFileSync(new URL('src/main/ets/components/QuotaUsageCard.ets', designRoot), 'utf8');
  assert.match(cardText, /export struct QuotaUsageCard/);
  assert.match(cardText, /export struct QuotaUsageMeterLine/);
  assert.match(cardText, /SymbolGlyph\(\$r\('sys\.symbol\.chevron_right'\)\)/);
  assert.match(cardText, /scaleFontSize\(/);
  assert.match(cardText, /scaleLineHeight\(/);
  assert.match(cardText, /scaleChromeFontSize\(/);
  assert.equal(/›/.test(cardText), false);
  assert.equal(/@Builder\b/.test(cardText), false);
  assert.equal(/@(Component|Observed|State|Prop|Link|ObjectLink)\b/.test(cardText), false);
  assert.equal(/\b(any|unknown|Object)\b/.test(cardText), false);
  assert.equal(/\b(Column|Row)\s*\{/.test(cardText), false);

  const helperStart = cardText.indexOf('export type QuotaBarTone');
  const componentStart = cardText.indexOf('@ComponentV2');
  assert.ok(helperStart >= 0 && componentStart > helperStart);
  const helperJs = typescript.transpileModule(cardText.slice(helperStart, componentStart), {
    fileName: 'QuotaUsageCardHelpers.ts',
    compilerOptions: {
      module: typescript.ModuleKind.ESNext,
      target: typescript.ScriptTarget.ES2022
    }
  }).outputText;
  const helpers = await import(`data:text/javascript,${encodeURIComponent(helperJs)}`);

  assert.equal(helpers.clampQuotaRatio(Number.NaN), 0);
  assert.equal(helpers.clampQuotaRatio(Number.NEGATIVE_INFINITY), 0);
  assert.equal(helpers.clampQuotaRatio(-0.25), 0);
  assert.equal(helpers.clampQuotaRatio(0), 0);
  assert.equal(helpers.clampQuotaRatio(0.42), 0.42);
  assert.equal(helpers.clampQuotaRatio(1), 1);
  assert.equal(helpers.clampQuotaRatio(1.4), 1);
  assert.equal(helpers.clampQuotaRatio(Number.POSITIVE_INFINITY), 1);

  assert.equal(helpers.formatQuotaPercent(Number.NaN), '0%');
  assert.equal(helpers.formatQuotaPercent(-0.1), '0%');
  assert.equal(helpers.formatQuotaPercent(0.004), '0%');
  assert.equal(helpers.formatQuotaPercent(0.845), '85%');
  assert.equal(helpers.formatQuotaPercent(1.2), '100%');

  assert.equal(helpers.resolveQuotaBarTone(Number.NaN), 'normal');
  assert.equal(helpers.resolveQuotaBarTone(-0.2), 'normal');
  assert.equal(helpers.resolveQuotaBarTone(0.799), 'normal');
  assert.equal(helpers.resolveQuotaBarTone(0.8), 'warning');
  assert.equal(helpers.resolveQuotaBarTone(0.949), 'warning');
  assert.equal(helpers.resolveQuotaBarTone(0.95), 'danger');
  assert.equal(helpers.resolveQuotaBarTone(1.5), 'danger');

  const sidebarChrome = readFileSync(
    new URL('../../../features/feat_devices/src/main/ets/components/SidebarChrome.ets', import.meta.url),
    'utf8'
  );
  assert.match(sidebarChrome, /QuotaUsageCard\(/);
  assert.equal(/\bstruct QuotaLine\b/.test(sidebarChrome), false);

  const sidebarPanel = readFileSync(
    new URL('../../../features/feat_devices/src/main/ets/components/DevicesSidebarPanel.ets', import.meta.url),
    'utf8'
  );
  assert.match(sidebarPanel, /QuotaCompactCard\(\{[\s\S]*?fontScale:\s*this\.prefs\.appFontScale/);
});

hooks.deregister();
