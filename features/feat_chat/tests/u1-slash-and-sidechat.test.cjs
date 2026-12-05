const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const sdkHome = process.env.DEVECO_SDK_HOME;
const ts = sdkHome
  ? require(path.join(sdkHome, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'))
  : require('typescript');

const repoRoot = path.resolve(__dirname, '../../..');
const chatModels = path.join(repoRoot, 'features/feat_chat/src/main/ets/models');
const workspaceComponents = path.join(repoRoot, 'features/feat_workspace/src/main/ets/components');
const networkSrc = path.join(repoRoot, 'commons/core_network/src/main/ets');

const moduleCache = new Map();
const platform = new Map([['@kit.ArkTS', { JSON, util: { generateRandomUUID: randomUUID } }]]);

function loadEts(file) {
  const resolved = path.resolve(file);
  if (moduleCache.has(resolved)) {
    return moduleCache.get(resolved).exports;
  }
  const mod = { exports: {} };
  moduleCache.set(resolved, mod);
  const localRequire = (specifier) => {
    if (platform.has(specifier)) {
      return platform.get(specifier);
    }
    assert.ok(specifier.startsWith('.'), `Missing test adapter for ${specifier}`);
    return loadEts(path.resolve(path.dirname(resolved), `${specifier}.ets`));
  };
  const { outputText } = ts.transpileModule(fs.readFileSync(resolved, 'utf8'), {
    fileName: `${resolved}.ts`,
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2022,
      experimentalDecorators: true
    }
  });
  const noOpDecorator = () => {};
  Function('require', 'module', 'exports', 'ObservedV2', 'Trace', outputText)(
    localRequire,
    mod,
    mod.exports,
    noOpDecorator,
    noOpDecorator
  );
  return mod.exports;
}

const network = {
  ...loadEts(path.join(networkSrc, 'models/ProtocolEnvelope.ets')),
  ...loadEts(path.join(networkSrc, 'models/ConversationModels.ets')),
  ...loadEts(path.join(networkSrc, 'models/ChatQuoteModels.ets')),
  ...loadEts(path.join(networkSrc, 'models/DomainLabels.ets')),
  ...loadEts(path.join(networkSrc, 'models/SettingsAndCatalogModels.ets')),
  ...loadEts(path.join(networkSrc, 'store/SideChatDraftStore.ets'))
};
platform.set('@kimi/core_network', network);

const {
  ConnectionHealthState,
  ConversationTurnState,
  SideChatDraftStore,
  TurnItemState,
  buildSideChatScopeKey
} = network;

const {
  SLASH_SKILL_SUGGESTION_LIMIT,
  computeApprovalDockMaxHeight,
  computeComposerSheetMaxHeight,
  computeSlashOverlayScrollMaxHeight,
  extractActiveSlashQuery,
  isSoftKeyboardCompressed,
  rankAndFilterSkills,
  resolveAssistantFooterActions,
  shouldHideAmbientChatStrips,
  shouldWrapCodeFenceLanguage,
  splitHighlightSegments,
  stepSlashHighlightIndex,
  stripSlashQueryFromText
} = loadEts(path.join(chatModels, 'ChatSlashSkillModels.ets'));

const {
  SideChatKeepAliveController,
  presentSideChatToolCall,
  sideChatItemMarkdownText,
  stripSideChatAnsiCodes
} = loadEts(path.join(workspaceComponents, 'SideChatKeepAliveController.ets'));

function flushMicrotasks(rounds = 6) {
  let chain = Promise.resolve();
  for (let i = 0; i < rounds; i++) {
    chain = chain.then(() => Promise.resolve());
  }
  return chain;
}

function makeTurnItem(overrides = {}) {
  const item = new TurnItemState();
  item.itemId = overrides.itemId ?? 'item-1';
  item.type = overrides.type ?? 'assistant_message';
  item.status = overrides.status ?? 'ended';
  item.text = overrides.text ?? '';
  if (overrides.systemKind !== undefined) {
    item.systemKind = overrides.systemKind;
  }
  if (overrides.toolName !== undefined) {
    item.toolName = overrides.toolName;
  }
  if (overrides.inputText !== undefined) {
    item.inputText = overrides.inputText;
  }
  if (overrides.output !== undefined) {
    item.output = overrides.output;
  }
  if (overrides.error !== undefined) {
    item.error = overrides.error;
  }
  if (overrides.outcome !== undefined) {
    item.outcome = overrides.outcome;
  }
  if (overrides.stage !== undefined) {
    item.stage = overrides.stage;
  }
  return item;
}

function makeTurn(turnId, items, status = 'ended', extra = {}) {
  const turn = new ConversationTurnState();
  turn.turnId = turnId;
  turn.ordinal = extra.ordinal ?? 0;
  turn.status = status;
  turn.items = items;
  if (extra.outcome !== undefined) {
    turn.outcome = extra.outcome;
  }
  if (extra.endReason !== undefined) {
    turn.endReason = extra.endReason;
  }
  if (extra.error !== undefined) {
    turn.error = extra.error;
  }
  return turn;
}

function createSideChatHarness(options = {}) {
  const focus = {
    activeSessionId: options.sessionId ?? 'sess-1',
    activeDeviceId: options.deviceId ?? 'dev-1',
    activeHostId: options.hostId ?? 'host-1',
    activeDataSourceMode: options.mode ?? 'live_relay',
    activeRelayRegion: options.region ?? 'mainland-cn',
    remoteAccessState: 'connected',
    realtimeChannelRevision: 0,
    sideChatModalOpen: true,
    sideChatDrafts: new SideChatDraftStore(),
    seedCleared: 0,
    modalClosed: 0,
    getActiveSideChatScopeKey() {
      return buildSideChatScopeKey(
        this.activeDataSourceMode,
        this.activeRelayRegion,
        this.activeDeviceId,
        this.activeHostId,
        this.activeSessionId
      );
    },
    clearPendingSideChatSeed() {
      this.seedCleared += 1;
    },
    closeSideChatModal() {
      this.sideChatModalOpen = false;
      this.modalClosed += 1;
    }
  };

  let nextAgentSeq = 1;
  let turnsPages = options.turns ?? [];
  let canWrite = options.canWrite ?? true;
  let health = ConnectionHealthState.ONLINE;
  let startError = options.startError ?? null;
  const wsListeners = new Set();
  const startedAgents = [];
  const closedAgents = [];
  const submittedPrompts = [];
  const listTurnsCalls = [];
  const subscriptionRetains = [];
  const subscriptionReleases = [];

  const source = {
    getCapabilities() {
      return { sideChatBtw: options.capability ?? 'available' };
    },
    getConnectionHealth() {
      return health;
    },
    getRealtimeChannelReadiness() {
      return {
        canWrite,
        state: canWrite ? 'ready' : 'reconnecting',
        deviceOnline: canWrite,
        reason: canWrite ? '' : '连接正在重连'
      };
    },
    async getAgentRuntimeSnapshot() {
      return {
        model: 'kimi-k2',
        thinking: 'high',
        permissionMode: 'default'
      };
    },
    async startSideChatBtw(sessionId, hostId) {
      if (startError) {
        throw startError;
      }
      const agentId = `btw-${nextAgentSeq++}`;
      startedAgents.push({ sessionId, hostId, agentId });
      return { agentId };
    },
    async submitPrompt(sessionId, request, hostId) {
      submittedPrompts.push({ sessionId, request, hostId });
      return { status: options.submitStatus ?? 'accepted' };
    },
    async listAgentTurns(sessionId, agentId, cursor, _limit, hostId) {
      listTurnsCalls.push({ sessionId, agentId, cursor, hostId });
      if (options.getPage) {
        return options.getPage(cursor);
      }
      return { turns: turnsPages, hasMore: false };
    },
    async closeAgent(sessionId, agentId, hostId) {
      closedAgents.push({ sessionId, agentId, hostId });
    },
    addWsListener(listener) {
      wsListeners.add(listener);
    },
    removeWsListener(listener) {
      wsListeners.delete(listener);
    }
  };

  const makeSnapshot = (sessionId, hostId) => ({
    mode: focus.activeDataSourceMode,
    region: focus.activeRelayRegion,
    accountId: 'acc-1',
    deviceId: focus.activeDeviceId,
    hostId: hostId !== undefined ? hostId : focus.activeHostId,
    sessionId: sessionId !== undefined ? sessionId : focus.activeSessionId,
    source
  });

  const deps = {
    getFocus: () => focus,
    captureRemoteSource: (sessionId, hostId) => makeSnapshot(sessionId, hostId),
    isRemoteSourceCurrent: (snapshot) => (
      snapshot.mode === focus.activeDataSourceMode &&
      snapshot.region === focus.activeRelayRegion &&
      snapshot.deviceId === focus.activeDeviceId &&
      snapshot.hostId === focus.activeHostId &&
      snapshot.sessionId === focus.activeSessionId
    ),
    retainSessionSubscription: async (snapshot, agentIds) => {
      const id = `sub-${subscriptionRetains.length + 1}`;
      subscriptionRetains.push({ id, sessionId: snapshot.sessionId, agentIds: [...(agentIds ?? [])] });
      return {
        id,
        release: async () => {
          subscriptionReleases.push(id);
        }
      };
    },
    resolveSourceForMode: () => source
  };

  const controller = new SideChatKeepAliveController(deps);

  return {
    focus,
    source,
    controller,
    wsListeners,
    startedAgents,
    closedAgents,
    submittedPrompts,
    listTurnsCalls,
    subscriptionRetains,
    subscriptionReleases,
    setTurns(nextTurns) {
      turnsPages = nextTurns;
    },
    setCanWrite(next) {
      canWrite = next;
    },
    setStartError(err) {
      startError = err;
    },
    setHealth(next) {
      health = next;
    },
    emitWsFrame(frame, sourceHostId = focus.activeHostId) {
      for (const listener of wsListeners) {
        listener.onFrame(frame, sourceHostId);
      }
    },
    emitWsConnected(sourceHostId = focus.activeHostId) {
      for (const listener of wsListeners) {
        listener.onConnected(sourceHostId);
      }
    }
  };
}

// ---------- ChatSlashSkillModels tests ----------

test('extractActiveSlashQuery and stripSlashQueryFromText handle triggers, non-triggers, and dismissal', () => {
  assert.deepEqual(extractActiveSlashQuery(''), { active: false, query: '', startIndex: -1, endIndex: -1 });
  assert.deepEqual(extractActiveSlashQuery('plain text'), { active: false, query: '', startIndex: -1, endIndex: -1 });
  assert.deepEqual(extractActiveSlashQuery('src/main/App.ets'), { active: false, query: '', startIndex: -1, endIndex: -1 });
  assert.deepEqual(extractActiveSlashQuery('/review extra'), { active: false, query: '', startIndex: -1, endIndex: -1 });
  assert.deepEqual(extractActiveSlashQuery('/foo/bar'), { active: false, query: '', startIndex: -1, endIndex: -1 });

  const bare = extractActiveSlashQuery('/');
  assert.deepEqual(bare, { active: true, query: '', startIndex: 0, endIndex: 1 });
  assert.equal(stripSlashQueryFromText('/', bare), '');

  const mid = extractActiveSlashQuery('请帮我检查 /rev');
  assert.deepEqual(mid, { active: true, query: 'rev', startIndex: 6, endIndex: 10 });
  assert.equal(stripSlashQueryFromText('请帮我检查 /rev', mid), '请帮我检查 ');

  const newline = extractActiveSlashQuery('第一行\n/kimi-audit');
  assert.deepEqual(newline, { active: true, query: 'kimi-audit', startIndex: 4, endIndex: 15 });
  assert.equal(stripSlashQueryFromText('第一行\n/kimi-audit', newline), '第一行\n');

  assert.equal(extractActiveSlashQuery('请帮我检查 ').active, false);
});

test('rankAndFilterSkills filters 50+ skills, pins recent skills, orders tiers, and caps at 6', () => {
  const skills = [];
  for (let i = 1; i <= 52; i++) {
    skills.push({
      name: `skill-${String(i).padStart(2, '0')}`,
      description: `General automation workflow #${i}`
    });
  }
  skills.push({ name: 'code-review-helper', description: 'Reviews code carefully' });
  skills.push({ name: 'rev', description: 'Exact short name' });
  skills.push({ name: 'review-pr', description: 'Prefix match' });
  skills.push({ name: 'doc-audit', description: 'Contains rev keyword in description' });
  skills.push({ name: 'late-recent-rev', description: 'Recently used skill at tail' });

  const unfiltered = rankAndFilterSkills(skills, '', ['late-recent-rev', 'skill-40', 'late-recent-rev'], SLASH_SKILL_SUGGESTION_LIMIT);
  assert.equal(unfiltered.length, 6);
  assert.equal(unfiltered[0].skill.name, 'late-recent-rev');
  assert.equal(unfiltered[0].isRecent, true);
  assert.equal(unfiltered[1].skill.name, 'skill-40');
  assert.equal(unfiltered[1].isRecent, true);
  assert.equal(unfiltered[2].skill.name, 'skill-01');
  assert.equal(unfiltered[2].isRecent, false);

  const filtered = rankAndFilterSkills(skills, 'rev', ['late-recent-rev'], SLASH_SKILL_SUGGESTION_LIMIT);
  assert.deepEqual(
    filtered.map((item) => item.skill.name),
    ['late-recent-rev', 'rev', 'review-pr', 'code-review-helper', 'doc-audit']
  );
  assert.equal(filtered[0].isRecent, true);
  assert.equal(filtered[1].isRecent, false);

  const noMatch = rankAndFilterSkills(skills, 'nonexistent-xyz', ['late-recent-rev'], SLASH_SKILL_SUGGESTION_LIMIT);
  assert.equal(noMatch.length, 0);
});

test('splitHighlightSegments splits case-insensitively and preserves full source string', () => {
  assert.deepEqual(splitHighlightSegments('', 'abc'), []);
  assert.deepEqual(splitHighlightSegments('Code-Review', ''), [{ text: 'Code-Review', matched: false }]);

  const segs = splitHighlightSegments('ReView-code-review', 'rev');
  assert.deepEqual(segs, [
    { text: 'ReV', matched: true },
    { text: 'iew-code-', matched: false },
    { text: 'rev', matched: true },
    { text: 'iew', matched: false }
  ]);
  assert.equal(segs.map((s) => s.text).join(''), 'ReView-code-review');
});

test('stepSlashHighlightIndex wraps cleanly across bounds', () => {
  assert.equal(stepSlashHighlightIndex(0, 0, 1), 0);
  assert.equal(stepSlashHighlightIndex(0, 4, 1), 1);
  assert.equal(stepSlashHighlightIndex(3, 4, 1), 0);
  assert.equal(stepSlashHighlightIndex(0, 4, -1), 3);
  assert.equal(stepSlashHighlightIndex(1, 4, -2), 3);
});

test('resolveAssistantFooterActions separates primary and overflow actions without duplication', () => {
  const withFork = resolveAssistantFooterActions(true);
  assert.deepEqual(withFork.primary, ['copy', 'side_chat']);
  assert.deepEqual(withFork.overflow, ['quote', 'fork']);
  assert.equal(withFork.primary.some((id) => withFork.overflow.includes(id)), false);

  const withoutFork = resolveAssistantFooterActions(false);
  assert.deepEqual(withoutFork.primary, ['copy', 'side_chat']);
  assert.deepEqual(withoutFork.overflow, ['quote']);
  assert.equal(withoutFork.primary.some((id) => withoutFork.overflow.includes(id)), false);
});

test('shouldWrapCodeFenceLanguage wraps prose fences and keeps code fences horizontal', () => {
  for (const proseLang of ['', '  ', 'markdown', 'MD', 'text', 'TXT', 'plain', 'PlainText']) {
    assert.equal(shouldWrapCodeFenceLanguage(proseLang), true, `Expected ${proseLang} to wrap`);
  }
  for (const codeLang of ['ts', 'typescript', 'arkts', 'json', 'bash', 'python', 'diff', 'yaml']) {
    assert.equal(shouldWrapCodeFenceLanguage(codeLang), false, `Expected ${codeLang} not to wrap`);
  }
});

// ---------- SideChatKeepAliveController tests ----------

test('closing side chat modal keeps agent alive, streams in background, and transitions status dot', async () => {
  const h = createSideChatHarness();
  const scopeKey = h.focus.getActiveSideChatScopeKey();
  const view = h.controller.activateCurrentScope('kimi-k2', 'high', 'default');
  await flushMicrotasks();

  assert.equal(view.btwAgentId, 'btw-1');
  assert.equal(h.startedAgents.length, 1);
  assert.equal(h.subscriptionRetains.length, 1);

  await h.controller.submit(scopeKey, '这段逻辑为什么这样写？', 'kimi-k2', 'high', 'default');
  assert.equal(view.generating, true);
  assert.equal(h.focus.sideChatDrafts.isGenerating(scopeKey), true);
  assert.equal(h.closedAgents.length, 0);

  // Modal closes (UI unmounts without calling close); background frames continue arriving.
  h.focus.sideChatModalOpen = false;
  h.emitWsFrame({
    type: 'item.started',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turnId: 'turn-1',
    item: makeTurnItem({ itemId: 'msg-1', type: 'assistant_message', status: 'running', text: '第一段' })
  });
  h.emitWsFrame({
    type: 'item.delta',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turnId: 'turn-1',
    itemId: 'msg-1',
    field: 'text',
    delta: '补充内容'
  });
  assert.equal(view.items.length, 1);
  assert.equal(view.items[0].text, '第一段补充内容');
  assert.equal(h.focus.sideChatDrafts.isGenerating(scopeKey), true);
  assert.equal(h.closedAgents.length, 0);

  h.emitWsFrame({
    type: 'turn.ended',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turn: { turnId: 'turn-1', status: 'ended', outcome: 'succeeded' }
  });
  assert.equal(view.generating, false);
  assert.equal(view.items[0].status, 'ended');
  assert.equal(h.focus.sideChatDrafts.isGenerating(scopeKey), false);
  assert.equal(h.focus.sideChatDrafts.hasCachedContent(scopeKey), true);

  // Re-opening modal reuses the exact same SideChatSessionView without spawning a second agent.
  const reopened = h.controller.activateCurrentScope('kimi-k2', 'high', 'default');
  await flushMicrotasks();
  assert.equal(reopened, view);
  assert.equal(reopened.items[0].text, '第一段补充内容');
  assert.equal(h.startedAgents.length, 1);
});

test('reset, session switch, device switch, and app exit close active btw agents with dedup', async () => {
  const h = createSideChatHarness();
  const view1 = h.controller.activateCurrentScope();
  await flushMicrotasks();
  assert.equal(view1.btwAgentId, 'btw-1');

  // New question ("新建提问") closes btw-1 and starts btw-2.
  const view2 = await h.controller.resetActiveSideChat();
  await flushMicrotasks();
  assert.equal(view2.btwAgentId, 'btw-2');
  assert.deepEqual(h.closedAgents.map((c) => c.agentId), ['btw-1']);
  assert.equal(h.subscriptionReleases.length, 1);

  // Switching session closes btw-2.
  h.focus.activeSessionId = 'sess-2';
  h.controller.syncForFocusChange();
  assert.deepEqual(h.closedAgents.map((c) => c.agentId), ['btw-1', 'btw-2']);

  // Start btw-3 in sess-2, then switch device -> closes btw-3.
  const view3 = h.controller.activateCurrentScope();
  await flushMicrotasks();
  assert.equal(view3.btwAgentId, 'btw-3');
  h.focus.activeDeviceId = 'dev-2';
  h.controller.syncForFocusChange();
  assert.deepEqual(h.closedAgents.map((c) => c.agentId), ['btw-1', 'btw-2', 'btw-3']);

  // Start btw-4 on dev-2, then app exit closeAllActiveSideChats() -> closes btw-4 once even if called twice.
  const view4 = h.controller.activateCurrentScope();
  await flushMicrotasks();
  assert.equal(view4.btwAgentId, 'btw-4');
  h.controller.closeAllActiveSideChats();
  h.controller.closeAllActiveSideChats();
  assert.deepEqual(h.closedAgents.map((c) => c.agentId), ['btw-1', 'btw-2', 'btw-3', 'btw-4']);
});

test('SideChatKeepAliveController handles turn.updated, turn.ended failure, turns.failed, item.removed, and turns.removed', async () => {
  const h = createSideChatHarness();
  const view = h.controller.activateCurrentScope();
  await flushMicrotasks();

  h.emitWsFrame({
    type: 'turn.started',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turn: { turnId: 't-1', status: 'running' }
  });
  assert.equal(view.generating, true);

  h.emitWsFrame({
    type: 'turn.updated',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turnId: 't-1',
    retry: { nextAttempt: 2, maxAttempts: 3 }
  });
  assert.equal(view.retryHint.includes('2/3'), true);

  h.emitWsFrame({
    type: 'turn.updated',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turnId: 't-1',
    clearRetry: true
  });
  assert.equal(view.retryHint, '');

  h.emitWsFrame({
    type: 'item.started',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turnId: 't-1',
    item: makeTurnItem({ itemId: 'i-a', type: 'assistant_message', status: 'running', text: 'A' })
  });
  h.emitWsFrame({
    type: 'item.started',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turnId: 't-1',
    item: makeTurnItem({ itemId: 'i-b', type: 'assistant_message', status: 'running', text: 'B' })
  });
  assert.equal(view.items.length, 2);

  // Remove single item.
  h.emitWsFrame({
    type: 'item.removed',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    itemId: 'i-a'
  });
  assert.deepEqual(view.items.map((it) => it.itemId), ['i-b']);

  // Turn ended with failure closes running item and surfaces error.
  h.emitWsFrame({
    type: 'turn.ended',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turn: { turnId: 't-1', status: 'ended', outcome: 'failed', endReason: 'max_steps' }
  });
  assert.equal(view.generating, false);
  assert.equal(view.items[0].status, 'ended');
  assert.equal(view.errorKind, 'turn');
  assert.equal(view.errorText.includes('最大步骤'), true);

  // turns.removed clears items belonging to t-1.
  h.emitWsFrame({
    type: 'turns.removed',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turnIds: ['t-1']
  });
  assert.equal(view.items.length, 0);

  // turns.failed surfaces error and stops generating.
  h.emitWsFrame({
    type: 'turn.started',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turn: { turnId: 't-2', status: 'running' }
  });
  h.emitWsFrame({
    type: 'turns.failed',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    msg: '上游模型超时'
  });
  assert.equal(view.generating, false);
  assert.equal(view.errorKind, 'turn');
  assert.equal(view.errorText, '上游模型超时');
});

test('unknown itemId delta creates provisional item without dropping text and reconciles with history', async () => {
  const h = createSideChatHarness();
  const view = h.controller.activateCurrentScope();
  await flushMicrotasks();
  const initialHistoryCalls = h.listTurnsCalls.length;

  h.setTurns([
    makeTurn('t-unknown', [
      makeTurnItem({ itemId: 'ghost-1', type: 'assistant_message', status: 'running', text: 'Hel' })
    ], 'running')
  ]);

  // Two rapid deltas before any item.started arrives.
  h.emitWsFrame({
    type: 'item.delta',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turnId: 't-unknown',
    itemId: 'ghost-1',
    field: 'text',
    delta: 'Hel'
  });
  h.emitWsFrame({
    type: 'item.delta',
    sessionId: 'sess-1',
    agentId: 'btw-1',
    turnId: 't-unknown',
    itemId: 'ghost-1',
    field: 'text',
    delta: 'lo World'
  });

  assert.equal(view.items.length, 1);
  assert.equal(view.items[0].text, 'Hello World');
  await flushMicrotasks();

  // Reconcile fetched history once and preserved longer live streamed text.
  assert.equal(h.listTurnsCalls.length, initialHistoryCalls + 1);
  assert.equal(view.items.length, 1);
  assert.equal(view.items[0].text, 'Hello World');
});

test('fork_boundary truncates inherited main session history from side chat view', async () => {
  const h = createSideChatHarness({
    turns: [
      makeTurn('main-turn-1', [
        makeTurnItem({ itemId: 'main-u1', type: 'user_message', text: '主会话问题' }),
        makeTurnItem({ itemId: 'main-a1', type: 'assistant_message', text: '主会话答复' })
      ]),
      makeTurn('boundary-turn', [
        makeTurnItem({ itemId: 'fork-1', type: 'system', systemKind: 'fork_boundary' })
      ]),
      makeTurn('btw-turn-1', [
        makeTurnItem({ itemId: 'btw-u1', type: 'user_message', text: '侧聊提问' }),
        makeTurnItem({ itemId: 'btw-a1', type: 'assistant_message', text: '侧聊回答' })
      ])
    ]
  });

  const view = h.controller.activateCurrentScope();
  await flushMicrotasks();

  assert.equal(view.lastBoundarySeen, true);
  assert.deepEqual(view.items.map((item) => item.itemId), ['btw-u1', 'btw-a1']);
});

test('realtimeChannelRevision change recovers subscription and reconciles history for background side chat', async () => {
  const h = createSideChatHarness();
  const scopeKey = h.focus.getActiveSideChatScopeKey();
  const view = h.controller.activateCurrentScope('kimi-k2', 'high', 'default');
  await flushMicrotasks();

  await h.controller.submit(scopeKey, '后台重连测试', 'kimi-k2', 'high', 'default');
  assert.equal(view.generating, true);
  const retainsBeforeDrop = h.subscriptionRetains.length;
  const listCallsBeforeDrop = h.listTurnsCalls.length;

  // Simulate modal closed (keep-alive in background) and channel drop.
  h.focus.sideChatModalOpen = false;
  h.setCanWrite(false);
  h.focus.realtimeChannelRevision = 1;
  h.controller.syncForRealtimeChannelChange();
  await flushMicrotasks();

  assert.equal(view.channelCanWrite, false);
  assert.equal(h.subscriptionRetains.length, retainsBeforeDrop);

  // Remote turn finished while disconnected; now channel reconnects and bumps realtimeChannelRevision.
  h.setTurns([
    makeTurn('btw-turn-reconciled', [
      makeTurnItem({ itemId: 'u-rec', type: 'user_message', text: '后台重连测试' }),
      makeTurnItem({ itemId: 'a-rec', type: 'assistant_message', status: 'ended', text: '重连后补齐的完整回答' })
    ], 'ended')
  ]);
  h.setCanWrite(true);
  h.focus.realtimeChannelRevision = 2;
  h.controller.syncForRealtimeChannelChange();
  // Second call on the same revision (e.g. shell + modal both reacting) must deduplicate.
  h.controller.syncForRealtimeChannelChange();
  await flushMicrotasks();

  assert.equal(view.channelCanWrite, true);
  assert.equal(h.subscriptionRetains.length, retainsBeforeDrop + 1);
  assert.deepEqual(h.subscriptionRetains[h.subscriptionRetains.length - 1].agentIds, ['btw-1']);
  assert.equal(h.subscriptionReleases.includes('sub-1'), true);
  assert.equal(h.listTurnsCalls.length, listCallsBeforeDrop + 1);
  assert.equal(view.generating, false);
  assert.equal(h.focus.sideChatDrafts.isGenerating(scopeKey), false);
  assert.equal(h.focus.sideChatDrafts.hasCachedContent(scopeKey), true);
  assert.equal(view.items[view.items.length - 1].text, '重连后补齐的完整回答');
});

test('realtimeChannelRevision bootstraps side chat automatically after initial offline start failure', async () => {
  const h = createSideChatHarness({
    canWrite: false,
    startError: new Error('offline')
  });
  const view = h.controller.activateCurrentScope('kimi-k2', 'medium', 'default');
  await flushMicrotasks();

  assert.equal(view.btwAgentId, '');
  assert.equal(view.errorKind, 'start');
  assert.equal(h.subscriptionRetains.length, 0);

  // Channel recovers and revision advances.
  h.setStartError(null);
  h.setCanWrite(true);
  h.focus.realtimeChannelRevision = 1;
  h.controller.syncForRealtimeChannelChange();
  await flushMicrotasks();

  assert.equal(view.btwAgentId, 'btw-1');
  assert.equal(view.errorKind, '');
  assert.equal(h.subscriptionRetains.length, 1);
  assert.equal(h.listTurnsCalls.length, 1);
});

test('side chat presentation helpers strip ANSI codes and format tool call badges', () => {
  assert.equal(stripSideChatAnsiCodes('\u001b[32mok\u001b[0m'), 'ok');
  const noteItem = makeTurnItem({ type: 'notification', text: '\u001b[31m警告\u001b[0m' });
  assert.equal(sideChatItemMarkdownText(noteItem), '警告');

  const toolItem = makeTurnItem({
    type: 'tool_call',
    toolName: 'Read',
    status: 'running',
    stage: 'awaiting_approval',
    inputText: 'src/App.ets'
  });
  const presented = presentSideChatToolCall(toolItem);
  assert.equal(presented.name, 'Read');
  assert.equal(presented.statusLabel, '等待审批');
  assert.equal(presented.tone, 'amber');
  assert.equal(presented.detail, 'src/App.ets');
});


function historyTurn(ordinal, itemId, status = 'ended') {
  return makeTurn(`turn-${ordinal}`, [makeTurnItem({ itemId, status, text: itemId })], status, { ordinal });
}

function boundaryTurn() {
  return makeTurn('turn-2', [
    makeTurnItem({ itemId: 'parent-item-in-boundary-turn' }),
    makeTurnItem({ itemId: 'fork', type: 'system', systemKind: 'fork_boundary' }),
    makeTurnItem({ itemId: 'first-side-item' })
  ], 'ended', { ordinal: 2 });
}

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((done, fail) => { resolve = done; reject = fail; });
  return { promise, resolve, reject };
}

test('side chat walks older pages to the boundary and preserves verified history across latest-page refreshes', async () => {
  const older = deferred();
  let latest = { turns: [historyTurn(4, 'side-4'), historyTurn(5, 'side-5')], hasMore: true };
  const h = createSideChatHarness({ getPage(cursor) {
    if (cursor === 4) return { turns: [historyTurn(3, 'side-3')], hasMore: true };
    if (cursor === 3) return older.promise;
    assert.equal(cursor, undefined);
    return latest;
  } });
  const view = h.controller.activateCurrentScope();
  await flushMicrotasks(16);
  assert.deepEqual(h.listTurnsCalls.map((call) => call.cursor), [undefined, 4, 3]);
  assert.deepEqual(view.items, []);

  older.resolve({ turns: [historyTurn(1, 'parent'), boundaryTurn()], hasMore: true });
  await flushMicrotasks();
  assert.equal(view.lastBoundarySeen, true);
  assert.deepEqual(view.items.map((item) => item.itemId), ['first-side-item', 'side-3', 'side-4', 'side-5']);

  latest = { turns: [historyTurn(5, 'side-5'), historyTurn(6, 'side-6')], hasMore: true };
  h.focus.realtimeChannelRevision += 1;
  h.controller.syncForRealtimeChannelChange();
  await flushMicrotasks(12);
  assert.deepEqual(h.listTurnsCalls.map((call) => call.cursor), [undefined, 4, 3, undefined]);
  assert.deepEqual(view.items.map((item) => item.itemId), ['first-side-item', 'side-3', 'side-4', 'side-5', 'side-6']);

  h.emitWsFrame({ type: 'item.delta', sessionId: 'sess-1', agentId: 'btw-1', turnId: 'turn-2',
    itemId: 'parent-item-in-boundary-turn', field: 'text', delta: 'private' });
  h.emitWsFrame({ type: 'turns', sessionId: 'sess-1', agentId: 'btw-1', turns: latest.turns, hasMore: true });
  assert.deepEqual(view.items.map((item) => item.itemId), ['first-side-item', 'side-3', 'side-4', 'side-5', 'side-6']);
});

test('side chat retries a failed boundary lookup without publishing an ambiguous partial page', async () => {
  let readable = false;
  const h = createSideChatHarness({ getPage(cursor) {
    if (cursor === undefined) return { turns: [historyTurn(3, 'side')], hasMore: true };
    assert.equal(cursor, 3);
    if (!readable) throw new Error('temporary network error');
    return { turns: [historyTurn(1, 'parent'), boundaryTurn()], hasMore: false };
  } });
  const view = h.controller.activateCurrentScope();
  await flushMicrotasks(12);
  assert.equal(view.errorKind, 'history');
  assert.deepEqual(view.items, []);

  readable = true;
  h.controller.retry(view.scopeKey);
  await flushMicrotasks();
  assert.equal(view.errorKind, '');
  assert.deepEqual(view.items.map((item) => item.itemId), ['first-side-item', 'side']);
});

test('accepted side chat submissions complete with pending history and stale responses cannot resurrect turns', async () => {
  const firstReload = deferred();
  const secondReload = deferred();
  const pages = [{ turns: [boundaryTurn()], hasMore: false }, firstReload.promise, secondReload.promise];
  const h = createSideChatHarness({ getPage: () => pages.shift() });
  const view = h.controller.activateCurrentScope();
  await flushMicrotasks(12);

  const firstSubmit = h.controller.submit(view.scopeKey, '第一问');
  let completed = false;
  void firstSubmit.then(() => { completed = true; });
  await flushMicrotasks();
  assert.equal(completed, true);
  assert.equal(view.submitting, false);
  assert.equal(view.generating, true);

  await h.controller.submit(view.scopeKey, '第二问');
  h.emitWsFrame({ type: 'turn.started', sessionId: 'sess-1', agentId: 'btw-1', turn: { turnId: 'turn-4', ordinal: 4 } });
  h.emitWsFrame({ type: 'item.started', sessionId: 'sess-1', agentId: 'btw-1', turnId: 'turn-4',
    item: makeTurnItem({ itemId: 'new', status: 'running', text: 'Live reply' }) });
  h.emitWsFrame({ type: 'item.removed', sessionId: 'sess-1', agentId: 'btw-1', itemId: 'removed' });
  h.emitWsFrame({ type: 'turn.ended', sessionId: 'sess-1', agentId: 'btw-1',
    turn: { turnId: 'turn-4', ordinal: 4, status: 'ended' } });
  secondReload.resolve({ turns: [boundaryTurn(), historyTurn(3, 'removed'), historyTurn(4, 'new', 'running')], hasMore: false });
  firstReload.reject(new Error('earlier history failed'));
  await flushMicrotasks(12);

  assert.equal(h.submittedPrompts.length, 2);
  assert.equal(view.generating, false);
  assert.equal(view.errorKind, '');
  assert.deepEqual(view.items.map((item) => [item.itemId, item.status, item.text]),
    [['first-side-item', 'ended', ''], ['new', 'ended', 'Live reply']]);
});

test('slash overlay scroll height and ambient strips adapt cleanly under short-screen soft keyboard compression', () => {
  // Pura X Max unfolded (939x664vp) with keyboard open: stage shrinks to ~288vp
  assert.equal(isSoftKeyboardCompressed(288, 665), true);
  assert.equal(shouldHideAmbientChatStrips(false, 288, 665), true);
  assert.equal(shouldHideAmbientChatStrips(true, 288, 665), true);
  const unfoldedWithChips = computeSlashOverlayScrollMaxHeight(288, 4, true, true);
  assert.equal(unfoldedWithChips, 80);
  const unfoldedNoChips = computeSlashOverlayScrollMaxHeight(288, 4, true, false);
  assert.equal(unfoldedNoChips, 108);

  // Pura X Max unfolded with keyboard closed: stage ~584vp, ambient strips stay visible when slash closed
  assert.equal(isSoftKeyboardCompressed(584, 665), false);
  assert.equal(shouldHideAmbientChatStrips(false, 584, 665), false);
  assert.equal(shouldHideAmbientChatStrips(true, 584, 665), true);
  assert.equal(computeSlashOverlayScrollMaxHeight(584, 4, true, true), 168);

  // Pura X Max folded narrow (459x672vp) with keyboard open: stage ~372vp, topReserve ~82vp
  assert.equal(isSoftKeyboardCompressed(372, 672), true);
  assert.equal(shouldHideAmbientChatStrips(false, 372, 672), false);
  assert.equal(shouldHideAmbientChatStrips(true, 372, 672), true);
  assert.equal(computeSlashOverlayScrollMaxHeight(372, 82, true, true), 86);

  // Regular phone (390x844vp) with keyboard open keeps full suggestion height
  assert.equal(computeSlashOverlayScrollMaxHeight(544, 96, false, false), 228);

  // Extreme compression floors at 56vp so at least one skill suggestion remains scrollable
  assert.equal(computeSlashOverlayScrollMaxHeight(220, 4, true, true), 56);
  // Unmeasured stage height falls back to default cap
  assert.equal(computeSlashOverlayScrollMaxHeight(0, 0, true, true), 168);
  assert.equal(computeSlashOverlayScrollMaxHeight(0, 0, false, false), 228);
});

test('computeApprovalDockMaxHeight adapts under soft keyboard compression without pushing ComposerCapsule off screen', () => {
  // Uncompressed states preserve compact (232vp) and regular (380vp) defaults
  assert.equal(computeApprovalDockMaxHeight(584, 664, 4, true, false), 232);
  assert.equal(computeApprovalDockMaxHeight(584, 664, 4, true, true), 232);
  assert.equal(computeApprovalDockMaxHeight(748, 844, 96, false, false), 380);
  assert.equal(computeApprovalDockMaxHeight(0, 664, 4, true, false), 232);
  assert.equal(computeApprovalDockMaxHeight(0, 844, 96, false, true), 380);

  // Pura X Max unfolded (939x664vp) with keyboard open: stage ~288vp, topReserve 4vp
  const unfoldedPlain = computeApprovalDockMaxHeight(288, 664, 4, true, false);
  const unfoldedFeedback = computeApprovalDockMaxHeight(288, 664, 4, true, true);
  assert.equal(unfoldedPlain, 120);
  assert.equal(unfoldedFeedback, 148);
  assert.ok(unfoldedPlain < 232 && unfoldedPlain >= 104);
  assert.ok(unfoldedFeedback < 232 && unfoldedFeedback > unfoldedPlain);
  // Dock content + chrome (26vp) + ComposerCapsule (~104vp) stays within usable 284vp
  assert.ok(unfoldedFeedback + 26 + 104 <= 288 - 4);

  // Pura X Max folded narrow (459x672vp) with keyboard open: stage ~372vp, topReserve 82vp
  const foldedPlain = computeApprovalDockMaxHeight(372, 672, 82, true, false);
  const foldedFeedback = computeApprovalDockMaxHeight(372, 672, 82, true, true);
  assert.equal(foldedPlain, 126);
  assert.equal(foldedFeedback, 154);
  assert.ok(foldedFeedback + 26 + 104 <= 372 - 82);

  // Regular phone (390x844vp) with keyboard open: stage ~544vp, topReserve 96vp
  assert.equal(computeApprovalDockMaxHeight(544, 844, 96, false, false), 284);
  assert.equal(computeApprovalDockMaxHeight(544, 844, 96, false, true), 312);

  // Wide tablet (1200x800vp) with plenty of room still respects baseMax cap
  assert.equal(computeApprovalDockMaxHeight(560, 800, 4, false, true), 380);

  // Extreme compression floors at 104vp so internal Scroll stays usable
  assert.equal(computeApprovalDockMaxHeight(220, 664, 4, true, false), 104);
  assert.equal(computeApprovalDockMaxHeight(220, 664, 4, true, true), 104);
});

test('computeComposerSheetMaxHeight clamps sheet and popover heights under soft keyboard compression', () => {
  // Uncompressed states preserve original windowHeightVp ratios (0.66 popover / 0.86 sheet)
  assert.equal(computeComposerSheetMaxHeight(584, 664, true), Math.floor(664 * 0.66));
  assert.equal(computeComposerSheetMaxHeight(584, 664, false), Math.floor(664 * 0.86));
  assert.equal(computeComposerSheetMaxHeight(748, 844, false), Math.floor(844 * 0.86));
  assert.equal(computeComposerSheetMaxHeight(0, 664, false), Math.floor(664 * 0.86));

  // Pura X Max unfolded (664vp) with keyboard open: stage ~288vp
  assert.equal(computeComposerSheetMaxHeight(288, 664, true), 264);
  assert.equal(computeComposerSheetMaxHeight(288, 664, false), 276);

  // Pura X Max folded narrow (672vp) with keyboard open: stage ~372vp -> sheet capped at 360vp
  assert.equal(computeComposerSheetMaxHeight(372, 672, false), 360);
  assert.equal(computeComposerSheetMaxHeight(372, 672, true), 348);

  // Regular phone (844vp) with keyboard open: stage ~544vp
  assert.equal(computeComposerSheetMaxHeight(544, 844, false), 532);
  assert.equal(computeComposerSheetMaxHeight(544, 844, true), 520);

  // Extreme compression floors at 180vp
  assert.equal(computeComposerSheetMaxHeight(180, 664, true), 180);
  assert.equal(computeComposerSheetMaxHeight(180, 664, false), 180);
});
