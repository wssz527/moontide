import assert from 'node:assert/strict';
import { once } from 'node:events';
import { existsSync, readFileSync } from 'node:fs';
import { createServer, request as httpRequest } from 'node:http';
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
const preferencesUrl = new URL('preferences/AppPreferencesStore.ets', storageRoot);
const stores = new Map();
globalThis.testArkStorage = { connect: (_type, key, init) => {
  if (!stores.has(key)) stores.set(key, init());
  return stores.get(key);
}, save() {} };
const harmonyModules = {
  '@kit.CoreFileKit': 'export const fileIo = globalThis.testFileIo; export const picker = globalThis.testPicker;',
  '@kit.ArkTS': 'export const JSON = globalThis.JSON; export const util = globalThis.testArkUtil;',
  '@kit.ArkUI': 'export const AppStorageV2 = globalThis.testArkStorage; export const PersistenceV2 = globalThis.testArkStorage;',
  '@kit.NetworkKit': 'export const webSocket = globalThis.testWebSocket;',
  '@kit.PerformanceAnalysisKit': 'export const hilog = { warn() {}, info() {}, error() {} };',
  '@kit.RemoteCommunicationKit': 'export const rcp = globalThis.testRcp;'
};

globalThis.ObservedV2 = (target) => target;
globalThis.Trace = () => {};
globalThis.testArkUtil = {
  TextDecoder: { create: () => ({ decodeToString: (bytes) => new TextDecoder().decode(bytes) }) },
  TextEncoder: class { encodeInto(text) { return new TextEncoder().encode(text); } },
  Base64Helper: class {
    encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); }
    decodeSync(text) {
      const decoded = Buffer.from(text, 'base64');
      const padded = new Uint8Array(decoded.length + 2);
      padded.set(decoded, 1);
      return padded.subarray(1, -1);
    }
  }
};

let respond;
globalThis.testRcp = {
  Request: class {
    constructor(url, method, headers, body, _cookies, range, config) {
      this.url = url;
      this.method = method;
      this.headers = headers;
      this.body = body;
      this.range = range;
      this.timeout = config?.transfer?.timeout?.transferMs;
      this.events = config?.tracing?.httpEventsHandler;
    }
  },
  MultipartForm: class {
    constructor(fields) {
      this.fields = fields;
    }
  },
  createSession: () => ({
    fetch: async (request) => respond(request),
    cancel: (request) => request.transfer.destroy(new Error('cancelled by client')),
    close() {}
  })
};

let sockets = [];
let acknowledgeSocketCommand = () => 0;

class FakeSocket {
  events = new Map();
  commands = [];
  closed = false;

  on(event, listener) { this.events.set(event, listener); }
  off(event) { this.events.delete(event); }
  async connect(url, options) {
    this.url = url;
    this.options = options;
  }
  async send(text) {
    const command = JSON.parse(text);
    this.commands.push(command);
    const result = acknowledgeSocketCommand(command, this);
    if (command.request_id && result !== undefined) {
      const payload = typeof result === 'number' ? { code: result } : result;
      this.receive({ type: 'response', request_id: command.request_id, ...payload });
    }
  }
  async close() { this.closed = true; }
  open() { this.events.get('open')(); }
  drop(code = 1006, reason = '') { this.events.get('close')(undefined, { code, reason }); }
  receive(frame) { this.events.get('message')?.(undefined, JSON.stringify(frame)); }
}

globalThis.testWebSocket = {
  createWebSocket() {
    const socket = new FakeSocket();
    sockets.push(socket);
    return socket;
  }
};

const hooks = registerHooks({
  resolve(specifier, context, nextResolve) {
    const moduleSource = harmonyModules[specifier];
    if (moduleSource !== undefined) {
      return { url: `data:text/javascript,${encodeURIComponent(moduleSource)}`, shortCircuit: true };
    }
    if ((context.parentURL?.startsWith(sourceRoot.href) || context.parentURL?.startsWith(storageRoot.href)) && specifier.startsWith('.')) {
      const url = new URL(`${specifier}.ets`, context.parentURL);
      if (existsSync(url)) {
        return { url: url.href, shortCircuit: true };
      }
    }
    return nextResolve(specifier, context);
  },
  load(url, context, nextLoad) {
    if ((url.startsWith(sourceRoot.href) || url.startsWith(storageRoot.href)) && url.endsWith('.ets')) {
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

const { LiveRemoteDataSource } = await import(new URL('datasource/LiveRemoteDataSource.ets', sourceRoot));
const { filterSideChatVisibleTurns } = await import(new URL('models/ConversationModels.ets', sourceRoot));
const { MockRemoteDataSource } = await import(new URL('datasource/MockRemoteDataSource.ets', sourceRoot));
const { ConnectionHealthState, RemoteApiError, RemoteErrorCode } =
  await import(new URL('models/ProtocolEnvelope.ets', sourceRoot));
const { RcpClient, isPreviewMediaMime } = await import(new URL('transport/RcpClient.ets', sourceRoot));
const { RouteBuilder } = await import(new URL('transport/RouteBuilder.ets', sourceRoot));
const { RcSocketEngine } = await import(new URL('transport/RcSocketEngine.ets', sourceRoot));
const { getWorkspaceFocusStore } = await import(new URL('store/WorkspaceFocusStore.ets', sourceRoot));
const { DataSourceProvider } = await import(new URL('datasource/DataSourceProvider.ets', sourceRoot));
const { decodeWsServerFrame, encodeWsClientFrame } = await import(new URL('transport/LiveWsDecoder.ets', sourceRoot));
const { encodeGlobalConfigPatch, encodeSubmitPromptRequest } = await import(new URL('datasource/LiveRequestEncoders.ets', sourceRoot));
const {
  decodeGlobalConfigSnapshot,
  decodeInteractionState,
  decodeLegacyTranscriptPage,
  decodeLegacyTranscriptTasks,
  decodeTaskState,
  decodeTurnItemState,
  extractSubagentTasksFromTurns,
  mergeSessionTaskLists
} = await import(new URL('datasource/LiveConversationMappers.ets', sourceRoot));
const { isProtocolMajorNewer, parseProtocolMajorVersion } = await import(new URL('models/AuthAndDeviceModels.ets', sourceRoot));
const { isSupportedInteractionKind } = await import(new URL('models/InteractionAndTaskModels.ets', sourceRoot));
const { extractSmartUiFromToolDisplay, extractSmartUiFromTurnItem } =
  await import(new URL('models/SmartUiModels.ets', sourceRoot));
const { InMemoryAuthCredentialProvider, parsePairingPayload } = await import(new URL('transport/AuthCredentialBridge.ets', sourceRoot));
const {
  decodeDeviceAuthorizationResponse,
  decodeDeviceTokenPollResponse,
  encodeDeviceAuthorizationBody,
  encodeDeviceTokenPollBody,
  extractRelaySessionCookieFromHeaders,
  getOrCreateOAuthDeviceId,
  KIMI_CODE_OAUTH_CLIENT_ID,
  parsePastedRelayCredential,
  RelayOAuthDeviceClient,
  resolveKimiOAuthHost
} = await import(new URL('transport/RelayOAuthDeviceClient.ets', sourceRoot));
const { getAppPreferencesStore } = await import(preferencesUrl);
const { getRelayTargetStore } = await import(new URL('store/RelayTargetStore.ets', sourceRoot));
globalThis.testPicker = { DocumentSaveOptions: class {}, DocumentViewPicker: class {
  save(options) { return globalThis.saveDocument(options); }
} };
globalThis.testFileIo = { OpenMode: { WRITE_ONLY: 1, TRUNC: 2 },
  open: (...args) => globalThis.openDocument(...args), write: (...args) => globalThis.writeDocument(...args),
  close: (...args) => globalThis.closeDocument(...args) };
const { saveBytesWithSystemPicker } = await import(new URL('files/DocumentSave.ets', storageRoot));
hooks.deregister();

const region = 'mainland-cn';
const localOrigin = 'http://localhost:3000/dev';

function response(statusCode, envelope) {
  return { statusCode, headers: {}, toString: () => JSON.stringify(envelope) };
}

async function connectLocal(t, websocket = false) {
  const source = new LiveRemoteDataSource();
  const focus = getWorkspaceFocusStore();
  focus.isDemoMode = false;
  focus.clearRemoteFocus();
  sockets = [];
  acknowledgeSocketCommand = () => 0;
  t.after(() => source.dispose());
  source.configureMode('live_local', region, localOrigin);
  respond = ({ url }) => {
    const session = new URL(url).pathname.match(/\/api\/v1\/sessions\/([^/]+)$/);
    const data = session ? { id: decodeURIComponent(session[1]) } :
      { server_version: '2.7.2', capabilities: { websocket } };
    return response(200, { code: 0, data });
  };
  await source.selectTarget('device', '');
  return source;
}

test('mkdir posts the same JSON contract to the main host and the selected SSH proxy', async (t) => {
  const source = await connectLocal(t);
  const requests = [];
  respond = (request) => {
    requests.push([request.method, request.url, JSON.parse(request.body)]);
    return response(200, { code: 0, data: { path: requests.length === 1 ? '/normalized/new folder' : '  ' } });
  };
  assert.equal(await source.createHostDirectory('  /workspace/new folder  ', ''), '/normalized/new folder');
  assert.equal(await source.createHostDirectory('  /workspace/new folder  ', ' build/host '), '/workspace/new folder');
  assert.deepEqual(requests, [
    ['POST', `${localOrigin}/api/v1/fs:mkdir`, { path: '/workspace/new folder' }],
    ['POST', `${localOrigin}/api/v1/hosts/build%2Fhost/proxy/api/v1/fs:mkdir`, { path: '/workspace/new folder' }]
  ]);
  await assert.rejects(source.createHostDirectory(' \t ', ''), { bizCode: 40001, message: '请输入合法的绝对目录路径' });
  assert.equal(requests.length, 2);
});

test('mkdir maps business errors and preserves request diagnostics', async (t) => {
  const source = await connectLocal(t);
  const errors = [
    [40001, 400, '请输入合法的绝对目录路径'],
    [40409, 404, '上级目录不存在'],
    [40411, 404, '没有在该目录创建文件夹的权限'],
    [40919, 409, '同名文件夹已存在']
  ];
  for (const [code, httpStatus, message] of errors) {
    for (const status of [httpStatus, 200]) {
      respond = () => response(status, { code, msg: 'host error', request_id: 'mkdir-error' });
      await assert.rejects(source.createHostDirectory('/workspace/new', ''), (err) =>
        err instanceof RemoteApiError && err.bizCode === code && err.httpStatus === status &&
        err.message === message && err.requestId === 'mkdir-error');
    }
  }
});

test('demo directory picker, mkdir and session creation share the same host paths', async () => {
  const mock = new MockRemoteDataSource();
  const { home, recentRoots } = await mock.getHostHome('');
  assert.equal(home, '/Users/demo');
  assert.ok(recentRoots.includes(`${home}/Projects`));
  const homeList = await mock.browseHostDirectories(undefined, '');
  assert.equal(homeList.path, home);
  assert.equal(homeList.parent, '/Users');
  assert.deepEqual(homeList.entries.map((entry) => entry.name), ['Desktop', 'Documents', 'Projects']);
  assert.equal((await mock.browseHostDirectories('/', '')).parent, '');
  const projects = `${home}/Projects`;
  assert.equal((await mock.browseHostDirectories(projects, '')).parent, home);
  const folder = await mock.createHostDirectory(`  ${projects}/./demo-project//  `, '');
  assert.equal(folder, `${projects}/demo-project`);
  assert.ok((await mock.browseHostDirectories(projects, '')).entries.some((entry) => entry.path === folder));
  assert.ok(!(await mock.browseHostDirectories(projects, 'other-host')).entries.some((entry) => entry.path === folder));
  await assert.rejects(mock.createHostDirectory(folder, ''), { bizCode: 40919 });
  await assert.rejects(mock.createHostDirectory(`${folder}/missing/subfolder`, ''), { bizCode: 40409 });
  await assert.rejects(mock.createHostDirectory('relative/folder', ''), { bizCode: 40001 });
  const child = await mock.createHostDirectory(`${folder}/nested`, '');
  assert.equal((await mock.browseHostDirectories(child, '')).parent, folder);
  const first = await mock.createSession({ cwd: folder, title: '目录会话' }, '');
  const second = await mock.createSession({ cwd: child }, '');
  assert.equal(first.cwd, folder);
  assert.equal(second.cwd, child);
  assert.equal(second.workspaceId, first.workspaceId);
  assert.equal((await mock.listWorkspaces(false)).find((item) => item.id === first.workspaceId).root, folder);
  const nestedWorkspace = await mock.registerWorkspace({ root: `${child}/` }, '');
  assert.equal((await mock.createSession({ cwd: child }, '')).workspaceId, nestedWorkspace.id);
  const manuallyRegistered = await mock.registerWorkspace({
    root: `${home}/Documents`, additionalDirs: [`${home}/Desktop`]
  }, '');
  assert.equal((await mock.createSession({ cwd: `${home}/Documents` }, '')).workspaceId, manuallyRegistered.id);
  assert.equal((await mock.createSession({ cwd: `${home}/Desktop` }, '')).workspaceId, manuallyRegistered.id);
});

for (const status of [502, 503, 504]) {
  test(`SSH proxy ${status} rejects without changing primary health`, async (t) => {
    const source = await connectLocal(t);
    const states = [];
    source.addConnectionHealthListener({ onHealthChanged: (state) => states.push(state) });
    const apiPath = '/api/v1/sessions/session/interactions';
    respond = (request) => {
      assert.equal(request.url, `${localOrigin}/api/v1/hosts/build%2Fhost/proxy${apiPath}`);
      return response(status, { request_id: 'ssh-error' });
    };
    await assert.rejects(source.listPendingInteractions('session', ' build/host '), (error) => (
      error instanceof RemoteApiError && error.httpStatus === status && error.bizCode === status &&
      error.requestId === 'ssh-error' && error.recoverable
    ));
    assert.deepEqual(states, []);
    assert.equal(source.getConnectionHealth(), ConnectionHealthState.ONLINE);

    respond = (request) => {
      assert.equal(request.url, `${localOrigin}${apiPath}`);
      return response(status, { request_id: 'primary-error' });
    };
    await assert.rejects(source.listPendingInteractions('session', ''), (error) => (
      error instanceof RemoteApiError && error.httpStatus === status && error.requestId === 'primary-error'
    ));
    assert.deepEqual(states, [ConnectionHealthState.HOST_SLEEPING]);
  });
}

test('a same-device SSH selection timeout preserves primary health', async (t) => {
  const source = await connectLocal(t);
  const states = [];
  source.addConnectionHealthListener({ onHealthChanged: (state) => states.push(state) });
  respond = (request) => {
    assert.equal(request.url, `${localOrigin}/api/v1/hosts/host/proxy/api/v1/meta`);
    return response(504, {});
  };
  await assert.rejects(source.selectTarget('device', 'host'), { httpStatus: 504 });
  assert.deepEqual(states, []);
  assert.equal(source.getConnectionHealth(), ConnectionHealthState.ONLINE);
});

test('a different-device SSH selection timeout keeps the committed device online', async (t) => {
  const source = await connectLocal(t);
  const states = [];
  source.addConnectionHealthListener({ onHealthChanged: (state) => states.push(state) });
  respond = () => response(504, {});
  await assert.rejects(source.selectTarget('different-device', 'host'), { httpStatus: 504 });
  assert.deepEqual(states, []);
  assert.equal(source.getActiveTarget().deviceId, 'device');
  assert.equal(source.getConnectionHealth(), ConnectionHealthState.ONLINE);
});

test('primary sleep recovery probes the primary host with an SSH host selected', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const source = await connectLocal(t);
  respond = () => response(504, {});
  await assert.equal(await source.checkHealth(''), false);
  assert.equal(source.getConnectionHealth(), ConnectionHealthState.HOST_SLEEPING);
  getWorkspaceFocusStore().selectSession('ws', 'Workspace', 'session', 'Session', 'host');
  await assert.rejects(source.selectTarget('device', 'other-host'), { httpStatus: 504 });
  const probeUrls = [];
  respond = (request) => {
    probeUrls.push(request.url);
    return response(200, { code: 0, data: { ok: true } });
  };
  t.mock.timers.tick(5000);
  await new Promise((resolve) => setImmediate(resolve));
  assert.deepEqual(probeUrls, [`${localOrigin}/api/v1/healthz`]);
  assert.equal(source.getConnectionHealth(), ConnectionHealthState.ONLINE);
});

test('SSH proxy timeouts are isolated for multipart uploads and binary downloads', async (t) => {
  const states = [];
  const client = new RcpClient({ getRelayCookie: () => 'test-cookie' }, {
    onHttpHealthSignal: (state) => states.push(state)
  });
  t.after(() => client.dispose());
  const ctx = { mode: 'live_relay', region };
  const proxyUrl = RouteBuilder.buildDeviceRestUrl(ctx.mode, region, 'device', '/api/v1/files', 'host');
  respond = () => response(504, {});
  const isTimeout = (error) => error instanceof RemoteApiError && error.httpStatus === 504;
  await assert.rejects(client.uploadMultipart(proxyUrl, 'file.txt', 'text/plain', new ArrayBuffer(1), ctx), isTimeout);
  await assert.rejects(client.downloadBinary('GET', `${proxyUrl}/file-id`, ctx), isTimeout);
  assert.deepEqual(states, []);

  const primaryUrl = RouteBuilder.buildDeviceRestUrl(ctx.mode, region, 'device',
    '/api/v1/sessions/session/fs/api/v1/hosts/host/proxy/project.txt:download');
  await assert.rejects(client.downloadBinary('GET', primaryUrl, ctx), isTimeout);
  const queryUrl = RouteBuilder.buildDeviceRestUrl(ctx.mode, region, 'device',
    '/api/v1/fs:content?path=/api/v1/hosts/host/proxy/file');
  await assert.rejects(client.downloadBinary('GET', queryUrl, ctx), isTimeout);
  assert.deepEqual(states, [ConnectionHealthState.HOST_SLEEPING, ConnectionHealthState.HOST_SLEEPING]);
});

test('WebSocket URLs follow the desktop device and SSH proxy route in relay and direct modes', () => {
  assert.equal(RouteBuilder.buildDeviceWsUrl('live_relay', region, 'device/i d'),
    'wss://code-rc.kimi.com/devices/device%2Fi%20d/api/v1/ws');
  assert.equal(RouteBuilder.buildDeviceWsUrl('live_relay', 'global', 'device/i d', '', ' host/中 '),
    'wss://code-rc.kimi.ai/devices/device%2Fi%20d/api/v1/hosts/host%2F%E4%B8%AD/proxy/api/v1/ws');
  assert.equal(RouteBuilder.buildDeviceWsUrl('live_local', region, 'device', `${localOrigin}/`, 'ssh'),
    'ws://localhost:3000/dev/api/v1/hosts/ssh/proxy/api/v1/ws');
  assert.equal(RouteBuilder.buildDeviceWsUrl('live_local', region, 'device', 'https://localhost/dev/'),
    'wss://localhost/dev/api/v1/ws');
});

test('each socket owns its command acknowledgements and keeps its reconnect delay', async (t) => {
  let nextTimer = 0;
  let elapsed = 0;
  const timers = new Map();
  t.mock.method(globalThis, 'setTimeout', (callback, delay) => {
    const id = ++nextTimer;
    timers.set(id, { callback, due: elapsed + delay });
    return id;
  });
  t.mock.method(globalThis, 'clearTimeout', (id) => timers.delete(id));
  const advance = (delay) => {
    elapsed += delay;
    for (const [id, timer] of timers) {
      if (timer.due <= elapsed) {
        timers.delete(id);
        timer.callback();
      }
    }
  };
  t.mock.method(Math, 'random', () => 0);
  sockets = [];
  const credentials = { getRelayCookie: () => 'relay-cookie' };
  const primary = new RcSocketEngine(credentials);
  const ssh = new RcSocketEngine(credentials);
  t.after(() => { primary.disconnect(true); ssh.disconnect(true); });
  const primarySpec = { mode: 'live_relay', region, deviceId: 'device', localBaseUrl: '' };
  const sshSpec = { ...primarySpec, hostId: 'build/host' };
  primary.connect(primarySpec);
  ssh.connect(sshSpec);
  const [primaryWire, sshWire] = sockets;
  assert.deepEqual(sshWire.options, { header: { Cookie: `code-rc-session=${credentials.getRelayCookie()}` } });
  const origins = [];
  const ready = [];
  const listener = {
    onFrame: (frame, hostId) => origins.push([frame.type, hostId]),
    onConnectionReady: (_generation, reconnected, hostId) => ready.push([reconnected, hostId])
  };
  primary.addListener(listener);
  ssh.addListener(listener);
  primaryWire.open();
  sshWire.open();
  await flushCalls();
  assert.deepEqual(ready, [[false, ''], [false, 'build/host']]);
  acknowledgeSocketCommand = (_command, socket) => socket === sshWire ? undefined : 0;
  const pending = ssh.stopTask('session', 'main', 'task');
  const stop = sshWire.commands[0];
  assert.equal(stop.type, 'task.stop');
  assert.deepEqual(primaryWire.commands, []);
  primaryWire.receive({ type: 'response', request_id: stop.request_id, code: 0 });
  sshWire.receive({ type: 'response', request_id: 'unrelated-ack', code: 0 });
  assert.deepEqual(origins, [['response', ''], ['response', 'build/host']]);
  const rejected = assert.rejects(pending, { bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE });
  sshWire.drop(1006, 'HTTP 504');
  await rejected;
  ssh.connect(sshSpec);
  assert.equal(sockets.length, 2);
  advance(2000);
  assert.equal(sockets.length, 3);
  assert.equal(sockets[2].url, sshWire.url);
  sockets[2].drop(1006, 'HTTP 403');
  advance(2000);
  assert.equal(sockets.length, 3);
  advance(2000);
  assert.equal(sockets.length, 4);
  assert.equal(sockets[3].url, sshWire.url);
  sockets[3].open();
  await flushCalls();
  assert.deepEqual(ready, [[false, ''], [false, 'build/host'], [true, 'build/host']]);
  assert.equal(primary.isConnected(), true);
  assert.equal(primaryWire.closed, false);
});

test('a rejected subscription replay still sends the remaining subscriptions and announces reconnection', async (t) => {
  sockets = [];
  acknowledgeSocketCommand = () => 0;
  const ready = [];
  const engine = new RcSocketEngine({ getLocalBearerToken: () => '' }, {
    onSocketHealthChanged() {},
    onSocketReconnected: () => ready.push('observer')
  });
  t.after(() => engine.disconnect(true));
  await engine.subscribeSession('first', ['main']);
  await engine.subscribeSession('second', ['main']);
  engine.connect({ mode: 'live_local', region, deviceId: 'device', localBaseUrl: localOrigin });
  sockets[0].open();
  await flushCalls();
  for (const name of ['first-listener', 'second-listener']) {
    engine.addListener({ onFrame() {}, onConnectionReady: (_generation, reconnected) => ready.push([name, reconnected]) });
  }

  sockets[0].drop();
  engine.notifyAppForeground();
  acknowledgeSocketCommand = command => {
    if (command.type === 'subscribe' && command.session_id === 'first') throw new Error('send rejected');
    return 0;
  };
  sockets[1].open();
  await flushCalls();

  assert.deepEqual(sockets[1].commands.map(command => [command.type, command.session_id]),
    [['subscribe', 'first'], ['subscribe', 'second']]);
  assert.deepEqual(ready, ['observer', ['first-listener', true], ['second-listener', true]]);
});

test('an SSH watch retains its UTF-8 cursor when replay itself is interrupted', async (t) => {
  sockets = [];
  acknowledgeSocketCommand = () => 0;
  const engine = new RcSocketEngine({ getLocalBearerToken: () => '' });
  t.after(() => engine.disconnect(true));
  await engine.subscribeSession('session', ['main']);
  engine.connect({ mode: 'live_local', region, deviceId: 'device', hostId: 'ssh', localBaseUrl: localOrigin });
  const firstWire = sockets[0];
  firstWire.open();
  await engine.watchTaskOutput('session', 'main', 'task', 0);
  firstWire.receive({ type: 'task.output', session_id: 'session', agent_id: 'main', task_id: 'task', offset: 0, text: '中🙂' });
  await flushCalls();
  firstWire.drop();
  engine.notifyAppForeground();
  const secondWire = sockets[1];
  acknowledgeSocketCommand = (command) => command.type === 'task.watch' ? undefined : 0;
  secondWire.open();
  await flushCalls();
  assert.equal(secondWire.commands.at(-1).since_offset, 7);
  secondWire.drop();
  await flushCalls();
  engine.notifyAppForeground();
  const thirdWire = sockets[2];
  acknowledgeSocketCommand = () => 0;
  thirdWire.open();
  await flushCalls();
  assert.deepEqual(sockets.map((socket) => socket.commands.map((command) => [command.type, command.since_offset])), [
    [['subscribe', undefined], ['task.watch', 0]],
    [['subscribe', undefined], ['task.watch', 7]],
    [['subscribe', undefined], ['task.watch', 7]]
  ]);
});

test('primary WebSocket gateway disconnect signals sleeping', async (t) => {
  const source = await connectLocal(t, true);
  sockets.at(-1).open();
  assert.equal(source.getConnectionHealth(), ConnectionHealthState.ONLINE);
  sockets.at(-1).drop(1006, 'HTTP 504');
  assert.equal(source.getConnectionHealth(), ConnectionHealthState.HOST_SLEEPING);
});

test('uploadFile sends the original UTF-8 display name and preserves the file part', async (t) => {
  const source = await connectLocal(t);
  const fileName = '会议记录 📎.txt';
  const content = new TextEncoder().encode('正文').buffer;
  respond = (request) => {
    assert.equal(request.url, `${localOrigin}/api/v1/files`);
    assert.equal(request.method, 'POST');
    assert.deepEqual(request.body.fields, {
      file: { contentType: 'text/plain', remoteFileName: fileName, contentOrPath: { content } },
      name: fileName
    });
    return response(200, { code: 0, data: { id: 'file-id', name: fileName } });
  };
  const result = await source.uploadFile({ fileName, mimeType: 'text/plain', content }, '');
  assert.equal(result.name, fileName);

  respond = (request) => {
    assert.deepEqual(request.body.fields, {
      file: { contentType: 'application/octet-stream', remoteFileName: 'upload.bin', contentOrPath: { content } }
    });
    return response(200, { code: 0, data: { id: 'fallback-id', name: 'upload.bin' } });
  };
  const unnamed = await source.uploadFile({ fileName: '', mimeType: '', content }, '');
  assert.equal(unnamed.name, 'upload.bin');
});

test('abortPrompt returns false when an HTTP 200 envelope says the prompt completed', async (t) => {
  const source = await connectReadyLocal(t);
  respond = (request) => {
    assert.equal(request.method, 'POST');
    assert.equal(request.url, `${localOrigin}/api/v1/sessions/session/prompts/prompt:abort`);
    return response(200, { code: RemoteErrorCode.PROMPT_ALREADY_COMPLETED, data: { aborted: false } });
  };
  assert.equal(await source.abortPrompt('session', 'prompt', ''), false);

  respond = () => response(200, { code: 0, data: { aborted: true } });
  assert.equal(await source.abortPrompt('session', 'prompt', ''), true);

  respond = () => response(200, { code: RemoteErrorCode.PROMPT_NOT_FOUND });
  await assert.rejects(source.abortPrompt('session', 'prompt', ''), (error) => (
    error instanceof RemoteApiError && error.bizCode === RemoteErrorCode.PROMPT_NOT_FOUND
  ));
});

for (const status of [401, 403, 404, 429, 502, 503, 504, 0]) {
  test(`candidate SSH failure ${status || 'network'} preserves committed focus, metadata and WS`, async (t) => {
    const source = await connectLocal(t, true);
    sockets.at(-1).open();
    const focus = getWorkspaceFocusStore();
    focus.selectSession('workspace', 'Workspace', 'old-session', 'Old session', 'old-host');
    focus.openWorkspaceFile('src/main.ets');
    const states = [];
    source.addConnectionHealthListener({ onHealthChanged: (state) => states.push(state) });
    const originalSocket = sockets.at(-1);
    const revision = source.getTargetRevision();
    respond = (request) => {
      assert.equal(request.url, `${localOrigin}/api/v1/hosts/bad-host/proxy/api/v1/meta`);
      if (status === 0) throw { code: 123, message: 'offline' };
      return response(status, { code: status, message: 'failed' });
    };
    await assert.rejects(source.selectTarget('different-device', 'bad-host'), { httpStatus: status });
    assert.equal(source.getTargetRevision(), revision);
    assert.equal(source.getActiveTarget().deviceId, 'device');
    assert.equal(source.getActiveTarget().hostId, 'old-host');
    assert.deepEqual([focus.activeDeviceId, focus.activeHostId, focus.activeSessionId, focus.openedFilePath],
      ['device', 'old-host', 'old-session', 'src/main.ets']);
    assert.equal(source.getConnectionHealth(), ConnectionHealthState.ONLINE);
    assert.equal(source.getCapabilities().websocket, true);
    assert.equal(sockets.at(-1), originalSocket);
    assert.deepEqual(states, []);
  });
}

test('superseded candidates cannot publish even when they finish last', async (t) => {
  assert.notEqual(RemoteErrorCode.TARGET_SELECTION_SUPERSEDED, RemoteErrorCode.CAPABILITY_UNSUPPORTED);
  const source = await connectLocal(t);
  let finishOld;
  respond = (request) => request.url.includes('/old/proxy/') ? new Promise((resolve) => { finishOld = resolve; }) :
    response(200, { code: 0, data: { server_version: '2.7.2', capabilities: { websocket: false } } });
  const old = source.selectTarget('device', 'old');
  const superseded = assert.rejects(old, { bizCode: RemoteErrorCode.TARGET_SELECTION_SUPERSEDED });
  await source.selectTarget('device', 'new');
  finishOld(response(200, { code: 0, data: { capabilities: { websocket: true } } }));
  await superseded;
  assert.equal(source.getActiveTarget().hostId, 'new');
  assert.equal(source.getCapabilities().websocket, false);
});

test('explicit host empty string selects the primary while undefined inherits focus', async (t) => {
  const source = await connectLocal(t);
  getWorkspaceFocusStore().selectSession('ws', 'Workspace', 'session', 'Session', 'remote');
  const paths = [];
  respond = (request) => {
    paths.push(request.url.replace(localOrigin, ''));
    return response(200, { code: 0, data: { items: [] } });
  };
  await source.listPendingInteractions('session');
  await source.listPendingInteractions('session', '');
  assert.deepEqual(paths, ['/api/v1/hosts/remote/proxy/api/v1/sessions/session/interactions',
    '/api/v1/sessions/session/interactions']);
});

test('global search clamps page size and prompts encode paths without an empty file_id', async (t) => {
  const source = await connectReadyLocal(t);
  const bodies = [];
  respond = (request) => {
    bodies.push(JSON.parse(request.body));
    return response(200, { code: 0, data: { status: 'queued', items: [] } });
  };
  for (const pageSize of [60, 0, 17.8, undefined, Infinity]) {
    await source.globalSearch({ query: 'remote', pageSize }, '');
  }
  assert.deepEqual(bodies.map((body) => body.page_size), [50, 1, 17, 50, 50]);
  await source.submitPrompt('session', { content: [
    { type: 'file', fileId: '', path: 'src/测试 file.ets' },
    { type: 'file', fileId: 'upload-id', path: '', name: 'note.txt' }
  ] }, '');
  assert.deepEqual(bodies.at(-1).content, [
    { type: 'file', path: 'src/测试 file.ets' }, { type: 'file', file_id: 'upload-id', name: 'note.txt' }
  ]);
});

async function connectReadyLocal(t, sessionId = 'session') {
  const source = await connectLocal(t, true);
  getWorkspaceFocusStore().selectSession('ws', 'Workspace', sessionId, 'Session', '');
  sockets[0].open();
  await flushCalls();
  return source;
}

async function openSubscribedSsh(source, sessionId, agentIds, hostId = 'ssh') {
  await source.subscribeSession(sessionId, agentIds, hostId);
  await flushCalls();
  const wire = sockets.find((socket) => socket.url.endsWith(`/hosts/${encodeURIComponent(hostId)}/proxy/api/v1/ws`));
  assert.ok(wire);
  wire.open();
  await flushCalls();
  return wire;
}

test('ratings use the offered appearance and the documented shown, answer and abandon bodies', async (t) => {
  const source = await connectReadyLocal(t);
  const bodies = [];
  let offer = { id: 'survey-1', survey: 'long_context' };
  respond = (req) => {
    assert.ok(req.url.endsWith('/api/v1/sessions/session/rating'));
    assert.equal(req.method, 'POST');
    bodies.push(JSON.parse(req.body));
    return response(200, { code: 0, data: bodies.at(-1).op === 'evaluate' ? { appearance: offer } : null });
  };
  assert.deepEqual(await source.evaluateRating('session', 'turn-1', ''), offer);
  for (const event of ['shown', 'good', 'dismissed', 'abandon']) {
    await source.reportRating('session', offer.id, event, '');
  }
  assert.deepEqual(bodies, [
    { op: 'evaluate', turn_id: 'turn-1' }, { op: 'shown', appearance_id: 'survey-1' },
    { op: 'respond', response: 'good', appearance_id: 'survey-1' },
    { op: 'respond', response: 'dismissed', appearance_id: 'survey-1' }, { op: 'abandon', appearance_id: 'survey-1' }
  ]);
  offer = null;
  assert.equal(await source.evaluateRating('session', 'turn-2', ''), undefined);
});

for (const supported of [false, true]) {
  test(`continue uses only the advertised host action (supported=${supported})`, async (t) => {
    const source = await connectReadyLocal(t);
    let calls = 0;
    const paths = supported ? { '/api/v1/sessions/{session_id}:continue': { post: {} } } : {};
    respond = (req) => {
      if (req.url.endsWith('/openapi.json')) return response(200, { paths });
      assert.ok(req.url.endsWith('/api/v1/sessions/session:continue'));
      assert.equal(req.method, 'POST');
      assert.deepEqual(JSON.parse(req.body), {});
      calls++;
      return response(200, { code: 0, data: { continued: calls === 1 } });
    };
    assert.equal(await source.continueSession('session', ''), supported);
    assert.equal(calls, Number(supported));
    if (supported) assert.equal(await source.continueSession('session', ''), false);
  });
}

function receiveFrame(frame, socket = sockets.at(-1)) {
  socket.receive(frame);
}

async function flushCalls() {
  await new Promise((resolve) => setImmediate(resolve));
}

test('profile uses latest cached Goal, Todo and context for the original host and agent', async (t) => {
  const source = await connectLocal(t, true);
  sockets.at(-1).open();
  const focus = getWorkspaceFocusStore();
  focus.selectSession('ws', 'Workspace', 'session', 'Session', 'ssh');
  await openSubscribedSsh(source, 'session', ['main', 'side']);
  const frame = { session_id: 'session', agent_id: 'main' };
  receiveFrame({ ...frame, type: 'goal', goal: { status: 'active', objective: 'Ship' } });
  receiveFrame({ ...frame, type: 'todo', items: [{ title: 'Verify', status: 'pending' }] });
  receiveFrame({ ...frame, type: 'context', context_tokens: 19, max_context_tokens: 100 });
  let finish;
  respond = (request) => {
    assert.match(request.url, /hosts\/ssh\/proxy\/api\/v1\/sessions\/session\/profile$/);
    return new Promise((resolve) => { finish = resolve; });
  };
  const pending = source.updateSessionProfile('session', { agentConfig: { planMode: true } }, 'ssh');
  await flushCalls();
  receiveFrame({ ...frame, type: 'context', context_tokens: 20, max_context_tokens: 100 });
  receiveFrame({ ...frame, agent_id: 'side', type: 'context', context_tokens: 0, max_context_tokens: 0 });
  focus.selectSession('ws', 'Workspace', 'session', 'Other host', '');
  finish(response(200, { code: 0, data: { session: { id: 'session' }, agent_config: { plan_mode: true } } }));
  const { agent } = await pending;
  assert.equal(agent.planMode, true);
  assert.equal(agent.goal.objective, 'Ship');
  assert.equal(agent.todos[0].title, 'Verify');
  assert.deepEqual([agent.contextTokens, agent.maxContextTokens], [20, 100]);
  assert.equal((await source.getAgentRuntimeSnapshot('session', 'main', '')).contextTokens, 0);
  assert.equal((await source.getAgentRuntimeSnapshot('session', 'main', 'ssh')).contextTokens, 20);
});

test('unknown interaction kind/status and invalid WS numeric codes cannot become actionable', async (t) => {
  const source = await connectLocal(t);
  const approval = { interaction_id: 'id', kind: 'approval', status: 'pending', request: { tool_name: 'Bash' } };
  const future = { ...approval, interaction_id: 'future-id', kind: 'future' };
  const entries = [approval, future, { ...approval, status: 'future' }, { ...approval, status: null }];
  const focus = getWorkspaceFocusStore();
  focus.selectSession('workspace', 'Workspace', 'session', 'Session');
  respond = () => response(200, { code: 0, data: { items: entries } });
  const interactions = await source.listPendingInteractions('session');
  assert.equal(interactions.length, 2);
  assert.equal(interactions[0].isSupported, true);
  const unsupported = interactions[1];
  assert.equal(unsupported.kind, 'unknown');
  assert.equal(unsupported.rawKind, 'future');
  assert.deepEqual(JSON.parse(unsupported.rawPayloadJson), future);
  assert.equal(unsupported.isSupported, false);
  assert.equal(isSupportedInteractionKind(unsupported.kind), false);
  assert.equal(unsupported.approvalRequest, undefined);
  assert.equal(unsupported.questionRequest, undefined);
  focus.setPendingApproval(unsupported.interactionId, 'Bash', 'Do not approve');
  assert.equal(focus.hasPendingApproval(), false);
  respond = () => assert.fail('Unsupported interaction reached RCP');
  await assert.rejects(source.respondApproval('session', unsupported.interactionId, { kind: 'approval', decision: 'approved' }),
    { bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
  await assert.rejects(source.respondQuestion('session', unsupported.interactionId, { kind: 'question', answers: {} }),
    { bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
  const futureFrame = { type: 'interaction', session_id: 'session', ...future };
  const frame = decodeWsServerFrame(JSON.stringify(futureFrame));
  assert.equal(frame.interaction.kind, 'unknown');
  assert.equal(frame.interaction.rawKind, 'future');
  assert.deepEqual(JSON.parse(frame.interaction.rawPayloadJson), futureFrame);
  for (const invalid of entries.slice(2)) {
    assert.equal(decodeWsServerFrame(JSON.stringify({ type: 'interaction', session_id: 'session', ...invalid })),
      undefined);
  }
  for (const code of [null, undefined, '0', {}]) {
    assert.equal(decodeWsServerFrame(JSON.stringify({ type: 'response', request_id: 'id', code })), undefined);
  }
  assert.equal(decodeWsServerFrame('{"type":"response","request_id":"id","code":0}').code, 0);
});

test('binary errors do not become downloads while ordinary JSON and empty files remain valid', async (t) => {
  const source = await connectLocal(t);
  const payload = { code: 40407, message: 'expired' };
  const raw = new TextEncoder().encode(JSON.stringify(payload)).buffer;
  respond = () => ({ ...response(200, payload), body: raw, headers: { 'content-type': 'application/json; charset=utf-8' } });
  await assert.rejects(source.exportSessionArchive('session'), { bizCode: 40407 });
  await assert.rejects(source.downloadSessionMediaBytes('session', 'media'), { bizCode: 40407 });
  assert.equal(await source.downloadSessionFileBytes('session', 'config.json'), raw);
  respond = () => ({ ...response(200, undefined), body: new ArrayBuffer(0) });
  assert.equal((await source.downloadSessionFileBytes('session', 'empty.txt')).byteLength, 0);
  await assert.rejects(source.exportSessionArchive('session'), { bizCode: RemoteErrorCode.INVALID_RESPONSE });
  for (const invalid of [null, { code: null }, { fakeSuccess: true }]) {
    respond = () => response(200, invalid);
    await assert.rejects(source.listPendingInteractions('session'), { bizCode: RemoteErrorCode.INVALID_RESPONSE });
  }
});

test('shared session subscription only unsubscribes on the last matching release', async (t) => {
  const source = await connectLocal(t, true);
  sockets.at(-1).open();
  await Promise.all([source.subscribeSession('session', ['main'], ''), source.subscribeSession('session', ['main'], '')]);
  assert.equal(sockets.flatMap((socket) => socket.commands).filter((command) => command.type === 'subscribe').length, 1);
  await source.unsubscribeSession('session', ['main']);
  assert.equal(sockets.flatMap((socket) => socket.commands).filter((command) => command.type === 'unsubscribe').length, 0);
  await source.unsubscribeSession('session', ['main']);
  assert.equal(sockets.flatMap((socket) => socket.commands).filter((command) => command.type === 'unsubscribe').length, 1);
  await source.unsubscribeSession('session', ['main']);
  assert.equal(sockets.flatMap((socket) => socket.commands).filter((command) => command.type === 'unsubscribe').length, 1);
});

test('task watch resumes at UTF-8 end, deduplicates overlap and preserves cache through a fresh list', async (t) => {
  const source = await connectLocal(t, true);
  sockets.at(-1).open();
  const seen = [];
  source.addWsListener({ onFrame: (frame) => { if (frame.type === 'task.output') seen.push(frame.text); } });
  await source.watchTaskOutput('session', 'main', 'task', 0, undefined, '');
  const task = { session_id: 'session', agent_id: 'main' };
  receiveFrame({ ...task, type: 'task.output', task_id: 'task', offset: 0, text: '中🙂' });
  receiveFrame({ ...task, type: 'task.output', task_id: 'task', offset: 0, text: '中🙂' });
  receiveFrame({ ...task, type: 'task.output', task_id: 'task', offset: 3, text: '🙂文' });
  receiveFrame({ ...task, type: 'task.list', tasks: [{ task_id: 'task', status: 'running' }] });
  assert.deepEqual(seen, ['中🙂', '文']);
  const [cached] = await source.listSessionTasks('session', 'main', '');
  assert.equal(cached.outputText, '中🙂文');
  assert.equal(cached.outputOffset, 10);
  sockets.at(-1).drop();
  respond = () => response(200, { code: 0, data: { ok: true } });
  await source.notifyAppForeground();
  sockets.at(-1).open();
  await flushCalls();
  const watches = sockets.flatMap((socket) => socket.commands).filter((command) => command.type === 'task.watch');
  assert.deepEqual(watches.map((command) => command.since_offset), [0, 10]);
  receiveFrame({ ...task, type: 'task.output', task_id: 'task', offset: 14, text: '尾' });
  assert.equal((await source.listSessionTasks('session'))[0].outputHasGap, true);
});

test('stopping a subagent updates its main task immediately and isolates child task lists', async (t) => {
  const sessionId = 'session';
  const hostId = 'ssh';
  const source = await connectLocal(t, true);
  sockets.at(-1).open();
  await openSubscribedSsh(source, sessionId, ['main', 'agent-sub'], hostId);
  const main = { session_id: sessionId, agent_id: 'main' };
  const task = { task_id: 'task-sub', kind: 'subagent', child_agent_id: 'agent-sub', status: 'running' };
  receiveFrame({ ...main, type: 'task.list', tasks: [task] });
  await source.watchTaskOutput(sessionId, 'main', task.task_id, 0, undefined, hostId);
  receiveFrame({ ...main, type: 'task.output', task_id: task.task_id, offset: 0, text: '中' });
  const [running] = await source.listSessionTasks(sessionId, 'main', hostId);
  assert.deepEqual([running.status, running.outputText], ['running', '中']);
  acknowledgeSocketCommand = (command) => command.type === 'task.stop'
    ? { code: 0, task: { task_id: task.task_id, kind: task.kind, status: 'ended', outcome: 'killed', detached: false } }
    : 0;

  const stopped = await source.stopTask(sessionId, 'main', task.task_id, hostId);
  assert.equal(stopped.outputText, '中');
  const assertStopped = async () => {
    const [cached] = await source.listSessionTasks(sessionId, 'main', hostId);
    assert.deepEqual([cached.status, cached.outcome, cached.childAgentId, cached.outputText, cached.outputOffset],
      ['ended', 'killed', 'agent-sub', '中', 3]);
  };
  await assertStopped();
  receiveFrame({ ...main, agent_id: 'agent-sub', type: 'task.list', tasks: [] });
  await assertStopped();
  assert.deepEqual(await source.listSessionTasks(sessionId, 'agent-sub', hostId), []);
  assert.deepEqual(await source.listSessionTasks(sessionId, 'main', ''), []);
});

test('task action success codes require matching confirmed task state and leave cache intact on malformed replies', async (t) => {
  const sessionId = 'session';
  const hostId = 'ssh';
  const source = await connectLocal(t, true);
  sockets.at(-1).open();
  await openSubscribedSsh(source, sessionId, ['main'], hostId);
  const task = { task_id: 'task-sub', kind: 'subagent', child_agent_id: 'agent-sub', status: 'running', detached: false };
  receiveFrame({ type: 'task.list', session_id: sessionId, agent_id: '', tasks: [task] });

  for (const invalid of [undefined, {}, task, { ...task, status: 'bogus' },
    { ...task, task_id: 'another', status: 'ended' }, { ...task, session_id: 'another', status: 'ended' }]) {
    acknowledgeSocketCommand = () => ({ code: 0, task: invalid });
    await assert.rejects(source.stopTask(sessionId, 'main', task.task_id, hostId), { bizCode: RemoteErrorCode.INVALID_RESPONSE });
  }
  for (const invalid of [undefined, {}, task, { ...task, status: 'bogus', detached: true }]) {
    acknowledgeSocketCommand = () => ({ code: 0, task: invalid });
    await assert.rejects(source.backgroundTask(sessionId, 'main', task.task_id, hostId), { bizCode: RemoteErrorCode.INVALID_RESPONSE });
  }
  const [cached] = await source.listSessionTasks(sessionId, 'main', hostId);
  assert.deepEqual([cached.childAgentId, cached.detached, cached.status, cached.outcome], ['agent-sub', false, 'running', undefined]);
  acknowledgeSocketCommand = (command) => ({ code: 0, task: {
    ...task, child_agent_id: undefined, detached: true,
    ...(command.type === 'task.stop' ? { status: 'ended', outcome: 'completed' } : {})
  } });
  assert.equal((await source.backgroundTask(sessionId, 'main', task.task_id, hostId)).childAgentId, 'agent-sub');
  const stopped = await source.stopTask(sessionId, 'main', task.task_id, hostId);
  assert.deepEqual([stopped.detached, stopped.status, stopped.outcome], [true, 'ended', 'completed']);
});

test('failed task watch is dropped before replay', async (t) => {
  const source = await connectLocal(t, true);
  sockets.at(-1).open();
  acknowledgeSocketCommand = (command) => command.type === 'task.watch' ? 404 : 0;
  await assert.rejects(source.watchTaskOutput('session', 'main', 'task', 0, undefined, ''), { bizCode: 404 });
  sockets.at(-1).drop();
  respond = () => response(200, { code: 0, data: { ok: true } });
  await source.notifyAppForeground();
  sockets.at(-1).open();
  await flushCalls();
  assert.equal(sockets.flatMap((socket) => socket.commands).filter((command) => command.type === 'task.watch').length, 1);
});

test('foreground recovers a silent stale link once and publishes ready after subscription ack', async (t) => {
  const source = await connectLocal(t, true);
  const clock = t.mock.method(Date, 'now', () => 100000);
  sockets.at(-1).open();
  await source.subscribeSession('session', ['main'], '');
  await flushCalls();
  const ready = [];
  source.addWsListener({ onFrame() {}, onConnectionReady: (generation, reconnected) => ready.push({ generation, reconnected }) });
  let probes = 0;
  respond = () => { probes++; return response(200, { code: 0, data: { ok: true } }); };
  await source.notifyAppForeground();
  assert.equal(sockets.length, 1);
  clock.mock.mockImplementation(() => 130000);
  const pending = source.notifyAppForeground();
  assert.equal(source.notifyAppForeground(), pending);
  assert.equal(sockets.length, 2);
  await pending;
  acknowledgeSocketCommand = () => undefined;
  sockets.at(-1).open();
  await flushCalls();
  assert.deepEqual(ready, []);
  const command = sockets.flatMap((socket) => socket.commands).at(-1);
  assert.equal(command.type, 'subscribe');
  receiveFrame({ type: 'response', request_id: command.request_id, code: 0 });
  await flushCalls();
  assert.equal(ready.length, 1);
  assert.equal(ready[0].reconnected, true);
  assert.equal(probes >= 1, true);
});

async function relayWithSshHosts(t) {
  const source = new LiveRemoteDataSource({ getRelayAccountId: () => 'account', getRelayCookie: () => 'test-cookie' });
  const focus = getWorkspaceFocusStore();
  const hosts = [{ id: 'ssh/a', status: 'ready' }, { id: 'ssh-b', status: 'ready' }];
  const requests = [];
  const unsupported = new Set();
  let handle;
  sockets = [];
  acknowledgeSocketCommand = () => 0;
  focus.isDemoMode = false;
  focus.clearRemoteFocus();
  t.after(() => source.dispose());
  source.configureMode('live_relay', region);
  respond = (request) => {
    const url = new URL(request.url);
    requests.push({ method: request.method, path: url.pathname, query: url.search });
    const custom = handle?.(request, url);
    if (custom !== undefined) return custom;
    if (url.pathname.endsWith('/api/v1/hosts')) {
      return response(200, { code: 0, data: { hosts: url.pathname.includes('/device-a/') ? hosts : [] } });
    }
    if (url.pathname.endsWith('/meta')) {
      const host = decodeURIComponent(url.pathname.match(/\/hosts\/([^/]+)\/proxy/)?.[1] ?? '');
      return response(200, { code: 0, data: { server_version: '2.7.2', capabilities: { websocket: !unsupported.has(host) } } });
    }
    if (request.method === 'GET' && url.pathname.endsWith('/sessions/ssh-discovered')) {
      return response(200, { code: 0, data: { id: 'ssh-discovered', host_id: 'ssh/a' } });
    }
    if (request.method === 'GET' && url.pathname.endsWith('/healthz')) return response(200, { code: 0, data: { ok: true } });
    if (request.method === 'GET') return response(404, { code: 40401, message: 'Session not found' });
    return response(200, { code: 0, data: {} });
  };
  await source.selectTarget('device-a', '');
  const primary = sockets[0];
  primary.open();
  await flushCalls();
  const wire = (device, host) => {
    const path = `/devices/${device}/api/v1${host ? `/hosts/${encodeURIComponent(host)}/proxy/api/v1` : ''}/ws`;
    return sockets.findLast((socket) => new URL(socket.url).pathname === path);
  };
  const ssh = wire('device-a', 'ssh/a');
  const peer = wire('device-a', 'ssh-b');
  assert.ok(ssh && peer);
  return { source, focus, requests, primary, ssh, peer, wire, unsupported, replyWith: (fn) => { handle = fn; } };
}

const samplePrompt = { content: [{ type: 'text', text: 'Run checks' }] };
const sampleApproval = { kind: 'approval', decision: 'approved' };
const sampleQuestion = { kind: 'question', answers: {} };

test('relay routes subscriptions, task commands and HTTP session writes to the owning host', async (t) => {
  const { source, focus, requests, primary, ssh, peer } = await relayWithSshHosts(t);
  const origins = [];
  const ready = [];
  source.addWsListener({
    onFrame(frame, host) {
      if (frame.type === 'interaction') origins.push([frame.sessionId, host]);
      if (frame.type === 'session') origins.push([frame.session.id, host, frame.session.hostId]);
    },
    onConnectionReady(generation, reconnected, host) { ready.push([generation, reconnected, host]); }
  });
  focus.selectSession('ws', 'Workspace', 'main-session', 'Main', '');
  ssh.open();
  peer.open();
  await flushCalls();
  ssh.receive({ type: 'interaction', session_id: 'ssh-session', agent_id: 'main', interaction_id: 'approval',
    kind: 'approval', status: 'pending', request: { tool_name: 'Bash' } });
  peer.receive({ type: 'interaction', session_id: 'peer-session', agent_id: 'main', interaction_id: 'approval',
    kind: 'approval', status: 'pending', request: { tool_name: 'Bash' } });
  primary.receive({ type: 'interaction', session_id: 'main-session', agent_id: 'main', interaction_id: 'approval',
    kind: 'approval', status: 'pending', request: { tool_name: 'Bash' } });
  primary.receive({ type: 'interaction', session_id: 'ssh-session', agent_id: 'main', interaction_id: 'approval',
    kind: 'approval', status: 'pending', request: { tool_name: 'Bash' } });
  ssh.receive({ type: 'event.session.created', session: { id: 'another-ssh-session' } });
  assert.deepEqual(origins, [['ssh-session', 'ssh/a'], ['peer-session', 'ssh-b'], ['main-session', ''],
    ['another-ssh-session', 'ssh/a', 'ssh/a']]);
  assert.deepEqual(ready.map((event) => event.slice(1)), [[false, 'ssh/a'], [false, 'ssh-b']]);
  assert.ok(ready[1][0] > ready[0][0]);

  await source.subscribeSession('main-session');
  await source.subscribeSession('ssh-session');
  await source.subscribeSession('peer-session');
  await source.watchTaskOutput('ssh-session', 'main', 'shared-task', 0);
  acknowledgeSocketCommand = ({ type, task_id }) => {
    if (type === 'task.stop' || type === 'task.background') {
      return { code: 0, task: { task_id, kind: 'shell', status: type === 'task.stop' ? 'ended' : 'running', detached: type === 'task.background' } };
    }
    return 0;
  };
  await source.stopTask('ssh-session', 'main', 'shared-task');
  await source.backgroundTask('peer-session', 'main', 'shared-task');
  await source.unwatchTaskOutput('ssh-session', 'main', 'shared-task');
  await source.unsubscribeSession('ssh-session');
  assert.deepEqual(primary.commands.map(({ type, session_id }) => [type, session_id]), [['subscribe', 'main-session']]);
  assert.deepEqual(ssh.commands.map(({ type, session_id }) => [type, session_id]),
    ['subscribe', 'task.watch', 'task.stop', 'task.unwatch', 'unsubscribe'].map((type) => [type, 'ssh-session']));
  assert.deepEqual(peer.commands.map(({ type, session_id }) => [type, session_id]),
    [['subscribe', 'peer-session'], ['task.background', 'peer-session']]);

  await assert.rejects(source.stopTask('ssh-session', 'main', 'shared-task', ''), /所属主机/);
  await assert.rejects(source.respondApproval('ssh-session', 'approval', sampleApproval, 'ssh-b'), /所属主机/);
  await source.respondApproval('ssh-session', 'approval', sampleApproval);
  await source.respondQuestion('peer-session', 'question', sampleQuestion);
  await source.submitPrompt('main-session', samplePrompt);
  await source.steerPrompt('ssh-session', samplePrompt);
  await source.abortPrompt('ssh-session', 'prompt');
  await source.undoTurn('ssh-discovered', { turnId: 't1' });
  assert.deepEqual(requests.filter(({ method }) => method === 'POST').map(({ path }) => path), [
    '/devices/device-a/api/v1/hosts/ssh%2Fa/proxy/api/v1/sessions/ssh-session/interactions/approval',
    '/devices/device-a/api/v1/hosts/ssh-b/proxy/api/v1/sessions/peer-session/interactions/question',
    '/devices/device-a/api/v1/sessions/main-session/prompts',
    '/devices/device-a/api/v1/hosts/ssh%2Fa/proxy/api/v1/sessions/ssh-session/steer',
    '/devices/device-a/api/v1/hosts/ssh%2Fa/proxy/api/v1/sessions/ssh-session/prompts/prompt:abort',
    '/devices/device-a/api/v1/hosts/ssh%2Fa/proxy/api/v1/sessions/ssh-discovered:undo'
  ]);
  assert.ok(requests.some(({ path, query }) => path.endsWith('/sessions/ssh-discovered') && query === '?hosts=include'));
});

test('SSH readiness independently blocks writes while connecting, disconnected or unsupported', async (t) => {
  const { source, focus, requests, primary, ssh, peer, wire, unsupported } = await relayWithSshHosts(t);
  const readyEvents = [];
  source.addWsListener({ onFrame() {}, onConnectionReady: (_gen, reconnected, host) => readyEvents.push([reconnected, host]) });
  const health = [];
  source.addConnectionHealthListener({ onHealthChanged: (state) => health.push(state) });
  focus.selectSession('ws', 'Workspace', 'ssh-session', 'SSH', 'ssh/a');
  await source.subscribeSession('ssh-session');
  const readiness = () => source.getRealtimeChannelReadiness('device-a', 'ssh/a');
  const attempts = [() => source.stopTask('ssh-session', 'main', 'task'),
    () => source.backgroundTask('ssh-session', 'main', 'task'),
    () => source.watchTaskOutput('ssh-session', 'main', 'task'),
    () => source.respondApproval('ssh-session', 'approval', sampleApproval),
    () => source.respondQuestion('ssh-session', 'question', sampleQuestion),
    () => source.submitPrompt('ssh-session', samplePrompt),
    () => source.steerPrompt('ssh-session', samplePrompt),
    () => source.abortPrompt('ssh-session', 'prompt'),
    () => source.undoTurn('ssh-session', { turnId: 't1' })];
  const assertBlocked = async (code) => {
    const { reason, canWrite } = readiness();
    assert.ok(reason);
    assert.equal(canWrite, false);
    for (const attempt of attempts) await assert.rejects(attempt(), { bizCode: code, message: reason });
  };
  assert.equal(readiness().state, 'connecting');
  await assertBlocked(RemoteErrorCode.NETWORK_UNAVAILABLE);
  const connectingRevision = focus.realtimeChannelRevision;
  ssh.open();
  peer.open();
  await flushCalls();
  assert.equal(readiness().state, 'ready');
  assert.ok(focus.realtimeChannelRevision > connectingRevision);
  assert.deepEqual(ssh.commands.map(({ type }) => type), ['subscribe']);
  ssh.drop(1006, 'HTTP 503');
  assert.equal(readiness().state, 'disconnected');
  assert.match(readiness().reason, /503/);
  await assertBlocked(RemoteErrorCode.NETWORK_UNAVAILABLE);
  assert.equal(source.getConnectionHealth(), ConnectionHealthState.ONLINE);
  assert.equal(source.getRealtimeChannelReadiness('device-a', 'ssh-b').canWrite, true);
  assert.equal(source.getRealtimeChannelReadiness('device-b', 'ssh/a').canWrite, false);
  assert.deepEqual(health, []);
  assert.deepEqual(primary.commands, []);
  assert.deepEqual(peer.commands, []);
  assert.equal(requests.some(({ method }) => method === 'POST'), false);

  await source.notifyAppForeground();
  const reconnected = wire('device-a', 'ssh/a');
  assert.notEqual(reconnected, ssh);
  reconnected.open();
  await flushCalls();
  assert.deepEqual(reconnected.commands.map(({ type }) => type), ['subscribe']);
  assert.deepEqual(readyEvents, [[false, 'ssh-b'], [false, 'ssh/a'], [true, 'ssh/a']]);
  unsupported.add('ssh/a');
  await source.refreshMeta('ssh/a');
  assert.equal(readiness().state, 'unsupported');
  assert.equal(reconnected.closed, true);
  await assertBlocked(RemoteErrorCode.CAPABILITY_UNSUPPORTED);
  const unsupportedRevision = focus.realtimeChannelRevision;
  await source.refreshMeta('ssh/a');
  assert.equal(focus.realtimeChannelRevision, unsupportedRevision);
  assert.deepEqual(health, []);
});

test('SSH inventory changes retain subscriptions and only reconnect the returning host', async (t) => {
  const { source, focus, primary, ssh, peer, wire } = await relayWithSshHosts(t);
  ssh.open();
  peer.open();
  focus.selectSession('ws', 'Workspace', 'peer-session', 'Peer', 'ssh-b');
  await source.subscribeSession('peer-session');
  const hostChanges = (state) => ({ type: 'event.host.changed', hosts: [
    { id: 'ssh/a', status: 'ready' }, { id: 'ssh-b', status: state }
  ] });
  primary.receive(hostChanges('disconnected'));
  assert.equal(peer.closed, true);
  assert.equal(ssh.closed, false);
  assert.equal(primary.closed, false);
  assert.match(source.getRealtimeChannelReadiness('device-a', 'ssh-b').reason, /SSH 代理尚未就绪/);
  const revision = focus.realtimeChannelRevision;
  primary.receive(hostChanges('disconnected'));
  assert.equal(focus.realtimeChannelRevision, revision);
  primary.receive(hostChanges('ready'));
  const next = wire('device-a', 'ssh-b');
  assert.notEqual(next, peer);
  assert.equal(wire('device-a', 'ssh/a'), ssh);
  next.open();
  await flushCalls();
  assert.deepEqual(next.commands.map(({ type, session_id }) => [type, session_id]), [['subscribe', 'peer-session']]);
});

test('a primary host advertising websocket false cannot send session writes', async (t) => {
  const source = await connectLocal(t, false);
  getWorkspaceFocusStore().selectSession('ws', 'Workspace', 'session', 'Session', '');
  assert.equal(source.getRealtimeChannelReadiness('device', '').state, 'unsupported');
  assert.equal(sockets.length, 0);
  respond = () => assert.fail('An unsupported host attempted a session write');
  await assert.rejects(source.respondApproval('session', 'approval', sampleApproval),
    { bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
  await assert.rejects(source.submitPrompt('session', samplePrompt), { bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
});

test('device switch discards old frames, subscriptions, task writes and pending session ownership lookups', async (t) => {
  const { source, focus, primary, ssh, peer, requests, wire, replyWith } = await relayWithSshHosts(t);
  ssh.open();
  peer.open();
  focus.selectSession('ws', 'Workspace', 'ssh-session', 'SSH', 'ssh/a');
  await source.subscribeSession('ssh-session');
  const seen = [];
  source.addWsListener({ onFrame: (frame, host) => seen.push([frame.type, host]) });
  const lateMessage = ssh.events.get('message');
  acknowledgeSocketCommand = (command) => command.type === 'task.stop' ? undefined : 0;
  const stopping = assert.rejects(source.stopTask('ssh-session', 'main', 'task'), { bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE });
  let finishLookup;
  replyWith((_request, url) => url.pathname.endsWith('/sessions/slow-session') && url.pathname.includes('/device-a/')
    ? new Promise((resolve) => { finishLookup = resolve; }) : undefined);
  const approving = assert.rejects(source.respondApproval('slow-session', 'approval', sampleApproval),
    { bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE });
  await flushCalls();
  assert.equal(ssh.commands.at(-1).type, 'task.stop');
  assert.equal(typeof finishLookup, 'function');
  await source.selectTarget('device-b', '');
  assert.ok(primary.closed && ssh.closed && peer.closed);
  finishLookup(response(200, { code: 0, data: { id: 'slow-session', host_id: 'ssh/a' } }));
  lateMessage(undefined, JSON.stringify({ type: 'task.list', session_id: 'ssh-session', agent_id: 'main', tasks: [] }));
  const next = wire('device-b', '');
  next.open();
  await Promise.all([stopping, approving]);
  await flushCalls();
  assert.deepEqual(seen, []);
  assert.deepEqual(next.commands, []);
  await assert.rejects(source.respondApproval('ssh-session', 'approval', sampleApproval, ''), { bizCode: 40401 });
  assert.equal(requests.some(({ method }) => method === 'POST'), false);
  assert.equal(source.getRealtimeChannelReadiness('device-a', 'ssh/a').state, 'disconnected');
});

test('relay cold start preserves the remembered SSH session until explicitly selecting the primary host', async (t) => {
  const live = DataSourceProvider.getLiveDataSource();
  const store = getRelayTargetStore();
  const previousSelections = store.selectionsJson;
  const previousCredentials = live.getCredentialProvider();
  t.after(() => {
    live.resetTarget();
    DataSourceProvider.bindCredentialProvider(previousCredentials);
    store.selectionsJson = previousSelections;
  });
  const remembered = { region, accountId: 'ssh-restore-account', deviceId: 'saved-device',
    hostId: 'ssh', sessionId: 'saved-session' };
  store.rememberSelection(remembered);
  DataSourceProvider.bindCredentialProvider({
    getRelayAccountId: () => remembered.accountId,
    getRelayCookie: () => 'relay-cookie'
  });
  const requests = [];
  let selectionDuringRestore;
  respond = (request) => {
    requests.push(request.url);
    if (request.url.endsWith('/sessions/saved-session')) {
      selectionDuringRestore = store.getSelection(region, remembered.accountId);
      return response(200, { code: 0, data: { id: remembered.sessionId, title: 'Saved' } });
    }
    const data = request.url.includes('/sessions?') ? { items: [] } :
      { server_version: '2.7.2', capabilities: { websocket: false } };
    return response(200, { code: 0, data });
  };
  await DataSourceProvider.switchToLiveRelay(region);
  assert.match(requests[0], /devices\/saved-device\/api\/v1\/meta$/);
  assert.match(requests[1], /devices\/saved-device\/api\/v1\/hosts\/ssh\/proxy\/api\/v1\/sessions\/saved-session$/);
  assert.deepEqual(selectionDuringRestore, remembered);
  assert.equal(live.getActiveTarget().hostId, 'ssh');

  await live.selectTarget(remembered.deviceId, '');
  assert.deepEqual(store.getSelection(region, remembered.accountId), { ...remembered, hostId: '', sessionId: '' });

  requests.length = 0;
  await DataSourceProvider.switchToLiveRelay(region);
  assert.equal(live.getActiveTarget().routeLayer, 'device_proxy');
  assert.equal(getWorkspaceFocusStore().activeSessionId, '');
  assert.equal(requests.some((url) => url.includes('/hosts/ssh/proxy/')), false);
});

test('account slot cold restore selects exact SSH session and local disconnect preserves all relay credentials', async (t) => {
  const prefs = getAppPreferencesStore();
  prefs.lastLiveDeviceId = 'legacy-device';
  getRelayTargetStore().selectionsJson = '[]';
  prefs.relayRegion = region;
  prefs.dataSourceMode = 'live_relay';
  const credentials = {
    localUrl: '', localToken: '',
    getRelayAccountId: (value) => value === region ? 'account-cn' : 'account-global',
    getRelayCookie: (value) => `cookie-${value}`,
    clearRelayCookie: () => assert.fail('relay cookie cleared'),
    getLocalBaseUrl() { return this.localUrl; },
    getLocalBearerToken() { return this.localToken; },
    async setLocalConnection(url, token) { this.localUrl = url; this.localToken = token; },
    async clearLocalConnection() { await this.setLocalConnection('', ''); prefs.clearLocalDirectPreference(); }
  };
  const live = DataSourceProvider.getLiveDataSource();
  t.after(() => live.resetTarget());
  DataSourceProvider.bindCredentialProvider(credentials);
  const focus = getWorkspaceFocusStore();
  const requests = [];
  respond = (request) => {
    requests.push(request.url);
    const data = request.url.endsWith('/saved-session') ? { id: 'saved-session', title: 'Saved' } :
      request.url.includes('/sessions?') ? { items: [] } : { server_version: '2.7.2', capabilities: { websocket: false } };
    return response(200, { code: 0, data });
  };
  await DataSourceProvider.switchToLiveRelay(region, 'current-device');
  focus.selectSession('ws', 'Workspace', 'saved-session', 'Saved', 'ssh');
  getRelayTargetStore().rememberSelection({ region: 'global', accountId: 'account-global', deviceId: 'global-device',
    hostId: '', sessionId: 'global-session' });
  await DataSourceProvider.switchToLiveRelay(region, 'legacy-device');
  assert.equal(focus.activeDeviceId, 'current-device');
  assert.equal(focus.activeSessionId, 'saved-session');
  assert.match(requests.at(-1), /devices\/current-device\/api\/v1\/hosts\/ssh\/proxy\/api\/v1\/sessions\/saved-session$/);
  const snapshot = DataSourceProvider.captureRemoteSource();
  assert.deepEqual([snapshot.hostId, snapshot.accountId], ['ssh', 'account-cn']);
  focus.selectSession('ws', 'Workspace', 'another-session', 'Another', '');
  assert.equal(DataSourceProvider.isRemoteSourceCurrent(snapshot), false);
  assert.equal(DataSourceProvider.isRemoteSourceCurrent(snapshot, false), true);
  await DataSourceProvider.switchToLiveLocal(localOrigin, 'local-token');
  prefs.dataSourceMode = 'live_local';
  prefs.localServerOrigin = localOrigin;
  await DataSourceProvider.disconnectLocalDirect();
  assert.equal(focus.activeDeviceId, '');
  assert.equal(DataSourceProvider.getActiveDataSource().getMode(), 'live_relay');
  assert.equal(credentials.localUrl, '');
  assert.equal(credentials.localToken, '');
  assert.equal(prefs.localServerOrigin, '');
  assert.equal(getRelayTargetStore().getSelection('global', 'account-global').sessionId, 'global-session');
});

test('document save sanitizes names, writes through short writes, and treats picker cancellation separately', async () => {
  let closeCalls = 0;
  const written = [];
  globalThis.saveDocument = async (options) => {
    assert.deepEqual(options.newFileNames, ['_报告_.txt']);
    return ['file://docs/report.txt'];
  };
  globalThis.openDocument = async () => ({ fd: 3 });
  globalThis.writeDocument = async (fd, bytes, { offset }) => {
    assert.equal(fd, 3);
    const part = [...new Uint8Array(bytes).slice(0, 2)];
    written.splice(offset, 0, ...part);
    return part.length;
  };
  globalThis.closeDocument = async () => { closeCalls++; };
  const bytes = new Uint8Array([1, 2, 3, 4, 5]).buffer;
  assert.deepEqual(await saveBytesWithSystemPicker({}, '/报告?.txt', bytes),
    { status: 'saved', uri: 'file://docs/report.txt', bytesWritten: 5 });
  assert.deepEqual(written, [1, 2, 3, 4, 5]);
  assert.equal(closeCalls, 1);
  globalThis.writeDocument = async () => 0;
  assert.equal((await saveBytesWithSystemPicker({}, '/报告?.txt', bytes)).status, 'failed');
  assert.equal(closeCalls, 2);
  globalThis.saveDocument = async () => [];
  assert.deepEqual(await saveBytesWithSystemPicker({}, 'ignored', bytes), { status: 'cancelled' });
  assert.equal(closeCalls, 2);
});

test('setDefaultModel routes slash model ids via config update on relay/SSH and falls back on local 404', async (t) => {
  const source = await connectLocal(t);
  const seen = [];
  respond = (request) => {
    seen.push([request.method, request.url, request.body ? String(request.body) : '']);
    if (request.url.includes(':set_default')) {
      return response(404, { code: 40400, msg: 'not found' });
    }
    if (request.url.endsWith('/api/v1/config') && request.method === 'POST') {
      assert.deepEqual(JSON.parse(String(request.body)), { default_model: 'kimi-code/kimi-for-coding' });
      return response(200, { code: 0, data: { default_model: 'kimi-code/kimi-for-coding' } });
    }
    if (request.url.endsWith('/api/v1/models')) {
      return response(200, { code: 0, data: { items: [
        { provider: 'kimi-code', model: 'kimi-code/kimi-for-coding', display_name: 'Kimi for Coding', capabilities: ['thinking'] }
      ] } });
    }
    assert.fail(`Unexpected request ${request.method} ${request.url}`);
  };
  const fallbackRes = await source.setDefaultModel('kimi-code/kimi-for-coding');
  assert.equal(fallbackRes.defaultModel, 'kimi-code/kimi-for-coding');
  assert.equal(seen[0][1].includes('kimi-code%2Fkimi-for-coding:set_default'), true);
  assert.equal(seen[1][1].endsWith('/api/v1/config'), true);

  seen.length = 0;
  const sshRes = await source.setDefaultModel('kimi-code/kimi-for-coding', 'ssh-box');
  assert.equal(sshRes.defaultModel, 'kimi-code/kimi-for-coding');
  assert.equal(seen[0][1].includes('/hosts/ssh-box/proxy/api/v1/config'), true);
});

test('createSession omits blank title and populates metadata.cwd alongside top-level cwd', async (t) => {
  const source = await connectLocal(t);
  let capturedBody = null;
  respond = (request) => {
    capturedBody = JSON.parse(String(request.body));
    return response(200, { code: 0, data: { id: 'sess-created', cwd: '/Users/demo/project' } });
  };
  await source.createSession({ title: '   ', cwd: ' /Users/demo/project ' });
  assert.equal('title' in capturedBody, false);
  assert.equal(capturedBody.cwd, '/Users/demo/project');
  assert.deepEqual(capturedBody.metadata, { cwd: '/Users/demo/project' });
});

test('legacy 2.4 global session events, agent.status.updated and flat turn frames decode cleanly', () => {
  const created = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-26T06:00:00Z',
    payload: {
      type: 'event.session.created',
      sessionId: 'sess-live-01',
      workspaceId: 'ws-01',
      cwd: '/Users/demo',
      title: '新建会话'
    }
  }));
  assert.equal(created?.type, 'session');
  assert.equal(created?.change, 'created');
  assert.equal(created?.session.id, 'sess-live-01');

  const workChanged = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-26T06:00:02Z',
    payload: {
      type: 'event.session.work.changed',
      sessionId: 'sess-live-01',
      busy: false,
      main_turn_active: false,
      last_turn_reason: 'completed'
    }
  }));
  assert.equal(workChanged?.type, 'session');
  assert.equal(workChanged?.change, 'updated');
  assert.equal(workChanged?.session.id, 'sess-live-01');
  assert.equal(workChanged?.session.activity, 'idle');

  const workBackground = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: '__global__',
    timestamp: '2026-11-26T06:00:02.500Z',
    payload: {
      type: 'event.session.work_changed',
      session_id: 'sess-live-01',
      busy: true,
      main_turn_active: false,
      last_turn_reason: 'completed'
    }
  }));
  assert.equal(workBackground?.type, 'session');
  assert.equal(workBackground?.session.id, 'sess-live-01');
  assert.equal(workBackground?.session.activity, 'background');

  const agentIdle = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: 'sess-live-01',
    timestamp: '2026-11-26T06:00:03Z',
    payload: {
      type: 'agent.status.updated',
      agentId: 'main',
      model: 'kimi-code/kimi-for-coding',
      thinkingEffort: 'high',
      permission: 'auto',
      contextTokens: 4096,
      maxContextTokens: 131072,
      planMode: false,
      swarmMode: false,
      towerMode: false,
      phase: { kind: 'idle' }
    }
  }));
  assert.equal(agentIdle?.type, 'agent');
  assert.equal(agentIdle?.status, 'idle');
  assert.equal(agentIdle?.thinking, 'high');
  assert.equal(agentIdle?.permissionMode, 'auto');
  assert.equal(agentIdle?.contextTokens, 4096);

  const turnEnded = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: 'sess-live-01',
    timestamp: '2026-11-26T06:00:04Z',
    payload: {
      type: 'turn.ended',
      agentId: 'main',
      turnId: 7,
      reason: 'completed'
    }
  }));
  assert.equal(turnEnded?.type, 'turn.ended');
  assert.equal(turnEnded?.turn.turnId, '7');
  assert.equal(turnEnded?.turn.status, 'ended');
  assert.equal(turnEnded?.turn.outcome, 'completed');
  assert.equal(turnEnded?.turn.endReason, undefined);

  const turnStarted = decodeWsServerFrame(JSON.stringify({
    type: 'turn.started',
    session_id: 'sess-live-01',
    timestamp: '2026-11-26T06:00:05Z',
    payload: {
      type: 'turn.started',
      agentId: 'main',
      turnId: 8,
      promptId: 'p_user_8',
      origin: { kind: 'user' },
      prompt: '测试实时流输入'
    }
  }));
  assert.equal(turnStarted?.type, 'turn.started');
  assert.equal(turnStarted?.turn.turnId, '8');
  assert.equal(turnStarted?.turn.prompt, '测试实时流输入');
  assert.equal(turnStarted?.turn.promptId, 'p_user_8');

  const contextOnly = decodeWsServerFrame(JSON.stringify({
    type: 'event',
    session_id: 'sess-live-01',
    timestamp: '2026-11-26T06:00:06Z',
    payload: {
      type: 'agent.status.updated',
      agentId: 'main',
      contextTokens: 8192,
      maxContextTokens: 500000
    }
  }));
  assert.equal(contextOnly?.type, 'context');
  assert.equal(contextOnly?.contextTokens, 8192);
  assert.equal(contextOnly?.maxContextTokens, 500000);

  const legacySub = JSON.parse(encodeWsClientFrame({
    type: 'subscribe',
    requestId: 'req_sub_1',
    sessionId: 'sess-live-01',
    agentIds: ['main']
  }, true));
  assert.equal(legacySub.type, 'subscribe');
  assert.deepEqual(legacySub.payload, {
    session_ids: ['sess-live-01'],
    agent_filter: { 'sess-live-01': ['main'] }
  });

  const encodedPrompt = JSON.parse(encodeSubmitPromptRequest({
    requestId: 'req_p1',
    content: [{ type: 'text', text: 'hello' }],
    model: '   ',
    thinking: ''
  }));
  assert.equal('model' in encodedPrompt, false);
  assert.equal('thinking' in encodedPrompt, false);
});

test('steerPrompt falls back to submitPrompt + prompts:steer when legacy 2.4 fsAction returns 40001 unsupported action', async (t) => {
  const source = await connectReadyLocal(t, 's1');
  const calls = [];
  respond = (request) => {
    calls.push({ method: request.method, url: request.url, body: request.body });
    if (request.url.endsWith('/sessions/s1/steer')) {
      return response(200, { code: 40001, msg: 'unsupported action: steer', data: null });
    }
    if (request.url.endsWith('/sessions/s1/prompts')) {
      return response(200, {
        code: 0,
        data: { prompt_id: 'p_queued_1', status: 'queued', content: [{ type: 'text', text: 'steer me' }] }
      });
    }
    if (request.url.endsWith('/sessions/s1/prompts:steer')) {
      return response(200, { code: 0, data: { steered: true, prompt_ids: ['p_queued_1'] } });
    }
    throw new Error(`Unexpected URL: ${request.url}`);
  };
  const steered = await source.steerPrompt('s1', {
    requestId: 'req_steer_1',
    content: [{ type: 'text', text: 'steer me' }]
  }, '');
  assert.equal(steered.promptId, 'p_queued_1');
  assert.equal(steered.status, 'running');
  assert.deepEqual(calls.map((c) => c.url.split('/api/v1')[1]), [
    '/sessions/s1/steer',
    '/sessions/s1/prompts',
    '/sessions/s1/prompts:steer'
  ]);

  const hashPaired = parsePairingPayload('http://10.0.2.2:58629/#token=my_secret_token_123');
  assert.equal(hashPaired?.kind, 'local_server');
  assert.equal(hashPaired?.localBaseUrl, 'http://10.0.2.2:58629');
  assert.equal(hashPaired?.bearerToken, 'my_secret_token_123');
});

test('OAuth device_authorization and token request encoding and state machine decoding', async (t) => {
  assert.equal(resolveKimiOAuthHost('mainland-cn'), 'https://auth.kimi.com');
  assert.equal(resolveKimiOAuthHost('global'), 'https://auth.kimi.ai');
  assert.equal(
    encodeDeviceAuthorizationBody(),
    `client_id=${KIMI_CODE_OAUTH_CLIENT_ID}`
  );
  assert.equal(
    encodeDeviceTokenPollBody('dev+code/123'),
    `client_id=${KIMI_CODE_OAUTH_CLIENT_ID}&device_code=dev%2Bcode%2F123&grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code`
  );

  const generatedIdA = getOrCreateOAuthDeviceId();
  const generatedIdB = getOrCreateOAuthDeviceId();
  assert.match(generatedIdA, /^[0-9a-f]{32}$/);
  assert.equal(generatedIdA, generatedIdB);

  const client = new RelayOAuthDeviceClient();
  t.after(() => client.dispose());

  let seenAuthRequest = null;
  respond = (request) => {
    seenAuthRequest = request;
    return response(200, {
      user_code: 'ABCD-1234',
      device_code: 'dev_secret_code',
      verification_uri: 'https://auth.kimi.com/activate',
      verification_uri_complete: '  https://auth.kimi.com/activate?user_code=ABCD-1234  ',
      expires_in: 1800,
      interval: 5
    });
  };

  const session = await client.startDeviceAuthorization('global');
  assert.equal(seenAuthRequest.method, 'POST');
  assert.equal(seenAuthRequest.url, 'https://auth.kimi.ai/api/oauth/device_authorization');
  assert.equal(seenAuthRequest.headers['X-Msh-Platform'], 'kimi_code_cli');
  assert.equal(seenAuthRequest.headers['X-Msh-Version'], '0.0.0');
  assert.match(seenAuthRequest.headers['X-Msh-Device-Id'], /^[0-9a-f]{32}$/);
  assert.equal(seenAuthRequest.headers['Accept'], 'application/json');
  assert.equal(seenAuthRequest.headers['Content-Type'], 'application/x-www-form-urlencoded');
  assert.equal(seenAuthRequest.body, `client_id=${KIMI_CODE_OAUTH_CLIENT_ID}`);
  assert.equal(session.region, 'global');
  assert.equal(session.userCode, 'ABCD-1234');
  assert.equal(session.deviceCode, 'dev_secret_code');
  assert.equal(session.verificationUri, 'https://auth.kimi.com/activate');
  assert.equal(session.verificationUriComplete, 'https://auth.kimi.com/activate?user_code=ABCD-1234');
  assert.equal(session.hasCompleteVerificationUri, true);
  assert.equal(session.expiresIn, 1800);
  assert.equal(session.intervalSec, 5);

  const decodedDefaults = decodeDeviceAuthorizationResponse('mainland-cn', 200, JSON.stringify({
    user_code: 'WXYZ-9876',
    device_code: 'dev_default',
    verification_uri: 'https://auth.kimi.com/device'
  }));
  assert.equal(decodedDefaults.expiresIn, 1800);
  assert.equal(decodedDefaults.intervalSec, 5);
  assert.equal(decodedDefaults.verificationUriComplete, 'https://auth.kimi.com/device');
  assert.equal(decodedDefaults.hasCompleteVerificationUri, false);
  const blankComplete = decodeDeviceAuthorizationResponse('mainland-cn', 200, JSON.stringify({
    user_code: 'WXYZ-9876',
    device_code: 'dev_default',
    verification_uri: ' https://auth.kimi.com/device ',
    verification_uri_complete: '  \t '
  }));
  assert.equal(blankComplete.verificationUriComplete, 'https://auth.kimi.com/device');
  assert.equal(blankComplete.hasCompleteVerificationUri, false);

  const pollStates = [
    {
      http: 400,
      payload: { error: 'authorization_pending', error_description: 'still waiting' },
      expect: { status: 'pending', slowDown: false }
    },
    {
      http: 400,
      payload: { error: 'slow_down', error_description: 'poll slower' },
      expect: { status: 'pending', slowDown: true }
    },
    {
      http: 400,
      payload: { error: 'expired_token' },
      expect: { status: 'expired', slowDown: false }
    },
    {
      http: 400,
      payload: { error: 'access_denied', error_description: 'user cancelled' },
      expect: { status: 'denied', slowDown: false }
    },
    {
      http: 502,
      payload: { error: 'server_error', message: 'upstream unavailable' },
      expect: { status: 'error', slowDown: false }
    }
  ];

  for (const item of pollStates) {
    let seenPoll = null;
    respond = (request) => {
      seenPoll = request;
      return response(item.http, item.payload);
    };
    const res = await client.pollDeviceToken('mainland-cn', 'dev_secret_code');
    assert.equal(seenPoll.url, 'https://auth.kimi.com/api/oauth/token');
    assert.equal(seenPoll.headers['X-Msh-Platform'], 'kimi_code_cli');
    assert.equal(seenPoll.headers['Content-Type'], 'application/x-www-form-urlencoded');
    assert.equal(
      seenPoll.body,
      `client_id=${KIMI_CODE_OAUTH_CLIENT_ID}&device_code=dev_secret_code&grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code`
    );
    assert.equal(res.status, item.expect.status);
    assert.equal(res.slowDown, item.expect.slowDown);
    assert.ok(res.message.length > 0);
  }

  const authed = decodeDeviceTokenPollResponse(200, JSON.stringify({
    access_token: 'atk_live_001',
    refresh_token: 'rtk_live_001',
    expires_in: 7200
  }));
  assert.equal(authed.status, 'authenticated');
  assert.equal(authed.slowDown, false);
  assert.equal(authed.accessToken, 'atk_live_001');
  assert.equal(authed.refreshToken, 'rtk_live_001');
  assert.equal(authed.expiresIn, 7200);
});

test('parsePastedRelayCredential recognizes code-rc-session cookies, bare tokens, and OAuth JSON', () => {
  const named = parsePastedRelayCredential('Cookie: lang=zh; code-rc-session=sess_abc_123456; theme=dark');
  assert.deepEqual(named, {
    kind: 'session_cookie',
    sessionCookie: 'sess_abc_123456',
    accessToken: '',
    refreshToken: '',
    expiresIn: 0
  });

  const bare = parsePastedRelayCredential('eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.payload.sig==');
  assert.equal(bare?.kind, 'session_cookie');
  assert.equal(bare?.sessionCookie, 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.payload.sig==');

  const nowMs = 1_800_000_000_000;
  const oauthJson = parsePastedRelayCredential(JSON.stringify({
    access_token: 'atk_from_cli',
    refresh_token: 'rtk_from_cli',
    expires_at: 1_800_001_500
  }), nowMs);
  assert.deepEqual(oauthJson, {
    kind: 'oauth_token',
    sessionCookie: '',
    accessToken: 'atk_from_cli',
    refreshToken: 'rtk_from_cli',
    expiresIn: 1500
  });

  const oauthExpiresIn = parsePastedRelayCredential(JSON.stringify({
    access_token: 'atk_only_in',
    refresh_token: 'rtk_only_in',
    expires_in: 2400
  }), nowMs);
  assert.equal(oauthExpiresIn?.kind, 'oauth_token');
  assert.equal(oauthExpiresIn?.expiresIn, 2400);

  assert.equal(parsePastedRelayCredential('other_cookie=not_a_relay_session'), undefined);
  assert.equal(parsePastedRelayCredential('https://code-rc.kimi.com/devices/dev-1'), undefined);
  assert.equal(parsePastedRelayCredential('{"hello":"world"}'), undefined);
  assert.equal(parsePastedRelayCredential('   '), undefined);
});

test('exchangeOAuthTokenForSessionCookie posts without Cookie header and extracts Set-Cookie cleanly', async (t) => {
  const client = new RelayOAuthDeviceClient('0123456789abcdef0123456789abcdef');
  t.after(() => client.dispose());

  let seenRequest = null;
  respond = (request) => {
    seenRequest = request;
    return {
      statusCode: 204,
      headers: {
        'Set-Cookie': [
          'locale=zh-CN; Path=/',
          'code-rc-session=fresh_session_cookie_999; Path=/; HttpOnly; Secure; SameSite=Lax'
        ]
      },
      toString: () => ''
    };
  };

  const cookie = await client.exchangeOAuthTokenForSessionCookie('mainland-cn', {
    accessToken: 'atk_exchange_1',
    refreshToken: 'rtk_exchange_1',
    expiresIn: 3600
  });
  assert.equal(cookie, 'fresh_session_cookie_999');
  assert.equal(seenRequest.method, 'POST');
  assert.equal(seenRequest.url, 'https://code-rc.kimi.com/auth/exchange');
  assert.equal(seenRequest.headers['Content-Type'], 'application/json');
  assert.equal('cookie' in seenRequest.headers, false);
  assert.equal('Cookie' in seenRequest.headers, false);
  assert.deepEqual(JSON.parse(String(seenRequest.body)), {
    access_token: 'atk_exchange_1',
    refresh_token: 'rtk_exchange_1',
    expires_in: 3600
  });

  assert.equal(
    extractRelaySessionCookieFromHeaders({ 'set-cookie': 'code-rc-session=lower_case_cookie; Path=/; HttpOnly' }),
    'lower_case_cookie'
  );
  assert.equal(
    extractRelaySessionCookieFromHeaders({ 'Set-Cookie': 'a=1; Path=/, code-rc-session=comma_cookie; HttpOnly' }),
    'comma_cookie'
  );

  respond = () => ({
    statusCode: 204,
    headers: { 'set-cookie': 'unrelated=1; Path=/' },
    toString: () => ''
  });
  await assert.rejects(
    () => client.exchangeOAuthTokenForSessionCookie('global', {
      accessToken: 'atk_missing',
      refreshToken: 'rtk_missing',
      expiresIn: 600
    }),
    (err) => err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.INVALID_RESPONSE
  );
});


test('current turn decoding keeps raw prompt text alongside clean composer metadata', () => {
  const raw = '[selected](kimi-code-composer://quote/full?source=assistant?comment=) raw prompt';
  const item = decodeTurnItemState({
    item_id: 'item', type: 'user_message', text: raw,
    metadata: { display_text: '[label](kimi-code-composer://browser-references/browser-id)' },
    origin: { kind: 'user', clientMetadata: [{ key: 'display_text', value: 'secondary' }] }
  });
  assert.equal(item.text, raw);
  assert.equal(item.displayText, 'label');
  assert.deepEqual(JSON.parse(item.metadataRawJson), {
    display_text: '[label](kimi-code-composer://browser-references/browser-id)'
  });
  assert.equal(decodeTurnItemState({
    type: 'user_message', metadata: '{invalid', origin: { clientMetadata: [{ display_text: 'from origin' }] }
  }).displayText, 'from origin');
});

test('legacy transcript decoding picks up composer metadata from frames and standalone prompts', () => {
  const doc = { type: 'doc', content: [{
    type: 'paragraph', content: [{ type: 'pasted_text', attrs: { text: 'first line\nsecond line' } }]
  }] };
  const page = decodeLegacyTranscriptPage({ items: [
    { kind: 'turn', turnId: 1, metadata: { display_text: 'turn fallback' }, steps: [{ frames: [
      { kind: 'text', frameId: 'm1', role: 'user', text: 'raw 1',
        origin: { clientMetadata: [{ key: 'kimi_code_composer', value: doc }] } },
      { kind: 'text', frameId: 'm2', role: 'assistant', text: 'assistant' }
    ] }] },
    { kind: 'turn', turnId: 2, prompt: 'raw 2', metadata: { display_text: 'turn opener' }, steps: [] },
    { kind: 'turn', turnId: 3, metadata: { display_text: 'metadata only' }, steps: [] },
    { kind: 'turn', turnId: 4, prompt: {
      text: 'raw 4', origin: { clientMetadata: [{ key: 'display_text', value: 'nested opener' }] }
    } }
  ] });
  assert.deepEqual(page.turns.map((turn) => turn.items.map((item) => [item.text, item.displayText])), [
    [['raw 1', 'first line\nsecond line'], ['assistant', '']],
    [['raw 2', 'turn opener']],
    [['', 'metadata only']],
    [['raw 4', 'nested opener']]
  ]);
});


const taskInjection = (status = 'completed') => `<notification id="task:agent:status" category="task" type="task.${status}">
Title: Background agent ${status}
Severity: info
Wall time: 1262.143 seconds
图片修复 ${status}.
<output-file path="/Users/example/output.log" bytes="7326">
Read the output file to retrieve the result: /Users/example/output.log
</output-file>
</notification>`;

const cronInjection = '<cron-fire cron="17 */6 * * *"><prompt>定时检查 &amp; 汇总</prompt></cron-fire>';
const skillInjection = 'User activated the skill "review". Follow the loaded skill instructions.\n' +
  'Skill tool loaded instructions for this request. Follow them.\n' +
  '<skill-loaded name="review">internal skill</skill-loaded>\n' +
  '<plugin-instructions>internal plugin</plugin-instructions>';

test('current turns and legacy transcript route task notifications with clean summary and status', () => {
  for (const [status, severity, title] of [
    ['completed', 'info', '后台任务已完成'], ['failed', 'error', '后台任务失败'], ['lost', 'warning', '后台任务已丢失']
  ]) {
    const raw = taskInjection(status);
    const current = decodeTurnItemState({ type: 'user_message', text: raw });
    const historical = decodeLegacyTranscriptPage({ items: [
      { kind: 'turn', turnId: 1, prompt: raw, origin: { kind: 'task' } },
      { kind: 'turn', turnId: 2, prompt: raw, origin: { kind: 'task' }, steps: [
        { frames: [{ kind: 'text', frameId: 'frame', role: 'user', text: raw }] }
      ] }
    ] }).turns.map((turn) => turn.items);
    assert.deepEqual(historical.map((items) => items.length), [1, 1]);
    for (const item of [current, ...historical.flat()]) {
      assert.deepEqual([item.type, item.notificationType, item.notificationTitle, item.notificationSeverity, item.text,
        item.notificationBody], ['notification', `task.${status}`, title, severity, '图片修复', '图片修复']);
      assert.doesNotMatch(`${item.text}\n${item.displayText}\n${item.notificationBody}`,
        /\/Users\/example|Wall time:|Severity:/);
    }
  }
  const item = decodeTurnItemState({ type: 'user_message', text: '', origin: { kind: 'task', payload: { type: 'task.failed' } } });
  assert.deepEqual([item.type, item.notificationTitle, item.notificationBody], ['notification', '后台任务失败', '']);
});

test('legacy transcript extracts cron and skill origins and removes pure reminders while keeping attachments', () => {
  const skillOrigin = { kind: 'other', payload: { kind: 'skill_activation', skillName: 'review', args: 'target files' } };
  const turns = decodeLegacyTranscriptPage({ items: [
    { kind: 'turn', turnId: 1, prompt: cronInjection, origin: { kind: 'cron', payload: { cron: '0 8 * * *' } } },
    { kind: 'turn', turnId: 2, prompt: '<cron-fire cron="30 6 * * *">纯正文</cron-fire>' },
    { kind: 'turn', turnId: 3, prompt: skillInjection, origin: skillOrigin },
    { kind: 'turn', turnId: 4, prompt: `${skillInjection}\n请检查正文`, steps: [
      { frames: [{ kind: 'text', frameId: 'skill-frame', role: 'user', text: `${skillInjection}\n请检查正文`, origin: skillOrigin }] }
    ] },
    { kind: 'turn', turnId: 5, prompt: '<system-reminder>private context</system-reminder>' },
    { kind: 'turn', turnId: 6, prompt: 'hidden by origin', origin: { kind: 'injection' }, steps: [
      { frames: [{ kind: 'text', frameId: 'injection', role: 'user', text: 'hidden by origin' },
        { kind: 'text', frameId: 'assistant', role: 'assistant', text: 'answer' }] }
    ] },
    { kind: 'turn', turnId: 7, prompt: '<system-reminder>private context</system-reminder>',
      attachments: [{ id: 'attachment', name: 'log.txt', kind: 'file' }] },
    { kind: 'turn', turnId: 8, prompt: skillInjection },
    { kind: 'turn', turnId: 9, prompt: '<system-reminder>private context</system-reminder>\n用户正文' },
    { kind: 'turn', turnId: 10, steps: [{ frames: [{
      kind: 'text', frameId: 'empty-cron', role: 'user', text: '<cron-fire cron="30 6 * * *"><prompt> </prompt></cron-fire>'
    }] }] }
  ] }).turns;
  assert.deepEqual(turns.map((turn) => turn.items.map((item) => [item.type, item.text])), [
    [['user_message', '定时检查 & 汇总']], [['user_message', '纯正文']], [['user_message', 'target files']],
    [['user_message', '请检查正文']], [], [['assistant_message', 'answer']], [['user_message', '']],
    [['user_message', '/review']], [['user_message', '用户正文']], []
  ]);
  assert.equal(turns[0].items[0].origin.schedule, '0 8 * * *');
  assert.equal(turns[1].items[0].origin.schedule, '30 6 * * *');
  assert.deepEqual(turns[2].items[0].origin, { kind: 'skill', name: 'review', args: 'target files' });
  assert.equal(turns[3].items[0].skills[0].name, 'review');
  assert.equal(turns[6].items[0].attachments[0].name, 'log.txt');
  assert.equal(turns[7].items[0].displayText, '/review');
});

test('WS turn.started filters injection origin and preserves cleaned task, cron and skill prompts and identifiers', () => {
  const send = (prompt, origin) => decodeWsServerFrame(JSON.stringify({
    type: 'event', session_id: 's', payload: { type: 'turn.started', turnId: 14, prompt, origin, promptId: 'p' }
  }));
  const task = send(taskInjection('failed'));
  assert.equal(task.turn.promptId, 'p');
  assert.match(task.turn.prompt, /图片修复/);
  assert.doesNotMatch(task.turn.prompt, /notification id|<output-file|\/Users\/example/);
  const cron = send(cronInjection, { kind: 'cron', payload: { cron: '17 */6 * * *' } });
  assert.match(cron.turn.prompt, /17 \*\/6 \* \* \*/);
  assert.match(cron.turn.prompt, /定时检查 & 汇总/);
  assert.doesNotMatch(cron.turn.prompt, /<cron-fire|<prompt>/);
  const skill = send(skillInjection, { kind: 'other', payload: { kind: 'skill_activation', skillName: 'review' } });
  assert.match(skill.turn.prompt, /\/review/);
  assert.doesNotMatch(skill.turn.prompt, /internal skill|internal plugin|User activated/);
  assert.equal(send('hidden', { kind: 'injection' }).turn.prompt, undefined);
  assert.equal(send('<system-reminder>private context</system-reminder>').turn.prompt, undefined);
  assert.equal(send('<system-reminder>private context</system-reminder>\n用户正文').turn.prompt, '用户正文');
  assert.equal(send('ordinary message').turn.prompt, 'ordinary message');
  assert.equal(send('<cron-fire cron="30 6 * * *"><prompt> </prompt></cron-fire>').turn.prompt, undefined);
  const nested = decodeWsServerFrame(JSON.stringify({ type: 'turn.started', session_id: 's', turn: {
    turn_id: 'nested-id', prompt: { text: 'plain scheduled prompt', origin: { kind: 'cron', payload: { cron: '0 8 * * *' } } }
  } }));
  assert.match(nested.turn.prompt, /plain scheduled prompt/);
  assert.match(nested.turn.prompt, /0 8 \* \* \*/);
});

test('v2.4.1 legacy transcript decodes agentRefs, deduplicates resumed subagents, and merges with live tasks', () => {
  const legacyRaw = {
    agent_id: 'main',
    items: [
      {
        kind: 'turn',
        turnId: 't1',
        ordinal: 1,
        state: 'completed',
        steps: [{
          frames: [{
            kind: 'tool',
            frameId: 'f-agent-1',
            toolCallId: 'tool-1',
            name: 'Agent',
            state: 'done',
            input: { description: '首轮排查', model: 'magpie/auto/gemini-4-neon' },
            output: 'task_id: agent-task-1\nagent_id: agent-252\n',
            agentRefs: [{ agentId: 'agent-252', role: 'child' }]
          }]
        }]
      }
    ],
    tasks: [
      {
        taskId: 'agent-task-1',
        kind: 'subagent',
        state: 'completed',
        detached: true,
        agentId: 'agent-252',
        description: '首轮排查',
        model: 'magpie/auto/gemini-4-neon',
        thinkingEffort: 'high',
        resultSummary: '首轮结果'
      },
      {
        taskId: 'agent-task-2',
        kind: 'subagent',
        state: 'completed',
        detached: true,
        agentId: 'agent-252',
        description: '二次收敛',
        model: 'magpie/auto/gemini-4-neon',
        thinkingEffort: 'xhigh',
        resultSummary: '最终结果'
      },
      {
        taskId: 'bash-1',
        kind: 'shell',
        state: 'failed',
        detached: true,
        description: 'build'
      }
    ],
    agents: [
      { agentId: 'main', type: 'main' },
      { agentId: 'agent-252', type: 'sub', parentAgentId: 'main' },
      { agentId: 'agent-299', type: 'sub', parentAgentId: 'main' }
    ]
  };

  const page = decodeLegacyTranscriptPage(legacyRaw);
  const toolItem = page.turns[0].items.find((i) => i.type === 'tool_call');
  assert.ok(toolItem);
  assert.deepEqual(toolItem.agentRefs, [{ agentId: 'agent-252', role: 'child', swarmIndex: undefined, taskId: undefined }]);

  const legacyTasks = decodeLegacyTranscriptTasks(legacyRaw, 'sess-sub');
  const subagents = legacyTasks.filter((t) => t.kind === 'subagent');
  assert.equal(subagents.length, 2);
  const a252 = subagents.find((t) => t.childAgentId === 'agent-252');
  assert.equal(a252.taskId, 'agent-task-2');
  assert.equal(a252.agentId, 'main');
  assert.equal(a252.description, '二次收敛');
  assert.equal(a252.status, 'ended');
  assert.equal(a252.outcome, 'completed');
  assert.equal(a252.thinking, 'xhigh');
  assert.equal(a252.resultSummary, '最终结果');

  const liveRunning = decodeTaskState({
    task_id: 'agent-task-live',
    kind: 'subagent',
    status: 'running',
    phase: 'working',
    child_agent_id: 'agent-252',
    agent_id: 'main'
  }, 'sess-sub', 'main');
  const merged = mergeSessionTaskLists([liveRunning], mergeSessionTaskLists(legacyTasks, extractSubagentTasksFromTurns('sess-sub', page.turns)));
  const merged252 = merged.find((t) => t.childAgentId === 'agent-252');
  assert.equal(merged252.status, 'running');
  assert.equal(merged252.description, '二次收敛');
  assert.equal(merged252.model, 'magpie/auto/gemini-4-neon');
});


test('device mutations add JSON to empty POST, PUT and PATCH and accept missing data in a successful envelope', async () => {
  const client = new RcpClient(new InMemoryAuthCredentialProvider());
  const url = `${localOrigin}/api/v1/sessions/s`;
  const ctx = { mode: 'live_local', region };
  const calls = [];
  respond = request => {
    calls.push([request.method, request.body, request.headers['content-type']]);
    return response(200, { code: 0, request_id: 'empty-success' });
  };
  for (const method of ['POST', 'PUT', 'PATCH', 'DELETE', 'GET']) {
    assert.deepEqual(await client.requestDeviceEnvelope(method, url, ctx), { data: null, requestId: 'empty-success' });
  }
  await client.requestDeviceEnvelope('POST', url, ctx, '{"keep":true}');
  await client.requestRelayRaw('POST', `${localOrigin}/auth/logout`, ctx);
  assert.deepEqual(calls, [
    ['POST', '{}', 'application/json'], ['PUT', '{}', 'application/json'], ['PATCH', '{}', 'application/json'],
    ['DELETE', undefined, undefined], ['GET', undefined, undefined], ['POST', '{"keep":true}', 'application/json'],
    ['POST', undefined, undefined]
  ]);
});

test('closing a side-chat agent uses an empty JSON POST and handles already closed or non-closable results', async t => {
  const source = await connectLocal(t);
  const cases = [
    [200, { code: 0, data: { closed: true } }, true], [200, { code: 0, data: { closed: false } }, false],
    [200, { code: 0 }, true], [200, { code: 40401 }, true], [404, undefined, true],
    [200, { code: 40939 }, false], [409, { code: 40939 }, false]
  ];
  const base = `${localOrigin}/api/v1/hosts/h/proxy/api/v1/sessions/s%2F1`;
  getWorkspaceFocusStore().selectSession('ws', 'Workspace', 's/1', 'Session', 'h');
  for (const [index, [status, envelope, expected]] of cases.entries()) {
    const agentId = `a/${index}`;
    respond = request => {
      if (request.url === `${base}:btw`) {
        assert.deepEqual([request.method, request.body], ['POST', '{}']);
        return response(200, { code: 0, data: { agent_id: agentId } });
      }
      assert.deepEqual([request.method, request.url, request.body], ['POST',
        `${base}/agents/a%2F${index}:close`, '{}']);
      return response(status, envelope);
    };
    assert.equal((await source.startSideChatBtw('s/1', 'h')).agentId, agentId);
    assert.equal(await source.closeAgent('s/1', agentId, 'h'), expected);
  }
  respond = () => response(401, { code: 40101 });
  await assert.rejects(source.closeAgent('s/1', 'a/1', 'h'), { bizCode: 40101 });
  for (const data of [undefined, null, {}, { agent_id: '  ' }, { agent_id: 5 }]) {
    respond = () => response(200, { code: 0, request_id: 'missing-agent', data });
    await assert.rejects(source.startSideChatBtw('s/1', 'h'), { bizCode: RemoteErrorCode.INVALID_RESPONSE, requestId: 'missing-agent' });
  }
});

test('meta reads active features, experimental flags and opt-in capabilities while preserving legacy negotiation', async t => {
  const source = await connectLocal(t);
  respond = () => response(200, { code: 0, data: {
    server_version: '2.8.0', kimi_agent_protocol_version: '2.1.0',
    experimental_flags: { notify_user: true, prompt_prediction: true, tower: false, wait_for: true },
    capabilities: { agent_close: true, session_continue: true, feedback: true },
    features: [{ name: 'btw', state: 'Active' }, { name: 'disabled', state: 'Disabled' }, { name: 'wait_for', state: 'Active' }]
  } });
  const meta = await source.refreshMeta();
  assert.equal(meta.protocolMajorVersion, 2);
  assert.deepEqual(meta.activeFeatures, ['btw', 'wait_for']);
  assert.deepEqual([meta.experimentalNotifyUser, meta.experimentalPromptPrediction, meta.experimentalTower, meta.experimentalWaitFor],
    [true, true, false, true]);
  const caps = source.getCapabilities();
  assert.deepEqual([caps.protocolMajorVersion, caps.agentClose, caps.sessionContinue, caps.feedback], [2, true, true, true]);
  assert.equal(caps.sideChatBtw, 'available');
  assert.equal(isProtocolMajorNewer('2.1.0'), true);
  assert.equal(isProtocolMajorNewer('2.1.0', 2), false);
  assert.equal(isProtocolMajorNewer('future'), false);
  assert.equal(parseProtocolMajorVersion(' v3.0.0-beta.1 '), 3);
  respond = () => response(200, { code: 0, data: { server_version: '2.4.1' } });
  assert.equal((await source.refreshMeta()).kimiAgentProtocolVersion, '1.0.0');
  assert.equal(caps.protocolTier, 'legacy_2_4');
  assert.deepEqual([caps.agentClose, caps.sessionContinue, caps.feedback], [false, false, false]);
});

test('global config reads and encodes 2.8 preferences without overwriting experimental flags or the secondary model pool', async t => {
  const pool = { keep: 'Keep model', 'vendor/other': 'Another model' };
  const raw = {
    experimental: { notify_user: true, prompt_prediction: false, tower: true, tool_select: true },
    thinking: { enabled: true, effort: 'xhigh' }, default_plan_mode: true, auto_session_title: false,
    secondary_model: { default_model: 'keep', models: pool }, disable_feedback_survey: true
  };
  const config = decodeGlobalConfigSnapshot(raw);
  assert.deepEqual([config.experimentalNotifyUser, config.experimentalPromptPrediction, config.experimentalTower,
    config.experimentalToolSelect, config.thinkingEnabled, config.thinkingEffort, config.defaultPlanMode,
    config.autoSessionTitle, config.secondaryDefaultModel, config.telemetry, config.disableFeedbackSurvey],
    [true, false, true, true, true, 'xhigh', true, false, 'keep', true, true]);
  assert.deepEqual(JSON.parse(config.secondaryModelsRawJson), pool);
  const patch = { experimentalPromptPrediction: true, thinkingEffort: 'ultra', defaultPlanMode: false,
    autoSessionTitle: true, secondaryDefaultModel: 'vendor/other', secondaryModelsRawJson: '{"keep":"stale"}',
    telemetry: false, disableFeedbackSurvey: false };
  assert.deepEqual(JSON.parse(encodeGlobalConfigPatch(patch, config.secondaryModelsRawJson, false)), {
    experimental: { prompt_prediction: true }, thinking: { enabled: true, effort: 'ultra' }, default_plan_mode: false,
    auto_session_title: true, secondary_model: { default_model: 'vendor/other' },
    telemetry: false, disable_feedback_survey: false
  });
  assert.deepEqual(JSON.parse(encodeGlobalConfigPatch({ experimentalNotifyUser: false, thinkingEffort: 'on' })),
    { experimental: { notify_user: false }, thinking: { enabled: true } });
  for (const input of [{ thinkingEffort: 'off', thinkingEnabled: true }, { thinkingEnabled: false, thinkingEffort: 'high' }]) {
    assert.deepEqual(JSON.parse(encodeGlobalConfigPatch(input)), { thinking: { enabled: false } });
  }
  assert.deepEqual(JSON.parse(encodeGlobalConfigPatch({ thinkingEffort: '', thinkingEnabled: true })),
    { thinking: { enabled: true } });
  const source = await connectLocal(t);
  const calls = [];
  respond = request => {
    calls.push([request.method, request.url, request.body === undefined ? undefined : JSON.parse(request.body)]);
    return response(200, { code: 0, data: raw });
  };
  const readback = await source.updateConfig({ secondaryDefaultModel: 'vendor/other', secondaryModelsRawJson: '{"keep":"stale"}' }, 'ssh');
  const url = `${localOrigin}/api/v1/hosts/ssh/proxy/api/v1/config`;
  assert.deepEqual(calls, [['GET', url, undefined], ['POST', url, { secondary_model: { default_model: 'vendor/other' } }],
    ['GET', url, undefined]]);
  assert.equal(readback.secondaryDefaultModel, 'keep');
  for (const rejected of [{ secondaryDefaultModel: '' },
    { secondaryDefaultModel: 'new', secondaryModel: { models: { new: 'Stale cached choice' } } },
    { secondaryModelsRawJson: 'null' }]) {
    calls.length = 0;
    await assert.rejects(source.updateConfig(rejected, 'ssh'), { bizCode: RemoteErrorCode.VALIDATION_FAILED });
    assert.deepEqual(calls, [['GET', url, undefined]]);
  }
  const mock = new MockRemoteDataSource();
  const before = await mock.getConfig();
  const mockPool = before.secondaryModelsRawJson;
  const selected = Object.keys(JSON.parse(mockPool)).at(-1);
  const merged = await mock.updateConfig({ experimentalPromptPrediction: false, secondaryDefaultModel: selected, thinkingEnabled: false });
  assert.equal(merged.experimentalNotifyUser, true);
  assert.equal(merged.experimentalPromptPrediction, false);
  assert.equal(merged.thinkingEnabled, false);
  assert.equal(merged.secondaryDefaultModel, selected);
  assert.deepEqual(JSON.parse(merged.secondaryModelsRawJson), JSON.parse(mockPool));
});

test('prompt prediction encodes the wire body and degrades when the old host has no route', async t => {
  const source = await connectReadyLocal(t, 's/1');
  const url = `${localOrigin}/api/v1/sessions/s%2F1`;
  const calls = [];
  respond = request => {
    calls.push([request.method, request.url, JSON.parse(request.body)]);
    return response(200, { code: 0, data: request.url.endsWith(':predict-prompt') ? { prediction: '继续验证' } : { cancelled: true } });
  };
  const predict = { predictionId: 'p1', expectedTurnId: 17 };
  const cancel = { predictionId: 'p1', reason: 'user_input' };
  assert.deepEqual(await source.predictPrompt('s/1', predict, ''), { prediction: '继续验证' });
  assert.equal(await source.cancelPromptPrediction('s/1', cancel, ''), true);
  assert.equal(await source.cancelPromptPrediction('s/1', { predictionId: 'p2' }, ''), true);
  assert.deepEqual(calls, [
    ['POST', `${url}:predict-prompt`, { prediction_id: 'p1', expected_turn_id: 17 }],
    ['POST', `${url}:cancel-prompt-prediction`, { prediction_id: 'p1', reason: 'user_input' }],
    ['POST', `${url}:cancel-prompt-prediction`, { prediction_id: 'p2' }]
  ]);
  respond = () => response(200, { code: 0, data: { prediction: null } });
  assert.deepEqual(await source.predictPrompt('s/1', predict, ''), { prediction: '' });
  for (const status of [404, 405]) {
    respond = () => response(status);
    assert.deepEqual(await source.predictPrompt('s/1', predict, ''), { prediction: '' });
    assert.equal(await source.cancelPromptPrediction('s/1', cancel, ''), false);
  }
  const mock = new MockRemoteDataSource();
  assert.match((await mock.predictPrompt('s/1', predict)).prediction, /验证/);
  assert.equal(await mock.cancelPromptPrediction('other', cancel), false);
  assert.equal(await mock.cancelPromptPrediction('s/1', cancel), true);
});

test('context inspection parses role groups, tool definitions, pagination and details and marks legacy hosts', async t => {
  const source = await connectLocal(t);
  const summary = { session_id: 's/1', agent_id: 'a/1', tokens: { used: 570, max: 3000 },
    groups: [{ role: 'assistant', count: 4, tokens: 570 }] };
  const item = { id: 'i/1', role: 'assistant', segment: 'reasoning', name: 'Analysis', sequence: 7,
    preview: '结果', tokens: 15, has_media: true };
  const calls = [];
  respond = request => {
    calls.push([request.method, request.url]);
    const pathname = new URL(request.url).pathname;
    const data = pathname.endsWith('/summary') ? summary : pathname.endsWith('/items') ? {
      summary, tools: [{ id: 'tool', role: 'tool', name: 'Read', tokens: 5 }], items: [item],
      offset: 0, limit: 1, total: 4, has_more: true
    } : { item, parts: [{ kind: 'text', text: '结果' }, { kind: 'definition', name: 'Read', data: { mode: 'text' } }],
      raw: { role: 'assistant', content: ['结果'] } };
    return response(200, { code: 0, data });
  };
  assert.deepEqual(await source.getContextSummary('s/1', 'a/1', 'ssh'),
    { sessionId: 's/1', agentId: 'a/1', tokens: summary.tokens, groups: summary.groups });
  const page = await source.listContextItems('s/1', { agentId: 'a/1', role: 'assistant', offset: 0, limit: 1 }, 'ssh');
  assert.deepEqual([page.items[0].hasMedia, page.items[0].sequence, page.tools[0].name, page.total, page.hasMore],
    [true, 7, 'Read', 4, true]);
  const detail = await source.getContextItemDetail('s/1', 'i/1', 'a/1', 'ssh');
  assert.equal(detail.item.id, 'i/1');
  assert.equal(detail.parts[0].text, '结果');
  assert.deepEqual(JSON.parse(detail.parts[1].dataRawJson), { mode: 'text' });
  assert.deepEqual(JSON.parse(detail.rawJson), { role: 'assistant', content: ['结果'] });
  const base = `${localOrigin}/api/v1/hosts/ssh/proxy/api/v1/sessions/s%2F1/context`;
  assert.deepEqual(calls, [['GET', `${base}/summary?agent_id=a%2F1`],
    ['GET', `${base}/items?agent_id=a%2F1&role=assistant&offset=0&limit=1`],
    ['GET', `${base}/items/i%2F1?agent_id=a%2F1`]]);
  for (const status of [404, 405]) {
    respond = () => response(status);
    await assert.rejects(source.getContextSummary('s/1'), { bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
  }
  respond = () => response(404, { code: 40401 });
  await assert.rejects(source.getContextSummary('missing'), { bizCode: 40401 });
  const mock = new MockRemoteDataSource();
  const mockPage = await mock.listContextItems('s1', { offset: 1, limit: 1 });
  assert.deepEqual([mockPage.items[0].role, mockPage.tools.length, mockPage.hasMore], ['user', 2, true]);
  assert.equal((await mock.getContextItemDetail('s1', mockPage.tools[0].id)).parts[0].kind, 'definition');
  const btw = await mock.startSideChatBtw('sess-demo-harmony-shell');
  assert.equal(await mock.closeAgent('sess-demo-harmony-shell', btw.agentId), true);
  assert.equal(await mock.closeAgent('sess-demo-harmony-shell', btw.agentId), true);
});

test('MCP edits use PUT with a path-owned name and optional cwd, grep and SSH copy preserve their contracts', async t => {
  const source = await connectLocal(t);
  const calls = [];
  respond = request => {
    calls.push([request.method, request.url, request.body === undefined ? undefined : JSON.parse(request.body)]);
    const path = new URL(request.url).pathname;
    const data = path.endsWith('fs:grep') ? { files: [], files_scanned: 7, truncated: false, elapsed_ms: 14 }
      : path.endsWith('hosts:copy-providers') ? { providers: ['kimi', 'custom'] }
      : [{ name: 'runner/test', config: { transport: 'stdio', command: 'runner' } }];
    return response(200, { code: 0, data });
  };
  const mcp = await source.updateMcpServer('runner/test', { name: 'ignored', config: { transport: 'stdio', command: 'runner' } },
    '/repo folder', 'ssh');
  assert.equal(mcp[0].config.command, 'runner');
  assert.equal((await source.grepSessionFiles('s/1', { pattern: 'import', regex: false, caseSensitive: true })).filesScanned, 7);
  assert.deepEqual(await source.copyProvidersToSshHost('build-host'), ['kimi', 'custom']);
  assert.deepEqual(calls, [
    ['PUT', `${localOrigin}/api/v1/hosts/ssh/proxy/api/v1/mcp/servers/runner%2Ftest?cwd=%2Frepo%20folder`,
      { transport: 'stdio', command: 'runner' }],
    ['POST', `${localOrigin}/api/v1/sessions/s%2F1/fs:grep`, { pattern: 'import', regex: false, case_sensitive: true }],
    ['POST', `${localOrigin}/api/v1/hosts:copy-providers`, { id: 'build-host' }]
  ]);
});

test('concurrent default model writes recheck the same host and preserve desktop edits after GET', async t => {
  const source = await connectLocal(t);
  const events = [];
  let startFirstGet;
  let releaseFirstGet;
  const firstGetStarted = new Promise(resolve => { startFirstGet = resolve; });
  const firstGetGate = new Promise(resolve => { releaseFirstGet = resolve; });
  const models = { 'pool-a': { description: 'A' }, 'pool-b': 'B', 'pool-c': 'C' };
  let defaultModel = 'pool-a';
  respond = async request => {
    const body = request.body === undefined ? undefined : JSON.parse(request.body);
    events.push([request.method, body]);
    if (request.method === 'GET') {
      if (events.length === 1) {
        startFirstGet();
        await firstGetGate;
      }
    } else {
      models['pool-a'] = { description: 'Desktop changed A after GET' };
      assert.deepEqual(Object.keys(body.secondary_model), ['defaultModel']);
      defaultModel = body.secondary_model.defaultModel;
      return response(200, { code: 0, data: { secondary_model: { defaultModel: 'stale' } } });
    }
    return response(200, { code: 0, data: { secondary_model: { defaultModel, models } } });
  };
  const first = source.updateConfig({ secondaryDefaultModel: 'pool-b' });
  const second = source.updateConfig({ secondaryDefaultModel: 'pool-c' });
  await firstGetStarted;
  assert.deepEqual(events, [['GET', undefined]]);
  releaseFirstGet();
  const [firstResult, secondResult] = await Promise.all([first, second]);
  assert.deepEqual(events, [['GET', undefined], ['POST', { secondary_model: { defaultModel: 'pool-b' } }], ['GET', undefined],
    ['GET', undefined], ['POST', { secondary_model: { defaultModel: 'pool-c' } }], ['GET', undefined]]);
  assert.equal(firstResult.secondaryDefaultModel, 'pool-b');
  assert.equal(secondResult.secondaryDefaultModel, 'pool-c');
  assert.deepEqual(JSON.parse(secondResult.secondaryModelsRawJson), models);
  assert.equal(models['pool-a'].description, 'Desktop changed A after GET');
});

test('queued updateConfig rejects after switching devices and syncs experimentalPromptPrediction without unrelated clobber', async (t) => {
  const source = new LiveRemoteDataSource();
  const previousCredentials = source.getCredentialProvider();
  t.after(() => {
    source.dispose();
    source.setCredentialProvider(previousCredentials);
  });
  source.setCredentialProvider({
    getRelayAccountId: () => 'acct-a',
    getRelayCookie: () => 'code-rc-session=token-a'
  });
  source.configureMode('live_relay', region);
  const postedUrls = [];
  let releaseFirstPost = () => {};
  const firstPostGate = new Promise((resolve) => { releaseFirstPost = resolve; });
  respond = async (request) => {
    const path = new URL(request.url).pathname;
    if (path.endsWith('/meta')) {
      return response(200, {
        code: 0,
        data: { server_version: '2.8.0', capabilities: { websocket: false }, experimental_flags: { prompt_prediction: false } }
      });
    }
    if (path.endsWith('/config') && request.method === 'POST') {
      postedUrls.push(path);
      const body = JSON.parse(request.body);
      if (postedUrls.length === 1) {
        await firstPostGate;
      }
      if (body.experimental !== undefined) {
        return response(200, { code: 0, data: { experimental: { prompt_prediction: body.experimental.prompt_prediction === true } } });
      }
      return response(200, { code: 0, data: { telemetry: { enabled: false } } });
    }
    return response(200, { code: 0, data: {} });
  };
  await source.selectTarget('device-a', '');
  assert.equal(source.getCapabilities().experimentalPromptPrediction, false);

  const first = source.updateConfig({ experimentalPromptPrediction: true }, '');
  const queued = source.updateConfig({ telemetryEnabled: false }, '');
  await new Promise((resolve) => setTimeout(resolve, 10));
  await source.selectTarget('device-b', '');
  releaseFirstPost();
  await assert.rejects(first, { message: /已切换/ });
  await assert.rejects(queued, { bizCode: RemoteErrorCode.TARGET_SELECTION_SUPERSEDED });
  assert.deepEqual(postedUrls, ['/devices/device-a/api/v1/config']);
  assert.equal(source.getCapabilities().experimentalPromptPrediction, false);

  await source.updateConfig({ experimentalPromptPrediction: true }, '');
  assert.equal(source.getCapabilities().experimentalPromptPrediction, true);
  await source.updateConfig({ telemetryEnabled: false }, '');
  assert.equal(source.getCapabilities().experimentalPromptPrediction, true);
});

test('startSideChatBtw binds closeAgent to original device and blocks cross-account close', async (t) => {
  const source = new LiveRemoteDataSource();
  const previousCredentials = source.getCredentialProvider();
  let activeAccount = 'acct-a';
  t.after(() => {
    source.dispose();
    source.setCredentialProvider(previousCredentials);
  });
  source.setCredentialProvider({
    getRelayAccountId: () => activeAccount,
    getRelayCookie: () => 'code-rc-session=token'
  });
  source.configureMode('live_relay', region);
  const calls = [];
  respond = (request) => {
    const path = new URL(request.url).pathname;
    calls.push([request.method, path]);
    if (path.endsWith('/meta')) {
      return response(200, { code: 0, data: { server_version: '2.8.0', capabilities: { websocket: false } } });
    }
    if (path.endsWith(':btw')) {
      return response(200, { code: 0, data: { agent_id: 'btw-a' } });
    }
    if (path.endsWith(':close')) {
      return response(200, { code: 0, data: { closed: true } });
    }
    return response(200, { code: 0, data: {} });
  };

  await source.selectTarget('device-a', '');
  getWorkspaceFocusStore().selectSession('ws', 'Workspace', 'sess-1', 'Session 1', '');
  const first = await source.startSideChatBtw('sess-1', '');
  assert.equal(first.agentId, 'btw-a');
  await source.selectTarget('device-b', '');
  assert.equal(await source.closeAgent('sess-1', 'btw-a', ''), true);
  assert.equal(calls.some(([, path]) => path === '/devices/device-a/api/v1/sessions/sess-1/agents/btw-a:close'), true);
  assert.equal(calls.some(([, path]) => path === '/devices/device-b/api/v1/sessions/sess-1/agents/btw-a:close'), false);

  getWorkspaceFocusStore().selectSession('ws', 'Workspace', 'sess-2', 'Session 2', '');
  const second = await source.startSideChatBtw('sess-2', '');
  activeAccount = 'acct-b';
  assert.equal(await source.closeAgent('sess-2', second.agentId, ''), false);
  assert.equal(calls.some(([, path]) => path.endsWith('/sessions/sess-2/agents/btw-a:close')), false);
  activeAccount = 'acct-a';
  await source.selectTarget('device-b', '');
  assert.equal(await source.closeAgent('sess-2', second.agentId, ''), true);
  assert.equal(calls.filter(([, path]) => path === '/devices/device-b/api/v1/sessions/sess-2/agents/btw-a:close').length, 1);
});

test('side-chat creation with a delayed host lookup never writes after the focused session changes', async t => {
  const source = await connectLocal(t);
  const focus = getWorkspaceFocusStore();
  let started;
  let release;
  const lookupStarted = new Promise(resolve => { started = resolve; });
  const lookupGate = new Promise(resolve => { release = resolve; });
  const calls = [];
  respond = async request => {
    calls.push([request.method, request.url]);
    started();
    await lookupGate;
    return response(200, { code: 0, data: { id: 'unfocused', host_id: 'ssh' } });
  };
  const result = assert.rejects(source.startSideChatBtw('unfocused', 'ssh'), {
    bizCode: RemoteErrorCode.TARGET_SELECTION_SUPERSEDED
  });
  await lookupStarted;
  focus.selectSession('ws', 'Workspace', 'different', 'Different session', '');
  release();
  await result;
  assert.deepEqual(calls, [['GET', `${localOrigin}/api/v1/hosts/ssh/proxy/api/v1/sessions/unfocused`]]);
});

test('late side-chat creation closes on the original SSH route and retries after reconnecting that target', async t => {
  const source = new LiveRemoteDataSource();
  t.after(() => source.dispose());
  source.setCredentialProvider({ getRelayAccountId: () => 'acct-a', getRelayCookie: () => 'test-session' });
  source.configureMode('live_relay', region);
  const focus = getWorkspaceFocusStore();
  focus.isDemoMode = false;
  focus.clearRemoteFocus();
  let started;
  let release;
  const createStarted = new Promise(resolve => { started = resolve; });
  const createGate = new Promise(resolve => { release = resolve; });
  const writes = [];
  let closeAttempts = 0;
  respond = async request => {
    const path = new URL(request.url).pathname;
    if (path.endsWith('/meta')) {
      return response(200, { code: 0, data: { server_version: '2.8.0', capabilities: { websocket: false } } });
    }
    writes.push([request.method, path, request.body]);
    if (path.endsWith(':btw')) {
      started();
      await createGate;
      return response(200, { code: 0, data: { agent_id: 'btw/a' } });
    }
    closeAttempts += 1;
    return closeAttempts === 1
      ? response(404, { code: RemoteErrorCode.HOST_NOT_FOUND })
      : response(200, { code: 0, data: { closed: true } });
  };
  await source.selectTarget('device-a', 'ssh/a');
  focus.selectSession('ws', 'Workspace', 'shared', 'First session', 'ssh/a');
  const result = assert.rejects(source.startSideChatBtw('shared', 'ssh/a'), {
    bizCode: RemoteErrorCode.TARGET_SELECTION_SUPERSEDED
  });
  await createStarted;
  await source.selectTarget('device-b', '');
  focus.selectSession('ws', 'Workspace', 'shared', 'New device session', '');
  release();
  await result;
  assert.equal(source.getConnectionHealth(), ConnectionHealthState.ONLINE);
  const base = '/devices/device-a/api/v1/hosts/ssh%2Fa/proxy/api/v1/sessions/shared';
  const close = ['POST', `${base}/agents/btw%2Fa:close`, '{}'];
  assert.deepEqual(writes, [['POST', `${base}:btw`, '{}'], close]);
  await source.selectTarget('device-a', 'ssh/a');
  assert.equal(await source.closeAgent('shared', 'btw/a', 'ssh/a'), true);
  assert.deepEqual(writes, [['POST', `${base}:btw`, '{}'], close, close]);
});

test('side-chat history drops content through the latest fork boundary while raw history keeps its provenance', async t => {
  const source = await connectLocal(t);
  const focus = getWorkspaceFocusStore();
  focus.selectSession('ws', 'Workspace', 'side', 'Session', '');
  const fork = { type: 'system', item_id: 'fork', kind: 'fork_boundary', source: 'btw',
    forked_from: { agent_id: 'original' }, fork_source: 'fork', forked_from_agent_id: 'old' };
  const compaction = { type: 'system', item_id: 'compact', kind: 'compaction', trigger: 'manual', summary: 'Compressed' };
  const turns = [{ turn_id: 't0', items: [fork] }, { turn_id: 't1', items: [
    { ...compaction, item_id: 'parent-compact' }, { ...fork, item_id: 'fork2' }, compaction
  ] }];
  respond = request => {
    assert.equal(request.url, `${localOrigin}/api/v1/sessions/side/agents/btw/turns`);
    return response(200, { code: 0, data: { turns, has_more: true } });
  };
  const full = await source.listAgentTurns('side', 'btw', undefined, undefined, '');
  const visible = filterSideChatVisibleTurns(full.turns);
  assert.equal(full.hasMore, true);
  assert.deepEqual(visible.map(turn => turn.items.map(item => item.itemId)), [['compact']]);
  assert.deepEqual(full.turns.map(turn => turn.items.map(item => item.itemId)),
    [['fork'], ['parent-compact', 'fork2', 'compact']]);
  assert.deepEqual([full.turns[0].items[0].forkSource, full.turns[0].items[0].forkedFromAgentId], ['btw', 'original']);
  assert.equal(visible[0].items[0].systemKind, 'compaction');
  for (const [fields, id] of [[{ source: 'fork', forkedFrom: { agentId: 'camel' } }, 'camel'],
    [{ forkSource: 'fork', forkedFromAgentId: 'legacy' }, 'legacy']]) {
    const item = decodeTurnItemState({ type: 'system', kind: 'fork_boundary', ...fields });
    assert.deepEqual([item.forkSource, item.forkedFromAgentId], ['fork', id]);
  }
});

test('Live ThinkingSpec uses model capabilities and keeps precise session and config effort readback', async t => {
  const source = await connectLocal(t);
  const models = [
    { model: 'forced', capabilities: ['always_thinking'], support_efforts: ['off', 'medium', 'xhigh', 'max'], default_effort: 'xhigh' },
    { model: 'forced-toggle', capabilities: ['always_thinking'] },
    { model: 'adaptive', adaptiveThinking: true, support_efforts: ['low', 'medium', 'high', 'xhigh', 'max'] },
    { model: 'toggle', capabilities: ['thinking'], adaptive_thinking: false },
    { model: 'unsupported', adaptiveThinking: 'true', support_efforts: ['high'] }
  ];
  respond = request => {
    assert.equal(request.url, `${localOrigin}/api/v1/hosts/ssh/proxy/api/v1/models`);
    return response(200, { code: 0, data: { items: models } });
  };
  for (const [model, efforts, defaultEffort, canDisable] of [
    ['forced', ['medium', 'xhigh', 'max'], 'xhigh', false], ['forced-toggle', ['on'], 'on', false],
    ['adaptive', ['off', 'low', 'medium', 'high', 'xhigh', 'max'], 'high', true],
    ['toggle', ['off', 'on'], 'on', true], ['unsupported', ['off'], 'off', false]
  ]) {
    assert.deepEqual(await source.getThinkingSpec(model, 'ssh'), { efforts, defaultEffort, canDisable });
  }
  const calls = [];
  respond = request => {
    calls.push(request.url);
    return response(200, { code: 0, data: { default_model: 'new-sessions', thinking: { enabled: true, effort: 'max' } } });
  };
  const existing = await source.getAgentRuntimeSnapshot('existing', 'main', '');
  assert.deepEqual([existing.model, existing.thinking], ['', '']);
  assert.deepEqual(calls, []);
  let actualEffort = 'medium';
  respond = request => {
    calls.push([request.method, request.body ? JSON.parse(request.body) : undefined]);
    const effort = request.method === 'GET' ? actualEffort : undefined;
    return response(200, { code: 0, data: { thinking: { enabled: true, effort } } });
  };
  assert.equal((await source.updateConfig({ thinkingEffort: 'medium' }, '')).thinkingEffort, 'medium');
  actualEffort = undefined;
  assert.equal((await source.updateConfig({ thinkingEffort: 'xhigh' }, '')).thinkingEffort, 'on');
  assert.deepEqual(calls, [['POST', { thinking: { enabled: true, effort: 'medium' } }], ['GET', undefined],
    ['POST', { thinking: { enabled: true, effort: 'xhigh' } }], ['GET', undefined]]);
  assert.equal(decodeGlobalConfigSnapshot({ thinking: { enabled: false, effort: 'medium' } }).thinkingEffort, 'off');
});

test('raw tool displays normalize identically for historical items and websocket patches', () => {
  const fixtures = [
    [{ kind: 'command', command: 'ls' }, 'shell'],
    [{ kind: 'file_io', operation: 'read', path: '/r', content: 'output' }, 'fileop'],
    [{ kind: 'file_io', operation: 'write', path: '/w', content: '' }, 'file'],
    [{ kind: 'file_io', operation: 'edit', path: '/e', before: '', after: 'new' }, 'diff'],
    [{ kind: 'file_io', operation: 'edit', path: '/e' }, 'fileop'],
    [{ kind: 'file_io', operation: 'grep', path: '/g' }, 'fileop'],
    [{ kind: 'search', query: 'test' }, 'search'],
    [{ kind: 'url_fetch', url: 'https://example.com' }, 'url'],
    [{ kind: 'agent_call', agent_name: 'worker', prompt: 'review' }, 'invocation'],
    [{ kind: 'skill_call', skill_name: 'check' }, 'invocation'],
    [{ kind: 'todo_list', items: [{ title: 'Check', status: 'pending' }] }, 'todo'],
    [{ kind: 'generic' }, 'generic'], [{ kind: 'future_kind', action: 'approve' }, 'future_kind']
  ];
  for (const [display, expected] of fixtures) {
    const item = decodeTurnItemState({ type: 'tool_call', display, interaction_id: 'i' });
    const patch = decodeWsServerFrame(JSON.stringify({ type: 'item.updated', session_id: 's', turn_id: 't', item_id: 'i', set: { display } }));
    assert.equal(item.displayKind, expected);
    assert.equal(patch.set.displayKind, expected);
    assert.deepEqual(JSON.parse(item.displayRawJson), display);
    assert.equal(patch.set.displayRawJson, item.displayRawJson);
    const historyPayload = extractSmartUiFromTurnItem(item, 's');
    const livePayload = extractSmartUiFromToolDisplay(patch.set.displayKind, patch.set.displayRawJson, 's', 'i');
    assert.deepEqual(livePayload, historyPayload);
    assert.equal(historyPayload?.kind, expected === 'future_kind' ? 'unknown_display' : undefined);
  }
  const legacy = decodeLegacyTranscriptPage({ items: [{ kind: 'turn', turnId: 1, steps: [{ frames: [
    { kind: 'tool', toolCallId: 'legacy', display: fixtures[0][0] }
  ] }] }] });
  assert.equal(legacy.turns[0].items.find(item => item.itemId === 'legacy')?.displayKind, 'shell');
  assert.equal(decodeInteractionState({ kind: 'future_kind', interaction_id: 'i', status: 'pending' }).isSupported, false);
});

test('decodeInteractionState rejects missing approval and question payloads as unsupported with raw payload preserved', () => {
  const missingApproval = decodeInteractionState({
    interaction_id: 'int-no-req',
    session_id: 'sess-1',
    kind: 'approval',
    status: 'pending'
  });
  assert.ok(missingApproval);
  assert.equal(missingApproval.isSupported, false);
  assert.equal(missingApproval.rawKind, 'approval');
  assert.match(missingApproval.rawPayloadJson, /int-no-req/);

  const emptyQuestion = decodeInteractionState({
    interaction_id: 'int-empty-q',
    session_id: 'sess-1',
    kind: 'question',
    status: 'pending',
    request: { questions: [] }
  });
  assert.ok(emptyQuestion);
  assert.equal(emptyQuestion.isSupported, false);
  assert.equal(emptyQuestion.rawKind, 'question');
  assert.match(emptyQuestion.rawPayloadJson, /int-empty-q/);
});

test('side-chat close retains original routes beyond 64 handles and skips unknown or ambiguous targets', async (t) => {
  const source = new LiveRemoteDataSource();
  const previousCredentials = source.getCredentialProvider();
  t.after(() => {
    source.dispose();
    source.setCredentialProvider(previousCredentials);
  });
  source.setCredentialProvider({
    getRelayAccountId: () => 'acct-a',
    getRelayCookie: () => 'code-rc-session=token'
  });
  source.configureMode('live_relay', region);
  let seq = 0;
  const closePaths = [];
  respond = (request) => {
    const path = new URL(request.url).pathname;
    if (path.endsWith('/meta')) {
      return response(200, { code: 0, data: { server_version: '2.8.0', capabilities: { websocket: false } } });
    }
    if (path.endsWith(':btw')) {
      seq += 1;
      return response(200, { code: 0, data: { agent_id: path.includes('collision') ? 'duplicate' : `btw-${seq}` } });
    }
    if (path.endsWith(':close')) {
      closePaths.push(path);
      return response(200, { code: 0, data: { closed: true } });
    }
    return response(200, { code: 0, data: {} });
  };
  await source.selectTarget('device-a', '');
  const focus = getWorkspaceFocusStore();
  for (let i = 0; i < 65; i += 1) {
    focus.selectSession('ws', 'Workspace', `sess-${i}`, 'Session', '');
    await source.startSideChatBtw(`sess-${i}`, '');
  }
  focus.selectSession('ws', 'Workspace', 'collision', 'Same session ID', '');
  await source.startSideChatBtw('collision', '');
  await source.selectTarget('device-b', '');
  focus.selectSession('ws', 'Workspace', 'collision', 'Same session ID', '');
  await source.startSideChatBtw('collision', '');
  assert.equal(await source.closeAgent('collision', 'duplicate', ''), false);
  assert.equal(await source.closeAgent('unknown', 'btw-1', ''), false);
  assert.equal(await source.closeAgent('sess-0', 'btw-1', 'wrong-host'), false);
  assert.equal(await source.closeAgent('sess-0', 'btw-1'), true);
  assert.equal(await source.closeAgent('sess-1', 'btw-2', ''), true);
  assert.deepEqual(closePaths, ['/devices/device-a/api/v1/sessions/sess-0/agents/btw-1:close',
    '/devices/device-a/api/v1/sessions/sess-1/agents/btw-2:close']);
});

test('MockRemoteDataSource preserves workspace image attachments without undefined label and returns PNG bytes', async () => {
  const mock = new MockRemoteDataSource();
  await mock.submitPrompt('sess-demo-harmony-shell', {
    content: [
      { type: 'text', text: '@assets/kimi-harmony-preview.png' },
      { type: 'file', path: 'assets/kimi-harmony-preview.png' }
    ]
  });
  const turns = await mock.listAgentTurns('sess-demo-harmony-shell', 'main');
  const lastUser = turns.turns.flatMap((turn) => turn.items).filter((item) => item.type === 'user_message').pop();
  assert.ok(lastUser);
  assert.equal(lastUser.text.includes('undefined'), false);
  assert.equal(lastUser.attachments.length, 1);
  assert.equal(lastUser.attachments[0].url, 'assets/kimi-harmony-preview.png');
  const pngBytes = new Uint8Array(await mock.downloadSessionFileBytes('sess-demo-harmony-shell', 'assets/kimi-harmony-preview.png'));
  assert.deepEqual(Array.from(pngBytes.slice(0, 4)), [137, 80, 78, 71]);
});


test('Live task snapshots require a real list and per-host watch acknowledgement, including on reconnection', async (t) => {
  const { source, focus, primary, ssh, peer, wire } = await relayWithSshHosts(t);
  const session = 'ssh-task-session';
  const host = 'ssh/a';
  const owner = { session_id: session, agent_id: 'main' };
  const task = { task_id: 'task', kind: 'shell', status: 'running' };
  const snapshot = () => source.getSessionTasksSnapshot(session, 'main', host);
  const state = async () => {
    const { state: value, listenerConfirmed } = await snapshot();
    return [value, listenerConfirmed];
  };
  focus.selectSession('ws', 'Workspace', session, 'SSH', host);
  await source.subscribeSession(session, ['main'], host);
  assert.deepEqual(await state(), ['syncing', false]);
  ssh.open();
  peer.open();
  await flushCalls();
  for (const socket of [primary, peer]) socket.receive({ ...owner, type: 'task.list', tasks: [] });
  ssh.receive({ ...owner, type: 'task.list' });
  ssh.receive({ ...owner, type: 'task', ...task });
  assert.deepEqual(await state(), ['syncing', false]);
  ssh.receive({ ...owner, type: 'task.list', tasks: [] });
  assert.deepEqual(await state(), ['ready_empty', true]);
  ssh.receive({ ...owner, type: 'task.list', tasks: [task] });
  assert.deepEqual(await state(), ['ready', true]);

  acknowledgeSocketCommand = (command) => command.type === 'task.watch' ? undefined : 0;
  const watching = source.watchTaskOutput(session, 'main', 'task', undefined, undefined, host);
  await flushCalls();
  const originalWatch = ssh.commands.findLast((command) => command.type === 'task.watch');
  assert.deepEqual(await state(), ['syncing', false]);
  const ackRevision = focus.realtimeChannelRevision;
  ssh.receive({ type: 'response', request_id: originalWatch.request_id, code: 0 });
  await watching;
  assert.deepEqual(await state(), ['ready', true]);
  assert.ok(focus.realtimeChannelRevision > ackRevision);

  const text = '中文🙂'.repeat(8000);
  const bytes = Buffer.byteLength(text);
  ssh.receive({ ...owner, type: 'task.output', task_id: 'task', offset: 0, text });
  let [cached] = (await snapshot()).tasks;
  assert.equal(cached.outputOffset, bytes);
  assert.ok(Buffer.byteLength(cached.outputText) <= 32 * 1024);
  assert.ok(text.endsWith(cached.outputText));
  assert.doesNotMatch(cached.outputText, /^[\uDC00-\uDFFF]/);

  ssh.drop();
  assert.deepEqual(await state(), ['disconnected', false]);
  await source.notifyAppForeground();
  const reconnect = wire('device-a', host);
  assert.notEqual(reconnect, ssh);
  reconnect.open();
  await flushCalls();
  reconnect.receive({ ...owner, type: 'task.list', tasks: [] });
  reconnect.receive({ ...owner, type: 'task.list', tasks: [task] });
  assert.deepEqual(await state(), ['syncing', false]);
  const replay = reconnect.commands.findLast((command) => command.type === 'task.watch');
  assert.equal(replay.since_offset, bytes);
  const failedRevision = focus.realtimeChannelRevision;
  reconnect.receive({ type: 'response', request_id: replay.request_id, code: 40406 });
  await flushCalls();
  assert.deepEqual(await state(), ['disconnected', false]);
  assert.ok(focus.realtimeChannelRevision > failedRevision);
  assert.equal(source.getRealtimeChannelReadiness('device-a', '').canWrite, true);

  const retry = source.watchTaskOutput(session, 'main', 'task', 0, undefined, host);
  await flushCalls();
  const retryCommand = reconnect.commands.findLast((command) => command.type === 'task.watch');
  assert.equal(retryCommand.since_offset, bytes);
  reconnect.receive({ type: 'response', request_id: retryCommand.request_id, code: 0 });
  reconnect.receive({ ...owner, type: 'task.output', task_id: 'task', offset: bytes - 4, text: '🙂尾' });
  await retry;
  [cached] = (await snapshot()).tasks;
  assert.equal(cached.outputOffset, bytes + 3);
  assert.ok(cached.outputText.endsWith('中文🙂尾'));
  assert.equal(cached.outputHasGap, false);
  assert.deepEqual(await state(), ['ready', true]);
  assert.equal(primary.commands.some((command) => command.type === 'task.watch'), false);
});

test('Live task snapshots surface old protocol and a host rejection as unsupported without affecting peers', async (t) => {
  const { source, focus, ssh, peer } = await relayWithSshHosts(t);
  ssh.open();
  peer.open();
  await flushCalls();
  focus.selectSession('ws', 'Workspace', 'old-task-session', 'SSH', 'ssh/a');
  ssh.receive({ type: 'server_hello' });
  const hello = ssh.commands.findLast((command) => command.type === 'client_hello');
  ssh.receive({ type: 'ack', id: hello.id, code: 0 });
  await flushCalls();
  assert.deepEqual(await source.getSessionTasksSnapshot('old-task-session', 'main', 'ssh/a'), {
    state: 'unsupported', listenerConfirmed: false, tasks: []
  });
  await assert.rejects(source.watchTaskOutput('old-task-session', 'main', 'task', 0, undefined, 'ssh/a'), {
    bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED, recoverable: false
  });
  assert.equal(ssh.commands.some((command) => command.type === 'task.watch'), false);

  focus.selectSession('ws', 'Workspace', 'peer-task-session', 'Peer', 'ssh-b');
  await source.subscribeSession('peer-task-session', ['main'], 'ssh-b');
  peer.receive({ type: 'task.list', session_id: 'peer-task-session', agent_id: 'main', tasks: [] });
  assert.equal((await source.getSessionTasksSnapshot('peer-task-session', 'main', 'ssh-b')).state, 'ready_empty');
  acknowledgeSocketCommand = (command) => command.type === 'task.watch'
    ? { code: 40001, message: 'unknown command type: task.watch' } : 0;
  const revision = focus.realtimeChannelRevision;
  await assert.rejects(source.watchTaskOutput('peer-task-session', 'main', 'task', 0, undefined, 'ssh-b'), {
    bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED, recoverable: false
  });
  assert.equal((await source.getSessionTasksSnapshot('peer-task-session', 'main', 'ssh-b')).state, 'unsupported');
  assert.ok(focus.realtimeChannelRevision > revision);
});

test('Live modern tokens advance through sparse pages and reconcile sourced session events and group identity', async (t) => {
  const { source, primary, ssh, peer, replyWith, requests } = await relayWithSshHosts(t);
  ssh.open();
  peer.open();
  await flushCalls();
  const updatedAt = '2026-11-27T00:00:00Z';
  const eventTime = '2026-11-27T00:00:05Z';
  const old = (id, title = id, host_id = '') => ({ id, title, host_id, workspace_id: 'same-ws',
    updated_at: updatedAt, last_prompt: 'prompt', activity: 'turn', pending_interaction: 'approval' });
  const query = { includeHosts: true, pageSize: 3, view: 'by_workspace', archived: 'false' };
  const firstToken = 'desktop/page+2==';
  const secondToken = 'desktop/page+3==';
  const group = (host_id, sessions) => ({ workspace_id: 'same-ws', host_id, sessions, total: sessions.length });
  const page = (groups, next_page_token) => response(200, { code: 0, data: {
    groups, has_more: next_page_token !== undefined, next_page_token, total: 7, unavailable_hosts: ['offline']
  } });
  let releasePage;
  replyWith((_, url) => {
    if (!url.pathname.endsWith('/api/v1/sessions')) return undefined;
    switch (url.searchParams.get('page_token')) {
      case null: return page([group('', [old('same-id', 'Main')]), group('ssh/a', [old('same-id', 'SSH', 'ssh/a')])], firstToken);
      case firstToken: return new Promise((resolve) => { releasePage = resolve; });
      case secondToken: return page([group('', [old('latest', 'Stale title')]), group('ssh-b', [old('same-id', 'Peer', 'ssh-b')])]);
      default: assert.fail(`unexpected page token ${url.search}`);
    }
  });
  const events = [];
  source.addWsListener({ onFrame(frame) { if (frame.type === 'session') events.push(frame); } });
  const first = await source.listSessions(query);
  assert.equal(first.nextPageToken, firstToken);
  assert.deepEqual(first.items.map(({ id, hostId }) => [id, hostId]), [['same-id', ''], ['same-id', 'ssh/a']]);
  assert.deepEqual(first.groups.map(({ workspaceId, sessions }) => [workspaceId, sessions[0].hostId]),
    [['same-ws', ''], ['same-ws', 'ssh/a']]);
  const inFlight = source.loadMoreSessions(query, firstToken);
  await flushCalls();
  const deleted = { type: 'event.session.deleted', session_id: 'gone', host_id: 'ssh/a', event_created_at: eventTime };
  primary.receive(deleted);
  ssh.receive(deleted);
  primary.receive({ type: 'event.session.archived', session_id: 'archived', event_created_at: eventTime });
  primary.receive({ type: 'session.meta.updated', session_id: 'latest', patch: { title: 'Live title' }, event_created_at: eventTime });
  primary.receive({ type: 'event.session.work.changed', session_id: 'latest', busy: false, event_created_at: eventTime });
  assert.equal(events.filter((frame) => frame.session.id === 'gone').length, 1);
  releasePage(page([group('', [old('same-id'), old('archived')]), group('ssh/a', [old('gone', 'Gone', 'ssh/a')])], secondToken));
  const sparse = await inFlight;
  assert.deepEqual(sparse.items, []);
  assert.equal(sparse.hasMore, true);
  assert.equal(sparse.nextPageToken, secondToken);
  const final = await source.loadMoreSessions(query, secondToken);
  assert.deepEqual(final.items.map(({ id, title, activity, hostId }) => [id, title, activity, hostId]), [
    ['latest', 'Live title', 'idle', ''], ['same-id', 'Peer', 'turn', 'ssh-b']
  ]);
  assert.equal(final.items.find(({ id }) => id === 'latest')?.pendingInteraction, 'approval',
    JSON.stringify(final.items.find(({ id }) => id === 'latest')));
  assert.deepEqual(final.unavailableHosts, [{ hostId: 'offline' }]);
  assert.equal(final.hasMore, false);
  assert.deepEqual(requests.filter(({ path }) => path.endsWith('/api/v1/sessions'))
    .map(({ query }) => new URLSearchParams(query).get('page_token')), [null, firstToken, secondToken]);
});

test('legacy file history uses turn_id and start/end while modern keeps turn_number and before/after', async (t) => {
  const { source, focus, unsupported } = await relayWithSshHosts(t);
  focus.selectSession('ws', 'Workspace', 'session', 'Session', 'ssh/a');
  const requests = [];
  let version = '2.7.2';
  unsupported.add('ssh/a');
  source.addWsListener({ onFrame() {} });
  await source.refreshMeta('ssh/a');
  respond = (request) => {
    requests.push(request.url);
    const target = new URL(request.url);
    if (target.pathname.endsWith('/meta')) {
      return response(200, { code: 0, data: { server_version: version, capabilities: { websocket: false } } });
    }
    const content = target.pathname.endsWith('/file-history/content');
    return response(200, { code: 0, data: content ? { content: { version: 1, content: 'text' } } :
      { changes: [{ path: 'AppScope/app.json5', status: 'modified', additions: 2, deletions: 2 }], recorded: true } });
  };
  const modernChanges = await source.getTurnFileChanges('session', 12, 'ssh/a');
  await source.getTurnFileContent('session', 12, modernChanges.changes[0].path, 'before', 'ssh/a');
  version = '2.4.1';
  await source.refreshMeta('ssh/a');
  const legacyChanges = await source.getTurnFileChanges('session', 9, 'ssh/a');
  await source.getTurnFileContent('session', 9, legacyChanges.changes[0].path, 'after', 'ssh/a');
  const query = (index) => Object.fromEntries(new URL(requests[index]).searchParams);
  const history = requests.filter((url) => url.includes('/file-history/'));
  assert.equal(history.length, 4);
  const queryAt = (index) => Object.fromEntries(new URL(history[index]).searchParams);
  assert.deepEqual(queryAt(0), { turn_number: '12' });
  assert.deepEqual(queryAt(1), { turn_number: '12', path: 'AppScope/app.json5', phase: 'before' });
  assert.deepEqual(queryAt(2), { turn_id: '9' });
  assert.deepEqual(queryAt(3), { turn_id: '9', path: 'AppScope/app.json5', phase: 'end' });
  respond = () => response(200, { code: 0, data: { content: null } });
  const missing = await source.getTurnFileContent('session', 9, 'AppScope/app.json5', 'before', 'ssh/a');
  assert.equal(missing.version, 0);
  assert.equal(missing.content, undefined);
  assert.equal(missing.binary, undefined);
});

test('legacy status events preserve approvals, outcomes and metadata without phantom background activity', () => {
  const status = (state) => decodeWsServerFrame(JSON.stringify({
    type: 'event', session_id: '__global__', timestamp: '2026-12-02T00:00:00Z', payload: {
      type: 'event.session.status_changed', session_id: 'legacy', status: state, previous_status: 'running'
    }
  }));
  for (const [state, pending] of [['awaiting_approval', 'approval'], ['awaiting_question', 'question']]) {
    const frame = status(state);
    assert.equal(frame?.type, 'session');
    assert.equal(frame.updateKind, 'work');
    assert.equal(frame.session.hostId, '', JSON.stringify(frame));
    assert.equal(frame.session.activity, 'turn');
    assert.equal(frame.session.pendingInteraction, pending);
  }
  const aborted = status('aborted');
  assert.equal(aborted?.session.activity, 'idle');
  assert.equal(aborted?.session.lastTurnOutcome, 'interrupted');
  assert.equal(aborted?.session.pendingInteraction, 'none');
  const idle = status('idle');
  assert.equal(idle?.session.activity, 'idle');
  assert.equal(idle?.session.lastTurnOutcome, 'completed');
  const detached = decodeWsServerFrame(JSON.stringify({ type: 'event.session.work_changed',
    session_id: 'legacy', busy: true, main_turn_active: false, event_created_at: '2026-12-02T00:00:00Z' }));
  assert.equal(detached?.session.activity, 'background');
  assert.equal(detached?.session.activityReported, true);
  assert.equal(detached?.session.pendingInteractionReported, false);
  const metadata = decodeWsServerFrame(JSON.stringify({ type: 'session.meta.updated', session_id: 'legacy',
    patch: { lastPrompt: 'last camel prompt' }, event_created_at: '2026-12-02T00:00:00Z' }));
  assert.equal(metadata?.session.lastPrompt, 'last camel prompt');
  assert.equal(metadata?.lastPromptChanged, true);
});

test('legacy transcript preserves numeric turn ids for file-history requests', () => {
  const page = decodeLegacyTranscriptPage({ items: [{ kind: 'turn', turnId: 37, ordinal: 1, state: 'completed', steps: [] }] });
  assert.equal(page.turns.length, 1);
  assert.equal(page.turns[0].kind, 'agent');
  assert.equal(page.turns[0].turnNumber, 37);
  const prefixed = decodeLegacyTranscriptPage({ items: [{ kind: 'turn', turnId: 't37', ordinal: 2, state: 'completed', steps: [] }] });
  assert.equal(prefixed.turns[0].turnNumber, 37);
});

test('Live legacy v1 pagination uses real before/after cursors and old archive filters', async (t) => {
  const source = await connectLocal(t);
  respond = () => response(200, { code: 0, data: { server_version: '2.4.1' } });
  await source.refreshMeta('');
  const requests = [];
  const pages = [
    { items: [{ id: 'z' }, { id: 'y' }], has_more: true },
    { items: [{ id: 'y' }, { id: 'x' }], has_more: false },
    { items: [{ id: 'r', archived: true }], has_more: true },
    { items: [{ id: 's', archived: true }], has_more: false }
  ];
  respond = ({ url }) => {
    const target = new URL(url);
    assert.ok(target.pathname.endsWith('/api/v1/sessions'));
    requests.push(Object.fromEntries(target.searchParams));
    return response(200, { code: 0, data: pages.shift() });
  };
  const active = { pageSize: 2, archived: 'false', hasPrompt: true, includeHosts: true };
  const first = await source.listSessions(active);
  assert.deepEqual(first.items.map((item) => item.id), ['z', 'y']);
  assert.deepEqual((await source.loadMoreSessions(active, first.nextPageToken)).items.map((item) => item.id), ['x']);
  const archived = { pageSize: 1, archived: 'true', includeArchive: true, afterId: 'q' };
  const back = await source.listSessions(archived);
  assert.deepEqual((await source.loadMoreSessions(archived, back.nextPageToken)).items.map((item) => item.id), ['s']);
  assert.deepEqual(requests, [
    { page_size: '2', exclude_empty: 'true' },
    { page_size: '2', before_id: 'y', exclude_empty: 'true' },
    { page_size: '1', after_id: 'q', archived_only: 'true' },
    { page_size: '1', after_id: 'r', archived_only: 'true' }
  ]);
  await assert.rejects(source.loadMoreSessions(active, ''), { bizCode: RemoteErrorCode.PAGE_TOKEN_MISMATCH });
});


function replayFileTransfer(request, origin, transfers) {
  const original = new URL(request.url);
  const destination = new URL(`${original.pathname}${original.search}`, origin);
  const headers = { ...request.headers };
  if (request.range) headers.range = `bytes=${request.range.from}-${request.range.to}`;
  const transfer = { path: original.searchParams.get('path') ?? original.pathname, range: headers.range, received: 0 };
  transfers.push(transfer);
  return new Promise((resolve, reject) => {
    request.transfer = httpRequest(destination, { headers }, (res) => {
      const buffer = [];
      res.on('error', reject);
      res.on('aborted', () => reject(new Error('transfer ended early')));
      res.on('data', (chunk) => {
        transfer.received += chunk.byteLength;
        if (request.events) {
          request.events.onDataReceive(new Uint8Array(chunk).buffer);
        } else {
          buffer.push(chunk);
        }
      });
      res.on('end', () => {
        const bytes = Buffer.concat(buffer);
        resolve({ statusCode: res.statusCode, headers: res.headers, body: new Uint8Array(bytes).buffer,
          toString: () => bytes.toString('utf8') });
      });
      request.events?.onStatusCodeReceive(res.statusCode);
      request.events?.onHeaderReceive(res.headers);
    });
    request.transfer.on('error', reject);
    request.transfer.end();
  });
}

test('Live legacy previews receive bounded Range bodies and download each image or PDF only once', async (t) => {
  const { source, replyWith, requests } = await relayWithSshHosts(t);
  const fileSize = 8 * 1024 * 1024;
  const cap = 512 * 1024;
  const blockSize = 16 * 1024;
  const content = Buffer.alloc(blockSize, 'x');
  const mediaBodySize = 192 * 1024;
  const transfers = [];
  const server = createServer((req, res) => {
    assert.equal(req.headers.cookie, ['code-rc-session', 'test-cookie'].join('='));
    const url = new URL(req.url, 'http://localhost');
    assert.match(url.pathname, /\/hosts\/ssh%2Fa\/proxy\/api\/v1\//);
    const path = url.searchParams.get('path') ?? url.pathname;
    const format = /\.png:download$|\/without-extension(?::download)?$/.test(path) ? 'image/png' :
      (path.endsWith('.pdf') ? 'application/pdf' : path.endsWith('.avif') ? 'image/avif' : 'text/plain');
    const media = format !== 'text/plain';
    const total = media ? mediaBodySize : fileSize;
    const range = /^bytes=(\d+)-(\d+)$/.exec(req.headers.range ?? '');
    const ignoresRange = /\/ignored\.txt(?::download)?$/.test(path);
    if (path.includes('/empty')) {
      res.writeHead(416, { 'Content-Range': 'bytes */0' });
      res.end();
      return;
    }
    const start = range && !ignoresRange ? Number(range[1]) : 0;
    const end = range && !ignoresRange ? Math.min(Number(range[2]), total - 1) : total - 1;
    const partial = range && !ignoresRange;
    const length = end - start + 1;
    res.writeHead(partial ? 206 : 200, {
      'Content-Type': format,
      'Content-Length': length,
      ETag: '"replay"',
      ...(partial ? { 'Content-Range': `bytes ${start}-${end}/${total}` } : {})
    });
    res.flushHeaders();
    let sent = 0;
    const timer = setInterval(() => {
      const bytes = Math.min(length - sent, blockSize);
      res.write(content.subarray(0, bytes));
      sent += bytes;
      if (sent === length) {
        clearInterval(timer);
        res.end();
      }
    }, media && partial ? 20 : 1);
    res.on('close', () => clearInterval(timer));
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => { server.closeAllConnections(); server.close(); });
  const origin = `http://127.0.0.1:${server.address().port}`;
  const host = 'ssh/a';
  const session = 'files';
  replyWith((request, url) => {
    if (url.pathname.endsWith('/sessions/files')) {
      return response(200, { code: 0, data: { id: 'files', cwd: '/legacy' } });
    }
    if (url.pathname.endsWith('/fs:read')) {
      const body = JSON.parse(request.body);
      assert.equal(body.allow_external_symlinks, true);
      if (body.offset === undefined) {
        assert.equal(body.length, cap);
        assert.equal(body.encoding, undefined);
      } else {
        assert.deepEqual(body, { path: '/large.txt', offset: 131, length: 3, encoding: 'base64', allow_external_symlinks: true });
      }
      return response(200, { code: 40001, msg: 'unsupported action: read' });
    }
    if (url.pathname.endsWith(':download')) {
      if (url.pathname.endsWith('/legacy.avif:download')) {
        assert.equal(url.searchParams.get('allow_external_symlinks'), 'true');
        return response(404, { code: 404, msg: 'route not found' });
      }
      if (url.pathname.endsWith('/denied.png:download')) {
        assert.equal(url.searchParams.get('allow_external_symlinks'), null);
        return response(404, { code: RemoteErrorCode.PATH_NOT_FOUND });
      }
      assert.equal(url.searchParams.get('allow_external_symlinks'), 'true');
    }
    if (url.pathname.endsWith('/fs:content') || url.pathname.endsWith(':download')) {
      return replayFileTransfer(request, origin, transfers);
    }
    return undefined;
  });
  const absolute = await source.readSessionFile(session, { path: '/large.txt' }, host);
  assert.deepEqual([absolute.content.length, absolute.size, absolute.truncated, absolute.etag],
    [cap, fileSize, true, '"replay"']);
  const legacy = await source.readSessionFile(session, { path: 'ignored.txt' }, host);
  assert.deepEqual([legacy.content.length, legacy.size, legacy.truncated], [cap, fileSize, true]);
  assert.deepEqual(transfers.slice(0, 2).map(({ path, range }) => [path, range]), [
    ['/large.txt', 'bytes=0-524287'],
    ['/devices/device-a/api/v1/hosts/ssh%2Fa/proxy/api/v1/sessions/files/fs/ignored.txt:download', 'bytes=0-524287']
  ]);
  assert.equal(transfers[0].received, cap);
  assert.ok(transfers[1].received > cap && transfers[1].received <= cap + 2 * blockSize);

  const offset = await source.readSessionFile(session, { path: '/large.txt', offset: 131, length: 3, encoding: 'base64' }, host);
  assert.equal(transfers.at(-1).range, 'bytes=131-133');
  assert.equal(offset.content, 'eHh4');
  const empty = await source.readSessionFile(session, { path: '/empty' }, host);
  assert.deepEqual([empty.content, empty.size, empty.truncated], ['', 0, false]);

  const mediaTransfers = [];
  for (const path of ['image.png', '/document.pdf', 'without-extension', '/without-extension']) {
    const start = transfers.length;
    const requestStart = requests.length;
    const preview = await source.readSessionFile(session, { path }, host);
    const knownMedia = /\.(png|pdf)$/.test(path);
    assert.deepEqual(requests.slice(requestStart).filter(({ path }) => /\/fs[:/]/.test(path)).map(({ method }) => method),
      knownMedia ? ['GET'] : ['POST', 'GET']);
    assert.deepEqual([preview.content, preview.size, preview.isBinary, preview.truncated], ['', mediaBodySize, true, false]);
    const rendered = await source.downloadSessionFileBytes(session, path, host);
    assert.equal(rendered.byteLength, mediaBodySize);
    const [metadata, download, extra] = transfers.slice(start);
    assert.ok(metadata.range);
    assert.equal(metadata.received, 0);
    assert.equal(download.range, undefined);
    assert.equal(download.received, mediaBodySize);
    assert.equal(extra, undefined);
    mediaTransfers.push(`${path}=${metadata.received}+${download.received}`);
  }
  const oldMediaStart = requests.length;
  const oldMedia = await source.readSessionFile(session, { path: 'legacy.avif', allowExternalSymlinks: true }, host);
  assert.deepEqual([oldMedia.content, oldMedia.mime, oldMedia.size, oldMedia.truncated], ['', 'image/avif', mediaBodySize, false]);
  assert.deepEqual(requests.slice(oldMediaStart).map(({ method, path }) => [method, path.split('/').at(-1)]), [
    ['GET', 'legacy.avif:download'], ['GET', 'files'], ['GET', 'fs:content']
  ]);
  assert.deepEqual(transfers.at(-1), { path: '/legacy/legacy.avif', range: 'bytes=0-0', received: 0 });
  const deniedMediaStart = requests.length;
  await assert.rejects(source.readSessionFile(session, { path: 'denied.png', allowExternalSymlinks: false }, host), {
    bizCode: RemoteErrorCode.PATH_NOT_FOUND
  });
  assert.deepEqual(requests.slice(deniedMediaStart).map(({ method }) => method), ['GET']);
  t.diagnostic(`8 MiB first-open bytes: HTTP 206=${transfers[0].received}, ignored Range=${transfers[1].received}; media probe+download: ${mediaTransfers.join(', ')}`);
});


test('session page and event identities are reset when the same relay device is opened under another account', async (t) => {
  let account = 'account-a';
  const source = new LiveRemoteDataSource({ getRelayAccountId: () => account, getRelayCookie: () => `test-${account}` });
  const focus = getWorkspaceFocusStore();
  focus.isDemoMode = false;
  focus.clearRemoteFocus();
  sockets = [];
  acknowledgeSocketCommand = () => 0;
  t.after(() => source.dispose());
  source.configureMode('live_relay', region);
  respond = ({ url }) => {
    const route = new URL(url);
    if (route.pathname.endsWith('/meta')) return response(200, { code: 0, data: { server_version: '2.7.2' } });
    if (route.pathname.endsWith('/hosts')) return response(200, { code: 0, data: { hosts: [] } });
    const next = route.searchParams.has('page_token') ? undefined : 'page-two';
    return response(200, { code: 0, data: {
      items: [{ id: 'same-session', workspace_id: 'same-workspace', title: account }],
      has_more: next !== undefined, next_page_token: next
    } });
  };
  const query = { view: 'by_workspace' };
  await source.selectTarget('shared-device', '');
  const firstWire = sockets.at(-1);
  firstWire.open();
  await flushCalls();
  firstWire.receive({ type: 'session.meta.updated', session_id: 'same-session', patch: { title: 'live account A' } });
  const initial = await source.listSessions(query);
  assert.equal(initial.items[0].title, 'live account A');
  assert.equal(initial.groups[0].workspaceId, 'same-workspace');

  account = 'account-b';
  source.configureMode('live_relay', region);
  assert.equal(firstWire.closed, true);
  assert.equal(source.getAccessState(), 'select_device');
  await source.selectTarget('shared-device', '');
  const second = await source.loadMoreSessions(query, initial.nextPageToken);
  assert.deepEqual(second.items.map(({ title }) => title), ['account-b']);
  assert.equal(second.groups[0].workspaceId, 'same-workspace');
});

const previewBytes = 512 * 1024;
const fsReadMaxBytes = 10 * 1024 * 1024;

function fsReadEnvelope(path, content, mime, fields = {}) {
  return response(200, { code: 0, data: {
    path, content, mime, size: Buffer.byteLength(content), encoding: 'utf-8', ...fields
  } });
}

function replayRange(request, headers, body) {
  let cancellation;
  request.transfer = { destroy: (error) => { cancellation = error; } };
  request.events.onStatusCodeReceive(206);
  request.events.onHeaderReceive(headers);
  if (!cancellation) request.events.onDataReceive(Uint8Array.from(body).buffer);
  if (cancellation) throw cancellation;
  return { statusCode: 206, headers };
}

test('relay previews HTML, JavaScript, CSS and SVG as unchanged UTF-8 from fs:read', async (t) => {
  const { source, replyWith } = await relayWithSshHosts(t);
  const fixtures = new Map([
    ['site/index.html', ['text/html', '<script src="/assets/app.js"></script>']],
    ['site/app.js', ['application/javascript', 'import "/sessions/app.js";']],
    ['site/design.css', ['text/css', 'body { background: url("/assets/image.png") }']],
    ['site/icon.svg', ['image/svg+xml', '<svg><title>图标</title></svg>']]
  ]);
  const calls = [];
  replyWith((request, url) => {
    if (url.pathname.endsWith(':download')) {
      calls.push(request.method);
      const content = '<script>relay()</script>';
      return replayRange(request, { 'content-type': 'text/html', 'content-range': 'bytes 0-2/3' }, Buffer.from(content));
    }
    assert.match(url.pathname, /\/hosts\/ssh%2Fa\/proxy\/api\/v1\/sessions\/session\/fs:read$/);
    assert.equal(request.headers.cookie, ['code-rc-session', 'test-cookie'].join('='));
    const payload = JSON.parse(request.body);
    calls.push([request.method, payload]);
    const [mime, content] = fixtures.get(payload.path);
    return fsReadEnvelope(payload.path, content, mime);
  });

  for (const [path, [mime, content]] of fixtures) {
    const request = path.endsWith('.css') ? { path, allowExternalSymlinks: true } : { path };
    const preview = await source.readSessionFile('session', request, 'ssh/a');
    assert.deepEqual([preview.mime, preview.content, preview.encoding, preview.isBinary], [mime, content, 'utf-8', false]);
  }
  await source.readSessionFile('session', { path: 'site/icon.svg', allowExternalSymlinks: false }, 'ssh/a');
  assert.deepEqual(calls.slice(0, 4), Array.from(fixtures.keys(), (path) => ['POST', {
    path, length: previewBytes, allow_external_symlinks: true
  }]));
  assert.deepEqual(calls.slice(4), [['POST', { path: 'site/icon.svg', length: previewBytes, allow_external_symlinks: false }]]);
  assert.equal(isPreviewMediaMime('image/svg+xml'), false);
  assert.equal(isPreviewMediaMime('IMAGE/SVG+XML; charset=UTF-8'), false);
  assert.equal(isPreviewMediaMime('image/avif'), true);
  assert.equal(isPreviewMediaMime('application/pdf'), true);
});

test('fs:read drops binary preview bodies but preserves explicit base64 reads and symlink opt-out', async (t) => {
  const { source, replyWith, requests } = await relayWithSshHosts(t);
  const calls = [];
  replyWith((request, url) => {
    assert.match(url.pathname, /\/fs:read$/);
    assert.equal(request.method, 'POST');
    const payload = JSON.parse(request.body);
    calls.push(payload);
    if (payload.path === '/outside.txt') {
      return response(413, { code: RemoteErrorCode.PATH_ESCAPES_WORKSPACE });
    }
    const media = payload.path === 'extensionless';
    return fsReadEnvelope(payload.path, 'AP8A', media ? 'image/avif' : 'application/octet-stream', {
      size: 600000, is_binary: !media, truncated: true, encoding: 'base64'
    });
  });
  const media = await source.readSessionFile('session', { path: 'extensionless' });
  assert.deepEqual([media.content, media.size, media.mime, media.isBinary, media.truncated], ['', 600000, 'image/avif', true, false]);
  const binary = await source.readSessionFile('session', { path: 'archive.zip' });
  assert.deepEqual([binary.content, binary.size, binary.mime, binary.isBinary, binary.truncated],
    ['', 600000, 'application/octet-stream', true, true]);
  const explicit = await source.readSessionFile('session', {
    path: 'archive.zip', offset: 4, length: 3, encoding: 'base64', allowExternalSymlinks: false
  });
  assert.deepEqual([explicit.content, explicit.encoding], ['AP8A', 'base64']);
  const requestStart = requests.length;
  await assert.rejects(source.readSessionFile('session', { path: '/outside.txt', allowExternalSymlinks: false }), {
    bizCode: RemoteErrorCode.PATH_ESCAPES_WORKSPACE
  });
  assert.deepEqual(requests.slice(requestStart).map(({ method }) => method), ['POST']);
  assert.deepEqual(calls.slice(-2), [
    { path: 'archive.zip', offset: 4, length: 3, encoding: 'base64', allow_external_symlinks: false },
    { path: '/outside.txt', length: previewBytes, allow_external_symlinks: false }
  ]);
});

test('41302 probes large text and extensionless media but preserves the original binary error', async (t) => {
  const { source, replyWith } = await relayWithSshHosts(t);
  const size = 12 * 1024 * 1024;
  const limitError = { code: RemoteErrorCode.FILE_TOO_LARGE, msg: `${size} bytes > ${fsReadMaxBytes}`, request_id: 'original' };
  const routes = new Map([
    ['video.mp4', ['video/mp4', Buffer.from([0, 0, 0, 32, 102, 116, 121, 112])]],
    ['archive.bin', ['application/octet-stream', Buffer.from('ASCII prefix')]],
    ['big.log', ['text/plain', Buffer.alloc(previewBytes, 'x')]],
    ['big-image', ['image/webp', Buffer.from('RIFF')]],
    ['/big-pdf', ['application/pdf', Buffer.from('%PDF-1.7')]]
  ]);
  const calls = [];
  replyWith((request, url) => {
    if (url.pathname.endsWith('/fs:read')) {
      const { path, length, allow_external_symlinks } = JSON.parse(request.body);
      assert.equal(request.method, 'POST');
      assert.equal(length, previewBytes);
      assert.equal(allow_external_symlinks, path !== 'archive.bin');
      calls.push(['POST', path]);
      return response(413, limitError);
    }
    const path = url.searchParams.get('path') ?? url.pathname.split('/').at(-1).replace(/:download$/, '');
    const [mime, bytes] = routes.get(path);
    if (path.startsWith('/')) {
      assert.match(url.pathname, /\/fs:content$/);
    } else {
      assert.match(url.pathname, /:download$/);
      assert.equal(url.searchParams.get('allow_external_symlinks'), path === 'archive.bin' ? null : 'true');
    }
    assert.deepEqual(request.range, { from: 0, to: previewBytes - 1 });
    assert.equal(request.method, 'GET');
    calls.push(['GET', path]);
    return replayRange(request, {
      'content-type': mime,
      'content-range': `bytes 0-${bytes.length - 1}/${path === 'big.log' ? '*' : size}`
    }, bytes);
  });

  for (const path of ['video.mp4', 'archive.bin']) {
    const request = path === 'archive.bin' ? { path, allowExternalSymlinks: false } : { path };
    await assert.rejects(source.readSessionFile('session', request), {
      bizCode: RemoteErrorCode.FILE_TOO_LARGE, requestId: 'original', message: limitError.msg
    });
  }
  const text = await source.readSessionFile('session', { path: 'big.log' });
  assert.deepEqual([text.size, text.encoding, text.truncated, text.isBinary], [size, 'utf-8', true, false]);
  assert.equal(text.content, 'x'.repeat(previewBytes));
  for (const path of ['big-image', '/big-pdf']) {
    const media = await source.readSessionFile('session', { path });
    assert.deepEqual([media.content, media.mime, media.size, media.truncated, media.isBinary],
      ['', routes.get(path)[0], size, false, true]);
  }
  assert.deepEqual(calls, Array.from(routes.keys()).flatMap((path) => [['POST', path], ['GET', path]]));
});

test('41302 probe propagates missing paths and target changes, retaining the original error otherwise', async (t) => {
  const { source, replyWith } = await relayWithSshHosts(t);
  const limitError = { code: RemoteErrorCode.FILE_TOO_LARGE, msg: 'size limit', request_id: 'original' };
  replyWith((request, url) => {
    if (url.pathname.endsWith('/fs:read')) return response(413, limitError);
    assert.ok(request.range);
    if (url.pathname.endsWith('/gone:download')) return response(404, { code: 404, request_id: 'http-missing' });
    if (url.pathname.endsWith('/missing:download')) {
      return response(400, { code: RemoteErrorCode.PATH_NOT_FOUND, request_id: 'path-missing' });
    }
    if (url.pathname.endsWith('/switch:download')) source.resetTarget();
    return response(500, { code: RemoteErrorCode.INTERNAL_ERROR });
  });
  await assert.rejects(source.readSessionFile('session', { path: 'gone' }), { httpStatus: 404, requestId: 'http-missing' });
  await assert.rejects(source.readSessionFile('session', { path: 'missing' }), {
    bizCode: RemoteErrorCode.PATH_NOT_FOUND, requestId: 'path-missing'
  });
  await assert.rejects(source.readSessionFile('session', { path: 'failed' }), {
    bizCode: RemoteErrorCode.FILE_TOO_LARGE, requestId: 'original'
  });
  await assert.rejects(source.readSessionFile('session', { path: 'switch' }), {
    bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE, recoverable: false
  });
});

test('relay Range fallbacks accept rewritten first text ranges and keep unrelated ranges strict', async (t) => {
  const { source, replyWith } = await relayWithSshHosts(t);
  const injection = '<script>relay()</script>';
  const fixtures = new Map([
    ['/outside.html', { mime: 'text/html; charset=utf-8', content: injection + '<p>ok</p>', range: 'bytes 0-8/9' }],
    ['/full.html', { mime: 'TEXT/HTML', content: injection + 'x'.repeat(previewBytes), range: `bytes 0-${previewBytes - 1}/${previewBytes}` }],
    ['/workspace/compat.js', { mime: 'application/javascript', content: 'import "/relay/assets/a";', range: 'bytes 0-18/*' }],
    ['/workspace/compat.css', { mime: 'text/css', content: 'url("/relay/sessions/a")', range: 'bytes 0-17/50' }],
    ['/explicit.html', { mime: 'text/html', content: injection, range: 'bytes 0-2/40' }],
    ['/workspace/icon.svg', { mime: 'image/svg+xml', content: '<svg/>', range: 'bytes 0-5/6' }],
    ['/strict.bin', { mime: 'application/octet-stream', content: 'extra bytes', range: 'bytes 0-1/2' }],
    ['/offset.html', { mime: 'text/html', content: injection, range: 'bytes 4-6/7' }],
    ['/short.html', { mime: 'text/html', content: 'ab', range: 'bytes 0-4/5' }],
    ['/invalid-total.html', { mime: 'text/html', content: injection, range: 'bytes 0-3/2' }]
  ]);
  const transfers = [];
  const server = createServer((req, res) => {
    assert.equal(req.headers.cookie, ['code-rc-session', 'test-cookie'].join('='));
    const file = new URL(req.url, 'http://localhost').searchParams.get('path');
    const fixture = fixtures.get(file);
    res.writeHead(206, {
      'Content-Type': fixture.mime,
      'Content-Range': fixture.range,
      'Content-Length': Buffer.byteLength(fixture.content)
    });
    res.end(fixture.content);
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => { server.closeAllConnections(); server.close(); });
  const origin = `http://127.0.0.1:${server.address().port}`;
  replyWith((request, url) => {
    if (url.pathname.endsWith('/sessions/session')) {
      return response(200, { code: 0, data: { id: 'session', cwd: '/workspace' } });
    }
    if (url.pathname.endsWith('/fs:read')) {
      const path = JSON.parse(request.body).path;
      return path.startsWith('/') ? response(413, { code: RemoteErrorCode.PATH_ESCAPES_WORKSPACE }) :
        response(200, { code: RemoteErrorCode.VALIDATION_FAILED, msg: 'unsupported action: read' });
    }
    if (url.pathname.endsWith(':download')) {
      return response(404, { code: 404, msg: 'route not found' });
    }
    assert.match(url.pathname, /\/fs:content$/);
    const path = url.searchParams.get('path');
    if (path === '/full.html' || path === '/offset.html') {
      const fixture = fixtures.get(path);
      const bytes = Buffer.from(fixture.content);
      const { from, to } = request.range;
      transfers.push({ path, range: `bytes=${from}-${to}`, received: bytes.byteLength });
      return replayRange(request, {
        'content-type': fixture.mime, 'content-range': fixture.range, 'content-length': String(bytes.byteLength)
      }, bytes);
    }
    return replayFileTransfer(request, origin, transfers);
  });
  for (const [path, size, truncated] of [
    ['/outside.html', 9, false], ['/full.html', previewBytes, true],
    ['compat.js', fixtures.get('/workspace/compat.js').content.length, false], ['compat.css', 50, true], ['icon.svg', 6, false]
  ]) {
    const file = await source.readSessionFile('session', { path });
    const fixture = fixtures.get(transfers.at(-1).path);
    assert.deepEqual([file.content, file.size, file.truncated, file.isBinary],
      [fixture.content.slice(0, previewBytes), size, truncated, false]);
    assert.equal(transfers.at(-1).range, 'bytes=0-524287');
  }
  assert.ok(transfers.find(({ path }) => path === '/full.html').received > previewBytes);
  for (const request of [
    { path: '/strict.bin' }, { path: '/offset.html', offset: 4, length: 3 },
    { path: '/explicit.html', offset: 0, length: 40, encoding: 'utf-8' },
    { path: '/short.html' }, { path: '/invalid-total.html' }
  ]) {
    await assert.rejects(source.readSessionFile('session', request), { bizCode: RemoteErrorCode.INVALID_RESPONSE });
  }
});

test('local preview and explicit reads reject a rewritten HTML range', async (t) => {
  const source = await connectLocal(t);
  respond = (request) => {
    if (new URL(request.url).pathname.endsWith('/fs:read')) {
      return response(404, { code: 404 });
    }
    return replayRange(request, {
      'content-type': 'text/html', 'content-range': 'bytes 0-1/8'
    }, Buffer.from('ABCDE'));
  };
  for (const range of [{}, { offset: 0, length: 8, encoding: 'utf-8' }]) {
    await assert.rejects(source.readSessionFile('session', { path: '/example.html', ...range }), {
      bizCode: RemoteErrorCode.INVALID_RESPONSE
    });
  }
});

test('relay web downloads preserve complete original bytes and reject unverifiable responses', async (t) => {
  const { source, replyWith, requests } = await relayWithSshHosts(t);
  const rawHtml = Buffer.from('<script src="/assets/original.js"></script>');
  const rawJs = Buffer.from('const name = "月引";');
  const rawCss = Buffer.from('/* 月引 */ body { background: url("/assets/illustration.png") }');
  const original = (path, data, fields = {}) => response(200, { code: 0, data: {
    path, content: data.toString('base64'), encoding: 'base64', size: data.length, truncated: false, ...fields
  } });
  const outcomes = new Map([
    ['site.html', original('site.html', rawHtml)],
    ['/workspace/script.js', original('/workspace/script.js', rawJs)],
    ['theme.css', original('theme.css', rawCss)],
    ['empty.mjs', original('empty.mjs', Buffer.alloc(0))],
    ['page-without-extension', original('page-without-extension', rawHtml)],
    ['large.css', response(413, { code: RemoteErrorCode.FILE_TOO_LARGE })],
    ['legacy.jsx', response(404, { code: 404 })],
    ['unsupported.cjs', response(200, { code: RemoteErrorCode.VALIDATION_FAILED, msg: 'unsupported action: read' })],
    ['/outside.htm', response(413, { code: RemoteErrorCode.PATH_ESCAPES_WORKSPACE })],
    ['missing.html', response(404, { code: RemoteErrorCode.PATH_NOT_FOUND })],
    ['truncated.js', original('truncated.js', rawJs, { truncated: true })],
    ['no-truncated.js', original('no-truncated.js', rawJs, { truncated: undefined })],
    ['no-content.js', original('no-content.js', rawJs, { content: undefined })],
    ['no-content-empty.js', original('no-content-empty.js', Buffer.alloc(0), { content: undefined })],
    ['null.html', response(200, { code: 0, data: null })],
    ['invalid.js', original('invalid.js', rawJs, { content: '!'.repeat(rawJs.toString('base64').length) })],
    ['wrong-length.js', original('wrong-length.js', Buffer.from('ab'), { size: 1 })],
    ['wrong-encoding.js', original('wrong-encoding.js', rawJs, { encoding: 'utf-8' })],
    ['login.html', response(401, { code: RemoteErrorCode.UNAUTHORIZED })],
    ['sleep.css', response(504, { code: RemoteErrorCode.INTERNAL_ERROR })]
  ]);
  replyWith((request, url) => {
    assert.equal(request.headers.cookie, ['code-rc-session', 'test-cookie'].join('='));
    if (url.pathname.endsWith('/fs:read')) {
      const { path, ...read } = JSON.parse(request.body);
      assert.equal(request.method, 'POST');
      assert.equal(request.timeout, 60000);
      assert.deepEqual(read, { length: fsReadMaxBytes, encoding: 'base64', allow_external_symlinks: true });
      if (path === 'cancel.js') {
        source.resetTarget();
        return response(413, { code: RemoteErrorCode.FILE_TOO_LARGE });
      }
      return outcomes.get(path);
    }
    assert.match(url.pathname, /\/page-without-extension:download$/);
    return {
      statusCode: 200, headers: { 'CONTENT-TYPE': 'Text/HTML; charset=utf-8' },
      body: Uint8Array.from(Buffer.from('<script>relay()</script>')).buffer
    };
  });
  for (const [path, bytes, methods] of [
    [' site.html ', rawHtml, ['POST']], ['/workspace/script.js', rawJs, ['POST']],
    ['theme.css', rawCss, ['POST']], ['empty.mjs', Buffer.alloc(0), ['POST']],
    ['page-without-extension', rawHtml, ['GET', 'POST']]
  ]) {
    const start = requests.length;
    assert.deepEqual(Buffer.from(await source.downloadSessionFileBytes('session', path, 'ssh/a')), bytes);
    assert.deepEqual(requests.slice(start).map(({ method }) => method), methods);
  }
  for (const [path, code] of [
    ['large.css', RemoteErrorCode.FILE_TOO_LARGE], ['legacy.jsx', RemoteErrorCode.ORIGINAL_FILE_UNAVAILABLE],
    ['unsupported.cjs', RemoteErrorCode.ORIGINAL_FILE_UNAVAILABLE], ['/outside.htm', RemoteErrorCode.ORIGINAL_FILE_UNAVAILABLE],
    ['missing.html', RemoteErrorCode.PATH_NOT_FOUND],
    ...['truncated.js', 'no-truncated.js', 'no-content.js', 'no-content-empty.js', 'null.html', 'invalid.js',
      'wrong-length.js', 'wrong-encoding.js'].map((path) => [path, RemoteErrorCode.INVALID_RESPONSE]),
    ['login.html', RemoteErrorCode.UNAUTHORIZED], ['sleep.css', RemoteErrorCode.HTTP_GATEWAY_TIMEOUT],
    ['cancel.js', RemoteErrorCode.NETWORK_UNAVAILABLE]
  ]) {
    const start = requests.length;
    await assert.rejects(source.downloadSessionFileBytes('session', path, 'ssh/a'), { bizCode: code });
    assert.deepEqual(requests.slice(start).map(({ method }) => method), ['POST']);
  }
});

for (const [version, route, probeMeta] of [['2.4.1', 'v2', true], ['2.4.1', 'v2', false], ['2.7.2', 'v1', true]]) {
  test(`MCP ${version} ${probeMeta ? 'advertised' : 'discovered by response'} uses its management schema and preserves full configs`, async (t) => {
    const source = await connectLocal(t);
    const legacy = route === 'v2';
    const calls = [];
    const configKey = (camel, snake) => legacy ? camel : snake;
    const stdio = {
      transport: 'stdio', command: 'runner', args: ['arg with space'], env: { EXAMPLE: 'fixture' }, cwd: '/work',
      executor: 'local', [legacy ? 'runtime_id' : 'environment_id']: 'fixture-runtime', deferred: false,
      [configKey('startupTimeoutMs', 'startup_timeout_ms')]: 1234,
      [configKey('toolTimeoutMs', 'tool_timeout_ms')]: 5678,
      [configKey('enabledTools', 'enabled_tools')]: [], [configKey('disabledTools', 'disabled_tools')]: ['private']
    };
    const http = {
      transport: 'http', url: 'https://mcp.example.test/service', headers: { 'X-Example': 'fixture' }, auth: 'oauth',
      [configKey('bearerTokenEnvVar', 'bearer_token_env_var')]: 'EXAMPLE_TOKEN', enabled: false, deferred: true,
      [configKey('enabledTools', 'enabled_tools')]: ['read'], [configKey('disabledTools', 'disabled_tools')]: []
    };
    const entry = (name, config, mutable = true) => ({ name, config, mutable,
      source: mutable ? 'global' : 'plugin', origin: mutable ? '/mcp.json' : 'plugin-id' });
    const entries = new Map();
    respond = (request) => {
      const path = request.url.replace(localOrigin, '');
      const body = request.body === undefined ? undefined : JSON.parse(request.body);
      calls.push([request.method, path, body]);
      if (path.endsWith('/meta')) return response(200, { code: 0, data: { server_version: version, capabilities: { websocket: false } } });
      if (legacy && path === '/api/v1/mcp/servers') {
        assert.equal(request.method, 'GET');
        return response(200, { code: 0, data: { servers: [] } });
      }
      assert.match(path, new RegExp(`^/api/${route}/mcp/servers(?:/|$)`));
      if (request.method === 'PUT') {
        const name = decodeURIComponent(path.split('/').at(-1));
        assert.deepEqual(body, { ...entries.get(name).config, enabled: name === 'service' });
        entries.get(name).config = body;
      }
      return response(200, { code: 0, data: [...entries.values()] });
    };
    if (probeMeta) await source.refreshMeta('');
    assert.deepEqual(await source.listMcpServers(''), []);
    assert.equal(calls.some(([, path]) => path === '/api/v1/mcp/servers'), !legacy || !probeMeta);
    entries.set('runner/a', entry('runner/a', stdio));
    entries.set('service', entry('service', http));
    entries.set('plugin-id', entry('plugin-id', { transport: 'stdio', command: 'plugin' }, false));
    const before = await source.listMcpServers('');
    assert.deepEqual([before[0].config.enabledTools, before[0].config.disabledTools, before[0].config.startupTimeoutMs,
      before[0].config[legacy ? 'runtimeId' : 'environmentId']], [[], ['private'], 1234, 'fixture-runtime']);
    assert.deepEqual([before[1].config.enabled, before[1].config.bearerTokenEnvVar, before[2].mutable], [false, 'EXAMPLE_TOKEN', false]);
    entries.get('runner/a').config = { ...stdio, command: 'changed on desktop', [configKey('disabledTools', 'disabled_tools')]: ['changed'] };
    calls.length = 0;
    const off = await source.setMcpServerEnabled('runner/a', false, '');
    assert.deepEqual([off[0].config.enabled, off[0].config.command, off[0].config.disabledTools], [false, 'changed on desktop', ['changed']]);
    const on = await source.setMcpServerEnabled('service', true, '');
    assert.deepEqual([on[1].config.enabled, on[1].config.enabledTools, on[1].config.disabledTools], [true, ['read'], []]);
    assert.deepEqual(calls.map(([method, path]) => [method, path]), [
      ['GET', `/api/${route}/mcp/servers`], ['PUT', `/api/${route}/mcp/servers/runner%2Fa`],
      ['GET', `/api/${route}/mcp/servers`], ['PUT', `/api/${route}/mcp/servers/service`]
    ]);
    calls.length = 0;
    await assert.rejects(source.setMcpServerEnabled('plugin-id', false), { bizCode: RemoteErrorCode.MCP_SERVER_NOT_FOUND });
    entries.get('service').config = { transport: 'http', url: http.url, [configKey('headerKeys', 'header_keys')]: ['X-Example'] };
    await assert.rejects(source.setMcpServerEnabled('service', false), { bizCode: RemoteErrorCode.INVALID_RESPONSE });
    assert.deepEqual(calls.map(([method]) => method), ['GET', 'GET']);
  });
}

test('queued MCP writes read the result of the preceding replacement and abort when their target changes', async (t) => {
  const source = await connectLocal(t);
  const path = '/api/v1/mcp/servers';
  const requests = [];
  let config = { transport: 'stdio', command: 'first', disabled_tools: ['old'] };
  let begin;
  let release;
  const started = new Promise((resolve) => { begin = resolve; });
  const gate = new Promise((resolve) => { release = resolve; });
  respond = async (request) => {
    const relative = request.url.replace(localOrigin, '');
    if (relative.endsWith('/meta')) return response(200, { code: 0, data: { server_version: '2.7.2', capabilities: { websocket: false } } });
    requests.push([request.method, relative]);
    if (request.method === 'PUT') {
      config = JSON.parse(request.body);
      if (requests.length === 1) {
        begin();
        await gate;
      }
    }
    return response(200, { code: 0, data: [{ name: 'runner', source: 'global', origin: '/mcp.json', mutable: true, config }] });
  };
  const edit = source.updateMcpServer('runner', { transport: 'stdio', command: 'new', disabledTools: ['new'] });
  await started;
  const toggle = source.setMcpServerEnabled('runner', false);
  await flushCalls();
  assert.deepEqual(requests, [['PUT', `${path}/runner`]]);
  release();
  await edit;
  await toggle;
  assert.deepEqual(requests, [['PUT', `${path}/runner`], ['GET', path], ['PUT', `${path}/runner`]]);
  assert.deepEqual(config, { transport: 'stdio', command: 'new', disabled_tools: ['new'], enabled: false });

  let gotRead;
  let releaseRead;
  const readStarted = new Promise((resolve) => { gotRead = resolve; });
  const readGate = new Promise((resolve) => { releaseRead = resolve; });
  const previous = respond;
  respond = async (request) => {
    if (request.url.endsWith(path)) {
      gotRead();
      await readGate;
    }
    return previous(request);
  };
  requests.length = 0;
  const oldTarget = assert.rejects(source.setMcpServerEnabled('runner', true), { bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE });
  await readStarted;
  await source.selectTarget('next-device', '');
  releaseRead();
  await oldTarget;
  assert.deepEqual(requests, [['GET', path]]);
});

test('retained SSH subscriptions release only the original exact channel and respect reference counts', async (t) => {
  const { source, focus, ssh, peer } = await relayWithSshHosts(t);
  DataSourceProvider.setActiveDataSource(source);
  t.after(() => DataSourceProvider.setActiveDataSource(DataSourceProvider.getLiveDataSource()));
  await source.selectTarget('device-a', 'ssh/a');
  ssh.open();
  await flushCalls();
  focus.selectSession('ws', 'Workspace', 'ssh-session', 'SSH A', 'ssh/a');
  const snapshot = DataSourceProvider.captureRemoteSource('ssh-session', 'ssh/a');
  const first = await DataSourceProvider.retainSessionSubscription(snapshot);
  const second = await DataSourceProvider.retainSessionSubscription(snapshot);
  await source.selectTarget('device-a', 'ssh-b');
  peer.open();
  await flushCalls();
  focus.selectSession('ws', 'Workspace', 'peer-session', 'SSH B', 'ssh-b');
  const peerSub = await DataSourceProvider.retainSessionSubscription(DataSourceProvider.captureRemoteSource());
  const count = (socket) => socket.commands.filter(({ type }) => type === 'unsubscribe').length;
  await first.release();
  await first.release();
  assert.equal(count(ssh), 0);
  await second.release();
  assert.equal(count(ssh), 1);
  assert.equal(count(peer), 0);
  assert.equal(ssh.commands.at(-1).session_id, 'ssh-session');
  await peerSub.release();
  assert.equal(count(peer), 1);
});

test('retained subscriptions skip cleanup after a device round trip or same-device account switch', async (t) => {
  let account = 'original-account';
  const { source, focus, wire } = await relayWithSshHosts(t);
  const credentials = { getRelayAccountId: () => account, getRelayCookie: () => `cookie-${account}` };
  source.setCredentialProvider(credentials);
  source.configureMode('live_relay', region);
  DataSourceProvider.setActiveDataSource(source);
  t.after(() => DataSourceProvider.setActiveDataSource(DataSourceProvider.getLiveDataSource()));
  await source.selectTarget('device-a', 'ssh/a');
  const original = wire('device-a', 'ssh/a');
  original.open();
  await flushCalls();
  focus.selectSession('ws', 'Workspace', 'same-session', 'SSH A', 'ssh/a');
  const old = await DataSourceProvider.retainSessionSubscription(DataSourceProvider.captureRemoteSource());
  await source.selectTarget('device-b', '');
  await source.selectTarget('device-a', 'ssh/a');
  const restored = sockets.filter((socket) => socket.url.includes('/hosts/ssh%2Fa/')).at(-1);
  assert.notEqual(restored, original);
  restored.open();
  focus.selectSession('ws', 'Workspace', 'same-session', 'SSH A', 'ssh/a');
  const existing = await DataSourceProvider.retainSessionSubscription(DataSourceProvider.captureRemoteSource());
  await old.release();
  assert.equal(restored.commands.filter(({ type }) => type === 'unsubscribe').length, 0);
  account = 'another-account';
  await existing.release();
  assert.equal(restored.commands.filter(({ type }) => type === 'unsubscribe').length, 0);
});

test('listPendingInteractions decodes status-less OpenAPI payloads and maps route 404 to unsupported', async (t) => {
  const source = await connectLocal(t);
  getWorkspaceFocusStore().selectSession('workspace', 'Workspace', 'session', 'Session');
  const approval = {
    interaction_id: 'approval-no-status',
    session_id: 'session',
    agent_id: 'main',
    created_at: '2026-12-03T00:00:00Z',
    kind: 'approval',
    request: { tool_name: 'Bash', action: 'npm test', expires_at: '2026-12-04T00:00:00Z' }
  };
  const question = {
    interaction_id: 'question-no-status',
    session_id: 'session',
    agent_id: 'sub-1',
    created_at: '2026-12-03T00:00:00Z',
    kind: 'question',
    request: {
      questions: [{ id: 'q1', question: '继续？', options: [{ id: 'yes', label: '是' }, { id: 'no', label: '否' }] }]
    }
  };
  const future = {
    interaction_id: 'future-no-status',
    session_id: 'session',
    agent_id: 'main',
    created_at: '2026-12-03T00:00:00Z',
    kind: 'future',
    request: {}
  };
  respond = () => response(200, {
    code: 0,
    data: {
      items: [approval, question, future, { ...approval, status: null }, { ...approval, status: 'future' }]
    }
  });
  const interactions = await source.listPendingInteractions('session');
  assert.deepEqual(interactions.map((item) => [item.interactionId, item.status, item.kind, item.isSupported, item.agentId]), [
    ['approval-no-status', 'pending', 'approval', true, 'main'],
    ['question-no-status', 'pending', 'question', true, 'sub-1'],
    ['future-no-status', 'pending', 'unknown', false, 'main']
  ]);
  assert.equal(decodeWsServerFrame(JSON.stringify({ type: 'interaction', ...approval })), undefined);
  respond = () => response(200, { code: 40401, msg: 'session not found', data: null });
  assert.deepEqual(await source.listPendingInteractions('session'), []);
  respond = () => response(404, { code: 404, msg: 'route not found' });
  await assert.rejects(source.listPendingInteractions('session'), { bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
});

const desktopOpenApi = JSON.parse(readFileSync(new URL('../../../DOCS/samples/desktop-openapi.json', import.meta.url)));
const desktopAsyncApi = JSON.parse(readFileSync(new URL('../../../DOCS/samples/desktop-asyncapi.json', import.meta.url)));

function getSuccessSchema(path) {
  return desktopOpenApi.paths[path].get.responses['200'].content['application/json'].schema.oneOf
    .find((branch) => branch.properties.code.enum.includes(0));
}

function requiredSchemaSample(schema, choices = new Map(), field = '', index = 0) {
  const branches = schema.oneOf ?? schema.anyOf;
  if (branches) return requiredSchemaSample(branches[choices.get(schema) ?? 0], choices, field, index);
  if ('const' in schema) return schema.const;
  if (schema.enum) return schema.enum[0];
  if (schema.type === 'object') {
    return Object.fromEntries((schema.required ?? []).map((key) =>
      [key, requiredSchemaSample(schema.properties[key], choices, key, index)]));
  }
  if (schema.type === 'array') {
    const count = Math.max(1, schema.minItems ?? 0);
    return Array.from({ length: count }, (_, i) => requiredSchemaSample(schema.items, choices, field, i));
  }
  if (field.endsWith('_at')) return '2026-12-02T00:00:00Z';
  if (schema.type === 'boolean') return false;
  if (schema.type === 'integer' || schema.type === 'number') return Math.max(1, schema.minimum ?? 1);
  if (schema.type === 'string') {
    const value = field === 'workspace_id' ? 'wd_sample_0123456789ab' : `${field || 'sample'}-${index}`;
    assert.ok(!schema.pattern || new RegExp(schema.pattern).test(value), `sample for ${field} violates ${schema.pattern}`);
    return value.padEnd(schema.minLength ?? 0, 'x');
  }
  assert.deepEqual(schema, {}, `unsupported sample schema for ${field}`);
  return null;
}

const sessionsPath = '/api/v1/sessions';
const sessionPath = `${sessionsPath}/{session_id}`;

function serveSchemaResponse(route, envelope) {
  respond = ({ method, url }) => {
    assert.equal(method, 'GET');
    assert.equal(new URL(url).pathname, `/dev${route}`);
    return response(200, envelope);
  };
}

test('OpenAPI GET /interactions decodes both required-only interaction kinds as pending', async (t) => {
  const source = await connectLocal(t);
  const schema = getSuccessSchema(`${sessionPath}/interactions`);
  const items = schema.properties.data.properties.items.items;
  for (const [index, kind] of ['approval', 'question'].entries()) {
    const sample = requiredSchemaSample(schema, new Map([[items, index]]));
    const [wire] = sample.data.items;
    assert.equal('status' in wire, false);
    serveSchemaResponse(`${sessionsPath}/${wire.session_id}/interactions`, sample);
    const [actual, unexpected] = await source.listPendingInteractions(wire.session_id, '');
    assert.equal(unexpected, undefined);
    assert.equal(actual.interactionId, wire.interaction_id);
    assert.equal(actual.kind, kind);
    assert.equal(actual.status, 'pending');
    assert.equal(actual.createdAt, wire.created_at);
    assert.equal(actual.isSupported, true);
    if (kind === 'approval') {
      assert.equal(actual.approvalRequest.expiresAt, wire.request.expires_at);
    } else {
      assert.equal(actual.questionRequest.questions[0].options.length, wire.request.questions[0].options.length);
    }
  }
});

test('OpenAPI GET /sessions decodes required-only flat, grouped and ID projection pages', async (t) => {
  const source = await connectLocal(t);
  const schema = getSuccessSchema(sessionsPath);
  const data = schema.properties.data;
  for (const [index, view] of ['flat', 'by_workspace'].entries()) {
    const rowSchema = data.anyOf[index].properties.items?.items ??
      data.anyOf[index].properties.groups.items.properties.sessions.items;
    for (const [projection, expectedReport] of [[0, true], [1, false]]) {
      const sample = requiredSchemaSample(schema, new Map([[data, index], [rowSchema, projection]]));
      const item = sample.data.items?.[0] ?? sample.data.groups[0].sessions[0];
      serveSchemaResponse(sessionsPath, sample);
      const page = await source.listSessions({ view });
      assert.equal(page.items.length, 1);
      assert.equal(page.items[0].id, item.id);
      assert.equal(page.items[0].pendingInteraction, 'none');
      assert.equal(page.items[0].pendingInteractionReported, expectedReport);
      assert.equal(page.total, sample.data.total);
      assert.equal(page.hasMore, sample.data.has_more);
      if (view === 'by_workspace') assert.equal(page.groups[0].workspaceId, sample.data.groups[0].workspace_id);
    }
  }
});

test('OpenAPI GET /sessions/{id} decodes a required-only session', async (t) => {
  const source = await connectLocal(t);
  const sample = requiredSchemaSample(getSuccessSchema(sessionPath));
  const wire = sample.data;
  serveSchemaResponse(`${sessionsPath}/${wire.id}`, sample);
  const session = await source.getSession(wire.id);
  assert.equal(session.id, wire.id);
  assert.equal(session.workspaceId, wire.workspace_id);
  assert.equal(session.cwd, wire.cwd);
  assert.equal(session.updatedAt, wire.updated_at);
  assert.equal(session.activity, wire.activity);
  assert.equal(session.pendingInteractionReported, true);
});

test('OpenAPI GET /prompts decodes required-only active and queued prompts, including a nullable active slot', async (t) => {
  const source = await connectLocal(t);
  const sample = requiredSchemaSample(getSuccessSchema(`${sessionPath}/prompts`));
  const path = `${sessionsPath}/session/prompts`;
  serveSchemaResponse(path, sample);
  const snapshot = await source.listPrompts('session', '');
  assert.equal(snapshot.active.promptId, sample.data.active.prompt_id);
  assert.equal(snapshot.active.content[0].text, sample.data.active.content[0].text);
  assert.equal(snapshot.queued.length, 1);
  assert.equal(snapshot.queued[0].promptId, sample.data.queued[0].prompt_id);
  const activeSchema = getSuccessSchema(`${sessionPath}/prompts`).properties.data.properties.active;
  assert.equal(activeSchema.nullable, true);
  sample.data.active = null;
  serveSchemaResponse(path, sample);
  assert.equal((await source.listPrompts('session', '')).active, undefined);
});

test('OpenAPI GET /agents/{id}/turns decodes a required-only history page', async (t) => {
  const source = await connectLocal(t);
  const sample = requiredSchemaSample(getSuccessSchema(`${sessionPath}/agents/{agent_id}/turns`));
  const [wire] = sample.data.turns;
  serveSchemaResponse(`${sessionsPath}/session/agents/main/turns`, sample);
  const page = await source.listAgentTurns('session', 'main', undefined, undefined, '');
  assert.equal(page.hasMore, sample.data.has_more);
  assert.equal(page.turns.length, 1);
  assert.equal(page.turns[0].turnId, wire.turn_id);
  assert.equal(page.turns[0].ordinal, wire.ordinal);
  assert.equal(page.turns[0].status, wire.status);
  assert.equal(page.turns[0].steps.length, wire.steps.length);
  assert.equal(page.turns[0].items.length, wire.items.length);
});

const desktopMessages = desktopAsyncApi.components.messages;
const decodeWireFrame = (frame) => decodeWsServerFrame(JSON.stringify(frame));

test('AsyncAPI interaction frames decode both required-only pending variants', () => {
  const schema = desktopMessages.interaction.payload;
  for (const variant of schema.oneOf) {
    const sample = requiredSchemaSample(variant);
    const frame = decodeWireFrame(sample);
    assert.equal(frame.type, 'interaction');
    assert.equal(frame.interaction.interactionId, sample.interaction_id);
    assert.equal(frame.interaction.kind, sample.kind);
    assert.equal(frame.interaction.status, 'pending');
    assert.equal(frame.interaction.isSupported, true);
  }
});

test('AsyncAPI session frames decode required-only session snapshots', () => {
  const schema = desktopMessages.session_event.payload.oneOf.find((branch) => branch.properties.type.const === 'session');
  const sample = requiredSchemaSample(schema);
  const frame = decodeWireFrame(sample);
  assert.equal(frame.type, 'session');
  assert.equal(frame.change, sample.change);
  assert.equal(frame.eventCreatedAt, sample.event_created_at);
  assert.equal(frame.session.id, sample.session.id);
  assert.equal(frame.session.pendingInteraction, 'none');
  assert.equal(frame.session.pendingInteractionReported, true);
});

test('AsyncAPI task.list decodes required-only tasks and skips an invalid sibling', () => {
  const sample = requiredSchemaSample(desktopMessages.task_list.payload);
  const [wire] = sample.tasks;
  const frame = decodeWireFrame(sample);
  assert.equal(frame.type, 'task.list');
  assert.equal(frame.tasks.length, 1);
  assert.equal(frame.tasks[0].taskId, wire.task_id);
  assert.equal(frame.tasks[0].status, wire.status);
  assert.equal(frame.tasks[0].detached, wire.detached);
  assert.deepEqual(decodeWireFrame({ ...sample, tasks: [{ status: 'running' }, wire, null] }).tasks, frame.tasks);
  assert.equal(decodeWireFrame({ ...sample, tasks: [{}] }), undefined);
  assert.deepEqual(decodeWireFrame({ ...sample, tasks: [] }).tasks, []);
});

test('AsyncAPI task, agent and turn.started frames decode required-only state', () => {
  const task = requiredSchemaSample(desktopMessages.task.payload);
  const taskFrame = decodeWireFrame(task);
  assert.equal(taskFrame.type, 'task');
  assert.equal(taskFrame.task.taskId, task.task_id);
  assert.equal(taskFrame.task.kind, task.kind);
  const agent = requiredSchemaSample(desktopMessages.agent.payload);
  const agentFrame = decodeWireFrame(agent);
  assert.equal(agentFrame.type, 'agent');
  assert.equal(agentFrame.status, agent.status);
  assert.equal(agentFrame.compacting, agent.compacting);
  assert.equal(agentFrame.planMode, agent.plan_mode);
  const started = requiredSchemaSample(desktopMessages.turn.payload);
  const startedFrame = decodeWireFrame(started);
  assert.equal(startedFrame.type, 'turn.started');
  assert.equal(startedFrame.turn.turnId, started.turn.turn_id);
  assert.equal(startedFrame.turn.status, started.turn.status);
  assert.equal(startedFrame.turn.steps.length, started.turn.steps.length);
});

test('AsyncAPI ended question answers retain wire primitives alongside structured answers', () => {
  const schema = desktopMessages.interaction.payload.oneOf.find((branch) => branch.properties.kind.const === 'question');
  const answerSchema = schema.properties.response.properties.answers.additionalProperties;
  const text = requiredSchemaSample(answerSchema);
  const flag = requiredSchemaSample(answerSchema, new Map([[answerSchema, 1]]));
  assert.equal(typeof text, 'string');
  assert.equal(flag, true);
  const answers = { 'Selected text': text, 'Confirmed': flag, legacy: { kind: 'single', option_id: 'first' } };
  const frame = decodeWireFrame({ ...requiredSchemaSample(schema), status: 'ended', outcome: 'answered',
    response: { answers: { ...answers, invalid: false } } });
  assert.deepEqual(frame.interaction.questionResponse.answers, {
    ...answers, legacy: { kind: 'single', optionId: 'first' }
  });
});

test('interaction timestamps accept numeric milliseconds and retain ISO strings', () => {
  const schema = desktopMessages.interaction.payload.oneOf.find((branch) => branch.properties.kind.const === 'approval');
  const approval = requiredSchemaSample(schema);
  const createdAt = '2026-12-02T00:00:00.000Z';
  const expiresAt = '2026-12-03T00:00:00.000Z';
  for (const convert of [Date.parse, (value) => value]) {
    const frame = decodeWireFrame({ ...approval, created_at: convert(createdAt),
      request: { ...approval.request, expires_at: convert(expiresAt) } });
    assert.equal(frame.interaction.createdAt, createdAt);
    assert.equal(frame.interaction.approvalRequest.expiresAt, expiresAt);
  }
});

test('GET /sessions serializes desktop query arrays as repeated parameters', async (t) => {
  const source = await connectLocal(t);
  const parameters = desktopOpenApi.paths[sessionsPath].get.parameters;
  for (const key of ['workspace_id', 'activity']) {
    assert.ok(parameters.find((entry) => entry.name === key).schema.anyOf.some((branch) => branch.type === 'array'));
  }
  const query = { workspaceId: 'first', workspaceIds: ['first', 'second'], activity: ['idle', 'turn'] };
  respond = ({ url }) => {
    const params = new URL(url).searchParams;
    assert.deepEqual(params.getAll('workspace_id'), ['first', 'second']);
    assert.deepEqual(params.getAll('activity'), ['idle', 'turn']);
    assert.equal(params.has('workspace_ids'), false);
    return response(200, requiredSchemaSample(getSuccessSchema(sessionsPath)));
  };
  await source.listSessions(query);
});

test('GET /prompts distinguishes session-not-found, modern route 404 and a legacy route without GET', async (t) => {
  const source = await connectLocal(t);
  const path = `${sessionPath}/prompts`;
  const schema = desktopOpenApi.paths[path].get.responses['200'].content['application/json'].schema;
  const notFound = requiredSchemaSample(schema.oneOf.find((branch) => branch.properties.code.enum.includes(40401)));
  for (const status of [200, 404]) {
    respond = () => response(status, notFound);
    assert.deepEqual(await source.listPrompts('session', ''), { active: undefined, queued: [] });
  }
  const routeNotFound = () => response(404, { message: 'route not found', request_id: 'missing-route' });
  respond = routeNotFound;
  await assert.rejects(source.listPrompts('session', ''), {
    httpStatus: 404, bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED, requestId: 'missing-route'
  });
  respond = () => response(404, { code: RemoteErrorCode.HOST_NOT_FOUND });
  await assert.rejects(source.listPrompts('session', ''), { httpStatus: 404, bizCode: RemoteErrorCode.HOST_NOT_FOUND });
  respond = () => response(200, { code: 0, data: { server_version: '2.4.1' } });
  await source.refreshMeta('');
  respond = routeNotFound;
  assert.deepEqual(await source.listPrompts('session', ''), { active: undefined, queued: [] });
});

test('a complete session frame wins over stale pending state without suppressing later work updates', async (t) => {
  const sample = requiredSchemaSample(getSuccessSchema(sessionPath));
  const wire = sample.data;
  const source = await connectReadyLocal(t, wire.id);
  const updatePending = (status, time) => receiveFrame({ type: 'event.session.work_changed', session_id: wire.id,
    pending_interaction: status, event_created_at: time });
  updatePending('question', '2026-12-02T00:01:00Z');
  receiveFrame({ type: 'session', change: 'updated', event_created_at: '2026-12-02T00:02:00Z',
    session: { ...wire, updated_at: '2026-12-02T00:02:00Z' } });
  const page = requiredSchemaSample(getSuccessSchema(sessionsPath));
  page.data.items = [{ ...wire, pending_interaction: 'approval' }];
  serveSchemaResponse(sessionsPath, page);
  const cleared = await source.listSessions();
  assert.equal(cleared.items[0].pendingInteraction, 'none');
  assert.equal(cleared.items[0].pendingInteractionReported, true);
  updatePending('question', '2026-12-02T00:03:00Z');
  assert.equal((await source.listSessions()).items[0].pendingInteraction, 'question');
});

for (const [name, path, payload, first, second, readValue, expected] of [
  ['listPendingInteractions', `${sessionsPath}/session/interactions`,
    { items: [{ interaction_id: 'approval', kind: 'approval', request: { action: 'Run', description: 'Confirm' } }] },
    (source) => source.listPendingInteractions('session', ''),
    (source) => source.listPendingInteractions('session', ' '),
    (items) => items.map((item) => [item.interactionId, item.status]), [['approval', 'pending']]],
  ['getSession', `${sessionsPath}/session`, { id: 'session' },
    (source) => source.getSession('session', false, ''), (source) => source.getSession('session'),
    (session) => session.id, 'session'],
  ['listSessions', `${sessionsPath}?page_size=50`, { items: [{ id: 'session' }] },
    (source) => source.listSessions(), (source) => source.listSessions({ pageSize: 50 }),
    (page) => page.items.map((session) => session.id), ['session']],
  ['listAgentTurns', `${sessionsPath}/session/agents/main/turns?before_ordinal=5&page_size=2`,
    { turns: [{ turn_id: 't4', ordinal: 4, items: [] }], has_more: true },
    (source) => source.listAgentTurns('session', 'main', 5, 2),
    (source) => source.listAgentTurns('session', 'main', 5, 2, ''),
    (page) => [page.turns[0].turnId, page.hasMore], ['t4', true]],
  ['listPrompts', `${sessionsPath}/session/prompts`, { queued: [{ prompt_id: 'queued', content: [] }] },
    (source) => source.listPrompts('session'), (source) => source.listPrompts('session', ''),
    (prompts) => prompts.queued.map((item) => item.promptId), ['queued']],
  ['refreshMeta', '/api/v1/meta', { server_version: '2.7.3', capabilities: { websocket: false } },
    (source) => source.refreshMeta(), (source) => source.refreshMeta(''),
    (meta) => meta.serverVersion, '2.7.3']
]) {
  test(`${name} shares the in-flight request and reads again after settlement`, async (t) => {
    const source = await connectLocal(t);
    const requests = [];
    const gate = Promise.withResolvers();
    respond = async ({ method, url }) => {
      requests.push([method, url]);
      await gate.promise;
      return response(200, { code: 0, data: payload });
    };
    const inFlight = first(source);
    const concurrent = second(source);
    gate.resolve();
    const results = await Promise.all([inFlight, concurrent]);
    assert.equal(concurrent, inFlight);
    assert.deepEqual(results.map(readValue), [expected, expected]);
    assert.deepEqual(requests, [['GET', `${localOrigin}${path}`]]);
    assert.deepEqual(readValue(await first(source)), expected);
    assert.equal(requests.length, 2);
  });
}

test('getAgentRuntimeSnapshot coalesces the legacy status read for the default agent', async (t) => {
  const source = await connectLocal(t);
  respond = () => response(200, { code: 0, data: { server_version: '2.4.1', capabilities: { websocket: false } } });
  await source.selectTarget('legacy', '');
  const requests = [];
  const gate = Promise.withResolvers();
  respond = async ({ method, url }) => {
    requests.push([method, url]);
    await gate.promise;
    return response(200, { code: 0, data: { model: 'legacy-model', busy: true } });
  };
  const first = source.getAgentRuntimeSnapshot('session');
  const second = source.getAgentRuntimeSnapshot('session', 'main', '');
  gate.resolve();
  const results = await Promise.all([first, second]);
  assert.equal(first, second);
  assert.deepEqual(results.map((state) => [state.model, state.status]), [['legacy-model', 'running'], ['legacy-model', 'running']]);
  assert.deepEqual(requests, [['GET', `${localOrigin}${sessionsPath}/session/status`]]);
});

test('different hosts, session IDs and query parameters use independent requests', async (t) => {
  const source = await connectLocal(t);
  const requests = [];
  const gate = Promise.withResolvers();
  respond = async ({ url }) => {
    const { pathname, search } = new URL(url);
    requests.push(pathname + search);
    await gate.promise;
    if (pathname.endsWith('/turns')) {
      return response(200, { code: 0, data: { turns: [], has_more: search.includes('before_ordinal=5') } });
    }
    const id = pathname.split('/').at(-1);
    return response(200, { code: 0, data: { id, title: pathname.includes('/proxy/') ? 'SSH' : 'Main' } });
  };
  const pending = [source.getSession('session', false, ''), source.getSession('session', false, 'ssh'),
    source.getSession('other', false, ''), source.listAgentTurns('session', 'main', 5),
    source.listAgentTurns('session', 'main', 6)];
  gate.resolve();
  const [main, ssh, other, earlier, later] = await Promise.all(pending);
  assert.deepEqual([main.title, ssh.title, other.id, earlier.hasMore, later.hasMore], ['Main', 'SSH', 'other', true, false]);
  assert.equal(requests.length, 5);
  assert.equal(new Set(requests).size, 5);
});

test('a shared pending interaction rejection keeps diagnostics and permits a retry', async (t) => {
  const source = await connectLocal(t);
  const gate = Promise.withResolvers();
  let requests = 0;
  respond = () => {
    requests += 1;
    return gate.promise;
  };
  const first = source.listPendingInteractions('session', '');
  const second = source.listPendingInteractions('session', '');
  const outcomes = Promise.allSettled([first, second]);
  gate.resolve(response(403, { code: 40301, msg: 'denied', request_id: 'single-flight-error' }));
  const [one, two] = await outcomes;
  assert.equal(requests, 1);
  assert.equal(one.status, 'rejected');
  assert.equal(two.status, 'rejected');
  assert.equal(one.reason, two.reason);
  assert.ok(one.reason instanceof RemoteApiError);
  assert.equal(one.reason.bizCode, 40301);
  assert.equal(one.reason.httpStatus, 403);
  assert.equal(one.reason.requestId, 'single-flight-error');
  respond = () => {
    requests += 1;
    return response(200, { code: 0, data: { items: [] } });
  };
  assert.deepEqual(await source.listPendingInteractions('session', ''), []);
  assert.equal(requests, 2);
});

test('target, credential, base URL and disposal isolate flights when the session ID is reused', async (t) => {
  const source = await connectLocal(t);
  const credentials = new InMemoryAuthCredentialProvider();
  await credentials.setLocalConnection(localOrigin, 'token-a');
  source.setCredentialProvider(credentials);
  const requests = [];
  respond = ({ url, headers }) => {
    if (url.endsWith('/meta')) {
      return response(200, { code: 0, data: { server_version: '2.7.2', capabilities: { websocket: false } } });
    }
    const gate = Promise.withResolvers();
    requests.push({ url, authorization: headers.authorization, gate });
    return gate.promise;
  };
  const first = source.getSession('session');
  const staleRequest = { bizCode: RemoteErrorCode.NETWORK_UNAVAILABLE, recoverable: false };
  const firstRejected = assert.rejects(first, staleRequest);
  await source.selectTarget('device-b', '');
  const second = source.getSession('session');
  const secondRejected = assert.rejects(second, staleRequest);
  assert.equal(requests.length, 2);
  assert.equal(requests[0].url, requests[1].url);
  await credentials.setLocalConnection(localOrigin, 'token-b');
  const third = source.getSession('session');
  const thirdRejected = assert.rejects(third, staleRequest);
  const nextOrigin = 'http://localhost:3001/dev';
  source.configureMode('live_local', region, nextOrigin);
  await source.selectTarget('device-b', '');
  const fourth = source.getSession('session');
  const fourthRejected = assert.rejects(fourth, staleRequest);
  source.dispose();
  const fifth = source.getSession('session');
  assert.deepEqual(requests.map(({ url, authorization }) => [url, authorization]), [
    [`${localOrigin}${sessionsPath}/session`, 'Bearer token-a'], [`${localOrigin}${sessionsPath}/session`, 'Bearer token-a'],
    [`${localOrigin}${sessionsPath}/session`, 'Bearer token-b'], [`${nextOrigin}${sessionsPath}/session`, 'Bearer token-b'],
    [`${nextOrigin}${sessionsPath}/session`, 'Bearer token-b']
  ]);
  for (const { gate } of requests) {
    gate.resolve(response(200, { code: 0, data: { id: 'session', title: 'Current' } }));
  }
  await Promise.all([firstRejected, secondRejected, thirdRejected, fourthRejected]);
  assert.equal((await fifth).title, 'Current');
});

test('a WS interaction change separates old and new snapshots without evicting the replacement flight', async (t) => {
  const source = await connectReadyLocal(t);
  const gates = [];
  respond = ({ url }) => {
    assert.equal(url, `${localOrigin}${sessionsPath}/session/interactions`);
    const gate = Promise.withResolvers();
    gates.push(gate);
    return gate.promise;
  };
  const old = source.listPendingInteractions('session', '');
  receiveFrame({ type: 'interaction', session_id: 'session', agent_id: 'main', interaction_id: 'second',
    kind: 'approval', status: 'pending', request: { action: 'Run', description: 'Confirm' } });
  const current = source.listPendingInteractions('session', '');
  assert.equal(gates.length, 2);
  gates[0].resolve(response(200, { code: 0, data: { items: [] } }));
  assert.deepEqual(await old, []);
  const duplicate = source.listPendingInteractions('session', '');
  assert.equal(duplicate, current);
  gates[1].resolve(response(200, { code: 0, data: { items: [{ interaction_id: 'second', kind: 'approval',
    request: { action: 'Run', description: 'Confirm' } }] } }));
  assert.deepEqual((await current).map((item) => item.interactionId), ['second']);
  assert.equal(gates.length, 2);
});
