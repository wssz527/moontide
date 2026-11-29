const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { dirname, join } = require('node:path');
const { setImmediate: nextTick } = require('node:timers/promises');
const { test } = require('node:test');

const sdk = process.env.DEVECO_SDK_HOME || '/Applications/DevEco-Studio.app/Contents/sdk';
const ts = require(join(sdk, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const servicesDirectory = join(__dirname, '../src/main/ets/services');
const networkDirectory = join(__dirname, '../../../commons/core_network/src/main/ets');
const compiled = new Map();

function compile(file) {
  if (!compiled.has(file)) {
    const { outputText } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file.replace(/\.ets$/, '.ts'),
      compilerOptions: {
        module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
        // Match ArkTS's constructor assignments, which do not infer names for field arrows.
        useDefineForClassFields: file !== join(servicesDirectory, 'RemoteNotificationCoordinator.ets')
      }
    });
    compiled.set(file, new Function('require', 'exports', 'canIUse', 'setTimeout', 'clearTimeout', 'ObservedV2', 'Trace',
      outputText));
  }
  return compiled.get(file);
}

function deferred() {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { promise, resolve };
}

function clock() {
  let nextId = 0;
  let now = 0;
  const scheduled = new Map();
  return {
    set: (callback, delay) => { scheduled.set(++nextId, { callback, dueAt: now + delay }); return nextId; },
    clear: id => scheduled.delete(id),
    delays: () => [...scheduled.values()].map(entry => entry.dueAt - now),
    runNext: async () => {
      const [id, entry] = [...scheduled].sort((a, b) => a[1].dueAt - b[1].dueAt)[0];
      scheduled.delete(id);
      now = entry.dueAt;
      entry.callback();
      await nextTick();
    }
  };
}

function httpResponse(statusCode, body) {
  return { statusCode, headers: {}, toString: () => JSON.stringify(body) };
}

function ok(data) {
  return httpResponse(200, { code: 0, data });
}

function createLiveNetwork(timers) {
  const origin = 'http://localhost:3000';
  const requests = [];
  const modules = new Map();
  let focus;
  let socketHandlers;
  let handleRequest;
  let websocketEnabled = false;
  const kit = {
    '@kit.ArkTS': { JSON, util: { generateRandomUUID: randomUUID } },
    '@kit.ArkUI': { AppStorageV2: { connect: (_type, _key, init) => (focus ??= init()) } },
    '@kit.PerformanceAnalysisKit': { hilog: { warn() {}, info() {}, error() {} } },
    '@kit.RemoteCommunicationKit': { rcp: {
      Request: class {
        constructor(url, method) { this.url = url; this.method = method; }
      },
      createSession: () => ({
        close() {},
        async fetch(request) {
          const { pathname } = new URL(request.url);
          requests.push(pathname);
          if (handleRequest !== undefined) {
            const response = handleRequest(pathname);
            if (response !== undefined) return response;
          }
          if (pathname === '/api/v1/meta') {
            return ok({ server_version: '2.7.2', capabilities: { websocket: websocketEnabled } });
          }
          if (pathname === '/api/v1/healthz') return ok({ ok: true });
          if (pathname === '/api/v1/sessions') return ok({ items: [] });
          assert.fail(`Unexpected RCP request ${request.method} ${request.url}`);
        }
      })
    } },
    '@kit.NetworkKit': { webSocket: {
      createWebSocket() {
        socketHandlers = new Map();
        return {
          on: (event, callback) => socketHandlers.set(event, callback),
          off: event => socketHandlers.delete(event),
          connect: async () => {},
          close: async () => {}
        };
      }
    } }
  };
  const load = file => {
    if (modules.has(file)) return modules.get(file);
    const exports = {};
    modules.set(file, exports);
    compile(file)(name => {
      if (name.startsWith('.')) return load(join(dirname(file), `${name}.ets`));
      assert.ok(kit[name], name);
      return kit[name];
    }, exports, () => true, timers.set, timers.clear, target => target, () => {});
    return exports;
  };
  const { LiveRemoteDataSource } = load(join(networkDirectory, 'datasource/LiveRemoteDataSource.ets'));
  const { getWorkspaceFocusStore } = load(join(networkDirectory, 'store/WorkspaceFocusStore.ets'));
  const protocol = load(join(networkDirectory, 'models/ProtocolEnvelope.ets'));
  const source = new LiveRemoteDataSource();
  return {
    source, focus: getWorkspaceFocusStore(), protocol, requests,
    replyWith: handler => { handleRequest = handler; },
    async select(websocket = false) {
      websocketEnabled = websocket;
      source.configureMode('live_local', 'mainland-cn', origin);
      await source.selectTarget('mac-a', '');
    },
    socketEvent(event, ...args) {
      const callback = socketHandlers?.get(event);
      assert.ok(callback, `Socket has no listener for ${event}`);
      callback(...args);
    }
  };
}

const monitorErrorDetails = {
  '130001': 'path must be string or Array of string.',
  '130002': 'the monitorFunc is illegal, monitorFunc must be function or but cannot be an anonymous function.'
};

function monitorError(operation, code) {
  return { code, message: `${operation} failed because ${monitorErrorDetails[code]}` };
}

function checkMonitorArguments(operation, paths, notify) {
  if (typeof paths !== 'string' && !Array.isArray(paths)) throw monitorError(operation, '130001');
  if (typeof notify !== 'function' || !notify.name) throw monitorError(operation, '130002');
}

function fixture(withLiveNetwork = false) {
  const publications = [];
  const cancellations = [];
  const approvals = [];
  const views = [];
  const reads = [];
  const diagnostics = [];
  const monitors = new Map();
  const monitorCalls = [];
  function recordMonitor(owner, paths, callback) {
    if (!monitors.has(owner)) monitors.set(owner, new Map());
    const registrations = monitors.get(owner);
    if (!registrations.has(callback.name)) registrations.set(callback.name, { callback, paths: new Set() });
    for (const path of paths) registrations.get(callback.name).paths.add(path);
  }
  function monitoredFields(owner) {
    return new Map([...(monitors.get(owner)?.values() ?? [])].flatMap(({ callback, paths }) =>
      [...paths].map(path => [path.split('.').at(-1), callback])));
  }
  function notifyMonitors(store, field) {
    for (const [owner, registrations] of monitors) {
      for (const { callback, paths } of registrations.values()) {
        if ([...paths].some(path => {
          const parts = path.split('.');
          return parts.pop() === field && parts.reduce((target, part) => target?.[part], owner) === store;
        })) callback.call(owner, { dirty: [field] });
      }
    }
  }
  const timers = clock();
  const network = withLiveNetwork ? createLiveNetwork(timers) : undefined;
  const focus = network?.focus ?? {
    activeDeviceId: 'mac-a', activeDataSourceMode: 'live_relay', activeRelayRegion: 'mainland-cn',
    activeSessionId: 'session-a', activeSessionTitle: '当前会话', activeHostId: '',
    appInForeground: true, connectionHealth: 'online', activeLocalOrigin: '', hasRunningSession: false,
    pendingJumpSeq: 0, remoteFocusRevision: 0,
    selectSession(workspaceId, cwd, id, title, hostId) {
      Object.assign(this, { activeWorkspaceId: workspaceId, activeWorkspaceName: cwd, activeSessionId: id,
        activeSessionTitle: title, activeHostId: hostId });
      this.remoteFocusRevision += 1;
    },
    requestJumpToSession(sessionId, interactionId, hostId) {
      Object.assign(this, { pendingJumpSessionId: sessionId, pendingJumpInteractionId: interactionId,
        pendingJumpHostId: hostId });
      this.pendingJumpSeq += 1;
    },
    clearPendingJump() { this.pendingJumpSessionId = this.pendingJumpInteractionId = this.pendingJumpHostId = ''; },
    closeSideChatModal() {}, closeSubagentModal() {}, closeAuthLoginSheet() {}
  };
  for (const [key, initial] of [['liveViewRuntimeStatus', 'idle'], ['liveViewStatusDetail', '']]) {
    let value = initial;
    Object.defineProperty(focus, key, {
      get: () => value,
      set(next) {
        if (value !== next) {
          value = next;
          queueMicrotask(() => notifyMonitors(focus, key));
        }
      }
    });
  }
  const prefs = { notifyTaskComplete: true, notifyInteraction: true, notifyBackgroundOnly: true, liveViewEnabled: true };
  const api = {
    listSessions: async () => ({ items: [], unavailableHosts: [] }),
    getSession: async () => { throw new Error('Unexpected session read'); },
    listPendingInteractions: async () => [],
    isNotificationEnabled: async () => true,
    isLiveViewEnabled: async () => true,
    requestEnableNotification: async () => assert.fail('Unexpected permission prompt'),
    getWantAgent: async info => info,
    publish: async () => {},
    startLiveView: async () => ({ resultCode: 0 }),
    stopLiveView: async () => ({ resultCode: 0 })
  };
  let accountId = 'account-a';
  const wsListeners = new Set();
  const healthListeners = new Set();
  let subscriber;
  const ds = network?.source ?? {
    getActiveTarget: () => ({ deviceId: focus.activeDeviceId }),
    getMode: () => focus.activeDataSourceMode,
    getRegion: () => focus.activeRelayRegion,
    selectTarget: async (deviceId, hostId) => { focus.activeDeviceId = deviceId; focus.activeHostId = hostId; },
    addWsListener: listener => wsListeners.add(listener), removeWsListener: listener => wsListeners.delete(listener),
    addConnectionHealthListener: listener => healthListeners.add(listener),
    removeConnectionHealthListener: listener => healthListeners.delete(listener),
    listSessions: async query => { reads.push(['list', query]); return api.listSessions(query); },
    getSession: async (id, _includeHosts, host) => { reads.push(['session', id, host]); return api.getSession(id, host); },
    listPendingInteractions: async (id, host) => { reads.push(['pending', id, host]); return api.listPendingInteractions(id, host); },
    respondApproval: async (...request) => { approvals.push(request); }
  };
  const captureRemoteSource = (sessionId = focus.activeSessionId, hostId = focus.activeHostId) => ({
    source: ds, mode: ds.getMode(), region: ds.getRegion(), accountId: ds.getMode() === 'live_relay' ? accountId : '',
    deviceId: ds.getActiveTarget().deviceId, hostId, sessionId, sourceRevision: ds.getTargetRevision?.() ?? 0,
    focusRevision: focus.remoteFocusRevision
  });
  const isRemoteSourceCurrent = (snapshot, sameFocus = true) => {
    const current = captureRemoteSource();
    return ['source', 'mode', 'region', 'accountId', 'deviceId', 'sourceRevision']
      .every(key => current[key] === snapshot[key]) && (!sameFocus || current.focusRevision === snapshot.focusRevision);
  };
  const imports = {
    '@kit.AbilityKit': {
      UIAbility: class {},
      ConfigurationConstant: {
        ColorMode: { COLOR_MODE_NOT_SET: -1, COLOR_MODE_DARK: 0, COLOR_MODE_LIGHT: 1 }
      },
      wantAgent: {
      OperationType: { START_ABILITY: 'open', SEND_COMMON_EVENT: 'broadcast' },
      WantAgentFlags: { CONSTANT_FLAG: 1 }, getWantAgent: info => api.getWantAgent(info)
    } },
    '@kit.ArkTS': { util: { generateRandomUUID: randomUUID } },
    '@kit.ArkUI': { UIUtils: {
      addMonitor: (owner, paths, notify) => {
        const fields = [].concat(paths);
        monitorCalls.push(['add', fields[0].split('.').at(-1), notify, owner]);
        checkMonitorArguments('addMonitor', paths, notify);
        api.addMonitor?.(owner, fields, notify);
        recordMonitor(owner, fields, notify);
      },
      clearMonitor: (owner, paths, notify) => {
        const fields = [].concat(paths);
        monitorCalls.push(['clear', fields[0].split('.').at(-1), notify, owner]);
        checkMonitorArguments('clearMonitor', paths, notify);
        api.clearMonitor?.(owner, fields, notify);
        const registrations = monitors.get(owner);
        const registration = registrations?.get(notify.name);
        for (const path of fields) registration?.paths.delete(path);
      }
    } },
    '@kit.BasicServicesKit': { deviceInfo: { apiAvailable: () => true }, commonEventManager: {
      createSubscriber: async info => { assert.equal(info.publisherBundleName, 'com.kimi.code.remote'); return info; },
      subscribe: (_info, callback) => { subscriber = callback; }, unsubscribe: () => { subscriber = undefined; }
    } },
    '@kit.LiveViewKit': { liveViewManager: {
      isLiveViewEnabled: () => api.isLiveViewEnabled(),
      LifeCycleMode: { AUTO_STOP_WHEN_APP_TERMINATE: 1 },
      CapsuleType: { CAPSULE_TYPE_TEXT: 1 }, LayoutType: { LAYOUT_TYPE_PICKUP: 4 },
      startLiveView: async view => { views.push(['start', view]); return api.startLiveView(view); },
      updateLiveView: async view => { views.push(['update', view]); return { resultCode: 0 }; },
      stopLiveView: async view => { views.push(['stop', view]); return api.stopLiveView(view); }
    } },
    '@kit.NotificationKit': { notificationManager: {
      isNotificationEnabled: () => api.isNotificationEnabled(),
      requestEnableNotification: () => api.requestEnableNotification(),
      publish: async request => { publications.push(request); await api.publish(request); },
      cancel: async id => { cancellations.push(id); },
      SlotType: { SERVICE_INFORMATION: 2 }, ContentType: { NOTIFICATION_CONTENT_BASIC_TEXT: 0 }
    } },
    '@kit.PerformanceAnalysisKit': { hilog: { info() {}, warn: (...args) => diagnostics.push(args.slice(3)) } },
    '@kimi/core_network': {
      ConnectionHealthState: { ONLINE: 'online', DISCONNECTED: 'disconnected', HOST_SLEEPING: 'host_sleeping' },
      RemoteApiError: class RemoteApiError extends Error {}, RemoteErrorCode: { SESSION_NOT_FOUND: 40401 },
      ...network?.protocol,
      getWorkspaceFocusStore: () => focus,
      DataSourceProvider: { getActiveDataSource: () => ds, captureRemoteSource, isRemoteSourceCurrent }
    },
    '@kimi/feat_chat': { resolveApprovalRisk: interaction => interaction.approvalRequest?.toolName === 'ExitPlanMode'
      ? 'plan_review' : interaction.risk ?? 'normal' }
  };
  for (const name of ['LiveViewBridge', 'NotificationSessionRoute', 'RemoteNotificationCoordinator']) {
    const exports = {};
    compile(join(servicesDirectory, `${name}.ets`))(module => { assert.ok(imports[module], module); return imports[module]; }, exports,
      capability => api.canIUse?.(capability) ?? true, timers.set, timers.clear, target => target, () => {});
    imports[`./${name}`] = exports;
  }
  const { LiveViewBridge } = imports['./LiveViewBridge'];
  const { RemoteNotificationCoordinator } = imports['./RemoteNotificationCoordinator'];
  const createCoordinator = () => new RemoteNotificationCoordinator(
    { abilityInfo: { bundleName: 'com.kimi.code.remote' } }, focus, prefs);
  const coordinator = createCoordinator();
  return {
    coordinator, createCoordinator, LiveViewBridge, focus, prefs, api, publications, cancellations, approvals, views, reads,
    timers, network, diagnostics, monitorCalls, recordMonitor, monitoredFields, notifyMonitors,
    get monitors() { return monitoredFields(monitorCalls[0]?.[3]); },
    routes: imports['./NotificationSessionRoute'],
    provider: imports['@kimi/core_network'].DataSourceProvider,
    setAccount: value => { accountId = value; },
    loadAbility: (vault = {}, options = {}) => {
      const privacyAgreed = options.privacyAgreed ?? true;
      focus.privacyConsentAccepted = privacyAgreed;
      focus.privacyConsentCheckReady = true;
      const hostedConsent = options.hostedConsent ?? false;
      const disabledHosted = [];
      const chatResets = [];
      const sideChatCloses = [];
      const bridgeExports = {};
      compile(join(servicesDirectory, 'PrivacyConsentBridge.ets'))(() => assert.fail('unexpected import'), bridgeExports,
        capability => api.canIUse?.(capability) ?? true, timers.set, timers.clear);
      const shellControlsExports = {};
      compile(join(servicesDirectory, '../shells/ShellControls.ets'))(name => {
        if (name === '@kit.IMEKit') {
          return { inputMethod: { getController: () => ({ stopInputSession: async () => {} }) } };
        }
        assert.ok(imports[name], name);
        return imports[name];
      }, shellControlsExports, capability => api.canIUse?.(capability) ?? true, timers.set, timers.clear);
      const abilityPrefs = options.prefs ?? {
        ...prefs,
        dataSourceMode: 'live_relay',
        relayRegion: 'mainland-cn',
        localServerOrigin: '',
        lastSelectedDeviceId: '',
        lastSelectedSessionId: '',
        lastLiveDeviceId: '',
        lastLiveDeviceAlias: '',
        privacyAgreedVersion: privacyAgreed ? '2026-11-27-v1' : '',
        privacyLocallyRevoked: false,
        privacyCredentialCleanupPending: false,
        hasAgreedPrivacyPolicy() { return this.privacyAgreedVersion === '2026-11-27-v1'; },
        agreePrivacyPolicy() { this.privacyAgreedVersion = '2026-11-27-v1'; this.privacyLocallyRevoked = false; },
        revokePrivacyPolicy() { this.privacyAgreedVersion = ''; this.privacyLocallyRevoked = true; }
      };
      const exports = {};
      const modules = {
        ...imports,
        '@kit.AppGalleryKit': {
          privacyManager: {
            AppPrivacyMgmtType: { FULL_MODE: 0 },
            AppPrivacyType: { PRIVACY_AGREEMENT: 0 },
            AppPrivacyResultType: { FULL_MODE_AGREED: 1, DISAGREED: 0 },
            getAppPrivacyMgmtInfo: () => ({ type: hostedConsent ? 0 : 1 }),
            getAppPrivacyResult: () => hostedConsent ? [{ type: 0, result: 1 }] : [],
            disableService: () => { disabledHosted.push(true); }
          }
        },
        '@kit.ArkUI': { ...imports['@kit.ArkUI'], ...options.arkUi },
        '@kit.PerformanceAnalysisKit': {
          hilog: { ...imports['@kit.PerformanceAnalysisKit'].hilog, info: options.onInfo ?? (() => {}) }
        },
        '@kimi/core_design': options.design ?? {},
        '@kimi/core_storage': {
          getAuthVault: () => vault,
          getAppPreferencesStore: () => abilityPrefs,
          saveAppPreferences: () => {}
        },
        '@kimi/feat_chat': {
          ...imports['@kimi/feat_chat'],
          getSharedChatStreamController: () => ({ resetForSourceChange: () => { chatResets.push(true); } })
        },
        '@kimi/feat_workspace': {
          closeAllActiveSideChats: () => { sideChatCloses.push(true); }
        },
        '../services/NotificationSessionRoute': imports['./NotificationSessionRoute'],
        '../services/PrivacyConsentBridge': bridgeExports,
        '../services/RemoteNotificationCoordinator': imports['./RemoteNotificationCoordinator'],
        '../shells/ShellControls': shellControlsExports
      };
      const file = join(servicesDirectory, '../entryability/EntryAbility.ets');
      compile(file)(name => { assert.ok(modules[name], name); return modules[name]; }, exports,
        capability => api.canIUse?.(capability) ?? true, timers.set, timers.clear);
      const ability = new exports.default();
      ability._privacyBridge = bridgeExports.privacyConsentBridge;
      ability._abilityPrefs = abilityPrefs;
      ability._chatResets = chatResets;
      ability._sideChatCloses = sideChatCloses;
      ability._disabledHosted = disabledHosted;
      return ability;
    },
    emit: (frame, sourceHostId) => {
      for (const listener of network ? [coordinator] : wsListeners) listener.onFrame(frame, sourceHostId);
    },
    reconnect: sourceHostId => {
      for (const listener of network ? [coordinator] : wsListeners) listener.onConnectionReady(2, true, sourceHostId);
    },
    connect: value => {
      focus.connectionHealth = value;
      for (const listener of healthListeners) listener.onHealthChanged(value);
    },
    changeFocus: (key, value, notify = true) => { focus[key] = value; if (notify) notifyMonitors(focus, key); },
    broadcast: (action, parameters) => subscriber(undefined, { event: action, parameters }),
    choose: (notify, title, overrides = {}) => {
      const want = notify.actionButtons.find(button => button.title === title).wantAgent.wants[0];
      subscriber(undefined, { event: want.action, parameters: { ...want.parameters, ...overrides } });
    },
    completions: () => publications.filter(request => request.content.normal.title === '任务已完成'),
    notificationsFor: session => publications.filter(request => request.wantAgent.wants[0].parameters.sessionId === session),
    stopCount: () => views.filter(([event]) => event === 'stop').length
  };
}

async function liveFixture(t, websocket = false) {
  const f = fixture(true);
  t.after(() => {
    f.coordinator.dispose();
    f.network.source.dispose();
  });
  await f.network.select(websocket);
  if (websocket) f.network.socketEvent('open');
  f.coordinator.start();
  await nextTick();
  return f;
}

function timestamp(order) {
  return new Date(1770000000000 + 1000 * order).toISOString();
}

function summary(id, hostId, activity, pendingInteraction, order, archived = false) {
  return { id, hostId, title: id, activity, pendingInteraction, updatedAt: timestamp(order), archived };
}

function sessionReply(id, hostId, activity, pendingInteraction, order) {
  return ok({ id, host_id: hostId, title: id, activity, pending_interaction: pendingInteraction, updated_at: timestamp(order) });
}

function sessionFrame(id, hostId, activity, pendingInteraction, order) {
  return { type: 'session', change: 'updated', eventCreatedAt: timestamp(order),
    session: summary(id, hostId, activity, pendingInteraction, order) };
}

function turnFrame(type, sessionId, turnId, order) {
  return { type, sessionId, agentId: 'main', eventCreatedAt: timestamp(order), turn: {
    turnId, kind: 'agent', status: type === 'turn.started' ? 'running' : 'ended', outcome: 'completed'
  } };
}

function emitMainAgentReplay(f, sessionId, order) {
  f.emit({ type: 'turns', sessionId, agentId: 'main', eventCreatedAt: timestamp(order),
    turns: [{ turnId: 'historical-turn', kind: 'agent', status: 'ended' }] });
  f.emit({ type: 'agent', sessionId, agentId: 'main', eventCreatedAt: timestamp(order), status: 'idle', compacting: false });
}

function interaction(id, kind, order, risk) {
  return { interactionId: id, kind, risk, status: 'pending', createdAt: timestamp(order),
    approvalRequest: kind === 'approval' ? { toolName: 'Bash', action: '执行构建',
      expiresAt: new Date(Date.now() + 60_000).toISOString() } : undefined,
    questionRequest: kind === 'question' ? { questions: [{ question: '选择开发分支？' }] } : undefined };
}

function interactionFrame(sessionId, request, order) {
  return { type: 'interaction', sessionId, agentId: 'main', eventCreatedAt: timestamp(order), interaction: request };
}

const presentation = key => ({ key, title: '会话', status: '运行中', detail: '查看进度', open: async () => ({}) });

const notificationObservers = new Map([
  ['activeDeviceId', 'notification target'],
  ['appInForeground', 'notification visibility'],
  ['activeSessionId', 'notification session'],
  ['notifyTaskComplete', 'notification preferences'],
  ['liveViewRuntimeStatus', 'live view status']
]);

test('the notification coordinator avoids unsupported ArkTS function binding and expressions', () => {
  const file = join(servicesDirectory, 'RemoteNotificationCoordinator.ets');
  const source = ts.createSourceFile(file, readFileSync(file, 'utf8'), ts.ScriptTarget.Latest);
  function check(node) {
    if (ts.isPropertyAccessExpression(node)) assert.notEqual(node.name.text, 'bind');
    if (ts.isElementAccessExpression(node) && ts.isStringLiteral(node.argumentExpression)) {
      assert.notEqual(node.argumentExpression.text, 'bind');
    }
    assert.equal(ts.isFunctionExpression(node), false);
    ts.forEachChild(node, check);
  }
  check(source);
});

test('all five ArkUI observers register named methods with the observed receiver and clear the same references', t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.coordinator.start();
  const added = f.monitorCalls.slice();
  assert.deepEqual(added.map(([, field]) => field), [...notificationObservers.keys()]);
  assert.equal(new Set(added.map(([, , callback]) => callback.name)).size, added.length);
  for (const [, field, callback, owner] of added) {
    assert.equal(owner, f.coordinator);
    assert.equal(f.monitors.get(field), callback);
    assert.equal(Object.getPrototypeOf(owner)[callback.name], callback);
    assert.doesNotThrow(() => callback.call(owner, { dirty: [field] }));
  }
  f.coordinator.start();
  assert.deepEqual(f.monitorCalls, added);
  f.coordinator.dispose();
  assert.deepEqual(f.monitorCalls.slice(added.length), added.map(([, ...args]) => ['clear', ...args]));
  assert.equal(f.monitors.size, 0);
  assert.deepEqual(f.diagnostics, []);
});

test('coordinators sharing stores receive their own callbacks and disposal suppresses late deliveries', t => {
  const f = fixture();
  const first = f.coordinator;
  const second = f.createCoordinator();
  t.after(() => { first.dispose(); second.dispose(); });
  first.start();
  second.start();
  const firstCallbacks = f.monitorCalls.filter(([, , , owner]) => owner === first);
  const secondCallbacks = f.monitorCalls.filter(([, , , owner]) => owner === second);
  assert.equal(firstCallbacks.length, 5);
  assert.equal(secondCallbacks.length, 5);
  const calls = [];
  for (const coordinator of [first, second]) {
    for (const method of ['syncTarget', 'refreshPresentations', 'maybeRequestNotificationPermission',
      'refreshInteractionNotifications']) {
      coordinator[method] = () => calls.push([coordinator, method]);
    }
  }
  f.notifyMonitors(f.focus, 'activeDeviceId');
  f.notifyMonitors(f.focus, 'activeHostId');
  f.notifyMonitors(f.prefs, 'notifyInteraction');
  f.notifyMonitors(f.focus, 'liveViewStatusDetail');
  assert.deepEqual(calls, [
    [first, 'syncTarget'], [second, 'syncTarget'],
    [first, 'refreshPresentations'], [second, 'refreshPresentations'],
    [first, 'maybeRequestNotificationPermission'], [first, 'refreshPresentations'],
    [second, 'maybeRequestNotificationPermission'], [second, 'refreshPresentations'],
    [first, 'refreshInteractionNotifications'], [second, 'refreshInteractionNotifications']
  ]);
  f.api.clearMonitor = (_owner, paths) => { if (paths[0] === 'focus.activeDeviceId') throw Error('clear failed'); };
  first.dispose();
  calls.length = 0;
  for (const [, field, callback, owner] of firstCallbacks) callback.call(owner, { dirty: [field] });
  assert.deepEqual(calls, []);
  f.notifyMonitors(f.focus, 'activeDeviceId');
  f.changeFocus('appInForeground', false);
  assert.deepEqual(calls, [[second, 'syncTarget'], [second, 'maybeRequestNotificationPermission'],
    [second, 'refreshPresentations']]);
  assert.deepEqual(f.monitorCalls.filter(([action, , , owner]) => action === 'clear' && owner === first),
    firstCallbacks.map(([, ...args]) => ['clear', ...args]));
  assert.equal(f.monitoredFields(second).size, 16);
});

for (const [failedField, name] of notificationObservers) {
  test(`a failed ${name} observer leaves the other observers installed and is retried after startup`, async t => {
    const f = fixture();
    t.after(() => f.coordinator.dispose());
    let fail = true;
    const error = monitorError('addMonitor', '130001');
    f.api.addMonitor = (_owner, fields) => {
      if (fields[0].endsWith(`.${failedField}`) && fail) {
        f.coordinator.start();
        throw error;
      }
    };
    f.coordinator.start();
    assert.deepEqual(f.diagnostics, [[`observe ${name}`, error.code, error.message]]);
    assert.deepEqual(f.monitorCalls.map(([action, field]) => [action, field]),
      [...notificationObservers.keys()].map(field => ['add', field]));
    const installed = new Map(f.monitors);
    for (const field of notificationObservers.keys()) assert.equal(installed.has(field), field !== failedField);
    fail = false;
    f.coordinator.start();
    f.coordinator.start();
    assert.equal(f.monitorCalls.length, notificationObservers.size);
    await f.timers.runNext();
    assert.deepEqual(f.monitorCalls.map(([, field]) => field), [...notificationObservers.keys(), failedField]);
    for (const [field, listener] of installed) assert.equal(f.monitors.get(field), listener);
    assert.equal(f.monitors.get(failedField), f.monitorCalls.find(([, field]) => field === failedField)[2]);
    assert.equal(f.reads.filter(([kind]) => kind === 'list').length, 1);
  });
}

for (const [trigger, recover] of [
  ['connection health', f => f.connect('online')],
  ['connection ready', f => f.reconnect()],
  ['foreground', f => { f.changeFocus('appInForeground', false); f.changeFocus('appInForeground', true); }]
]) {
  test(`${trigger} recovers a failed observer after the startup retry`, async t => {
    const f = fixture();
    t.after(() => f.coordinator.dispose());
    let fail = true;
    const error = monitorError('addMonitor', '130002');
    f.api.addMonitor = (_owner, fields) => {
      if (fields[0] === 'prefs.notifyTaskComplete' && fail) throw error;
    };
    f.coordinator.start();
    f.connect('online');
    f.reconnect();
    f.emit(sessionFrame('session-b', '', 'running', undefined, 1));
    assert.equal(f.monitorCalls.length, notificationObservers.size);
    await f.timers.runNext();
    assert.equal(f.monitors.has('notifyTaskComplete'), false);
    assert.deepEqual(f.timers.delays(), []);
    assert.deepEqual(f.diagnostics, [['observe notification preferences', error.code, error.message]]);
    fail = false;
    recover(f);
    assert.equal(f.monitors.has('notifyTaskComplete'), true);
    assert.deepEqual(f.monitorCalls.slice(notificationObservers.size).map(([action, field]) => [action, field]),
      [['add', 'notifyTaskComplete'], ['add', 'notifyTaskComplete']]);
  });
}

test('unexpected registration errors clean up a partial observer and dispose cancels retries', async () => {
  const f = fixture();
  f.api.addMonitor = (owner, fields, callback) => {
    if (fields[0] === 'focus.appInForeground') {
      f.recordMonitor(owner, fields, callback);
      throw new Error('internal error');
    }
  };
  f.coordinator.start();
  assert.equal(f.monitors.has('appInForeground'), false);
  const failedCallback = f.monitorCalls.find(([action, field]) => action === 'add' && field === 'appInForeground')[2];
  assert.deepEqual(f.monitorCalls.filter(([action]) => action === 'clear'),
    [['clear', 'appInForeground', failedCallback, f.coordinator]]);
  const error = monitorError('clearMonitor', '130002');
  f.api.clearMonitor = (_owner, fields) => {
    if (fields[0] === 'focus.activeDeviceId') throw error;
  };
  f.coordinator.dispose();
  assert.deepEqual(f.timers.delays(), []);
  assert.deepEqual(f.monitorCalls.filter(([action]) => action === 'clear').map(([, field]) => field),
    ['appInForeground', ...[...notificationObservers.keys()].filter(field => field !== 'appInForeground')]);
  assert.equal(f.monitors.has('notifyTaskComplete'), false);
  assert.equal(f.monitors.has('liveViewRuntimeStatus'), false);
  const callsBefore = f.monitorCalls.length;
  f.coordinator.start();
  await nextTick();
  assert.equal(f.monitorCalls.length, callsBefore);
  assert.deepEqual(f.diagnostics, [
    ['observe notification visibility', '-1', '[redacted]'],
    ['remove notification target listener', error.code, error.message]
  ]);
});

test('foreground suppression is scoped to the current session and SSH host', async () => {
  const f = fixture();
  f.coordinator.start();
  await nextTick();
  f.emit(turnFrame('turn.started', 'session-a', 'turn-a', 1));
  f.emit(interactionFrame('session-a', interaction('approval-a', 'approval', 2), 2));
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'none', 2));
  const pending = interaction('approval-b', 'approval', 3);
  f.emit(interactionFrame('session-b', pending, 3));
  f.emit(interactionFrame('session-b', interaction('question-b', 'question', 4), 4));
  await nextTick();
  assert.equal(f.notificationsFor('session-a').length, 0);
  assert.equal(f.notificationsFor('session-b').length, 2);
  const approval = f.notificationsFor('session-b').find(request => request.actionButtons?.length > 0);
  assert.deepEqual(approval.actionButtons.map(button => button.title), ['允许', '拒绝']);
  f.api.listPendingInteractions = async () => [pending];
  assert.equal(approval.wantAgent.wants[0].parameters.hostId, 'ssh-b');
  f.choose(approval, '拒绝', { nonce: 'invalid' });
  f.choose(approval, '拒绝');
  f.choose(approval, '允许');
  await nextTick();
  assert.deepEqual(f.approvals, [['session-b', 'approval-b', { kind: 'approval', decision: 'rejected' }, 'ssh-b']]);
  assert.ok(f.cancellations.includes(approval.id));
  f.emit(sessionFrame('session-b', 'ssh-b', 'idle', 'none', 5));
  f.emit(turnFrame('turn.ended', 'session-a', 'turn-a', 6));
  await nextTick();
  assert.equal(f.completions().length, 1);
  assert.equal(f.completions()[0].wantAgent.wants[0].parameters.sessionId, 'session-b');

  f.changeFocus('activeHostId', 'different-host');
  f.emit(interactionFrame('session-a', interaction('approval-other-host', 'approval', 7), 7));
  await nextTick();
  assert.equal(f.notificationsFor('session-a').length, 1);
  assert.equal(f.notificationsFor('session-a')[0].wantAgent.wants[0].parameters.hostId, '');
  f.changeFocus('activeHostId', '');
  f.changeFocus('appInForeground', false);
  f.emit(interactionFrame('session-a', interaction('question-background', 'question', 8), 8));
  await nextTick();
  assert.equal(f.notificationsFor('session-a').length, 2);
  f.coordinator.dispose();
});

test('moving into the destination session during WantAgent creation suppresses both notice types', async () => {
  const f = fixture();
  const want = deferred();
  f.coordinator.start();
  await nextTick();
  f.prefs.liveViewEnabled = false;
  f.api.getWantAgent = async info => { await want.promise; return info; };
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'none', 1));
  f.emit(interactionFrame('session-b', interaction('question-b', 'question', 2), 2));
  f.emit(sessionFrame('session-c', 'ssh-b', 'turn', 'none', 1));
  f.emit(sessionFrame('session-c', 'ssh-b', 'idle', 'none', 2));
  await nextTick();
  f.changeFocus('activeHostId', 'ssh-b');
  f.changeFocus('activeSessionId', 'session-b');
  want.resolve();
  await nextTick();
  assert.equal(f.notificationsFor('session-b').length, 0);
  assert.equal(f.completions().length, 1);

  const finishWant = deferred();
  f.api.getWantAgent = async info => { await finishWant.promise; return info; };
  f.emit(sessionFrame('session-c', 'ssh-b', 'turn', 'none', 3));
  f.emit(sessionFrame('session-c', 'ssh-b', 'idle', 'none', 4));
  await nextTick();
  f.changeFocus('activeSessionId', 'session-c');
  finishWant.resolve();
  await nextTick();
  assert.equal(f.completions().length, 1);
  f.coordinator.dispose();
});

test('same-device reconnect confirms missing busy rows individually and clears stale status', async () => {
  const f = fixture();
  f.coordinator.start();
  await nextTick();
  const approval = interaction('approval-b', 'approval', 2);
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'none', 1));
  f.emit(interactionFrame('session-b', approval, 2));
  await nextTick();
  const staleNotice = f.notificationsFor('session-b')[0];
  assert.equal(f.focus.hasRunningSession, true);
  assert.equal(f.focus.liveViewRuntimeStatus, 'active');
  f.connect('disconnected');
  f.api.getSession = async (id, host) => summary(id, host, 'idle', 'none', 3);
  f.api.listSessions = async () => ({ items: [], hasMore: true, unavailableHosts: [] });
  f.connect('online');
  f.connect('online');
  await nextTick();
  assert.deepEqual(f.reads.filter(([kind]) => kind === 'session'), [['session', 'session-b', 'ssh-b']]);
  assert.equal(f.reads.filter(([kind]) => kind === 'list').length, 2);
  assert.ok(f.cancellations.includes(staleNotice.id));
  assert.equal(f.focus.hasRunningSession, false);
  assert.equal(f.stopCount(), 1);
  assert.equal(f.focus.liveViewRuntimeStatus, 'idle');
  f.coordinator.dispose();
});

test('main-agent history and idle replay do not hide a background session that finished offline', async () => {
  const f = fixture();
  const details = deferred();
  f.coordinator.start();
  await nextTick();
  f.emit(sessionFrame('session-b', 'ssh-b', 'background', 'none', 1));
  await nextTick();
  f.connect('disconnected');
  f.api.getSession = () => details.promise;
  f.connect('online');
  await nextTick();
  assert.deepEqual(f.reads.filter(([kind]) => kind === 'session'), [['session', 'session-b', 'ssh-b']]);
  emitMainAgentReplay(f, 'session-b', 3);
  assert.equal(f.focus.hasRunningSession, true);
  details.resolve(summary('session-b', 'ssh-b', 'idle', 'none', 2));
  await nextTick();
  assert.equal(f.focus.hasRunningSession, false);
  assert.equal(f.focus.liveViewRuntimeStatus, 'idle');
  assert.equal(f.stopCount(), 1);
  assert.equal(f.completions().length, 1);
  f.coordinator.dispose();
});

test('reconnect waits for the session summary when a turn moved to background with approval offline', async () => {
  const f = fixture();
  const details = deferred();
  f.coordinator.start();
  await nextTick();
  f.emit(sessionFrame('session-b', '', 'turn', 'none', 1));
  await nextTick();
  f.connect('disconnected');
  f.api.getSession = () => details.promise;
  f.api.listPendingInteractions = async () => [interaction('offline-approval', 'approval', 2)];
  f.connect('online');
  await nextTick();
  assert.deepEqual(f.reads.filter(([kind]) => kind === 'session'), [['session', 'session-b', '']]);
  emitMainAgentReplay(f, 'session-b', 3);
  await nextTick();
  assert.equal(f.focus.hasRunningSession, true);
  assert.equal(f.completions().length, 0);
  assert.equal(f.stopCount(), 0);
  details.resolve(summary('session-b', '', 'background', 'approval', 2));
  await nextTick();
  assert.equal(f.focus.hasRunningSession, true);
  assert.equal(f.completions().length, 0);
  const [request] = f.notificationsFor('session-b');
  assert.equal(request.wantAgent.wants[0].parameters.interactionId, 'offline-approval');
  assert.equal(f.focus.liveViewStatusDetail, '等待审批');
  f.emit(sessionFrame('session-b', '', 'idle', 'none', 4));
  await nextTick();
  assert.equal(f.focus.hasRunningSession, false);
  assert.equal(f.completions().length, 1);
  assert.ok(f.cancellations.includes(request.id));
  f.coordinator.dispose();
});

test('main-agent replay during busy discovery still reveals background activity and approval', async () => {
  const f = fixture();
  const busy = deferred();
  f.focus.appInForeground = false;
  f.api.listSessions = () => busy.promise;
  f.api.listPendingInteractions = async () => [interaction('offline-approval', 'approval', 1)];
  f.coordinator.start();
  emitMainAgentReplay(f, 'session-a', 3);
  busy.resolve({ items: [summary('session-a', '', 'background', 'approval', 2)], unavailableHosts: [] });
  await nextTick();
  assert.deepEqual(f.reads.filter(([kind]) => kind === 'pending'), [['pending', 'session-a', '']]);
  assert.equal(f.focus.hasRunningSession, true);
  const [request] = f.notificationsFor('session-a');
  assert.equal(request.wantAgent.wants[0].parameters.interactionId, 'offline-approval');
  assert.equal(f.focus.liveViewStatusDetail, '等待审批');
  f.coordinator.dispose();
});

test('a live turn during busy discovery survives the older session activity while pending approval is loaded', async () => {
  const f = fixture();
  const busy = deferred();
  f.focus.appInForeground = false;
  f.api.listSessions = () => busy.promise;
  f.api.listPendingInteractions = async () => [interaction('existing-approval', 'approval', 1)];
  f.coordinator.start();
  f.emit(turnFrame('turn.started', 'session-a', 'fresh-turn', 3));
  busy.resolve({ items: [summary('session-a', '', 'idle', 'approval', 2)], unavailableHosts: [] });
  await nextTick();
  assert.equal(f.focus.hasRunningSession, true);
  const [request] = f.notificationsFor('session-a');
  assert.equal(request.wantAgent.wants[0].parameters.interactionId, 'existing-approval');
  assert.equal(f.completions().length, 0);
  f.coordinator.dispose();
});

test('an actual WebSocket HOST_SLEEPING signal invalidates a late primary-host reconciliation response', async t => {
  const f = await liveFixture(t, true);
  const details = deferred();
  let reads = 0;
  f.network.replyWith(path => {
    if (path === '/api/v1/sessions/session-b') {
      reads += 1;
      return reads === 1 ? details.promise : sessionReply('session-b', '', 'idle', 'none', 4);
    }
  });
  f.emit(sessionFrame('session-b', '', 'background', 'none', 1));
  f.emit(interactionFrame('session-b', interaction('pending-approval', 'approval', 2), 2));
  await nextTick();
  const [approval] = f.notificationsFor('session-b');
  f.network.socketEvent('close', undefined, { code: 1006, reason: 'socket closed' });
  await f.timers.runNext();
  f.network.socketEvent('open');
  await nextTick();
  assert.equal(reads, 1);
  f.network.socketEvent('close', undefined, { code: 1006, reason: 'HTTP 504' });
  assert.equal(f.focus.connectionHealth, 'host_sleeping');
  details.resolve(sessionReply('session-b', '', 'idle', 'none', 3));
  await nextTick();
  assert.equal(f.focus.hasRunningSession, true);
  assert.equal(f.focus.liveViewStatusDetail, '等待审批');
  assert.equal(f.stopCount(), 0);
  assert.equal(f.cancellations.includes(approval.id), false);
  assert.equal(f.completions().length, 0);

  await f.timers.runNext();
  f.network.socketEvent('open');
  await nextTick();
  assert.equal(f.focus.connectionHealth, 'online');
  assert.ok(reads > 1);
  assert.ok(f.cancellations.includes(approval.id));
  assert.equal(f.focus.hasRunningSession, false);
  assert.equal(f.focus.liveViewRuntimeStatus, 'idle');
  assert.equal(f.completions().length, 1);
});

test('SSH proxy 504 rejects locally while a primary HTTP 504 signals HOST_SLEEPING', async t => {
  const f = await liveFixture(t);
  const states = [];
  f.network.source.addConnectionHealthListener({ onHealthChanged: state => states.push(state) });
  const apiPath = '/api/v1/sessions/probe/interactions';
  const sshPath = `/api/v1/hosts/build%2Fhost/proxy${apiPath}`;
  f.network.replyWith(path => {
    if (path === sshPath) return httpResponse(504, { request_id: 'ssh-timeout' });
    if (path === apiPath) return httpResponse(504, { request_id: 'primary-timeout' });
  });
  const { RemoteApiError } = f.network.protocol;
  await assert.rejects(f.network.source.listPendingInteractions('probe', 'build/host'), error =>
    error instanceof RemoteApiError && error.httpStatus === 504 && error.requestId === 'ssh-timeout');
  assert.deepEqual(states, []);
  assert.equal(f.network.source.getConnectionHealth(), 'online');
  await assert.rejects(f.network.source.listPendingInteractions('probe', ''), error =>
    error instanceof RemoteApiError && error.httpStatus === 504 && error.requestId === 'primary-timeout');
  assert.deepEqual(states, ['host_sleeping']);
  assert.equal(f.focus.connectionHealth, 'host_sleeping');
  assert.deepEqual(f.network.requests.slice(-2), [sshPath, apiPath]);
});

test('an independently triggered SSH approval 504 does not invalidate a primary-host reconciliation', async t => {
  const f = await liveFixture(t);
  const primary = deferred();
  const ssh = deferred();
  const primaryPath = '/api/v1/sessions/primary';
  const sshPath = '/api/v1/hosts/ssh-flaky/proxy/api/v1/sessions/ssh-task/interactions';
  f.network.replyWith(path => {
    if (path === primaryPath) return primary.promise;
    if (path === sshPath) return ssh.promise;
  });
  f.emit(sessionFrame('primary', '', 'background', 'none', 1));
  f.emit(interactionFrame('primary', interaction('primary-approval', 'approval', 2), 2));
  await nextTick();
  const [approval] = f.notificationsFor('primary');
  f.network.source.disconnectRealtime();
  assert.equal(await f.network.source.checkHealth(''), true);
  await nextTick();
  assert.ok(f.network.requests.includes(primaryPath));
  const states = [];
  f.network.source.addConnectionHealthListener({ onHealthChanged: state => states.push(state) });

  f.emit(sessionFrame('ssh-task', 'ssh-flaky', 'idle', 'approval', 3));
  await nextTick();
  assert.ok(f.network.requests.includes(sshPath));
  assert.equal(f.cancellations.includes(approval.id), false);
  ssh.resolve(httpResponse(504, { request_id: 'independent-ssh-timeout' }));
  await nextTick();
  assert.deepEqual(states, []);
  assert.equal(f.focus.connectionHealth, 'online');

  primary.resolve(sessionReply('primary', '', 'idle', 'none', 4));
  await nextTick();
  assert.ok(f.cancellations.includes(approval.id));
  assert.equal(f.focus.hasRunningSession, false);
  assert.equal(f.focus.liveViewRuntimeStatus, 'idle');
  assert.deepEqual(f.completions().map(request => request.wantAgent.wants[0].parameters.sessionId), ['primary']);
  assert.equal(f.notificationsFor('ssh-task').length, 0);
});

test('a 504 in a reconciliation batch does not invalidate another SSH host or query listed unavailable hosts', async t => {
  const f = await liveFixture(t);
  const healthy = deferred();
  const flaky = deferred();
  const flakyPath = '/api/v1/hosts/ssh-flaky/proxy/api/v1/sessions/flaky';
  const healthyPath = '/api/v1/hosts/ssh-good/proxy/api/v1/sessions/healthy';
  f.network.replyWith(path => {
    if (path === '/api/v1/sessions') return ok({ items: [], unavailable_hosts: [{ host_id: 'ssh-down' }] });
    if (path === flakyPath) return flaky.promise;
    if (path === healthyPath) return healthy.promise;
  });
  f.emit(sessionFrame('listed-unavailable', 'ssh-down', 'background', 'none', 1));
  f.emit(sessionFrame('flaky', 'ssh-flaky', 'background', 'none', 1));
  f.emit(sessionFrame('healthy', 'ssh-good', 'background', 'none', 1));
  f.emit(interactionFrame('listed-unavailable', interaction('offline-approval', 'approval', 2), 2));
  f.emit(interactionFrame('healthy', interaction('healthy-approval', 'approval', 2), 2));
  await nextTick();
  const [unavailableNotice] = f.notificationsFor('listed-unavailable');
  const [healthyNotice] = f.notificationsFor('healthy');
  f.network.source.disconnectRealtime();
  assert.equal(await f.network.source.checkHealth(''), true);
  await nextTick();
  assert.deepEqual(f.network.requests.filter(path => path.includes('/proxy/')), [flakyPath, healthyPath]);
  const states = [];
  f.network.source.addConnectionHealthListener({ onHealthChanged: state => states.push(state) });
  flaky.resolve(httpResponse(504, { request_id: 'batch-ssh-timeout' }));
  await nextTick();
  assert.deepEqual(states, []);
  assert.equal(f.focus.connectionHealth, 'online');

  healthy.resolve(sessionReply('healthy', 'ssh-good', 'idle', 'none', 3));
  await nextTick();
  assert.ok(f.cancellations.includes(healthyNotice.id));
  assert.equal(f.cancellations.includes(unavailableNotice.id), false);
  assert.deepEqual(f.completions().map(request => request.wantAgent.wants[0].parameters.sessionId), ['healthy']);
  assert.equal(f.focus.hasRunningSession, true);
});

test('a coalesced primary-host approval refresh allows healthy SSH reconciliation in parallel', async () => {
  const f = fixture();
  const previousSnapshot = deferred();
  const currentSnapshot = deferred();
  let reads = 0;
  f.api.listPendingInteractions = () => (++reads === 1 ? previousSnapshot.promise : currentSnapshot.promise);
  f.api.getSession = async (id, host) => host === ''
    ? summary(id, host, 'turn', 'approval', 2) : summary(id, host, 'idle', 'none', 2);
  f.coordinator.start();
  await nextTick();
  f.emit(sessionFrame('ssh-session', 'ssh-a', 'turn', 'none', 1));
  f.emit(sessionFrame('primary-session', '', 'turn', 'approval', 1));
  f.connect('disconnected');
  f.connect('online');
  await nextTick();
  assert.equal(reads, 1);
  assert.deepEqual(f.reads.filter(([kind]) => kind === 'session'), [
    ['session', 'ssh-session', 'ssh-a'], ['session', 'primary-session', '']
  ]);
  assert.deepEqual(f.completions().map(request => request.wantAgent.wants[0].parameters.sessionId), ['ssh-session']);
  previousSnapshot.resolve([]);
  await nextTick();
  assert.equal(reads, 2);
  currentSnapshot.resolve([interaction('primary-approval', 'approval', 2)]);
  await nextTick();
  assert.equal(f.notificationsFor('primary-session').length, 1);
  f.coordinator.dispose();
});

test('reconnect preserves newer WebSocket activity and reconciles pending IDs in a still-running session', async () => {
  const f = fixture();
  f.coordinator.start();
  await nextTick();
  const oldApproval = interaction('old-approval', 'approval', 2);
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'none', 1));
  f.emit(interactionFrame('session-b', oldApproval, 2));
  f.emit(sessionFrame('session-c', 'ssh-c', 'turn', 'none', 1));
  f.emit(interactionFrame('session-c', interaction('old-question', 'question', 2), 2));
  await nextTick();
  const originalB = f.notificationsFor('session-b')[0];
  const originalC = f.notificationsFor('session-c')[0];
  const sessionB = deferred();
  const sessionC = deferred();
  f.api.getSession = id => id === 'session-b' ? sessionB.promise : sessionC.promise;
  const freshApproval = interaction('fresh-approval', 'approval', 5);
  f.api.listPendingInteractions = async id => id === 'session-b'
    ? [freshApproval] : [interaction('new-question', 'question', 3)];
  f.connect('connecting');
  f.connect('online');
  await nextTick();
  assert.equal(f.reads.filter(([kind]) => kind === 'session').length, 2);
  f.emit(turnFrame('turn.started', 'session-b', 'fresh-turn', 4));
  f.emit(interactionFrame('session-b', freshApproval, 5));
  sessionB.resolve(summary('session-b', 'ssh-b', 'idle', 'none', 3));
  sessionC.resolve(summary('session-c', 'ssh-c', 'turn', 'question', 3));
  await nextTick();
  assert.equal(f.focus.hasRunningSession, true);
  assert.ok(f.cancellations.includes(originalB.id));
  assert.ok(f.cancellations.includes(originalC.id));
  assert.equal(f.notificationsFor('session-b').length, 2);
  assert.equal(f.notificationsFor('session-c').length, 2);
  assert.equal(f.cancellations.includes(f.notificationsFor('session-b')[1].id), false);
  assert.equal(f.completions().length, 0);
  f.coordinator.dispose();
});

test('reconnect limits simultaneous fallback session reads', async () => {
  const f = fixture();
  f.prefs.liveViewEnabled = false;
  f.coordinator.start();
  await nextTick();
  for (let i = 0; i < 7; i += 1) {
    f.emit(sessionFrame(`tracked-${i}`, 'ssh-b', 'turn', 'none', 1));
  }
  const gate = deferred();
  const later = deferred();
  let active = 0;
  let peak = 0;
  let calls = 0;
  f.api.getSession = async (id, host) => {
    active += 1;
    peak = Math.max(peak, active);
    calls += 1;
    await (calls <= 4 ? gate.promise : later.promise);
    active -= 1;
    return summary(id, host, 'idle', 'none', 2);
  };
  f.connect('disconnected');
  f.connect('online');
  await nextTick();
  assert.equal(calls, 4);
  gate.resolve();
  await nextTick();
  assert.equal(calls, 7);
  assert.equal(peak, 4);
  later.resolve();
  await nextTick();
  assert.equal(f.focus.hasRunningSession, false);
  f.coordinator.dispose();
});

test('a rapid clear and replacement coalesces into one extra pending snapshot read', async () => {
  const f = fixture();
  const first = deferred();
  const second = deferred();
  f.coordinator.start();
  await nextTick();
  let reads = 0;
  f.api.listPendingInteractions = () => (++reads === 1 ? first.promise : second.promise);
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'approval', 1));
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'none', 2));
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'question', 3));
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'question', 4));
  assert.equal(reads, 1);
  first.resolve([interaction('old-approval', 'approval', 1)]);
  await nextTick();
  assert.equal(reads, 2);
  assert.equal(f.publications.length, 0);
  second.resolve([interaction('new-question', 'question', 3)]);
  await nextTick();
  assert.equal(reads, 2);
  assert.equal(f.publications.length, 1);
  assert.match(f.publications[0].content.normal.text, /选择开发分支/);
  f.coordinator.dispose();
});

for (const kind of ['completion', 'interaction']) {
  for (const pendingStep of ['permission', 'want', 'publish']) {
    test(`${kind} cannot survive a target switch during ${pendingStep}`, async () => {
      const f = fixture();
      const pause = deferred();
      f.prefs.liveViewEnabled = false;
      f.coordinator.start();
      await nextTick();
      let paused = false;
      if (pendingStep === 'permission') {
        f.api.isNotificationEnabled = async () => { paused = true; await pause.promise; return true; };
      } else if (pendingStep === 'want') {
        f.api.getWantAgent = async info => { paused = true; await pause.promise; return info; };
      } else {
        f.api.publish = () => { paused = true; return pause.promise; };
      }
      f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'none', 1));
      if (kind === 'completion') {
        f.emit(sessionFrame('session-b', 'ssh-b', 'idle', 'none', 2));
      } else {
        f.emit(interactionFrame('session-b', interaction('question-b', 'question', 2), 2));
      }
      await nextTick();
      assert.equal(paused, true);
      // V2 may report the changed target after the asynchronous system call resumes.
      f.changeFocus('activeDeviceId', 'mac-b', false);
      pause.resolve();
      await nextTick();
      const stale = f.notificationsFor('session-b');
      assert.equal(stale.length, pendingStep === 'publish' ? 1 : 0);
      if (pendingStep === 'publish') {
        assert.deepEqual(f.cancellations, [stale[0].id]);
      }
      f.coordinator.dispose();
    });
  }
}

test('a partial Live View stop keeps error status until cleanup succeeds or is confirmed ended', async () => {
  const f = fixture();
  const bridge = new f.LiveViewBridge(f.focus);
  const results = [4, 4, 0];
  f.api.stopLiveView = async () => ({ resultCode: results.shift() });
  bridge.show(true, presentation('initial'));
  await nextTick();
  bridge.show(true);
  await nextTick();
  assert.equal(f.focus.liveViewRuntimeStatus, 'error');
  assert.match(f.focus.liveViewStatusDetail, /无法关闭/);
  assert.equal(f.stopCount(), 1);
  assert.deepEqual(f.timers.delays(), [500]);
  bridge.show(true);
  await nextTick();
  assert.equal(f.stopCount(), 1);
  await f.timers.runNext();
  assert.equal(f.focus.liveViewRuntimeStatus, 'error');
  assert.deepEqual(f.timers.delays(), [1500]);
  await f.timers.runNext();
  assert.equal(f.stopCount(), 3);
  assert.equal(f.focus.liveViewRuntimeStatus, 'idle');
  bridge.show(true, presentation('again'));
  await nextTick();
  f.api.stopLiveView = async () => { throw { code: 1003500010 }; };
  bridge.show(true);
  await nextTick();
  assert.equal(f.focus.liveViewRuntimeStatus, 'idle');
  assert.deepEqual(f.timers.delays(), []);
});

test('Live View stop retries are bounded and a later desired view first clears the retained capsule', async () => {
  const f = fixture();
  const bridge = new f.LiveViewBridge(f.focus);
  f.api.stopLiveView = async () => ({ resultCode: 4 });
  bridge.show(true, presentation('old'));
  await nextTick();
  bridge.show(true);
  await nextTick();
  await f.timers.runNext();
  await f.timers.runNext();
  bridge.show(true);
  await nextTick();
  assert.equal(f.stopCount(), 3);
  assert.equal(f.focus.liveViewRuntimeStatus, 'error');
  assert.deepEqual(f.timers.delays(), []);
  f.api.stopLiveView = async () => { throw { code: 1003500009 }; };
  bridge.show(true, presentation('new'));
  await nextTick();
  assert.deepEqual(f.views.slice(-2).map(([action]) => action), ['stop', 'start']);
  assert.equal(f.focus.liveViewRuntimeStatus, 'active');
});

test('Live View permission failures still permit system notification delivery', async () => {
  const f = fixture();
  f.api.startLiveView = async () => { throw { code: 1003500005 }; };
  f.coordinator.start();
  await nextTick();
  f.emit(sessionFrame('session-b', '', 'turn', 'none', 1));
  f.emit(interactionFrame('session-b', interaction('approval-b', 'approval', 2), 2));
  await nextTick();
  assert.equal(f.focus.liveViewRuntimeStatus, 'permission_restricted');
  assert.equal(f.views.filter(([event]) => event === 'start').length, 1);
  assert.equal(f.notificationsFor('session-b').length, 1);
  f.coordinator.dispose();
});

function emitBackgroundInteraction(f, pending, hostId = 'ssh-b') {
  f.emit(sessionFrame('session-b', hostId, 'turn', 'none', 1));
  f.emit(interactionFrame('session-b', pending, 2));
}

for (const status of ['unsupported', 'disabled', 'permission_restricted', 'error']) {
  test(`Live View ${status} falls back only for approvals when both notification preferences are off`, async t => {
    const f = fixture();
    t.after(() => f.coordinator.dispose());
    f.prefs.notifyInteraction = false;
    f.prefs.notifyTaskComplete = false;
    if (status === 'unsupported') f.api.canIUse = capability => capability !== 'SystemCapability.LiveView.LiveViewService';
    if (status === 'disabled') f.api.isLiveViewEnabled = async () => false;
    if (status === 'permission_restricted') f.api.startLiveView = async () => { throw { code: 1003500005 }; };
    if (status === 'error') f.api.startLiveView = async () => ({ resultCode: 1 });
    f.coordinator.start();
    await nextTick();
    emitBackgroundInteraction(f, interaction('normal', 'approval', 2));
    f.emit(interactionFrame('session-b', interaction('high-risk', 'approval', 3, 'high_risk'), 3));
    f.emit(interactionFrame('session-b', interaction('plan', 'approval', 4, 'plan_review'), 4));
    f.emit(interactionFrame('session-b', interaction('question', 'question', 5), 5));
    f.emit(sessionFrame('session-c', '', 'turn', 'none', 5));
    f.emit(sessionFrame('session-c', '', 'idle', 'none', 6));
    await nextTick();
    assert.equal(f.focus.liveViewRuntimeStatus, status);
    const notices = new Map(f.publications.map(request => [request.wantAgent.wants[0].parameters.interactionId, request]));
    assert.deepEqual([...notices.keys()].sort(), ['high-risk', 'normal', 'plan']);
    assert.equal(notices.get('normal').actionButtons.length, 2);
    assert.equal(notices.get('high-risk').actionButtons, undefined);
    assert.equal(notices.get('plan').actionButtons, undefined);
    assert.match(notices.get('high-risk').content.normal.text, /高危操作待确认/);
    assert.match(notices.get('plan').content.normal.text, /实施计划待审阅/);
  });
}

test('Live View fallback permission requires a pending approval outside the visible session and defers to foreground', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.prefs.notifyInteraction = false;
  f.prefs.notifyTaskComplete = false;
  let granted = false;
  let prompted = 0;
  f.api.isLiveViewEnabled = async () => false;
  f.api.isNotificationEnabled = async () => granted;
  f.api.requestEnableNotification = async () => { prompted += 1; granted = true; };
  f.coordinator.start();
  await nextTick();
  assert.equal(prompted, 0);
  f.emit(interactionFrame('session-a', interaction('current', 'approval', 2), 2));
  await nextTick();
  assert.equal(prompted, 0);
  f.changeFocus('appInForeground', false);
  await nextTick();
  assert.equal(prompted, 0);
  emitBackgroundInteraction(f, interaction('other-session', 'approval', 2));
  await nextTick();
  assert.equal(prompted, 0);
  f.changeFocus('appInForeground', true);
  await nextTick();
  assert.equal(prompted, 1);
  assert.deepEqual(f.publications.map(request => request.wantAgent.wants[0].parameters.interactionId), ['other-session']);
});

test('turning off Live View while a fallback permission check is in flight suppresses the prompt', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.prefs.notifyInteraction = false;
  f.prefs.notifyTaskComplete = false;
  f.api.isLiveViewEnabled = async () => false;
  const permission = deferred();
  let checks = 0;
  f.api.isNotificationEnabled = () => { checks += 1; return permission.promise; };
  let prompted = 0;
  f.api.requestEnableNotification = async () => { prompted += 1; };
  f.coordinator.start();
  await nextTick();
  emitBackgroundInteraction(f, interaction('request', 'approval', 2));
  await nextTick();
  assert.ok(checks > 0);
  f.prefs.liveViewEnabled = false;
  f.notifyMonitors(f.prefs, 'liveViewEnabled');
  permission.resolve(false);
  await nextTick();
  assert.equal(prompted, 0);
  assert.equal(f.publications.length, 0);
});

test('enabling Live View waits for actual system availability before using the approval fallback', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.prefs.notifyInteraction = false;
  f.prefs.notifyTaskComplete = false;
  f.prefs.liveViewEnabled = false;
  const available = deferred();
  f.api.isLiveViewEnabled = () => available.promise;
  f.coordinator.start();
  await nextTick();
  emitBackgroundInteraction(f, interaction('request', 'approval', 2));
  f.prefs.liveViewEnabled = true;
  f.notifyMonitors(f.prefs, 'liveViewEnabled');
  await nextTick();
  assert.equal(f.focus.liveViewRuntimeStatus, 'disabled');
  assert.equal(f.publications.length, 0);
  available.resolve(false);
  await nextTick();
  assert.equal(f.publications.length, 1);
});

test('a successful Live View retry withdraws the fallback approval and prevents an extra alert', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.prefs.notifyInteraction = false;
  f.prefs.notifyTaskComplete = false;
  let available = false;
  f.api.isLiveViewEnabled = async () => available;
  f.coordinator.start();
  await nextTick();
  emitBackgroundInteraction(f, interaction('request', 'approval', 2));
  await nextTick();
  assert.equal(f.publications.length, 1);
  available = true;
  f.changeFocus('appInForeground', false);
  f.changeFocus('appInForeground', true);
  await nextTick();
  assert.equal(f.focus.liveViewRuntimeStatus, 'active');
  assert.equal(f.publications.length, 1);
  assert.deepEqual(f.cancellations, [f.publications[0].id]);
  f.emit(interactionFrame('session-b', interaction('new-request', 'approval', 3), 3));
  await nextTick();
  assert.equal(f.publications.length, 1);
});

test('notification diagnostics suppress arbitrary request and signing material', async t => {
  const { message: fixedMessage } = monitorError('addMonitor', '130002');
  const message = `${fixedMessage}\n正文示例\nCookie: sample-session; Authorization: Bearer sample-secret\n`
    + '-----BEGIN PRIVATE KEY-----\nsample-signing-material';
  for (const [code, loggedCode] of [['130002', '130002'], ['credential-as-code', '-1']]) {
    const f = fixture();
    t.after(() => f.coordinator.dispose());
    f.prefs.liveViewEnabled = false;
    f.coordinator.start();
    await nextTick();
    f.api.publish = async () => { throw { code, message }; };
    emitBackgroundInteraction(f, interaction('diagnostics', 'approval', 2));
    await nextTick();
    assert.deepEqual(f.diagnostics, [['notification publish', loggedCode, '[redacted]']]);
  }
});

test('native notification requests omit absent fields and keep valid future expiry', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.prefs.liveViewEnabled = false;
  f.coordinator.start();
  await nextTick();
  f.api.publish = async request => {
    if ((Object.hasOwn(request, 'autoDeletedTime') && !Number.isFinite(request.autoDeletedTime)) ||
      (Object.hasOwn(request, 'actionButtons') && request.actionButtons.length === 0)) {
      throw { code: 401 };
    }
  };
  const valid = interaction('valid', 'approval', 2);
  const missing = interaction('missing', 'approval', 3);
  delete missing.approvalRequest.expiresAt;
  const expired = interaction('expired', 'approval', 4);
  expired.approvalRequest.expiresAt = new Date(Date.now() - 1000).toISOString();
  emitBackgroundInteraction(f, valid);
  f.emit(interactionFrame('session-b', missing, 3));
  f.emit(interactionFrame('session-b', expired, 4));
  f.emit(interactionFrame('session-b', interaction('question', 'question', 5), 5));
  await nextTick();
  const requests = new Map(f.publications.map(request => [request.wantAgent.wants[0].parameters.interactionId, request]));
  assert.equal(requests.size, 3);
  assert.equal(requests.get('valid').autoDeletedTime, Date.parse(valid.approvalRequest.expiresAt));
  assert.equal(Object.hasOwn(requests.get('missing'), 'autoDeletedTime'), false);
  assert.equal(Object.hasOwn(requests.get('question'), 'actionButtons'), false);
  assert.equal(Object.hasOwn(requests.get('question'), 'autoDeletedTime'), false);
  assert.equal(requests.get('missing').actionButtons.length, 2);
  assert.deepEqual(f.diagnostics, []);
});

for (const step of ['permission check', 'open session WantAgent', 'approve WantAgent', 'deny WantAgent', 'publish']) {
  test(`system notification diagnostics identify ${step} errors`, async t => {
    const f = fixture();
    t.after(() => f.coordinator.dispose());
    f.prefs.liveViewEnabled = false;
    f.coordinator.start();
    await nextTick();
    const fail = () => { throw { code: 401, message: 'Invalid parameter: Cookie: fake-cookie; Bearer fake-token' }; };
    if (step === 'permission check') f.api.isNotificationEnabled = fail;
    if (step.endsWith('WantAgent')) {
      f.api.getWantAgent = async info => {
        if ((step === 'open session WantAgent' && info.actionType === 'open') ||
          `${info.wants[0].parameters.decision} WantAgent` === step) fail();
        return info;
      };
    }
    if (step === 'publish') f.api.publish = fail;
    emitBackgroundInteraction(f, interaction('request', 'approval', 2));
    await nextTick();
    assert.deepEqual(f.diagnostics, [[`notification ${step}`, '401', '[redacted]']]);
    if (step === 'approve WantAgent' || step === 'deny WantAgent') {
      const [request] = f.publications;
      assert.equal(f.publications.length, 1);
      assert.equal(Object.hasOwn(request, 'actionButtons'), false);
      assert.equal(request.wantAgent.actionType, 'open');
      assert.match(request.content.normal.text, /点击打开会话/);
    } else {
      assert.equal(f.publications.length, step === 'publish' ? 1 : 0);
    }
  });
}

for (const kind of ['high_risk', 'plan_review']) {
  test(`${kind} approvals only open their session from notification and Live View`, async t => {
    const f = fixture();
    t.after(() => f.coordinator.dispose());
    f.coordinator.start();
    await nextTick();
    const pending = interaction('requires-review', 'approval', 2, kind === 'high_risk' ? kind : undefined);
    if (kind === 'plan_review') pending.approvalRequest.toolName = 'ExitPlanMode';
    f.api.getWantAgent = async info => {
      assert.equal(info.actionType, 'open');
      return info;
    };
    emitBackgroundInteraction(f, pending);
    await nextTick();
    const [request] = f.publications;
    assert.equal(Object.hasOwn(request, 'actionButtons'), false);
    assert.equal(request.wantAgent.wants[0].parameters.interactionId, 'requires-review');
    assert.match(request.content.normal.text, kind === 'high_risk' ? /高危操作待确认/ : /实施计划待审阅/);
    const primary = f.views.at(-1)[1].liveViewData.primary;
    assert.equal(primary.clickAction.wants[0].parameters.hostId, 'ssh-b');
    assert.deepEqual(primary.layoutData.serviceButtons.map(button => [button.name, button.clickAction.actionType]),
      [['查看', 'open']]);
    assert.deepEqual(f.approvals, []);
  });
}

test('ordinary Live View approval buttons share the notification decision route', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.coordinator.start();
  await nextTick();
  const pending = interaction('approval', 'approval', 2);
  f.api.listPendingInteractions = async () => [pending];
  emitBackgroundInteraction(f, pending);
  await nextTick();
  const buttons = f.views.at(-1)[1].liveViewData.primary.layoutData.serviceButtons;
  assert.deepEqual(buttons.map(button => button.name), ['允许', '拒绝']);
  const want = buttons[0].clickAction.wants[0];
  f.broadcast(want.action, want.parameters);
  await nextTick();
  assert.deepEqual(f.approvals, [['session-b', 'approval', { kind: 'approval', decision: 'approved' }, 'ssh-b']]);
});

test('decision broadcasts check scope, fresh server status and account changes in flight', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.prefs.liveViewEnabled = false;
  f.coordinator.start();
  await nextTick();
  const pending = interaction('approval', 'approval', 2);
  const fresh = deferred();
  f.api.listPendingInteractions = () => fresh.promise;
  emitBackgroundInteraction(f, pending);
  await nextTick();
  const [request] = f.publications;
  for (const overrides of [{ deviceId: 'wrong' }, { hostId: '' }, { accountId: 'account-b' },
    { region: 'global' }, { interactionId: 'another-approval' }]) {
    f.choose(request, '允许', overrides);
  }
  assert.deepEqual(f.reads.filter(([kind]) => kind === 'pending'), []);
  f.choose(request, '允许');
  assert.deepEqual(f.reads.filter(([kind]) => kind === 'pending'), [['pending', 'session-b', 'ssh-b']]);
  f.setAccount('account-b');
  fresh.resolve([pending]);
  await nextTick();
  assert.deepEqual(f.approvals, []);
  f.choose(request, '允许');
  await nextTick();
  assert.ok(f.cancellations.includes(request.id));
});

test('an approval already handled elsewhere is not submitted a second time', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.coordinator.start();
  await nextTick();
  emitBackgroundInteraction(f, interaction('approval', 'approval', 2));
  await nextTick();
  const [request] = f.publications;
  f.choose(request, '允许');
  await nextTick();
  assert.ok(f.cancellations.includes(request.id));
  assert.deepEqual(f.approvals, []);
});

test('WebSocket ready reconciles offline interactions even if REST health never changed', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.coordinator.start();
  await nextTick();
  f.api.listSessions = async () => ({ items: [summary('session-b', 'ssh-b', 'turn', 'question', 2)], unavailableHosts: [] });
  f.api.listPendingInteractions = async () => [interaction('missed', 'question', 2)];
  f.coordinator.onConnectionReady(7, true);
  await nextTick();
  assert.equal(f.focus.hasRunningSession, true);
  assert.equal(f.publications[0].wantAgent.wants[0].parameters.interactionId, 'missed');
});

for (const initial of ['disabled', 'temporary error', 'permission restricted', 'unsupported']) {
  test(`foreground transition rechecks Live View after ${initial} when available`, async t => {
    const f = fixture();
    t.after(() => f.coordinator.dispose());
    let checks = 0;
    f.api.isLiveViewEnabled = async () => {
      checks += 1;
      if (checks > 1) return true;
      if (initial === 'temporary error') throw { code: 1003500001 };
      if (initial === 'permission restricted') throw { code: 1003500005 };
      if (initial === 'unsupported') throw { code: 801 };
      return false;
    };
    f.changeFocus('appInForeground', false);
    f.coordinator.start();
    await nextTick();
    emitBackgroundInteraction(f, interaction('approval', 'approval', 2));
    await nextTick();
    assert.equal(checks, 1);
    assert.equal(f.views.length, 0);
    f.changeFocus('appInForeground', true);
    await nextTick();
    assert.equal(checks, initial === 'unsupported' ? 1 : 2);
    assert.equal(f.focus.liveViewRuntimeStatus, initial === 'unsupported' ? 'unsupported' : 'active');
  });
}

function noticeRoute(f, sessionId, hostId, interactionId = 'ask', accountId = 'account-a', deviceId = 'mac-a') {
  return new f.routes.NotificationSessionRoute(sessionId, hostId, interactionId, deviceId, 'live_relay',
    'mainland-cn', accountId, '');
}

async function notificationWant(f, route) {
  const agent = await f.routes.makeOpenSessionAgent('com.kimi.code.remote', route, 15);
  return agent.wants[0];
}

test('the first SSH approval routes its notice, decision and tap through the actual socket host', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.coordinator.start();
  await nextTick();
  const request = interaction('ssh-approval', 'approval', 1);
  assert.equal(f.focus.activeHostId, '');
  f.emit(interactionFrame('ssh-session', request, 1), 'ssh-b');
  f.emit(interactionFrame('ssh-session', { ...request, status: 'ended' }, 2), '');
  f.emit(interactionFrame('ssh-session', interaction('wrong-host', 'approval', 3), 3), 'ssh-c');
  await nextTick();
  assert.equal(f.publications.length, 1);
  assert.deepEqual(f.cancellations, []);
  const [notice] = f.publications;
  const route = f.routes.readNotificationRoute(notice.wantAgent.wants[0]);
  assert.deepEqual([route.sessionId, route.hostId, route.interactionId], ['ssh-session', 'ssh-b', 'ssh-approval']);
  f.api.getSession = async (id, host) => summary(id, host, 'turn', 'approval', 1);
  await f.routes.focusNotificationSession(f.focus, route, () => true);
  assert.deepEqual(f.reads.at(-1), ['session', 'ssh-session', 'ssh-b']);
  assert.deepEqual([f.focus.activeSessionId, f.focus.activeHostId, f.focus.pendingJumpInteractionId],
    ['ssh-session', 'ssh-b', 'ssh-approval']);
  f.api.listPendingInteractions = async () => [request];
  f.choose(notice, '允许');
  await nextTick();
  assert.deepEqual(f.reads.at(-1), ['pending', 'ssh-session', 'ssh-b']);
  assert.deepEqual(f.approvals, [['ssh-session', 'ssh-approval', { kind: 'approval', decision: 'approved' }, 'ssh-b']]);
});

test('host-tagged turns and global summaries cannot mutate activity originating from another host', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.coordinator.start();
  await nextTick();
  f.emit(turnFrame('turn.started', 'ssh-session', 'ssh-turn', 1), 'ssh-b');
  f.emit(sessionFrame('ssh-session', 'ssh-b', 'turn', 'none', 2), '');
  f.emit(sessionFrame('ssh-session', 'ssh-b', 'idle', 'none', 3), 'ssh-c');
  f.emit(turnFrame('turn.ended', 'ssh-session', 'ssh-turn', 4), '');
  await nextTick();
  assert.equal(f.focus.hasRunningSession, true);
  assert.equal(f.completions().length, 0);
  f.emit(turnFrame('turn.ended', 'ssh-session', 'ssh-turn', 5), 'ssh-b');
  await nextTick();
  assert.equal(f.focus.hasRunningSession, false);
  assert.equal(f.completions().length, 1);
  assert.equal(f.completions()[0].wantAgent.wants[0].parameters.hostId, 'ssh-b');
});

test('SSH socket readiness does not treat a pending primary-health update as a primary reconnect', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.focus.connectionHealth = 'disconnected';
  f.coordinator.start();
  await nextTick();
  f.changeFocus('connectionHealth', 'online', false);
  f.reconnect('ssh-b');
  await nextTick();
  assert.deepEqual(f.reads, []);
  f.reconnect('');
  await nextTick();
  assert.ok(f.reads.some(([kind]) => kind === 'list'));
});

test('opening a notice validates the account, region, computer and explicit SSH route before focusing', async () => {
  const f = fixture();
  const route = noticeRoute(f, 'session-b', 'ssh-b');
  const want = await notificationWant(f, route);
  assert.deepEqual(f.routes.readNotificationRoute(want), route);
  assert.equal(f.routes.readNotificationRoute({ parameters: { ...want.parameters, hostId: undefined } }), undefined);
  for (const field of ['accountId', 'region', 'deviceId']) {
    const invalid = f.routes.readNotificationRoute({ parameters: { ...want.parameters, [field]: 'wrong' } });
    await assert.rejects(f.routes.focusNotificationSession(f.focus, invalid, () => true), /source changed/);
  }
  assert.deepEqual(f.reads, []);
  f.api.getSession = async id => summary(id, 'wrong-ssh', 'idle', 'none', 1);
  await assert.rejects(f.routes.focusNotificationSession(f.focus, route, () => true), /did not match/);
  assert.equal(f.focus.pendingJumpSeq, 0);
  f.api.getSession = async (id, host) => summary(id, host, 'idle', 'question', 1);
  await f.routes.focusNotificationSession(f.focus, route, () => true);
  assert.deepEqual(f.reads, [['session', 'session-b', 'ssh-b'], ['session', 'session-b', 'ssh-b']]);
  assert.deepEqual([f.focus.activeSessionId, f.focus.activeHostId, f.focus.pendingJumpInteractionId, f.focus.pendingJumpSeq],
    ['session-b', 'ssh-b', 'ask', 1]);
});

test('warm notification Wants are monotonic even when the older SSH lookup returns last', async () => {
  const f = fixture();
  const ability = f.loadAbility();
  ability.remoteSessionRestored = true;
  const slow = deferred();
  f.api.getSession = (id, host) => id === 'older' ? slow.promise : Promise.resolve(summary(id, host, 'turn', 'question', 2));
  ability.onNewWant(await notificationWant(f, noticeRoute(f, 'older', 'ssh-old', 'old-ask')));
  ability.onNewWant(await notificationWant(f, noticeRoute(f, 'newer', 'ssh-new', 'new-ask')));
  await nextTick();
  slow.resolve(summary('older', 'ssh-old', 'turn', 'question', 1));
  await nextTick();
  assert.deepEqual([f.focus.activeSessionId, f.focus.activeHostId, f.focus.pendingJumpInteractionId, f.focus.pendingJumpSeq],
    ['newer', 'ssh-new', 'new-ask', 1]);
});

test('cold notification waits for the remembered account target and verifies before switching computers', async () => {
  const f = fixture();
  const restoreCalls = [];
  const vault = {
    hydrate: async () => {}, hasRelayCookie: () => true, getRelayAccountId: () => 'account-a',
    getRememberedRelayDeviceId: () => 'older-device'
  };
  const target = { region: 'mainland-cn', accountId: 'account-a', deviceId: 'mac-remembered',
    hostId: 'ssh-remembered', sessionId: 'remembered' };
  f.provider.bindCredentialProvider = () => {};
  f.provider.getRememberedRelayTarget = (...args) => { restoreCalls.push(args); return target; };
  f.provider.resolveRelayDeviceId = (...ids) => ids.find(Boolean);
  f.provider.switchToLiveRelay = async (region, deviceId) => {
    restoreCalls.push([region, deviceId]);
    f.focus.activeDeviceId = deviceId;
    f.focus.selectSession('work', 'cwd', target.sessionId, 'Remembered session', target.hostId);
  };
  const ability = f.loadAbility(vault);
  f.api.getSession = async (id, host) => summary(id, host, 'turn', 'question', 2);
  ability.onNewWant(await notificationWant(f, noticeRoute(f, 'new', 'ssh-new', 'new-ask', 'account-a', 'mac-new')));
  assert.deepEqual(f.reads, []);
  await ability.restoreRemoteSession({ dataSourceMode: 'live_relay', relayRegion: 'mainland-cn', lastLiveDeviceId: 'legacy' });
  assert.deepEqual(restoreCalls, [['mainland-cn', 'account-a'], ['mainland-cn', 'mac-remembered']]);
  assert.deepEqual([f.focus.activeDeviceId, f.focus.activeHostId, f.focus.activeSessionId],
    ['mac-remembered', 'ssh-remembered', 'remembered']);
  ability.remoteSessionRestored = true;
  await ability.openNotificationSession();
  assert.deepEqual(f.reads, [['session', 'new', 'ssh-new']]);
  assert.deepEqual([f.focus.activeDeviceId, f.focus.activeHostId, f.focus.activeSessionId, f.focus.pendingJumpInteractionId],
    ['mac-new', 'ssh-new', 'new', 'new-ask']);
  ability.onNewWant(await notificationWant(f, noticeRoute(f, 'old-account', '', 'old-ask', 'account-b', 'other-mac')));
  await nextTick();
  assert.equal(f.focus.activeDeviceId, 'mac-new');
  assert.equal(f.reads.length, 1);
});

test('entry ability wakes remote recovery when moving to the foreground', async () => {
  const f = fixture();
  const ability = f.loadAbility();
  let recoveries = 0;
  f.provider.notifyAppForeground = async () => { recoveries += 1; };
  ability.onBackground();
  assert.equal(f.focus.appInForeground, false);
  ability.onForeground();
  assert.equal(f.focus.appInForeground, true);
  assert.equal(recoveries, 1);
});

test('entry ability blocks remote foreground recovery and notifications before privacy consent, then starts on agree', async () => {
  const f = fixture();
  let recoveries = 0;
  let restores = 0;
  const vault = {
    hydrate: async () => { restores += 1; },
    hasRelayCookie: () => false,
    getLocalBaseUrl: () => '',
    getLocalBearerToken: () => ''
  };
  f.provider.bindCredentialProvider = () => {};
  f.provider.notifyAppForeground = async () => { recoveries += 1; };
  f.provider.switchToLoggedOutRelay = () => {};
  const ability = f.loadAbility(vault, { privacyAgreed: false });
  ability.context = { abilityInfo: { bundleName: 'com.kimi.code.remote' }, terminateSelf: async () => {} };
  ability.initializePrivacyConsent(ability._abilityPrefs);
  assert.equal(f.focus.privacyConsentCheckReady, true);
  assert.equal(f.focus.privacyConsentAccepted, false);

  ability.onForeground();
  assert.equal(recoveries, 0);
  assert.equal(restores, 0);

  const accepted = await ability._privacyBridge.agree();
  await nextTick();
  assert.equal(accepted, true);
  assert.equal(f.focus.privacyConsentAccepted, true);
  assert.equal(ability._abilityPrefs.hasAgreedPrivacyPolicy(), true);
  assert.equal(restores, 1);

  ability.onForeground();
  assert.equal(recoveries, 1);
});

test('entry ability decline and revoke clear credentials and terminate without leaking remote state', async () => {
  const f = fixture();
  let terminated = 0;
  let clearedRelay = 0;
  let clearedLocal = 0;
  let loggedOutCalls = 0;
  const vault = {
    hydrate: async () => {},
    hasRelayCookie: () => false,
    clearAllRelayCookies: async () => { clearedRelay += 1; },
    clearLocalConnection: async () => { clearedLocal += 1; },
    listRelayAccounts: () => [],
    clearRelayCookie: async () => {}
  };
  f.provider.switchToLoggedOutRelay = () => { loggedOutCalls += 1; };

  const declineAbility = f.loadAbility(vault, { privacyAgreed: false });
  declineAbility.context = { abilityInfo: { bundleName: 'com.kimi.code.remote' }, terminateSelf: async () => { terminated += 1; } };
  declineAbility.initializePrivacyConsent(declineAbility._abilityPrefs);
  await declineAbility._privacyBridge.decline();
  assert.equal(terminated, 1);
  assert.equal(clearedRelay, 0);

  const revokeAbility = f.loadAbility(vault, { privacyAgreed: true, hostedConsent: true });
  revokeAbility.context = { abilityInfo: { bundleName: 'com.kimi.code.remote' }, terminateSelf: async () => { terminated += 1; } };
  revokeAbility.initializePrivacyConsent(revokeAbility._abilityPrefs);
  await revokeAbility._privacyBridge.revoke();
  assert.equal(terminated, 2);
  assert.equal(clearedRelay, 1);
  assert.equal(clearedLocal, 1);
  assert.equal(loggedOutCalls, 1);
  assert.equal(revokeAbility._chatResets.length, 1);
  assert.equal(revokeAbility._disabledHosted.length, 1);
  assert.equal(f.focus.privacyConsentAccepted, false);
  assert.equal(revokeAbility._abilityPrefs.hasAgreedPrivacyPolicy(), false);
  assert.equal(revokeAbility._abilityPrefs.privacyLocallyRevoked, true);
});


test('future interactions cannot publish decision buttons or pass direct approval reconciliation', async () => {
  const f = fixture();
  f.coordinator.start();
  await nextTick();
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'none', 2));
  const future = { ...interaction('future', 'approval', 3), kind: 'unknown', rawKind: 'future_kind' };
  f.emit(interactionFrame('session-b', future, 3));
  await nextTick();
  assert.ok(f.notificationsFor('session-b').every(request => !request.actionButtons?.length));

  const pending = interaction('existing', 'approval', 4);
  f.emit(interactionFrame('session-b', pending, 4));
  await nextTick();
  const request = f.notificationsFor('session-b').find(publication => publication.actionButtons?.length > 0);
  assert.ok(request);
  f.api.listPendingInteractions = async () => [{ ...future, interactionId: pending.interactionId }];
  f.choose(request, '允许');
  await nextTick();
  assert.deepEqual(f.approvals, []);
});

test('entry ability keeps dark mode across unset floating-window config updates and syncs decor/background chrome', () => {
  const f = fixture();
  f.focus.colorModePreference = 'system';
  f.focus.systemIsDark = false;
  f.focus.isDarkTheme = () => f.focus.colorModePreference === 'dark'
    ? true
    : (f.focus.colorModePreference === 'light' ? false : f.focus.systemIsDark);
  const ability = f.loadAbility();
  ability.context = { config: { colorMode: 0 } };
  const bgColors = [];
  const decorStyles = [];
  ability.mainWindow = {
    getUIContext: () => ({ px2vp: v => v }),
    getWindowProperties: () => ({ windowRect: { width: 420, height: 680 } }),
    getWindowStatus: () => 4,
    getWindowAvoidArea: () => ({ topRect: { height: 0 }, bottomRect: { height: 0 } }),
    getWindowDecorHeight: () => 42,
    setWindowSystemBarProperties: async () => {},
    setWindowBackgroundColor: color => bgColors.push(color),
    setDecorButtonStyle: style => decorStyles.push(style)
  };
  ability.onCreate({}, {});
  assert.equal(f.focus.systemIsDark, true);

  ability.onConfigurationUpdate({ colorMode: -1 });
  assert.equal(f.focus.systemIsDark, true);
  ability.onConfigurationUpdate({});
  assert.equal(f.focus.systemIsDark, true);
  assert.equal(bgColors[bgColors.length - 1], '#FF121212');
  assert.equal(decorStyles[decorStyles.length - 1].colorMode, 0);

  ability.onConfigurationUpdate({ colorMode: 1 });
  assert.equal(f.focus.systemIsDark, false);
  assert.equal(bgColors[bgColors.length - 1], '#FFFFFFFF');
  assert.equal(decorStyles[decorStyles.length - 1].colorMode, 1);
});

test('incomplete approval payloads cannot publish direct notification buttons and floating windows stay in phone_single shell', async t => {
  const f = fixture();
  t.after(() => f.coordinator.dispose());
  f.prefs.liveViewEnabled = false;
  f.coordinator.start();
  await nextTick();
  f.emit(sessionFrame('session-b', 'ssh-b', 'turn', 'none', 1));
  const incomplete = interaction('incomplete-approval', 'approval', 2);
  incomplete.approvalRequest = { toolName: '  ', action: '' };
  f.emit(interactionFrame('session-b', incomplete, 2));
  await nextTick();
  const notices = f.notificationsFor('session-b');
  assert.ok(notices.every(request => !request.actionButtons?.length));

  const { BreakpointObserver } = loadBreakpointDesign();
  assert.equal(BreakpointObserver.resolveShellFormFactor(326, 326, 'sm', 'md', false), 'outer_mini');
  assert.equal(BreakpointObserver.resolveShellFormFactor(326, 326, 'sm', 'md', true), 'phone_single');
  assert.equal(BreakpointObserver.resolveShellFormFactor(350, 410, 'sm', 'md', true), 'phone_single');
});


function loadBreakpointDesign() {
  const designDir = join(__dirname, '../../../commons/core_design/src/main/ets/responsive');
  const dependencies = {
    '@kit.ArkUI': { AppStorageV2: { connect: (_type, _key, init) => (state ??= init()) } },
    '@kit.BasicServicesKit': { deviceInfo: { sdkApiVersion: 26 } },
    './BreakpointState': {}
  };
  let state;
  const loadDesign = (name, exports) => compile(join(designDir, `${name}.ets`))(
    spec => { assert.ok(dependencies[spec], spec); return dependencies[spec]; },
    exports, () => true, setTimeout, clearTimeout, type => type, () => {});
  loadDesign('BreakpointState', dependencies['./BreakpointState']);
  const observer = {};
  loadDesign('BreakpointObserver', observer);
  return { ...dependencies['./BreakpointState'], ...observer };
}

function foldWindowFixture({ sessionCapability = true, foldable = true, failedDisplayEvent } = {}) {
  const f = fixture();
  const displayListeners = new Map();
  const displayOff = [];
  const windowListeners = new Map();
  const avoidAreaReads = [];
  const backgrounds = [];
  const metricLogs = [];
  const folded = { width: 1264, height: 1848 };
  const expanded = { width: 2584, height: 1828 };
  let windowRect = folded;
  let rectReads = 0;
  let foldableChecks = 0;
  let floating = false;
  const design = loadBreakpointDesign();
  const mainWindow = {
    on: (event, callback) => windowListeners.set(event, callback),
    off: (event, callback) => {
      assert.equal(windowListeners.get(event), callback);
      windowListeners.delete(event);
    },
    getUIContext: () => ({ px2vp: px => px / 2.75, setKeyboardAvoidMode() {} }),
    getWindowProperties: () => { rectReads++; return { windowRect }; },
    getWindowStatus: () => floating ? 4 : 1,
    getWindowAvoidArea: type => {
      avoidAreaReads.push(type);
      return { topRect: { height: 110 }, bottomRect: { height: 66 } };
    },
    getWindowDecorHeight: () => 48,
    setWindowLayoutFullScreen: async () => {},
    setWindowSystemBarProperties: async () => {},
    setWindowBackgroundColor: color => backgrounds.push(color),
    setDecorButtonStyle() {}
  };
  f.api.canIUse = capability => capability !== 'SystemCapability.Window.SessionManager' || sessionCapability;
  f.focus.isDarkTheme = () => f.focus.systemIsDark;
  const ability = f.loadAbility({}, {
    privacyAgreed: false,
    design,
    onInfo: (_domain, _tag, _format, ...fields) => metricLogs.push(fields),
    arkUi: {
      KeyboardAvoidMode: { RESIZE: 1 },
      window: {
        WindowStatusType: { FLOATING: 4 },
        AvoidAreaType: { TYPE_SYSTEM: 0, TYPE_NAVIGATION_INDICATOR: 3 }
      },
      display: {
        isFoldable: () => { foldableChecks++; return foldable; },
        on: (event, callback) => {
          if (event === failedDisplayEvent) throw new Error('Display service unavailable');
          displayListeners.set(event, callback);
        },
        off: (event, callback) => {
          assert.equal(displayListeners.get(event), callback);
          displayOff.push(event);
          displayListeners.delete(event);
        }
      }
    }
  });
  ability.context = { config: {}, getApplicationContext: () => ({ setColorMode() {} }) };
  const stage = {
    getMainWindow: callback => callback(undefined, mainWindow),
    loadContent: (_path, callback) => callback(undefined)
  };
  return {
    ability, stage, timers: f.timers, focus: f.focus, bp: design.getBreakpointState(),
    displayListeners, displayOff, windowListeners, avoidAreaReads, backgrounds, metricLogs, folded, expanded,
    get rectReads() { return rectReads; },
    get foldableChecks() { return foldableChecks; },
    setRect: rect => { windowRect = rect; },
    setFloating: value => { floating = value; }
  };
}

test('windowSizeChange applies event pixels immediately against a stale windowRect and preserves floating safe areas', () => {
  const f = foldWindowFixture();
  f.ability.onWindowStageCreate(f.stage);
  const sizeListener = f.windowListeners.get('windowSizeChange');
  const initialRectReads = f.rectReads;
  assert.equal(f.bp.shellFormFactor, 'phone_single');

  sizeListener(f.expanded);
  assert.equal(f.rectReads, initialRectReads);
  assert.equal(f.bp.widthVp, 2584 / 2.75);
  assert.equal(f.bp.heightVp, 1828 / 2.75);
  assert.equal(f.bp.shellFormFactor, 'split_dual');
  assert.deepEqual(f.avoidAreaReads.slice(-2), [0, 3]);
  assert.equal(f.bp.topSafeAreaVp, 40);
  assert.equal(f.bp.bottomSafeAreaVp, 24);
  assert.deepEqual(f.metricLogs.at(-1), ['windowSizeChange', 2584, 1828, '939.64', '664.73', 'split_dual']);
  const logCount = f.metricLogs.length;
  sizeListener(f.expanded);
  assert.equal(f.metricLogs.length, logCount);

  f.setFloating(true);
  sizeListener({ width: 896, height: 896 });
  assert.equal(f.rectReads, initialRectReads);
  assert.equal(f.bp.isFloatingWindow, true);
  assert.equal(f.bp.shellFormFactor, 'phone_single');
  assert.equal(f.bp.topSafeAreaVp, 48);
  sizeListener({ width: 896, height: 0 });
  assert.equal(f.rectReads, initialRectReads + 1);
  assert.equal(f.bp.widthVp, 1264 / 2.75);
  f.ability.onWindowStageDestroy();
});

test('fold display events replace older rechecks, adopt the settled WMS rectangle, and reapply the current theme', async () => {
  const f = foldWindowFixture();
  f.ability.onWindowStageCreate(f.stage);
  f.focus.systemIsDark = true;
  f.displayListeners.get('foldStatusChange')(1);
  assert.equal(f.backgrounds.at(-1), '#FF121212');
  assert.deepEqual(f.timers.delays(), [60, 220]);
  await f.timers.runNext();
  assert.equal(f.bp.shellFormFactor, 'phone_single');
  assert.deepEqual(f.timers.delays(), [160]);

  f.displayListeners.get('foldDisplayModeChange')(1);
  assert.deepEqual(f.timers.delays(), [60, 220]);
  await f.timers.runNext();
  assert.equal(f.bp.shellFormFactor, 'phone_single');
  f.setRect(f.expanded);
  f.focus.systemIsDark = false;
  await f.timers.runNext();
  assert.equal(f.bp.shellFormFactor, 'split_dual');
  assert.deepEqual(f.metricLogs.at(-1), ['foldDisplayModeChange', 2584, 1828, '939.64', '664.73', 'split_dual']);
  assert.equal(f.backgrounds.at(-1), '#FFFFFFFF');
  assert.deepEqual(f.timers.delays(), []);
  f.ability.onWindowStageDestroy();
});

test('window stage teardown unregisters exact callbacks, cancels timers and ignores stale callbacks', () => {
  const f = foldWindowFixture();
  f.ability.onWindowStageCreate(f.stage);
  const staleModeListener = f.displayListeners.get('foldDisplayModeChange');
  const staleSizeListener = f.windowListeners.get('windowSizeChange');
  staleModeListener(1);
  assert.deepEqual(f.timers.delays(), [60, 220]);

  f.ability.onWindowStageDestroy();
  assert.deepEqual(f.displayOff, ['foldDisplayModeChange', 'foldStatusChange']);
  assert.deepEqual([...f.displayListeners], []);
  assert.deepEqual([...f.windowListeners], []);
  assert.deepEqual(f.timers.delays(), []);
  const reads = f.rectReads;
  staleModeListener(1);
  staleSizeListener(f.expanded);
  assert.equal(f.rectReads, reads);
  assert.deepEqual(f.timers.delays(), []);
  assert.equal(f.bp.shellFormFactor, 'phone_single');
});

test('fold display registration requires Window.SessionManager support and a foldable device', () => {
  for (const sessionCapability of [false, true]) {
    const f = foldWindowFixture({ sessionCapability, foldable: false });
    f.ability.onWindowStageCreate(f.stage);
    assert.equal(f.foldableChecks, sessionCapability ? 1 : 0);
    assert.deepEqual([...f.displayListeners], []);
    f.windowListeners.get('windowSizeChange')(f.expanded);
    assert.equal(f.bp.shellFormFactor, 'split_dual');
    f.ability.onWindowStageDestroy();
    assert.deepEqual(f.displayOff, []);
    assert.deepEqual(f.timers.delays(), []);
  }
});

test('ability teardown releases a partial display subscription after a later registration fails', () => {
  const f = foldWindowFixture({ failedDisplayEvent: 'foldStatusChange' });
  f.ability.onWindowStageCreate(f.stage);
  assert.deepEqual([...f.displayListeners.keys()], ['foldDisplayModeChange']);
  f.displayListeners.get('foldDisplayModeChange')(1);
  f.ability.onDestroy();
  assert.deepEqual(f.displayOff, ['foldDisplayModeChange']);
  assert.deepEqual(f.timers.delays(), []);
  f.ability.onWindowStageDestroy();
  assert.deepEqual(f.displayOff, ['foldDisplayModeChange']);
});

test('a late loadContent callback cannot register fold listeners for a destroyed window stage', () => {
  const f = foldWindowFixture();
  let finishLoad;
  f.ability.onWindowStageCreate({ ...f.stage, loadContent: (_path, callback) => { finishLoad = callback; } });
  f.ability.onWindowStageDestroy();
  finishLoad(undefined);
  assert.deepEqual([...f.windowListeners], []);
  assert.deepEqual([...f.displayListeners], []);
  assert.deepEqual(f.timers.delays(), []);
});

test('entry ability window listeners use strict ArkTS without V1 state decorators', () => {
  const entry = readFileSync(join(servicesDirectory, '../entryability/EntryAbility.ets'), 'utf8');
  assert.doesNotMatch(entry, /\b(?:any|unknown|Object)\b/);
  assert.doesNotMatch(entry, /@(?:Component|Observed|State|Prop|Link|Provide|Consume|Watch|StorageLink|StorageProp|ObjectLink)\b/);
});
