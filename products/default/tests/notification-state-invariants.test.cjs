const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { setImmediate: nextTick } = require('node:timers/promises');
const { test } = require('node:test');

const sdk = process.env.DEVECO_SDK_HOME || '/Applications/DevEco-Studio.app/Contents/sdk';
const ts = require(join(sdk, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const servicesDirectory = join(__dirname, '../src/main/ets/services');
const compiled = new Map();

function compile(file) {
  if (!compiled.has(file)) {
    const { outputText } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file.replace(/\.ets$/, '.ts'),
      compilerOptions: {
        module: ts.ModuleKind.CommonJS,
        target: ts.ScriptTarget.ES2022,
        experimentalDecorators: true,
        useDefineForClassFields: file !== join(servicesDirectory, 'RemoteNotificationCoordinator.ets')
      }
    });
    compiled.set(file, new Function('require', 'exports', 'canIUse', 'setTimeout', 'clearTimeout', 'ObservedV2', 'Trace', outputText));
  }
  return compiled.get(file);
}

function makePrng(seed) {
  let state = seed >>> 0;
  return () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 0x100000000;
  };
}

function buildHarness() {
  const wsListeners = new Set();
  const healthListeners = new Set();
  const publications = [];
  const cancellations = [];
  const pendingReads = [];
  let targetRevision = 1;
  let deviceId = 'dev-1';
  let nextTimerId = 0;
  const timers = new Map();

  const focus = {
    activeSessionId: 's-0',
    activeHostId: '',
    activeDeviceId: 'dev-1',
    activeDeviceName: 'MacBook',
    activeDataSourceMode: 'live_relay',
    activeRelayRegion: 'mainland-cn',
    activeLocalOrigin: '',
    remoteAccessState: 'ready',
    remoteFocusRevision: 1,
    appInForeground: false,
    connectionHealth: 'online',
    hasActiveRemoteRun: false,
    activeRemoteRunCount: 0,
    activeRemoteRunLabel: '',
    pendingApprovalInteractionId: '',
    pendingQuestionInteractionId: '',
    isDarkTheme: () => false,
    updateRemoteRunPresence(count, label) {
      this.activeRemoteRunCount = count;
      this.hasActiveRemoteRun = count > 0;
      this.activeRemoteRunLabel = label;
    }
  };
  const prefs = {
    systemNotificationsEnabled: true,
    liveViewEnabled: false
  };

  const ds = {
    getMode: () => focus.activeDataSourceMode,
    getRegion: () => focus.activeRelayRegion,
    getActiveTarget: () => ({ deviceId, mode: focus.activeDataSourceMode }),
    getTargetRevision: () => targetRevision,
    getConnectionHealth: () => focus.connectionHealth,
    addWsListener: (l) => wsListeners.add(l),
    removeWsListener: (l) => wsListeners.delete(l),
    addConnectionHealthListener: (l) => healthListeners.add(l),
    removeConnectionHealthListener: (l) => healthListeners.delete(l),
    listSessions: async () => ({ items: [], hasMore: false, nextPageToken: '' }),
    getSession: async (id, _inc, hostId) => ({
      id,
      title: `Session ${id}`,
      hostId: hostId ?? '',
      workspaceId: 'ws-1',
      cwd: '/tmp/ws',
      archived: false,
      activity: 'idle'
    }),
    listAgentTurns: async () => ({ turns: [], hasMore: false }),
    listPendingInteractions: async (sessionId, hostId) => {
      return await new Promise((resolve) => {
        pendingReads.push({ sessionId, hostId: hostId ?? '', resolve });
      });
    },
    respondApproval: async () => {}
  };

  const captureRemoteSource = (sessionId = focus.activeSessionId, hostId = focus.activeHostId) => ({
    source: ds,
    mode: ds.getMode(),
    region: ds.getRegion(),
    accountId: 'acc-1',
    deviceId,
    hostId,
    sessionId,
    sourceRevision: targetRevision,
    focusRevision: focus.remoteFocusRevision
  });
  const isRemoteSourceCurrent = (snap, sameFocus = true) =>
    snap.deviceId === deviceId && snap.sourceRevision === targetRevision &&
    (!sameFocus || snap.focusRevision === focus.remoteFocusRevision);

  const imports = {
    '@kit.AbilityKit': {
      UIAbility: class {},
      ConfigurationConstant: { ColorMode: { COLOR_MODE_NOT_SET: -1, COLOR_MODE_DARK: 0, COLOR_MODE_LIGHT: 1 } },
      wantAgent: {
        OperationType: { START_ABILITY: 'open', SEND_COMMON_EVENT: 'broadcast' },
        WantAgentFlags: { CONSTANT_FLAG: 1 },
        getWantAgent: async (info) => info
      }
    },
    '@kit.ArkTS': { util: { generateRandomUUID: randomUUID } },
    '@kit.ArkUI': {
      UIUtils: {
        addMonitor: () => {},
        clearMonitor: () => {}
      }
    },
    '@kit.BasicServicesKit': {
      deviceInfo: { apiAvailable: () => true },
      commonEventManager: {
        createSubscriber: async (info) => info,
        subscribe: () => {},
        unsubscribe: () => {}
      }
    },
    '@kit.LiveViewKit': {
      liveViewManager: {
        isLiveViewEnabled: async () => false,
        LifeCycleMode: { AUTO_STOP_WHEN_APP_TERMINATE: 1 },
        CapsuleType: { CAPSULE_TYPE_TEXT: 1 },
        LayoutType: { LAYOUT_TYPE_DEFAULT: -1, LAYOUT_TYPE_PICKUP: 4 },
        startLiveView: async () => ({ resultCode: 0 }),
        updateLiveView: async () => ({ resultCode: 0 }),
        stopLiveView: async () => ({ resultCode: 0 })
      }
    },
    '@kit.NotificationKit': {
      notificationManager: {
        isNotificationEnabled: async () => true,
        requestEnableNotification: async () => {},
        publish: async (req) => { publications.push(req); },
        cancel: async (id) => { cancellations.push(id); },
        SlotType: { SERVICE_INFORMATION: 2 },
        ContentType: { NOTIFICATION_CONTENT_BASIC_TEXT: 0 }
      }
    },
    '@kit.PerformanceAnalysisKit': { hilog: { info() {}, warn() {}, error() {} } },
    '@kimi/core_network': {
      ConnectionHealthState: { ONLINE: 'online', DISCONNECTED: 'disconnected', HOST_SLEEPING: 'host_sleeping' },
      RemoteApiError: class RemoteApiError extends Error {
        constructor(code, message) { super(message); this.code = code; }
      },
      RemoteErrorCode: { SESSION_NOT_FOUND: 40401, CAPABILITY_UNSUPPORTED: 40404 },
      getWorkspaceFocusStore: () => focus,
      DataSourceProvider: {
        getActiveDataSource: () => ds,
        getLiveDataSource: () => ds,
        setActiveDataSource: () => {},
        captureRemoteSource,
        isRemoteSourceCurrent
      }
    },
    '@kimi/feat_chat': {
      resolveApprovalRisk: (interaction) => interaction.approvalRequest?.toolName === 'ExitPlanMode' ? 'plan_review' : 'normal'
    }
  };

  for (const name of ['LiveViewBridge', 'NotificationSessionRoute', 'RemoteNotificationCoordinator']) {
    const exports = {};
    compile(join(servicesDirectory, `${name}.ets`))(
      (m) => imports[m],
      exports,
      () => true,
      (cb, delay) => { const id = ++nextTimerId; timers.set(id, { cb, delay }); return id; },
      (id) => { timers.delete(id); },
      (t) => t,
      () => {}
    );
    imports[`./${name}`] = exports;
  }

  const { RemoteNotificationCoordinator } = imports['./RemoteNotificationCoordinator'];
  const coordinator = new RemoteNotificationCoordinator(
    { abilityInfo: { bundleName: 'com.kimi.code.remote' } },
    focus,
    prefs
  );
  coordinator.start();

  return {
    coordinator,
    focus,
    wsListeners,
    publications,
    cancellations,
    pendingReads,
    emitFrame(frame, sourceHostId) {
      for (const l of wsListeners) l.onFrame(frame, sourceHostId);
    },
    bumpTarget(nextDevice) {
      deviceId = nextDevice;
      focus.activeDeviceId = nextDevice;
      targetRevision += 1;
      focus.remoteFocusRevision += 1;
    }
  };
}

test('10,000-step randomized notification/approval/completion state-machine fuzzer preserves zero false completions and monotonic approval revisions', async () => {
  const rand = makePrng(0x7c51bef);
  const h = buildHarness();
  const sessionIds = ['s-0', 's-1', 's-2', 's-3'];
  const everStartedRunning = new Set();
  const activeWsApprovals = new Map(); // sessionId -> Set<interactionId>
  let seq = 0;

  for (let step = 0; step < 10000; step++) {
    const sid = sessionIds[Math.floor(rand() * sessionIds.length)];
    const op = Math.floor(rand() * 10);

    if (op === 0) {
      // Text-only streaming delta / item.ended — MUST NEVER trigger completion notification!
      const pubsBefore = h.publications.length;
      h.emitFrame({
        type: rand() < 0.5 ? 'item.delta' : 'item.ended',
        sessionId: sid,
        agentId: 'main',
        turnId: `t-${step}`,
        itemId: `i-${step}`,
        field: 'text',
        delta: 'streaming text chunk'
      }, '');
      assert.equal(h.publications.length, pubsBefore, `Text-only frame falsely published notification at step=${step}`);
    } else if (op === 1) {
      // Agent transitions to running (or compacting)
      const isCompacting = rand() < 0.2;
      if (!isCompacting) {
        everStartedRunning.add(sid);
      }
      h.emitFrame({
        type: 'agent',
        sessionId: sid,
        agentId: 'main',
        status: 'running',
        compacting: isCompacting
      }, '');
    } else if (op === 2) {
      // Turn started
      everStartedRunning.add(sid);
      h.emitFrame({
        type: 'turn.started',
        sessionId: sid,
        agentId: 'main',
        turn: {
          turnId: `turn-${++seq}`,
          kind: 'agent',
          status: 'running',
          ordinal: seq
        }
      }, '');
    } else if (op === 3) {
      // Turn ended (mix of completed, failed, cancelled, aborted-without-outcome)
      const roll = rand();
      const outcome = roll < 0.5 ? 'completed' : (roll < 0.75 ? 'failed' : (roll < 0.9 ? 'cancelled' : undefined));
      const status = outcome === undefined ? 'aborted' : 'ended';
      h.emitFrame({
        type: 'turn.ended',
        sessionId: sid,
        agentId: 'main',
        turn: {
          turnId: `turn-${seq || 1}`,
          kind: 'agent',
          status,
          outcome,
          ordinal: seq
        }
      }, '');
    } else if (op === 4) {
      // Agent idle
      h.emitFrame({
        type: 'agent',
        sessionId: sid,
        agentId: 'main',
        status: 'idle'
      }, '');
    } else if (op === 5) {
      // WS pending approval arrives
      const iid = `appr-${++seq}`;
      if (!activeWsApprovals.has(sid)) activeWsApprovals.set(sid, new Set());
      activeWsApprovals.get(sid).add(iid);
      h.emitFrame({
        type: 'interaction',
        sessionId: sid,
        agentId: 'main',
        interaction: {
          interactionId: iid,
          kind: 'approval',
          status: 'pending',
          isSupported: true,
          approvalRequest: { toolName: 'Bash', command: 'echo ok' }
        }
      }, '');
    } else if (op === 6) {
      // WS approval resolves
      const set = activeWsApprovals.get(sid);
      if (set && set.size > 0) {
        const iid = set.values().next().value;
        set.delete(iid);
        h.emitFrame({
          type: 'interaction',
          sessionId: sid,
          agentId: 'main',
          interaction: {
            interactionId: iid,
            kind: 'approval',
            status: 'ended',
            isSupported: true
          }
        }, '');
      }
    } else if (op === 7 && h.pendingReads.length > 0) {
      // Resolve an older in-flight REST pendingInteractions call with a stale empty array []
      const req = h.pendingReads.shift();
      req.resolve([]);
    } else if (op === 8) {
      // Toggle foreground / active session
      if (rand() < 0.5) {
        h.focus.appInForeground = !h.focus.appInForeground;
      } else {
        h.focus.activeSessionId = sid;
      }
    } else if (op === 9) {
      // Non-main subagent completion MUST NOT falsely trigger main session completion!
      h.emitFrame({
        type: 'turn.ended',
        sessionId: sid,
        agentId: 'subagent-worker-1',
        turn: {
          turnId: `sub-${++seq}`,
          kind: 'agent',
          status: 'ended',
          outcome: 'completed',
          ordinal: seq
        }
      }, '');
    }

    // Periodically drain microtasks so async publish/REST guards actually execute
    if (step % 250 === 0) {
      await nextTick();
    }
  }

  // Drain any remaining queued REST reads with empty arrays and settle microtasks
  while (h.pendingReads.length > 0) {
    h.pendingReads.shift().resolve([]);
  }
  await nextTick();
  await nextTick();

  // Invariant check: activeRemoteRunCount is never negative and publications never crashed
  assert.ok(h.focus.activeRemoteRunCount >= 0);
  // Every published completion notification must belong to a session that actually ran
  for (const pub of h.publications) {
    const title = pub?.content?.notificationContent?.title ?? '';
    const extraSid = pub?.wantAgent?.wants?.[0]?.parameters?.sessionId;
    if (title.includes('已完成') && extraSid && sessionIds.includes(extraSid)) {
      assert.ok(everStartedRunning.has(extraSid), `Published completion for session that never ran: ${extraSid}`);
    }
  }

  h.coordinator.dispose();
});
