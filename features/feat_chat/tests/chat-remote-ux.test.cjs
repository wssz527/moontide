const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const sdkHome = process.env.DEVECO_SDK_HOME;
const ts = sdkHome
  ? require(path.join(sdkHome, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'))
  : require('typescript');
const chat = path.join(__dirname, '../src/main/ets');
const networkModels = path.resolve(__dirname, '../../../commons/core_network/src/main/ets/models');
const cache = new Map();
const platform = new Map([
  ['@kit.ArkTS', { JSON, util: { generateRandomUUID: randomUUID } }],
  ['@kit.PerformanceAnalysisKit', { hilog: { info() {}, warn() {}, error() {}, debug() {} } }]
]);

function loadEts(file) {
  if (cache.has(file)) {
    return cache.get(file).exports;
  }
  const module = { exports: {} };
  cache.set(file, module);
  const localRequire = (specifier) => {
    if (platform.has(specifier)) {
      return platform.get(specifier);
    }
    assert.ok(specifier.startsWith('.'), `Missing test adapter for ${specifier}`);
    return loadEts(path.resolve(path.dirname(file), `${specifier}.ets`));
  };
  const { outputText } = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    fileName: `${file}.ts`,
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, experimentalDecorators: true }
  });
  const noOpDecorator = () => {};
  Function('require', 'module', 'exports', 'ObservedV2', 'Trace', outputText)(
    localRequire, module, module.exports, noOpDecorator, noOpDecorator
  );
  return module.exports;
}

const network = {
  ...loadEts(path.join(networkModels, 'ConversationModels.ets')),
  ...loadEts(path.join(networkModels, 'SmartUiModels.ets')),
  ...loadEts(path.join(networkModels, 'InteractionAndTaskModels.ets')),
  ...loadEts(path.join(networkModels, 'ProtocolEnvelope.ets')),
  ...loadEts(path.join(networkModels, 'ChatQuoteModels.ets')),
  ...loadEts(path.join(networkModels, 'SettingsAndCatalogModels.ets')),
  ...loadEts(path.join(networkModels, 'DomainLabels.ets')),
  ...loadEts(path.join(networkModels, '../datasource/LiveConversationMappers.ets'))
};
platform.set('@kimi/core_network', network);
const {
  AgentRuntimeState,
  ConversationTurnState,
  InteractionState,
  QuoteRef,
  RemoteApiError,
  TaskState,
  TurnItemState,
  resolveThinkingSpec
} = network;
const { buildChatSubagentSummaries, buildRows, collectSessionContextImages, resolveSessionImageGallery } =
  loadEts(path.join(chat, 'models/ChatRowModels.ets'));
const {
  buildMarkdownContextImage,
  classifyMarkdownImageSource,
  extractAttachmentImages,
  extractToolMediaImages,
  resolveContextImageQuoteTarget
} = loadEts(path.join(chat, 'models/ChatContextImages.ets'));
const {
  ComposerChip,
  ModelOptionEntry,
  THINKING_EFFORT_OPTIONS,
  describeChatChannelReadiness,
  formatModelThinkingSummary,
  matchesChatSourceHost,
  resolveAllowedEfforts,
  resolveModelThinkingSpec,
  resolveVisibleThinkingOptions,
  selectThinkingEffortForModel
} = loadEts(path.join(chat, 'models/ChatComposerModels.ets'));
const {
  describeChannelReadinessReason,
  isSideChatVisibleItem,
  matchesWsSourceHost
} = loadEts(path.resolve(__dirname, '../../feat_workspace/src/main/ets/components/WorkspaceModels.ets'));
const { phoneAttachmentName, phoneAttachmentMimeType, uploadedAttachmentPart } =
  loadEts(path.join(chat, 'models/PhoneAttachmentModels.ets'));
const { LocalPromptDraft, LocalPromptQueueStore, buildQueueStripItems, joinDraftText } =
  loadEts(path.join(chat, 'state/LocalPromptQueueStore.ets'));
const { decodeWsServerFrame } = loadEts(path.join(networkModels, '../transport/LiveWsDecoder.ets'));
const { buildChatTextLines, chatWorkspaceFilePath, formatLatexMath, splitChatText } =
  loadEts(path.join(chat, 'models/ChatTextSegments.ets'));
const interactionModels = loadEts(path.join(chat, 'models/ChatInteractionModels.ets'));
const { planReviewApprovalOptions } = interactionModels;
const { ChatStreamController, getSharedChatStreamController } =
  loadEts(path.join(chat, 'state/ChatStreamController.ets'));
const { ChatSessionCache } = loadEts(path.join(chat, 'state/ChatSessionCache.ets'));
const { ComposerSessionDraftStore, getComposerSessionDraftStore, nextComposerDraftOwnerId } =
  loadEts(path.join(chat, 'state/ComposerSessionDraftStore.ets'));
const { DevicesSidebarCache, devicesSidebarSourceTargetKey } = loadEts(path.resolve(__dirname,
  '../../feat_devices/src/main/ets/models/DevicesSidebarCache.ets'));

function componentMethod(file, name, bindings) {
  const source = fs.readFileSync(path.join(chat, file), 'utf8');
  const method = source.match(new RegExp(`^  private ((?:async )?${name}\\([^]*?^  \\})`, 'm'));
  assert.ok(method, `Missing ${name} in ${file}`);
  const { outputText } = ts.transpileModule(`class TestComponent { ${method[1]} }`, {
    compilerOptions: { target: ts.ScriptTarget.ES2022 }
  });
  return Function(...Object.keys(bindings), `${outputText}\nreturn TestComponent.prototype.${name};`)(
    ...Object.values(bindings)
  );
}

function item(itemId, type, text = '', extra = {}) {
  return Object.assign(new TurnItemState(), { itemId, type, text, status: 'ended' }, extra);
}

function opener(id, text = '', kind = 'user', extra = {}) {
  return item(id, 'user_message', text, { origin: { kind }, placement: 'opener', ...extra });
}

function turn(ordinal, items, extra = {}) {
  return Object.assign(new ConversationTurnState(), {
    turnId: `turn-${ordinal}`, ordinal, items, turnNumber: ordinal * 2, status: 'ended', outcome: 'completed'
  }, extra);
}

function tails(rows) {
  return rows.filter((row) => row.isTailAssistant);
}

test('one footer copies the whole round and forks at its last turn, including a tool-only continuation', () => {
  const turns = [
    turn(1, [opener('prompt', '先看状态'), item('first', 'assistant_message', '第一段')]),
    turn(2, [opener('wake', '', 'system'), item('second', 'assistant_message', '第二段'),
      item('empty', 'assistant_message', '  ')]),
    turn(3, [opener('retry', '', 'retry'), item('tool', 'tool_call')]),
    turn(4, [opener('next', '下一问'), item('next-reply', 'assistant_message', '新一轮')])
  ];
  const rows = buildRows('chat', turns.slice().reverse());
  assert.deepEqual(rows.filter((row) => row.kind === 'user_message').map((row) => row.itemId), ['prompt', 'next']);
  assert.deepEqual(tails(rows).map((row) => [row.itemId, row.roundCopyText, row.forkTurnNumber, row.canForkFromTurn]), [
    ['second', '第一段\n\n第二段', 6, true], ['next-reply', '新一轮', 8, true]
  ]);
  assert.equal(rows.find((row) => row.itemId === 'first').roundCopyText, '');
});

test('round grouping distinguishes visible openers, steer input and system boundaries', () => {
  const turns = [
    turn(1, [opener('empty-user'), item('a', 'assistant_message', 'A')]),
    turn(2, [opener('empty-hook', '', 'hook'), opener('steer', '插队', 'user', { placement: 'steer' }),
      item('b', 'assistant_message', 'B')]),
    turn(3, [item('compaction', 'system', '', { systemKind: 'compaction' })], { kind: 'system', turnNumber: undefined }),
    turn(4, [item('c', 'assistant_message', 'C')]),
    turn(5, [opener('attachments', '', 'user', { attachments: [{ name: '白板.png' }] }),
      item('d', 'assistant_message', 'D')]),
    turn(6, [opener('skills', '', 'user', { skills: [{ name: 'outline' }] }), item('e', 'assistant_message', 'E')]),
    ...['cron', 'goal', 'skill', 'plugin_command'].map((kind, index) =>
      turn(7 + index, [opener(kind, '', kind), item(`reply-${kind}`, 'assistant_message', kind)])),
    turn(11, [item('fork', 'system', '', { systemKind: 'fork_boundary' })], { kind: 'system', turnNumber: undefined }),
    turn(12, [item('f', 'assistant_message', 'F')]),
    turn(13, [opener('hook-with-text', '系统准备就绪', 'hook'), item('g', 'assistant_message', 'G')])
  ];
  const rows = buildRows('chat', turns);
  assert.deepEqual(tails(rows).map((row) => row.roundCopyText),
    ['A\n\nB', 'C', 'D', 'E', 'cron', 'goal', 'skill', 'plugin_command', 'F', 'G']);
  assert.deepEqual(rows.filter((row) => row.kind === 'user_message').map((row) => row.itemId),
    ['steer', 'attachments', 'skills', 'cron', 'goal', 'skill', 'plugin_command', 'hook-with-text']);
});

test('a mounted footer is hidden for a running continuation and moves to its final prose when ended', () => {
  const firstTurn = turn(1, [opener('prompt', '问'), item('a', 'assistant_message', 'A')]);
  const initial = buildRows('chat', [firstTurn]);
  const a = tails(initial)[0];
  const map = new Map(initial.map((row) => [row.rowKey, row]));
  const continuation = turn(2, [opener('wake', '', 'system')], { status: 'running', outcome: undefined });
  const running = buildRows('chat', [firstTurn, continuation], map);
  assert.equal(tails(running)[0], a);
  assert.equal(a.turnCompleted, false);
  assert.equal(a.canForkFromTurn, false);
  continuation.items.push(item('b', 'assistant_message', 'B'));
  continuation.status = 'ended';
  const ended = buildRows('chat', [firstTurn, continuation], map);
  assert.equal(a.isTailAssistant, false);
  assert.equal(a.roundCopyText, '');
  assert.deepEqual(tails(ended).map((row) => [row.itemId, row.turnCompleted]), [['b', true]]);
});

test('phone URI names, case-insensitive MIME types and uploaded prompt parts match the protocol', () => {
  assert.equal(phoneAttachmentName('file://media/Photo/8/IMG/%E7%99%BD%E6%9D%BF%20%23%2B.PNG?x=1'), '白板 #+.PNG');
  assert.equal(phoneAttachmentName('file://docs/storage/%E6%8D%9F%25%E5%9D%8F.pdf'), '损%坏.pdf');
  assert.equal(phoneAttachmentName('file://docs/storage/%invalid.txt'), '%invalid.txt');
  const chip = (label, id) => new ComposerChip('upload', label, id, id, phoneAttachmentMimeType(label), 12);
  assert.equal(phoneAttachmentMimeType('photo.HEIC'), 'image/heic');
  assert.equal(phoneAttachmentMimeType('track.M4A'), 'audio/mp4');
  assert.equal(phoneAttachmentMimeType('archive.unknown'), 'application/octet-stream');
  assert.deepEqual(uploadedAttachmentPart(chip('白板 #+.PNG', 'one')),
    { type: 'image', source: { kind: 'file', fileId: 'one' }, name: '白板 #+.PNG' });
  assert.deepEqual(uploadedAttachmentPart(chip('演示.MOV', 'two')),
    { type: 'video', source: { kind: 'file', fileId: 'two' }, name: '演示.MOV' });
  assert.deepEqual(uploadedAttachmentPart(chip('记录.pdf', 'three')),
    { type: 'file', fileId: 'three', name: '记录.pdf', mediaType: 'application/pdf', size: 12 });
});

test('native picker options, cancellation, real bytes and FD cleanup at the kit boundary', async () => {
  const context = {};
  let size = 3;
  let reads = [1, 2];
  let readAt = 0;
  let closes = 0;
  const file = { fd: 40 };
  const photoUri = 'file://media/Photo/8/IMG/test.mp4';
  platform.set('@kit.MediaLibraryKit', { photoAccessHelper: {
    PhotoSelectOptions: class {},
    PhotoViewMIMETypes: { IMAGE_VIDEO_TYPE: 'all-media' },
    PhotoViewPicker: class {
      async select(options) {
        assert.deepEqual({ ...options }, { MIMEType: 'all-media', maxSelectNumber: 5, isOriginalSupported: true });
        return { photoUris: [photoUri] };
      }
    }
  } });
  platform.set('@kit.CoreFileKit', {
    picker: {
      DocumentSelectOptions: class {},
      DocumentViewPicker: class {
        constructor(actual) { assert.equal(actual, context); }
        async select(options) { assert.equal(options.maxSelectNumber, 5); return []; }
      }
    },
    fileIo: {
      OpenMode: { READ_ONLY: 0 },
      async open(uri, mode) { assert.equal(uri, photoUri); assert.equal(mode, 0); readAt = 0; return file; },
      async stat(fd) { assert.equal(fd, file.fd); return { size }; },
      async read(fd, buffer, options) {
        assert.equal(fd, file.fd);
        const count = reads.shift() ?? 0;
        assert.ok(count <= options.length);
        new Uint8Array(buffer).set([65, 0, 255].slice(readAt, readAt + count));
        readAt += count;
        return count;
      },
      async close(actual) { assert.equal(actual, file); closes += 1; }
    }
  });
  const { pickPhoneAttachments, readPhoneAttachment } =
    loadEts(path.join(chat, 'components/composer/PhoneAttachmentPicker.ets'));
  assert.deepEqual(await pickPhoneAttachments('album', context), [photoUri]);
  assert.deepEqual(await pickPhoneAttachments('document', context), []);
  const payload = await readPhoneAttachment(photoUri);
  assert.equal(payload.fileName, 'test.mp4');
  assert.equal(payload.mimeType, 'video/mp4');
  assert.deepEqual([...new Uint8Array(payload.content)], [65, 0, 255]);
  reads = [2, 0];
  await assert.rejects(() => readPhoneAttachment(photoUri), /读取不完整/);
  size = 0;
  await assert.rejects(() => readPhoneAttachment(photoUri), /空文件/);
  size = 50 * 1024 * 1024 + 1;
  await assert.rejects(() => readPhoneAttachment(photoUri), /超过 50 MB/);
  assert.equal(closes, 4);
});

function draft(id, extras = {}) {
  const { editText = id, chips = [], quoteRefs = [], quoteComment = '', hostId = 'ssh-a' } = extras;
  return new LocalPromptDraft(id, { content: [{ type: 'text', text: id }], promptId: id },
    editText, chips, quoteRefs, quoteComment, hostId);
}

function prompt(id, status) {
  return { promptId: id, content: [{ type: 'text', text: id }], status };
}

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
}

function controllerFixture(t, uid) {
  const sessionId = `session-${uid}`;
  const unsupportedIds = new Set();
  const focus = {
    activeDeviceId: `device-${uid}`,
    activeHostId: 'ssh-a',
    activeDataSourceMode: 'live_relay',
    activeRelayRegion: 'mainland-cn',
    activeSessionId: sessionId,
    accountId: `account-${uid}`,
    sourceRevision: 0,
    focusRevision: 0,
    lastScenarioEventSeq: 0,
    hasPendingApproval: () => false,
    hasPendingQuestion: () => false,
    setPendingApproval: () => {},
    setPendingQuestion: () => {},
    setUnsupportedInteraction: (id) => { unsupportedIds.add(id); },
    isUnsupportedInteraction: (id) => unsupportedIds.has(id),
    clearUnsupportedInteraction: (id) => {
      if (id === undefined) {
        unsupportedIds.clear();
      } else {
        unsupportedIds.delete(id);
      }
    },
    setSessionSubagentSummary: (total, running, primaryId, primaryTitle) => {
      focus.activeSessionSubagentCount = total;
      focus.activeSessionRunningSubagentCount = running;
      focus.activeSessionPrimarySubagentId = primaryId;
      focus.activeSessionPrimarySubagentTitle = primaryTitle;
    },
    bumpSessionMutation: () => {}
  };
  const listeners = new Set();
  const calls = [];
  const runtime = new AgentRuntimeState();
  runtime.sessionId = sessionId;
  runtime.model = 'fixture';
  let history = [];
  let historyMore = false;
  let remote = [];
  let remoteActive;
  let pendingInteractions = [];
  let listPromptsOverride;
  let listTurnsOverride;
  let undoResult = [];
  const subscriptions = [];
  const releases = [];
  let retainSubscriptionOverride;
  let submitResult;
  let steerResult;
  let remoteSteer = true;
  let readinessOverride;
  const ds = {
    addWsListener: (listener) => listeners.add(listener),
    removeWsListener: (listener) => listeners.delete(listener),
    subscribeSession: async () => {},
    unsubscribeSession: async () => {},
    getRealtimeChannelReadiness: (deviceId, hostId = '') => readinessOverride !== undefined
      ? readinessOverride
      : { deviceId, hostId, state: 'ready', canWrite: true, reason: '' },
    abortPrompt: async (session, hostId) => {
      calls.push(['abort', session, hostId]);
      return true;
    },
    listAgentTurns: async (_session, _agent, before) =>
      listTurnsOverride ? await listTurnsOverride(before, _session) : { turns: history, hasMore: historyMore },
    listPendingInteractions: async () => await pendingInteractions,
    listSessionTasks: async () => [],
    getAgentRuntimeSnapshot: async () => runtime,
    listPrompts: async (session) => listPromptsOverride ? await listPromptsOverride(session) :
      { active: remoteActive, queued: remote },
    undoTurn: async () => {
      if (undoResult instanceof Error) throw undoResult;
      history = history.filter((turn) => !undoResult.includes(turn.turnId));
      return { removedTurnIds: undoResult };
    },
    deleteUploadedFile: async (id, hostId) => { calls.push(['delete', id, hostId]); return true; },
    submitPrompt: async (session, request, hostId) => {
      calls.push(['submit', request.promptId, hostId, session]);
      return submitResult === undefined ? prompt(request.promptId, 'running') : await submitResult;
    },
    steerPrompt: async (session, request, hostId) => {
      calls.push(['steer', request.promptId, hostId, session]);
      return steerResult === undefined ? prompt(request.promptId, 'running') : await steerResult;
    },
    steerQueuedPrompts: async (session, ids, hostId) => {
      calls.push(['remote-steer', ids, hostId, session]);
      if (remoteSteer) remote = remote.filter((row) => !ids.includes(row.promptId));
      return { steered: remoteSteer, promptIds: remoteSteer ? ids : [] };
    }
  };
  network.getWorkspaceFocusStore = () => focus;
  network.DataSourceProvider = {
    getActiveDataSource: () => ds,
    captureRemoteSource: (session = focus.activeSessionId, host = focus.activeHostId) => ({
      source: ds, sessionId: session, hostId: host, mode: focus.activeDataSourceMode, region: focus.activeRelayRegion,
      accountId: focus.accountId, deviceId: focus.activeDeviceId,
      sourceRevision: focus.sourceRevision, focusRevision: focus.focusRevision
    }),
    isRemoteSourceCurrent: (source, requireFocus = true) => source.source === ds &&
      source.accountId === focus.accountId && source.deviceId === focus.activeDeviceId &&
      source.sourceRevision === focus.sourceRevision && (!requireFocus ||
        (source.focusRevision === focus.focusRevision && source.hostId === focus.activeHostId)),
    retainSessionSubscription: async (source) => {
      subscriptions.push([source.sessionId, source.hostId]);
      if (retainSubscriptionOverride) await retainSubscriptionOverride;
      return { release: async () => { releases.push([source.sessionId, source.hostId]); } };
    }
  };
  const controller = new ChatStreamController();
  t.after(() => controller.detach());
  const emit = (frame, sourceHostId) => {
    for (const listener of listeners) {
      listener.onFrame({ sessionId, agentId: 'main', ...frame }, sourceHostId);
    }
  };
  const agent = (status) => {
    runtime.status = status;
    emit({ type: 'agent', status, compacting: false, model: 'fixture' });
  };
  const start = (ordinal) => {
    agent('running');
    emit({ type: 'turn.started', turn: turn(ordinal, [], { status: 'running', outcome: undefined }) });
  };
  const end = (ordinal, extra = {}) => emit({ type: 'turn.ended', turn: turn(ordinal, [], extra) });
  return { controller, sessionId, focus, calls, emit, agent, start, end, subscriptions, releases,
    ready: (generation, sourceHostId) => {
      for (const listener of listeners) listener.onConnectionReady(generation, true, sourceHostId);
    },
    setReadiness: (next) => { readinessOverride = next; },
    setHistory: (next, hasMore = false) => { history = next; historyMore = hasMore; },
    setListTurns: (override) => { listTurnsOverride = override; },
    setRetainSubscription: (override) => { retainSubscriptionOverride = override; },
    setRemote: (next, active) => { remote = next; remoteActive = active; },
    setInteractions: (next) => { pendingInteractions = next; },
    setListPrompts: (override) => { listPromptsOverride = override; },
    setUndoResult: (result) => { undoResult = result; },
    setSubmitResult: (next) => { submitResult = next; },
    setSteerResult: (next) => { steerResult = next; },
    setRemoteSteer: (next) => { remoteSteer = next; },
    listeners };
}

function nextTimer() {
  return new Promise((resolve) => setTimeout(resolve, 0));
}

test('local draft edit preserves attachments, skill and quote metadata; cancel deletes only uploads', async (t) => {
  const { controller, sessionId, focus, calls, start } = controllerFixture(t, 'edit');
  await controller.attach(sessionId);
  start(1);
  const upload = new ComposerChip('upload', '图片.png', 'upload-1', 'chip-1', 'image/png', 30);
  const file = new ComposerChip('file', 'README.md', '/README.md', 'chip-2');
  const skill = new ComposerChip('skill', 'review', 'review', 'chip-3');
  const quote = new QuoteRef('原文', '消息引用', '来源说明', '摘要');
  const entry = draft('edit-id', { chips: [upload, file, skill], quoteRefs: [quote], quoteComment: '原说明' });
  assert.equal(controller.enqueueIfBusy(entry, sessionId, true), true);
  upload.label = 'changed after capture';
  assert.deepEqual(controller.queueStripItems(), [{ id: 'edit-id', preview: 'edit-id', origin: 'local' }]);
  focus.activeHostId = 'ssh-b';
  await controller.attach(sessionId);
  assert.deepEqual(controller.queueStripItems(), []);
  focus.activeHostId = 'ssh-a';
  await controller.attach(`${sessionId}-different`);
  assert.deepEqual(controller.queueStripItems(), []);
  await controller.attach(sessionId);
  const editable = controller.editLocalQueued('edit-id');
  assert.equal(editable.editText, 'edit-id');
  assert.deepEqual(editable.chips.map((chip) => [chip.kind, chip.label]),
    [['upload', '图片.png'], ['file', 'README.md'], ['skill', 'review']]);
  assert.deepEqual(editable.quoteRefs, [quote]);
  assert.equal(joinDraftText(editable.quoteComment, '新说明'), '原说明\n\n新说明');
  assert.equal(joinDraftText(editable.editText, '还在写'), 'edit-id\n\n还在写');
  assert.deepEqual(calls, []);
  controller.enqueueIfBusy(draft('cancel-id', { chips: editable.chips }), sessionId, true);
  controller.cancelLocalQueued('cancel-id');
  assert.deepEqual(controller.queueStripItems(), []);
  assert.deepEqual(calls, [['delete', 'upload-1', 'ssh-a']]);
});

test('normal turn end plus idle flushes one head at a time and rejects concurrent duplicate dispatch', async (t) => {
  const { controller, sessionId, calls, start, end, agent, setSubmitResult } = controllerFixture(t, 'auto');
  await controller.attach(sessionId);
  start(1);
  controller.enqueueIfBusy(draft('a'), sessionId, true);
  controller.enqueueIfBusy(draft('b'), sessionId, true);
  end(1);
  await nextTimer();
  assert.deepEqual(calls, []);
  const inFlight = deferred();
  setSubmitResult(inFlight.promise);
  agent('idle');
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'a', 'ssh-a', sessionId]]);
  assert.equal(controller.enqueueIfBusy(draft('c'), sessionId, false), true);
  assert.equal(await controller.sendLocalQueued('b'), false);
  end(1); // duplicate completion frame
  await nextTimer();
  assert.equal(calls.length, 1);
  start(2);
  end(2);
  agent('idle');
  setSubmitResult(undefined);
  inFlight.resolve(prompt('a', 'running'));
  await nextTimer();
  await nextTimer();
  assert.deepEqual(calls.map((call) => call[1]), ['a', 'b']);
  assert.deepEqual(controller.queueStripItems().map((row) => row.id), ['c']);
});

test('cancelled, aborted and failed turns retain drafts for manual send', async (t) => {
  const { controller, sessionId, calls, start, end, agent } = controllerFixture(t, 'stop');
  await controller.attach(sessionId);
  for (const [index, reason] of ['user_cancelled', 'aborted', 'error'].entries()) {
    start(index + 1);
    controller.enqueueIfBusy(draft(reason), sessionId, true);
    end(index + 1, { endReason: reason, outcome: reason === 'error' ? 'failed' : 'interrupted' });
    agent('idle');
    await nextTimer();
    assert.equal(calls.length, index);
    assert.equal(controller.queueStripItems()[0].id, reason);
    assert.equal(await controller.sendLocalQueued(reason), true);
    assert.deepEqual(calls.at(-1), ['submit', reason, 'ssh-a', sessionId]);
  }
});

test('an immediately rejected turn supersedes an earlier normal finish before auto-send', async (t) => {
  const { controller, sessionId, calls, start, end, agent, emit } = controllerFixture(t, 'hook');
  await controller.attach(sessionId);
  start(1);
  controller.enqueueIfBusy(draft('hold'), sessionId, true);
  end(1);
  const blocked = turn(2, [], { outcome: 'failed', endReason: 'blocked' });
  emit({ type: 'turn.started', turn: blocked });
  emit({ type: 'turn.ended', turn: blocked });
  agent('idle');
  await nextTimer();
  assert.equal(calls.length, 0);
  assert.equal(controller.queueStripItems()[0].id, 'hold');
});

test('auto-flush terminal failure restores the head and manually retries with a fresh request id', async (t) => {
  const { controller, sessionId, calls, start, end, agent, setSubmitResult } = controllerFixture(t, 'retry');
  await controller.attach(sessionId);
  start(1);
  controller.enqueueIfBusy(draft('retry-me'), sessionId, true);
  controller.enqueueIfBusy(draft('wait'), sessionId, true);
  setSubmitResult(prompt('retry-me', 'failed'));
  end(1);
  agent('idle');
  await nextTimer();
  assert.match(controller.localQueue.notice, /发送失败/);
  assert.deepEqual(controller.queueStripItems().map((row) => row.id), ['retry-me', 'wait']);
  await controller.syncQueue();
  agent('idle');
  await nextTimer();
  assert.equal(calls.length, 1);
  setSubmitResult(undefined);
  assert.equal(await controller.sendLocalQueued('retry-me'), true);
  assert.equal(calls.length, 2);
  assert.equal(calls[0][1], 'retry-me');
  assert.notEqual(calls[1][1], 'retry-me');
  assert.equal(controller.queueStripItems()[0].id, 'wait');
});

test('local steer and remote steer use their distinct routes and surface failures', async (t) => {
  const fixture = controllerFixture(t, 'steer');
  const { controller, sessionId, calls, start, setRemote, setSteerResult, setRemoteSteer } = fixture;
  setRemote([prompt('desktop-id', 'queued')]);
  await controller.attach(sessionId);
  start(1);
  assert.equal(controller.enqueueIfBusy(draft('mobile-id'), sessionId, true), true);
  assert.deepEqual(controller.queueStripItems().map(({ id, origin }) => [id, origin]),
    [['mobile-id', 'local'], ['desktop-id', 'remote']]);
  const failure = deferred();
  setSteerResult(failure.promise);
  const attempt = controller.sendLocalQueued('mobile-id');
  failure.reject(new Error('offline'));
  assert.equal(await attempt, false);
  assert.match(controller.localQueue.notice, /插队失败/);
  setSteerResult(undefined);
  assert.equal(await controller.sendLocalQueued('mobile-id'), true);
  setRemoteSteer(false);
  assert.equal(await controller.steerQueued('desktop-id'), false);
  assert.match(controller.remoteQueueNotice, /远端排队消息插队失败/);
  setRemoteSteer(true);
  assert.equal(await controller.steerQueued('desktop-id'), true);
  await controller.syncQueue();
  assert.deepEqual(calls, [
    ['steer', 'mobile-id', 'ssh-a', sessionId], ['steer', 'mobile-id', 'ssh-a', sessionId],
    ['remote-steer', ['desktop-id'], 'ssh-a', sessionId], ['remote-steer', ['desktop-id'], 'ssh-a', sessionId]
  ]);
  assert.deepEqual(controller.queueStripItems(), []);
});

test('known normal completion is recovered from history after returning to the session', async (t) => {
  const { controller, sessionId, calls, start, setHistory, agent } = controllerFixture(t, 'return');
  await controller.attach(sessionId);
  start(1);
  controller.enqueueIfBusy(draft('held'), sessionId, true);
  await controller.attach(`${sessionId}-other`);
  setHistory([turn(1, [])]);
  agent('idle');
  await controller.attach(sessionId);
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'held', 'ssh-a', sessionId]]);
});

test('rollback retains the draft before later enqueues when other local items are edited in flight', async () => {
  const store = new LocalPromptQueueStore();
  const queue = store.forSession('target', 'session');
  queue.enqueue(draft('before'));
  queue.enqueue(draft('in-flight'));
  queue.enqueue(draft('after'));
  const pending = deferred();
  const delivery = queue.deliver('in-flight', () => pending.promise, '失败');
  queue.remove('before');
  queue.remove('after');
  queue.enqueue(draft('new'));
  pending.resolve(false);
  assert.equal(await delivery, false);
  assert.deepEqual(queue.drafts.map((entry) => entry.id), ['in-flight', 'new']);
});


test('only main and unqualified frames can replace the context, goal and todos', async (t) => {
  const { controller, sessionId, emit } = controllerFixture(t, 'main-agent');
  await controller.attach(sessionId);
  const goal = { objective: '主会话目标', status: 'active' };
  const todos = [{ title: '主会话任务', status: 'in_progress' }];
  emit({ type: 'context', agentId: '', contextTokens: 304, maxContextTokens: 900 });
  emit({ type: 'goal', goal });
  emit({ type: 'todo', items: todos });
  for (const agentId of ['subagent-check', 'btw-another-question']) {
    emit({ type: 'agent', agentId, status: 'running', model: 'child' });
    emit({ type: 'context', agentId, contextTokens: 0, maxContextTokens: 1 });
    emit({ type: 'goal', agentId, goal: undefined });
    emit({ type: 'todo', agentId, items: [{ title: '子任务', status: 'pending' }] });
  }
  emit({ type: 'context', sessionId: 'other-session', contextTokens: 1 });
  assert.equal(controller.runtime.model, 'fixture');
  assert.equal(controller.runtime.status, 'idle');
  assert.equal(controller.runtime.contextTokens, 304);
  assert.equal(controller.runtime.maxContextTokens, 900);
  assert.deepEqual(controller.runtime.goal, goal);
  assert.deepEqual(controller.runtime.todos, todos);
  emit({ type: 'goal', agentId: '', goal: undefined });
  emit({ type: 'todo', agentId: '', items: [] });
  assert.equal(controller.runtime.goal, undefined);
  assert.deepEqual(controller.runtime.todos, []);
});

test('subagent frames sharing main turn and item IDs cannot overwrite main prose', async (t) => {
  const { controller, sessionId, emit, setHistory } = controllerFixture(t, 'agent-item-isolation');
  const itemId = 'shared-item';
  const turnId = 'turn-1';
  const mainReply = item(itemId, 'assistant_message', '主会话正文', { status: 'running' });
  setHistory([turn(1, [mainReply], { status: 'running', outcome: undefined })]);
  await controller.attach(sessionId);
  const row = controller.rows.find((entry) => entry.itemId === itemId);
  assert.ok(row);

  for (const agentId of ['subagent-review', 'btw-question']) {
    emit({ type: 'item.started', agentId, turnId, item: item(itemId, 'assistant_message', `${agentId} 开始`) });
    emit({ type: 'item.delta', agentId, turnId, itemId, field: 'text', delta: `${agentId} 增量` });
    emit({ type: 'item.ended', agentId, turnId, item: item(itemId, 'assistant_message', `${agentId} 结束`) });
  }
  emit({ type: 'item.delta', turnId, itemId, field: 'text', delta: '继续' });
  emit({ type: 'item.ended', turnId, item: item(itemId, 'assistant_message') });
  assert.deepEqual(controller.rows.filter((entry) => entry.itemId === itemId), [row]);
  assert.equal(row.text, '主会话正文继续');
  assert.equal(row.displayText, '主会话正文继续');
});

test('reconnect reconciles an authoritative history and pending interactions without remounting rows', async (t) => {
  const { controller, sessionId, ready, setHistory, setInteractions, setRemote, subscriptions, releases } =
    controllerFixture(t, 'reconnect');
  const tool = item('same-tool', 'tool_call', '', { status: 'running', toolName: 'ReadFile', stage: 'executing' });
  const first = turn(0, [opener('user', '查文件'), tool], { status: 'running', outcome: undefined });
  const tail = turn(1, [opener('withdrawn', '离线期间撤回')]);
  const oldApproval = Object.assign(new InteractionState(), {
    interactionId: 'old-approval',
    sessionId,
    approvalRequest: { toolName: 'Bash', action: 'git status' }
  });
  setHistory([first, tail]);
  setInteractions([oldApproval]);
  await controller.attach(sessionId);
  const revision = controller.attachmentRevision;
  const previousToolRow = controller.rows.find((row) => row.itemId === 'same-tool');
  assert.ok(previousToolRow);
  assert.equal(previousToolRow.status, 'running');
  assert.equal(controller.pendingApprovals[0].interactionId, 'old-approval');

  const terminal = item('same-tool', 'tool_call', '补齐正文', { toolName: 'ReadFile', output: '完整输出',
    status: 'ended', outcome: 'failed', error: '读取失败', endedAt: '2026-11-26T09:00:01Z', durationMs: 600 });
  setHistory([turn(0, [first.items[0], terminal], { status: 'running', outcome: undefined })]);
  setInteractions([]);
  setRemote([prompt('desktop-pending', 'queued')]);
  ready(7);
  await nextTimer();
  assert.equal(controller.attachmentRevision, revision);
  assert.equal(controller.loadState, 'ready');
  assert.equal(controller.rows.some((row) => row.itemId === 'withdrawn'), false);
  assert.equal(controller.rows.find((row) => row.itemId === 'same-tool'), previousToolRow);
  assert.equal(previousToolRow.text, '补齐正文');
  assert.equal(previousToolRow.toolOutput, '完整输出');
  assert.equal(previousToolRow.status, 'ended');
  assert.equal(previousToolRow.outcome, 'failed');
  assert.equal(previousToolRow.toolError, '读取失败');
  assert.equal(previousToolRow.durationMs, 600);
  assert.deepEqual(controller.pendingApprovals, []);
  assert.deepEqual(controller.queuedPrompts.map((entry) => entry.promptId), ['desktop-pending']);
  assert.deepEqual(subscriptions, [[sessionId, 'ssh-a']]);
  await controller.attach('');
  assert.deepEqual(releases, [[sessionId, 'ssh-a']]);
});

test('notification refresh accepts a shorter authoritative final text without item.ended', async (t) => {
  const { controller, sessionId, setHistory } = controllerFixture(t, 'notification-short-final');
  const streamed = item('a9', 'assistant_message', 'M18 streaming segment', {
    status: 'running', textPresent: true, createdAt: '2026-12-02T00:00:01Z'
  });
  setHistory([turn(9, [opener('u9', '更新通知正文'), streamed], { status: 'running', outcome: undefined })]);
  await controller.attach(sessionId);
  const latest = item('a9', 'assistant_message', '1.0.6 通知回跳最新正文', {
    status: 'ended', outcome: 'completed', textPresent: true, createdAt: '2026-12-02T00:00:02Z'
  });
  setHistory([turn(9, [opener('u9', '更新通知正文'), latest], { status: 'ended', outcome: 'completed' })]);
  await controller.refreshInPlace();
  await nextTimer();
  assert.equal(controller.rows.find((row) => row.itemId === 'a9').text, '1.0.6 通知回跳最新正文');
  latest.text = '';
  await controller.refreshInPlace();
  assert.equal(controller.rows.find((row) => row.itemId === 'a9').text, '');
});

test('latest snapshots preserve paged history and a turn that starts during REST, then accept an empty session', async (t) => {
  const { controller, sessionId, emit, setHistory, setListTurns } = controllerFixture(t, 'windows');
  const older = turn(1, [opener('old', '已分页')]);
  const latest = turn(5, [opener('kept', '保留')]);
  const withdrawn = turn(6, [opener('gone', '已撤回')]);
  setHistory([latest, withdrawn], true);
  setListTurns((before) => before === undefined
    ? { turns: [latest, withdrawn], hasMore: true }
    : { turns: [older], hasMore: false });
  await controller.attach(sessionId);
  assert.equal(await controller.loadEarlierHistory(), true);
  const rest = deferred();
  setListTurns(() => rest.promise);
  const refresh = controller.refreshInPlace();
  await nextTimer();
  const newTurn = turn(7, [], { status: 'running', outcome: undefined });
  emit({ type: 'turn.started', turn: newTurn });
  emit({ type: 'item.ended', turnId: newTurn.turnId, item: opener('new', '请求期间开始') });
  rest.resolve({ turns: [latest], hasMore: true });
  await refresh;
  assert.deepEqual(controller.rows.map((row) => row.itemId), ['old', 'kept', 'new']);
  emit({ type: 'turns', turns: [], hasMore: false });
  assert.deepEqual(controller.rows, []);
  assert.equal(controller.hasMoreHistory, false);
});

test('turns.failed keeps mounted content and exposes a retry when REST is also unavailable', async (t) => {
  const { controller, sessionId, emit, setHistory, setListTurns } = controllerFixture(t, 'turns-failed');
  setHistory([turn(0, [opener('kept', '断线前消息')])]);
  await controller.attach(sessionId);
  const row = controller.rows[0];
  setListTurns(() => { throw new Error('offline'); });
  emit({ type: 'turns.failed', code: 50001, msg: 'temporarily unavailable' });
  await nextTimer();
  assert.equal(controller.loadState, 'ready');
  assert.equal(controller.rows[0], row);
  assert.match(controller.historySyncNotice, /同步失败.*重试/);
  setListTurns(undefined);
  await controller.refreshInPlace();
  assert.equal(controller.historySyncNotice, '');
  assert.equal(controller.rows[0], row);
});

test('turn index zero is forkable for the initial prompt and assistant footer; missing index is not', () => {
  const rows = buildRows('chat', [
    turn(0, [opener('first-user', '开始'), item('first-reply', 'assistant_message', '第一轮')], { turnNumber: 0 }),
    turn(1, [opener('unset-user', '继续'), item('unset-reply', 'assistant_message', '继续')], { turnNumber: undefined })
  ]);
  assert.deepEqual(rows.map((row) => [row.itemId, row.forkTurnNumber, row.canForkFromTurn]), [
    ['first-user', 0, true], ['first-reply', 0, true], ['unset-user', -1, false], ['unset-reply', -1, false]
  ]);
});

test('undo removes every returned turn and distinguishes a concurrent history mutation from rejection', async (t) => {
  const { controller, sessionId, setHistory, setUndoResult } = controllerFixture(t, 'undo');
  const turns = [0, 1, 2].map((i) => turn(i, [opener(`user-${i}`, `消息 ${i}`)]));
  setHistory(turns);
  await controller.attach(sessionId);
  setUndoResult(['turn-1', 'turn-2']);
  assert.equal(await controller.undoTurn('turn-1'), 'removed');
  assert.deepEqual(controller.rows.map((row) => row.itemId), ['user-0']);
  setUndoResult(new RemoteApiError({ message: 'denied', bizCode: 40911 }));
  assert.equal(await controller.undoTurn('turn-0'), 'not_allowed');
  setHistory([]);
  setUndoResult(new RemoteApiError({ message: 'changed', bizCode: 40932 }));
  assert.equal(await controller.undoTurn('turn-0'), 'history_changed');
  assert.deepEqual(controller.rows, []);
});

test('a direct prompt and a timed-out queue head are confirmed by their original IDs', async (t) => {
  const fixture = controllerFixture(t, 'idempotency');
  const { controller, sessionId, calls, emit, start, setSteerResult, setRemote, setHistory } = fixture;
  await controller.attach(sessionId);
  controller.localQueue.trackDirect('direct-id');
  start(1);
  emit({ type: 'item.ended', turnId: 'turn-1', item: opener('direct', '正文', 'user', { promptIds: ['direct-id'] }) });
  assert.equal(controller.localQueue.confirmedDirectId, 'direct-id');

  controller.enqueueIfBusy(draft('confirmed-in-flight'), sessionId, true);
  const transport = deferred();
  setSteerResult(transport.promise);
  const inFlight = controller.sendLocalQueued('confirmed-in-flight');
  assert.equal(controller.localQueue.sendingId, 'confirmed-in-flight');
  setRemote([], prompt('confirmed-in-flight', 'running'));
  await controller.syncQueue();
  assert.equal(await inFlight, true);
  assert.equal(controller.localQueue.sendingId, '');
  transport.reject(new Error('timeout after server accepted'));
  assert.equal(controller.localQueue.notice, '');
  assert.equal(controller.localQueue.drafts.length, 0);

  const delayed = deferred();
  setSteerResult(delayed.promise);
  controller.enqueueIfBusy(draft('confirmed-after-timeout'), sessionId, true);
  const timedOut = controller.sendLocalQueued('confirmed-after-timeout');
  delayed.reject(new Error('timeout'));
  assert.equal(await timedOut, false);
  assert.equal(controller.localQueue.drafts[0].request.promptId, 'confirmed-after-timeout');
  setHistory([turn(1, [opener('reconciled', '重连找回', 'user', { promptIds: ['confirmed-after-timeout'] })])]);
  await controller.refreshInPlace();
  assert.deepEqual(controller.localQueue.drafts, []);
  assert.deepEqual(calls.map((call) => call[1]), ['confirmed-in-flight', 'confirmed-after-timeout']);
});

test('auto dispatch requires the newest queue snapshot and waits while another client is active', async (t) => {
  const { controller, sessionId, calls, start, end, agent, setListPrompts, ready } =
    controllerFixture(t, 'queue-snapshot');
  await controller.attach(sessionId);
  start(1);
  controller.enqueueIfBusy(draft('next'), sessionId, true);
  end(1);
  const older = deferred();
  const newer = deferred();
  const reads = [older, newer];
  setListPrompts(() => reads.shift().promise);
  agent('idle');
  const otherRead = controller.syncQueue();
  newer.resolve({ active: prompt('desktop-running', 'running'), queued: [] });
  await otherRead;
  older.resolve({ queued: [] });
  await nextTimer();
  assert.deepEqual(calls, []);

  controller.suspendQueueDispatch();
  setListPrompts(() => ({ queued: [] }));
  await controller.syncQueue();
  await nextTimer();
  assert.deepEqual(calls, []);
  ready(8);
  await nextTimer();
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'next', 'ssh-a', sessionId]]);
});

test('expired attachments remain available to edit', async (t) => {
  const { controller, sessionId, start, setSteerResult } = controllerFixture(t, 'queue-expired-attachment');
  await controller.attach(sessionId);
  start(1);
  const expired = deferred();
  setSteerResult(expired.promise);
  controller.enqueueIfBusy(draft('needs-file'), sessionId, true);
  const attempt = controller.sendLocalQueued('needs-file');
  expired.reject(new RemoteApiError({ message: 'file not found', bizCode: 40407 }));
  assert.equal(await attempt, false);
  assert.equal(controller.localQueue.notice, '附件暂存已过期，请重新添加');
  assert.equal(controller.localQueue.drafts[0].id, 'needs-file');
});

test('empty selection prunes empty slots while only an account change removes nonempty drafts', () => {
  const store = new LocalPromptQueueStore();
  const source = { mode: 'live_relay', region: 'cn', accountId: 'original-account' };
  store.setScope(source, true);
  const first = store.forSession('desktop', 'first-session');
  first.enqueue(draft('first-draft'));
  const second = store.forSession('ssh', 'second-session');
  second.enqueue(draft('second-draft'));
  const empty = store.forSession('desktop', 'empty-session');

  store.setScope(source, false);
  assert.notEqual(store.forSession('desktop', 'empty-session'), empty);
  store.setScope(source, true);
  assert.deepEqual(store.forSession('desktop', 'first-session').drafts.map((entry) => entry.id), ['first-draft']);
  assert.deepEqual(store.forSession('ssh', 'second-session').drafts.map((entry) => entry.id), ['second-draft']);

  store.setScope({ ...source, accountId: 'other-account' }, false);
  assert.deepEqual(store.forSession('desktop', 'first-session').drafts, []);
  assert.deepEqual(store.forSession('ssh', 'second-session').drafts, []);
  store.setScope(source, true);
  assert.deepEqual(store.forSession('desktop', 'first-session').drafts, []);
  assert.deepEqual(store.forSession('ssh', 'second-session').drafts, []);
});

test('assistant prose links explicit workspace paths, preserves HTTP links and excludes absolute paths', () => {
  const input = '见 src/main.ts、`features/foo/Bar.ets:42`，以及 HTTPS://example.test/src/main.ts。 /tmp/skip.json ../nope/file.ts';
  const runs = buildChatTextLines(input, 'paths')[0].runs;
  assert.deepEqual(runs.filter((run) => run.isLink).map((run) => [run.kind, run.text]), [
    ['file', 'src/main.ts'], ['file', 'features/foo/Bar.ets:42'], ['link', 'HTTPS://example.test/src/main.ts']
  ]);
  assert.equal(chatWorkspaceFilePath('./目录/文件.ts:42:5'), '目录/文件.ts');
  assert.equal(chatWorkspaceFilePath('.github/workflows/ci.yaml'), '.github/workflows/ci.yaml');
  assert.equal(chatWorkspaceFilePath('../private/nope.txt'), '');
  assert.equal(chatWorkspaceFilePath('src/../file.ts'), '');
  assert.equal(chatWorkspaceFilePath('/private/file.ts'), '');
});


test('pending-interaction reconciliation preserves a new question and discards a concurrently resolved approval', async (t) => {
  const { controller, sessionId, emit, setInteractions } = controllerFixture(t, 'interactions');
  const approval = Object.assign(new InteractionState(), {
    interactionId: 'approved-elsewhere',
    sessionId,
    approvalRequest: { toolName: 'Bash', action: 'npm test' }
  });
  const question = Object.assign(new InteractionState(), {
    interactionId: 'new-question',
    sessionId,
    kind: 'question',
    questionRequest: { questions: [{ id: 'q1', question: '继续？', options: [{ id: 'yes', label: '是' }] }] }
  });
  setInteractions([approval]);
  await controller.attach(sessionId);
  const pending = deferred();
  setInteractions(pending.promise);
  const refresh = controller.refreshPendingInteractions();
  const endedApproval = Object.assign(new InteractionState(), approval, { status: 'ended' });
  emit({ type: 'interaction', interaction: endedApproval });
  emit({ type: 'interaction', interaction: question });
  pending.resolve([approval]);
  await refresh;
  assert.deepEqual(controller.pendingApprovals, []);
  assert.equal(controller.hasEndedInteraction(approval.interactionId), true);
  assert.deepEqual(controller.pendingQuestions.map((entry) => entry.interactionId), [question.interactionId]);
});

test('40902 shows an already-handled notice and reconciles approval, question and Plan submissions', async (t) => {
  const { controller, sessionId, focus, setInteractions } = controllerFixture(t, 'ended-submit');
  const provider = network.DataSourceProvider;
  const ds = provider.getActiveDataSource();
  const interactionId = 'handled-elsewhere';
  const cases = [
    { file: 'components/chat/ApprovalDock.ets', route: 'respondApproval', kind: 'approval', argument: 'approved',
      sentKey: 'decisionSent' },
    { file: 'components/cards/AskUserQuestionCard.ets', route: 'respondQuestion', kind: 'question',
      argument: { kind: 'question', dismissed: true }, sentKey: 'answerSent' },
    { file: 'components/cards/PlanReviewCard.ets', route: 'respondApproval', kind: 'approval', argument: 'approved',
      sentKey: 'decisionSent' }
  ];
  const showToast = componentMethod('components/ChatStagePanel.ets', 'handleInteractionEnded', {
    DataSourceProvider: provider
  });
  for (const entry of cases) {
    const interaction = Object.assign(new InteractionState(), { interactionId, sessionId, kind: entry.kind });
    setInteractions([interaction]);
    await controller.attach(sessionId);
    const pending = controller.refreshPendingInteractions.bind(controller);
    const notices = [];
    const reads = [];
    const stage = { controller, focus, showToast: (message) => notices.push(message) };
    const listPending = ds.listPendingInteractions;
    ds.listPendingInteractions = (session, host) => {
      reads.push([session, host]);
      return listPending(session, host);
    };
    const card = {
      sessionId, interactionId, hostId: 'ssh-a', submitSeq: 0, feedback: '', selectedLabel: '',
      writeEnabled: true, writeDisabledReason: '',
      primaryApprovalId: () => interactionId, canApprove: () => true,
      isPlanReview: () => false, selectedPlanLabel: () => '',
      onInteractionEnded: showToast.bind(stage)
    };
    const respond = componentMethod(entry.file, 'respond', { DataSourceProvider: provider, ...interactionModels });
    ds[entry.route] = async (session, id, payload, host) => {
      assert.deepEqual([session, id, payload.kind, host], [sessionId, interactionId, entry.kind, 'ssh-a']);
      throw new RemoteApiError({ message: 'ended', bizCode: network.RemoteErrorCode.INTERACTION_ENDED });
    };
    setInteractions([]);
    await respond.call(card, entry.argument);
    await nextTimer();
    assert.equal(card[entry.sentKey], true);
    assert.equal(card.submitting, false);
    assert.match(card.submitError, /已在其他设备处理/);
    assert.deepEqual(notices, [card.submitError]);
    assert.deepEqual(reads, [[sessionId, 'ssh-a']]);
    assert.deepEqual(controller.pendingApprovals, []);
    assert.deepEqual(controller.pendingQuestions, []);

    card[entry.sentKey] = false;
    const submitted = deferred();
    ds[entry.route] = () => submitted.promise;
    const attempt = respond.call(card, entry.argument);
    const staleSource = provider.captureRemoteSource();
    focus.focusRevision += 1;
    submitted.reject(new RemoteApiError({ message: 'ended', bizCode: network.RemoteErrorCode.INTERACTION_ENDED }));
    await attempt;
    await pending(staleSource);
    assert.equal(card.submitError, '');
    assert.equal(card[entry.sentKey], false);
    assert.equal(notices.length, 1);
    assert.equal(reads.length, 1);
    ds.listPendingInteractions = listPending;
  }
});

test('plan approvals can read valid options even before the corresponding tool row arrives', () => {
  assert.deepEqual(planReviewApprovalOptions(JSON.stringify({ kind: 'plan_review', options: [
    { label: '逐步执行', description: '先验证第一步' }, null, { label: 404, description: '' }
  ] })), [{ label: '逐步执行', description: '先验证第一步' }]);
  assert.deepEqual(planReviewApprovalOptions('invalid JSON'), []);
});

test('runtime idle without a terminal outcome holds drafts, then an explicit normal outcome releases them', async (t) => {
  const { controller, sessionId, calls, agent, end, setHistory } = controllerFixture(t, 'unbound-busy');
  await controller.attach(sessionId);
  agent('running');
  assert.equal(controller.enqueueIfBusy(draft('queued-without-turn'), sessionId, false), true);
  agent('idle');
  await nextTimer();
  assert.deepEqual(calls, []);
  assert.equal(controller.queueStripItems().length, 1);
  setHistory([turn(1, [])]);
  end(1);
  await nextTimer();
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'queued-without-turn', 'ssh-a', sessionId]]);
  assert.deepEqual(controller.queueStripItems(), []);
});

test('splitChatText and buildChatTextLines render GFM tables, display/inline LaTeX math, and preserve currency', () => {
  const md = [
    '模型性能对比：',
    '',
    '| 模型 | 延迟 (ms) | 准确率 |',
    '| :--- | :---: | ---: |',
    '| Kimi \\| K2 | `120` | $98.5\\%$ |',
    '| Baseline | 240 | 94.1% |',
    '',
    '$$',
    '\\mathcal{L} = \\frac{1}{N} \\sum_{i=1}^{N} \\sqrt{x_i^2 + \\alpha}',
    '$$',
    '',
    '行内公式 $E = mc^2$ 与 \\(\\beta_0 + \\beta_1\\) 正常渲染，但价格 $100 到 $200 不误判为公式。'
  ].join('\n');

  const segments = splitChatText(md);
  const kinds = segments.map((seg) => seg.kind);
  assert.deepEqual(kinds, ['text', 'table', 'math', 'text']);

  const table = segments[1].table;
  assert.ok(table);
  assert.deepEqual(table.alignments, ['left', 'center', 'right']);
  assert.deepEqual(table.headers.map((cell) => cell.rawText), ['模型', '延迟 (ms)', '准确率']);
  assert.equal(table.rows.length, 2);
  assert.equal(table.rows[0].cells[0].rawText, 'Kimi | K2');
  assert.equal(table.rows[0].cells[1].runs.some((run) => run.kind === 'inline_code' && run.text === '120'), true);
  assert.equal(table.rows[0].cells[2].runs.some((run) => run.kind === 'math'), true);

  const mathSeg = segments[2];
  assert.match(mathSeg.content, /\\frac\{1\}\{N\}/);
  assert.match(mathSeg.mathDisplay, /∑/);
  assert.match(mathSeg.mathDisplay, /√/);
  assert.match(mathSeg.mathDisplay, /α/);

  const tailLines = buildChatTextLines(segments[3].content, 'tail');
  const mathRuns = tailLines[0].runs.filter((run) => run.kind === 'math').map((run) => run.text);
  assert.equal(mathRuns.length, 2);
  assert.match(mathRuns[0], /mc²/);
  assert.match(mathRuns[1], /β₀ \+ β₁/);
  const plainJoined = tailLines[0].runs.filter((run) => run.kind === 'plain').map((run) => run.text).join('');
  assert.match(plainJoined, /\$100 到 \$200/);
  assert.equal(formatLatexMath('\\frac{a+b}{2}', false).includes('/'), true);
});

test('splitChatText splits standalone and inline Markdown images while ignoring code spans and fences', () => {
  const md = [
    '先看整体架构图：',
    '',
    '![架构总览](./docs/arch.png "Architecture")',
    '',
    '对比页面效果 ![首页](assets/home.webp) 以及外链图 ![线上预览](https://cdn.example.com/demo_(v2).jpg) 确认一致。',
    '示例代码 `![不算图片](ignored.png)` 不应被拆分。',
    '',
    '```md',
    '![代码块内的图](inside-fence.png)',
    '```'
  ].join('\n');

  const segments = splitChatText(md);
  assert.deepEqual(
    segments.map((seg) => seg.kind),
    ['text', 'image', 'text', 'image', 'text', 'image', 'text', 'code']
  );

  assert.equal(segments[1].imageAlt, '架构总览');
  assert.equal(segments[1].imageSrc, './docs/arch.png');
  assert.equal(segments[3].imageAlt, '首页');
  assert.equal(segments[3].imageSrc, 'assets/home.webp');
  assert.equal(segments[5].imageAlt, '线上预览');
  assert.equal(segments[5].imageSrc, 'https://cdn.example.com/demo_(v2).jpg');
  assert.match(segments[6].content, /`!\[不算图片\]\(ignored\.png\)`/);
  assert.match(segments[7].content, /inside-fence\.png/);
});

test('ChatContextImages classifies attachments, tool media, and markdown images and extracts quote targets', () => {
  const attImages = extractAttachmentImages([
    { kind: 'image', fileId: 'upl-101', name: 'IMG_001.PNG', mediaType: 'image/png', ordinal: 0 },
    { kind: 'file', name: './assets/design/hero.webp', ordinal: 1 },
    { kind: 'file', fileId: 'upl-202', name: 'spec.pdf', mediaType: 'application/pdf', ordinal: 2 },
    { kind: 'file', fileId: 'upl-303', name: 'docs/diagram.jpg', mediaType: 'image/jpeg', ordinal: 3 }
  ], 'sess-1', 'ssh-a', 'u1');

  assert.equal(attImages.length, 3);
  assert.equal(attImages[0].sourceKind, 'uploaded');
  assert.equal(attImages[0].uploadId, 'upl-101');
  assert.equal(attImages[0].filePath, '');
  assert.equal(attImages[0].sessionId, 'sess-1');
  assert.equal(attImages[0].hostId, 'ssh-a');

  assert.equal(attImages[1].sourceKind, 'workspace_file');
  assert.equal(attImages[1].filePath, 'assets/design/hero.webp');

  assert.equal(attImages[2].sourceKind, 'uploaded');
  assert.equal(attImages[2].uploadId, 'upl-303');
  assert.equal(attImages[2].filePath, 'docs/diagram.jpg');

  const toolImages = extractToolMediaImages([
    { kind: 'image', fileId: 'shot_01.png', url: '/api/v1/sessions/sess-1/media/shot_01.png', mediaType: 'image/png' },
    { kind: 'video', fileId: 'clip.mp4', mediaType: 'video/mp4' },
    { kind: 'image', url: 'https://img.example.com/chart.png', mediaType: 'image/png' }
  ], 'sess-1', 'ssh-a', 't1');

  assert.equal(toolImages.length, 2);
  assert.equal(toolImages[0].sourceKind, 'session_media');
  assert.equal(toolImages[0].src, 'shot_01.png');
  assert.equal(toolImages[1].sourceKind, 'external_url');
  assert.equal(toolImages[1].src, 'https://img.example.com/chart.png');

  assert.equal(classifyMarkdownImageSource('https://example.com/a.png'), 'external_url');
  assert.equal(classifyMarkdownImageSource('/api/v1/sessions/sess-1/media/m_1.png'), 'session_media');
  assert.equal(classifyMarkdownImageSource('media_9f8a2c.webp'), 'session_media');
  assert.equal(classifyMarkdownImageSource('./work/preview.png'), 'workspace_file');

  const wsItem = buildMarkdownContextImage('设计稿', './work/preview.png', 'sess-1', 'ssh-a', 'md-1');
  assert.ok(wsItem);
  assert.equal(wsItem.sourceKind, 'workspace_file');
  assert.equal(wsItem.filePath, 'work/preview.png');

  const wsQuote = resolveContextImageQuoteTarget(wsItem);
  assert.equal(wsQuote.kind, 'mention_file');
  assert.equal(wsQuote.filePath, 'work/preview.png');

  const uploadQuote = resolveContextImageQuoteTarget(attImages[0]);
  assert.equal(uploadQuote.kind, 'quote_text');
  assert.equal(uploadQuote.quoteText, '[图片: IMG_001.PNG]');
  assert.equal(uploadQuote.quoteSource, '上下文图片');

  const mediaQuote = resolveContextImageQuoteTarget(toolImages[0]);
  assert.equal(mediaQuote.kind, 'quote_text');
  assert.equal(mediaQuote.quoteText, '[图片: shot_01.png]');
  assert.equal(mediaQuote.quoteSource, '上下文图片');
});

test('session gallery collects deduplicated context images across messages and folded tool groups with accurate index', () => {
  const turns = [
    turn(1, [
      opener('u1', '帮我看下这张截图', 'user', {
        attachments: [
          { kind: 'image', fileId: 'upl-1', name: 'crash.png', mediaType: 'image/png', ordinal: 0 }
        ]
      }),
      item('t1', 'tool_call', '', {
        toolName: 'Screenshot',
        media: [{ kind: 'image', url: '/api/v1/sessions/sess-g/media/frame_1.png', mediaType: 'image/png' }]
      }),
      item('t2', 'tool_call', '', {
        toolName: 'RenderChart',
        media: [
          { kind: 'image', fileId: 'frame_1.png', mediaType: 'image/png' },
          { kind: 'image', fileId: 'frame_2.png', mediaType: 'image/png' }
        ]
      }),
      item('p1', 'tool_call', '', {
        toolName: 'NotifyUser',
        inputRawJson: JSON.stringify({ title: '阶段截图', message: '已完成渲染 ![阶段图](./docs/stage.png)' })
      }),
      item('a1', 'assistant_message', '复查 ![阶段图](docs/stage.png) 与 ![远端图](https://cdn.example.com/final.png)')
    ])
  ];

  const rows = buildRows('sess-g', turns, undefined, 'host-1');
  const groupRow = rows.find((row) => row.kind === 'tool_group');
  assert.ok(groupRow);
  assert.equal(groupRow.contextImages.length, 2);
  assert.deepEqual(groupRow.contextImages.map((img) => img.src), ['frame_1.png', 'frame_2.png']);

  const allImages = collectSessionContextImages(rows);
  assert.equal(allImages.length, 5);
  assert.deepEqual(
    allImages.map((img) => `${img.sourceKind}:${img.filePath || img.uploadId || img.src}`),
    [
      'uploaded:upl-1',
      'session_media:frame_1.png',
      'session_media:frame_2.png',
      'workspace_file:docs/stage.png',
      'external_url:https://cdn.example.com/final.png'
    ]
  );

  const duplicateClick = buildMarkdownContextImage('重复点击', 'docs/stage.png', 'sess-g', 'host-1', 'adhoc');
  const selection = resolveSessionImageGallery(rows, duplicateClick);
  assert.equal(selection.images.length, 5);
  assert.equal(selection.initialIndex, 3);

  const outsideClick = buildMarkdownContextImage('未入列图', 'https://cdn.example.com/extra.png', 'sess-g', 'host-1', 'ext');
  const fallbackSelection = resolveSessionImageGallery(rows, outsideClick, [allImages[4], outsideClick]);
  assert.equal(fallbackSelection.images.length, 2);
  assert.equal(fallbackSelection.initialIndex, 1);
});


test('local queue renders quote-only previews from references or wire text and falls back for attachments', () => {
  const ref = new QuoteRef('需要核对的原文', '消息', '', '旧摘要');
  const raw = network.buildQuoteMarkdown(ref.fullText, ref.source);
  const quotePart = { type: 'text', text: raw };
  const attachment = { type: 'file', fileId: 'f1', name: 'draft.txt' };
  const localPreview = (content, refs = [], editText = '') =>
    new LocalPromptDraft('draft', { content }, editText, [], refs, '');
  assert.equal(localPreview([quotePart], [ref]).previewText, '引用：消息 · 需要核对的原文');
  assert.equal(localPreview([quotePart]).previewText, '引用：消息 · 需要核对的原文');
  assert.equal(localPreview([quotePart, attachment]).previewText, '引用：消息 · 需要核对的原文');
  assert.equal(localPreview([attachment]).previewText, '（仅包含附件）');
  assert.equal(localPreview([{ type: 'text', text: `${raw}\n可读正文` }, attachment], [ref]).previewText, '可读正文');
  assert.equal(localPreview([quotePart], [ref], ' 本地编辑 ').previewText, '本地编辑');
  assert.deepEqual(buildQueueStripItems([localPreview([quotePart])], []), [
    { id: 'draft', origin: 'local', preview: '引用：消息 · 需要核对的原文' }
  ]);
});

test('chat stream renders decoded v2.4 task, cron and skill openers and suppresses pure injections', async (t) => {
  const { controller, sessionId, emit } = controllerFixture(t, 'injected-turns');
  await controller.attach(sessionId);
  const send = (turnId, prompt, origin) => {
    const frame = decodeWsServerFrame(JSON.stringify({
      type: 'event', session_id: sessionId, payload: { type: 'turn.started', turnId, prompt, origin }
    }));
    assert.equal(frame.type, 'turn.started');
    emit(frame);
  };
  send(1, '<notification id="n-1" type="task.completed">\nTitle: Background agent completed\n' +
    'Severity: info\nWall time: 1262.143 seconds\n图片修复 completed.\n' +
    '<output-file path="/Users/demo/output.log">Read the output file to retrieve the result: /Users/demo/output.log\n' +
    '</output-file>\n</notification>');
  send(2, '<cron-fire cron="17 */6 * * *"><prompt>定时检查 &amp; 汇总</prompt></cron-fire>');
  send(3, 'User activated the skill "review". Follow the loaded skill instructions.\n' +
    '<skill-loaded name="review">long internal instructions</skill-loaded>\n' +
    '<plugin-instructions>plugin text</plugin-instructions>\n请检查本次改动',
    { kind: 'other', payload: { kind: 'skill_activation', skillName: 'review', args: 'target' } });
  send(4, '<system-reminder>internal</system-reminder>');
  send(5, 'hidden by origin', { kind: 'injection' });
  const notice = controller.rows.find((row) => row.itemId === '1:prompt');
  assert.deepEqual([notice.kind, notice.noticeTitle, notice.text, notice.displayText, notice.turnPromptText],
    ['notification', '后台任务已完成', '图片修复', '图片修复', '']);
  const cron = controller.rows.find((row) => row.itemId === '2:prompt');
  assert.deepEqual([cron.kind, cron.originLabel, cron.text, cron.displayText],
    ['user_message', '定时任务 · 17 */6 * * *', '定时检查 & 汇总', '定时检查 & 汇总']);
  const skill = controller.rows.find((row) => row.itemId === '3:prompt');
  assert.deepEqual([skill.originLabel, skill.text, skill.skillNames], ['技能 · review', '请检查本次改动', ['review']]);
  assert.equal(controller.rows.some((row) => row.itemId === '4:prompt' || row.itemId === '5:prompt'), false);
  send(6, '<notification category="progress" type="progress.update">正在处理</notification>');
  const progress = controller.rows.find((row) => row.itemId === '6:prompt');
  assert.deepEqual([progress.kind, progress.noticeTitle, progress.displayText], ['notification', '进度更新', '正在处理']);
});

test('row fallback handles undecoded notification and keeps attachment-only injection rows empty', () => {
  const task = opener('lost', '<notification type="task.lost">\nTitle: Background agent lost\n标题 lost.\n</notification>');
  const hidden = opener('hidden', '<system-reminder>metadata</system-reminder>');
  const attachment = opener('attach', 'hidden by origin', 'injection', {
    attachments: [{ kind: 'file', name: 'notes.txt', ordinal: 0 }]
  });
  const [notice, files] = buildRows('id', [turn(1, [task, hidden, attachment])]);
  assert.deepEqual([notice.kind, notice.noticeTitle, notice.severity, notice.text, notice.displayText],
    ['notification', '后台任务已丢失', 'warning', '标题', '标题']);
  assert.equal(files.itemId, 'attach');
  assert.equal(files.displayText, '');
  assert.equal(files.turnPromptText, '');
  assert.deepEqual(files.attachmentNames, ['notes.txt']);
});

test('subagent launch tools stay ungrouped while sibling tools collapse and summaries prioritize running agents', () => {
  const turns = [
    turn(1, [
      opener('u1', '启动并行子代理'),
      item('r1', 'tool_call', '', { toolName: 'Read', inputRawJson: JSON.stringify({ path: 'a.ets' }) }),
      item('r2', 'tool_call', '', { toolName: 'Read', inputRawJson: JSON.stringify({ path: 'b.ets' }) }),
      item('ag1', 'tool_call', '', {
        toolName: 'Agent',
        inputRawJson: JSON.stringify({ description: '子代理排查 A' }),
        agentRefs: [{ agentId: 'agent-a', role: 'child', taskId: 'task-a' }]
      }),
      item('ag2', 'tool_call', '', {
        toolName: 'AgentSwarm',
        inputRawJson: JSON.stringify({ description: 'Swarm 审查' }),
        agentRefs: [
          { agentId: 'agent-b1', role: 'member', swarmIndex: 0, taskId: 'task-b1' },
          { agentId: 'agent-b2', role: 'member', swarmIndex: 1, taskId: 'task-b2' }
        ]
      }),
      item('r3', 'tool_call', '', { toolName: 'Grep', inputRawJson: JSON.stringify({ pattern: 'foo' }) }),
      item('r4', 'tool_call', '', { toolName: 'Glob', inputRawJson: JSON.stringify({ pattern: '*.ets' }) })
    ])
  ];
  const rows = buildRows('sess-sub', turns);
  const kinds = rows.map((r) => r.kind);
  assert.deepEqual(kinds, ['user_message', 'tool_group', 'tool_call', 'tool_call', 'tool_group']);
  assert.equal(rows[2].primarySubagentId, 'agent-a');
  assert.equal(rows[3].subagentRefs.length, 2);

  const doneTask = Object.assign(new TaskState(), {
    taskId: 't-done', kind: 'subagent', childAgentId: 'agent-old',
    description: '旧任务', status: 'ended', outcome: 'completed', startedAt: '2026-11-26T10:00:00Z'
  });
  const runningTask = Object.assign(new TaskState(), {
    taskId: 't-run', kind: 'subagent', childAgentId: 'agent-run',
    description: '运行中子代理', status: 'running', phase: 'working', startedAt: '2026-11-26T09:00:00Z'
  });
  const newerDone = Object.assign(new TaskState(), {
    taskId: 't-new', kind: 'subagent', childAgentId: 'agent-new',
    description: '最新已完成', status: 'ended', outcome: 'completed', startedAt: '2026-11-26T12:00:00Z'
  });
  const summaries = buildChatSubagentSummaries([doneTask, runningTask, newerDone]);
  assert.deepEqual(summaries.map((s) => s.agentId), ['agent-run', 'agent-new', 'agent-old']);
  assert.equal(summaries[0].isRunning, true);
});


test('session snapshots and scroll positions share a 20-session LRU and isolate target keys', () => {
  const cache = new ChatSessionCache();
  const snapshot = {
    turns: [], rows: [], runtime: new AgentRuntimeState(), pendingApprovals: [], pendingQuestions: [],
    hasMoreHistory: false, historyReconcileRevision: 3, cachedAtMs: Date.now()
  };
  for (let i = 0; i < 20; i++) cache.set('target-a', `session-${i}`, snapshot);
  const scroll = { atBottom: false, visibleStartIndex: 8, unseenNewContent: true,
    anchorRowKey: 'row-8', anchorOffsetRatio: -3, savedAtMs: 10 };
  cache.saveScrollState('target-a', 'session-0', scroll);
  scroll.anchorRowKey = 'changed';
  cache.saveScrollState('target-a', 'session-1', { atBottom: true, visibleStartIndex: 2, unseenNewContent: false,
    anchorRowKey: 'row-2', anchorOffsetRatio: Infinity, savedAtMs: 0 });
  const normalized = cache.getScrollState('target-a', 'session-1');
  assert.equal(normalized.anchorOffsetRatio, 0);
  assert.ok(normalized.savedAtMs > 0);
  assert.equal(cache.get('target-a', 'session-0'), snapshot);
  for (let i = 2; i < 20; i++) assert.equal(cache.get('target-a', `session-${i}`), snapshot);
  cache.set('target-b', 'session-0', snapshot);
  assert.equal(cache.get('target-a', 'session-1'), undefined);
  assert.equal(cache.getScrollState('target-a', 'session-1'), undefined);
  const state = cache.getScrollState('target-a', 'session-0');
  assert.deepEqual(state, { atBottom: false, visibleStartIndex: 8, unseenNewContent: true,
    anchorRowKey: 'row-8', anchorOffsetRatio: -2, savedAtMs: 10 });
  state.visibleStartIndex = 99;
  assert.equal(cache.getScrollState('target-a', 'session-0').visibleStartIndex, 8);
  assert.equal(cache.getScrollState('target-b', 'session-0'), undefined);
  cache.clearForSource('target-a');
  assert.equal(cache.get('target-a', 'session-0'), undefined);
  assert.equal(cache.get('target-b', 'session-0'), snapshot);
  cache.delete('target-b', 'session-0');
  assert.equal(cache.get('target-b', 'session-0'), undefined);
  cache.set('target-b', 'session-0', snapshot);
  cache.clearAll();
  assert.equal(cache.get('target-b', 'session-0'), undefined);
});

test('composer drafts retain ordered chips and quotes, isolate mutable values and evict by 24-session LRU', () => {
  const store = new ComposerSessionDraftStore();
  assert.equal(getComposerSessionDraftStore(), getComposerSessionDraftStore());
  const file = new ComposerChip('file', 'README.md', '/README.md', 'file-1');
  const upload = new ComposerChip('upload', '图片.png', 'upload-1', 'chip-1', 'image/png', 30);
  const skill = new ComposerChip('skill', 'review', 'review', 'skill-1');
  const quote = new QuoteRef('原文', '消息引用', '', '摘要');
  const draft = { draftText: '未发送', selectedFiles: ['/unfinished.md'], chips: [file, upload, skill],
    quoteRefs: [quote], quoteComment: '补充信息' };
  for (let i = 0; i < 24; i++) store.set(`host-a/session-${i}`, draft);
  draft.selectedFiles[0] = '/changed.md';
  upload.label = 'changed';
  const first = store.get('host-a/session-0');
  assert.equal(first.draftText, '未发送');
  assert.deepEqual(first.selectedFiles, ['/unfinished.md']);
  assert.deepEqual(first.chips.map(({ kind, value }) => [kind, value]),
    [['file', '/README.md'], ['upload', 'upload-1'], ['skill', 'review']]);
  assert.equal(first.chips[1].label, '图片.png');
  assert.equal(first.chips[1].badge, 'image/png');
  assert.equal(first.chips[1].size, 30);
  assert.deepEqual(first.quoteRefs, [quote]);
  assert.equal(first.quoteComment, '补充信息');
  first.chips[1].value = 'modified';
  store.set('host-b/session-0', draft);
  assert.equal(store.get('host-a/session-1'), undefined);
  assert.equal(store.get('host-a/session-0').chips[1].value, 'upload-1');
  assert.equal(store.get('host-b/session-0').chips[1].label, 'changed');
  store.delete('host-a/session-0');
  assert.equal(store.get('host-a/session-0'), undefined);
  store.clearAll();
  assert.equal(store.get('host-b/session-0'), undefined);
});

test('sidebar cache hydrates only the matching source and reports freshness without discarding a stale snapshot', () => {
  const cache = new DevicesSidebarCache();
  const target = { mode: 'live_relay', region: 'mainland-cn', accountId: 'account-a', deviceId: 'device',
    hostId: 'ssh-a', sourceRevision: 1 };
  const key = devicesSidebarSourceTargetKey(target);
  const snapshot = { devices: [], sshHosts: [], workspaces: [], activeSessions: [{ id: 'session-a' }],
    archivedSessions: [], quota: { planLabel: 'Plan', quotaStatusHint: '套餐额度', ratio5h: 0.2, ratio7d: 0.1,
      quotaUnavailable: false }, filterTab: 'done', collapsedWorkspaceIds: ['work-a'], cachedAtMs: Date.now() };
  cache.set(key, snapshot);
  assert.equal(cache.get(key), snapshot);
  assert.equal(cache.isFresh(key, 5000), true);
  assert.equal(cache.get(devicesSidebarSourceTargetKey({ ...target, accountId: 'account-b' })), undefined);
  assert.equal(cache.get(devicesSidebarSourceTargetKey({ ...target, hostId: 'ssh-b' })), undefined);
  assert.equal(cache.get(devicesSidebarSourceTargetKey({ ...target, sourceRevision: 2 })), undefined);
  cache.set(key, { ...snapshot, cachedAtMs: Date.now() - 6000 });
  assert.equal(cache.isFresh(key, 5000), false);
  assert.equal(cache.get(key).filterTab, 'done');
});

test('cold attach starts REST and WS in parallel and REST paints with subscribe still pending', async (t) => {
  const { controller, sessionId, setRetainSubscription, setListTurns, subscriptions } = controllerFixture(t, 'rest-first');
  const ack = deferred();
  t.after(() => ack.resolve());
  setRetainSubscription(ack.promise);
  const rest = deferred();
  let reads = 0;
  setListTurns(() => { reads++; return rest.promise; });
  const attachment = controller.attach(sessionId);
  await controller.attach(sessionId);
  assert.equal(controller.loadState, 'loading');
  assert.equal(reads, 1);
  assert.deepEqual(subscriptions, [[sessionId, 'ssh-a']]);
  rest.resolve({ turns: [turn(1, [opener('rest-first', 'REST 首屏')])], hasMore: false });
  await attachment;
  assert.equal(controller.loadState, 'ready');
  assert.equal(controller.rows[0].text, 'REST 首屏');
  ack.resolve();
});

test('first WS snapshot paints immediately and a late REST page adds only older distinct turns', async (t) => {
  const { controller, sessionId, emit, setListTurns } = controllerFixture(t, 'socket-first');
  const rest = deferred();
  setListTurns(() => rest.promise);
  const attachment = controller.attach(sessionId);
  emit({ type: 'turns', hasMore: true, turns: [turn(2, [opener('ws', '较新的 WS 内容')], { turnId: 't2' })] });
  assert.equal(controller.loadState, 'ready');
  const visible = controller.rows[0];
  assert.equal(visible.text, '较新的 WS 内容');
  rest.resolve({ turns: [
    turn(1, [opener('rest-old', '较早的 REST 内容')], { turnId: '1' }),
    turn(2, [opener('ws', '较旧的重叠内容')], { turnId: '2' })
  ], hasMore: false });
  await attachment;
  assert.deepEqual(controller.rows.map((row) => row.text), ['较早的 REST 内容', '较新的 WS 内容']);
  assert.equal(controller.rows[1], visible);
  assert.equal(controller.hasMoreHistory, false);
});

test('warm switch hydrates rows and scroll synchronously and UI consumer churn keeps its subscription', async (t) => {
  const { controller, sessionId, focus, subscriptions, releases, setHistory, setListTurns, setInteractions } =
    controllerFixture(t, 'warm-switch');
  const approval = Object.assign(new InteractionState(), {
    interactionId: 'approval-a',
    sessionId,
    approvalRequest: { toolName: 'Bash', action: 'ls' }
  });
  setInteractions([approval]);
  setHistory([turn(1, [opener('original', '缓存正文')])], true);
  assert.equal(getSharedChatStreamController(), getSharedChatStreamController());
  controller.acquireUiConsumer();
  await controller.attach(sessionId);
  const original = controller.rows[0];
  const originalRevision = controller.historyReconcileRevision;
  controller.saveUiScrollState(false, 6, true);
  const originalScroll = controller.readSavedUiScrollState();
  assert.deepEqual(originalScroll, { atBottom: false, visibleStartIndex: 6, unseenNewContent: true,
    anchorRowKey: '', anchorOffsetRatio: 0, savedAtMs: originalScroll.savedAtMs });
  assert.ok(originalScroll.savedAtMs > 0);
  setHistory([]);
  setInteractions([]);
  await controller.attach('other');
  assert.deepEqual(controller.rows, []);
  const refresh = deferred();
  let reads = 0;
  setListTurns(() => { reads++; return refresh.promise; });
  const warm = controller.attach(sessionId);
  assert.equal(controller.rows[0], original);
  assert.equal(controller.runtime.model, 'fixture');
  assert.deepEqual(controller.pendingApprovals, [approval]);
  assert.equal(controller.historyReconcileRevision, originalRevision);
  assert.equal(controller.hasMoreHistory, true);
  assert.equal(controller.loadState, 'ready');
  assert.equal(controller.isRefreshing, true);
  assert.deepEqual(controller.readUiScrollState(), originalScroll);
  const revision = controller.attachmentRevision;
  controller.releaseUiConsumer();
  await nextTimer();
  controller.acquireUiConsumer();
  await warm;
  await controller.attach(sessionId);
  assert.equal(reads, 1);
  assert.equal(controller.attachmentRevision, revision);
  assert.deepEqual(subscriptions, [[sessionId, 'ssh-a'], ['other', 'ssh-a'], [sessionId, 'ssh-a']]);
  assert.deepEqual(releases, [[sessionId, 'ssh-a'], ['other', 'ssh-a']]);
  refresh.resolve({ turns: [turn(1, [opener('original', '缓存正文以及最新补充')])], hasMore: false });
  await nextTimer();
  assert.equal(controller.isRefreshing, false);
  assert.equal(controller.rows[0], original);
  assert.equal(original.text, '缓存正文以及最新补充');
  focus.accountId = 'different-account';
  focus.focusRevision += 1;
  const drafts = getComposerSessionDraftStore();
  drafts.set('old-account/session', { draftText: '旧账号草稿', chips: [], selectedFiles: [] });
  setHistory([]);
  setListTurns(undefined);
  const newAccount = controller.attach(sessionId);
  assert.equal(controller.loadState, 'loading');
  assert.deepEqual(controller.rows, []);
  assert.equal(drafts.get('old-account/session'), undefined);
  assert.deepEqual(controller.readUiScrollState(), { atBottom: true, visibleStartIndex: 0, unseenNewContent: false,
    anchorRowKey: '', anchorOffsetRatio: 0, savedAtMs: 0 });
  await newAccount;
  assert.deepEqual(controller.rows, []);
});

test('a late subscription and history response cannot replace a session selected in the meantime', async (t) => {
  const { controller, sessionId, focus, releases, setRetainSubscription, setListTurns, setHistory } =
    controllerFixture(t, 'late-old-session');
  const firstAck = deferred();
  const firstHistory = deferred();
  setRetainSubscription(firstAck.promise);
  setListTurns(() => firstHistory.promise);
  const firstAttachment = controller.attach(sessionId);
  focus.activeSessionId = 'newer';
  focus.focusRevision += 1;
  setRetainSubscription(undefined);
  setListTurns(undefined);
  setHistory([turn(2, [opener('newer', '当前会话')])]);
  await controller.attach('newer');
  firstAck.resolve();
  firstHistory.resolve({ turns: [turn(1, [opener('obsolete', '旧会话')])], hasMore: false });
  await firstAttachment;
  await nextTimer();
  assert.equal(controller.isAttachedTo('newer'), true);
  assert.equal(controller.loadState, 'ready');
  assert.deepEqual(controller.rows.map((row) => row.itemId), ['newer']);
  assert.deepEqual(releases, [[sessionId, 'ssh-a']]);
  controller.resetForSourceChange();
  assert.equal(controller.loadState, 'idle');
  assert.deepEqual(controller.rows, []);
  assert.deepEqual(releases, [[sessionId, 'ssh-a'], ['newer', 'ssh-a']]);
});

test('composer draft owner handoff preserves live edits when foldable shell mounts before old shell disappears', () => {
  const store = new ComposerSessionDraftStore();
  const key = 'host-a/session-fold';
  const unfoldedOwner = nextComposerDraftOwnerId();
  const foldedOwner = nextComposerDraftOwnerId();
  assert.ok(foldedOwner > unfoldedOwner);

  store.claimOwner(key, unfoldedOwner);
  assert.equal(store.isOwner(key, unfoldedOwner), true);
  store.set(key, { draftText: 'FOLD_KEEP_DRAFT_999', selectedFiles: ['/a.ets'], chips: [] });

  // ArkUI conditional shell switch mounts the incoming shell before tearing down the outgoing one.
  store.claimOwner(key, foldedOwner);
  assert.equal(store.isOwner(key, foldedOwner), true);
  assert.equal(store.isOwner(key, unfoldedOwner), false);
  assert.equal(store.get(key)?.draftText, 'FOLD_KEEP_DRAFT_999');

  // Outgoing shell aboutToDisappear must not delete or overwrite the handed-off draft.
  store.releaseOwner(key, unfoldedOwner);
  assert.equal(store.isOwner(key, foldedOwner), true);
  assert.equal(store.get(key)?.draftText, 'FOLD_KEEP_DRAFT_999');

  // Incoming shell edits and later hands off back to unfolded shell.
  store.set(key, { draftText: 'FOLD_KEEP_DRAFT_999_PLUS', selectedFiles: ['/a.ets'], chips: [] });
  store.releaseOwner(key, foldedOwner);
  assert.equal(store.isOwner(key, foldedOwner), false);
  assert.equal(store.get(key)?.draftText, 'FOLD_KEEP_DRAFT_999_PLUS');
});

test('the outgoing shell can leave a final anchor for the same session after the incoming shell claims ownership', async (t) => {
  const { controller, sessionId, setHistory } = controllerFixture(t, 'fold-scroll-handoff');
  setHistory([turn(1, [opener('m1', '内容')])]);
  const unfoldedConsumer = controller.acquireUiConsumer();
  await controller.attach(sessionId);
  assert.equal(controller.readSavedUiScrollState(), undefined);
  assert.equal(controller.isActiveUiConsumer(unfoldedConsumer), true);
  controller.saveUiScrollState(false, 3, true, 'previous-row', 0.25, sessionId);

  const foldedConsumer = controller.acquireUiConsumer();
  assert.equal(controller.isActiveUiConsumer(foldedConsumer), true);
  assert.equal(controller.isActiveUiConsumer(unfoldedConsumer), false);
  controller.saveUiScrollState(false, 5, true, 'anchor-row', -0.75, sessionId);
  controller.releaseUiConsumer(unfoldedConsumer);
  assert.equal(controller.isActiveUiConsumer(foldedConsumer), true);
  const saved = controller.readSavedUiScrollState(sessionId);
  assert.deepEqual(saved, { atBottom: false, visibleStartIndex: 5, unseenNewContent: true,
    anchorRowKey: 'anchor-row', anchorOffsetRatio: -0.75, savedAtMs: saved.savedAtMs });
  assert.ok(saved.savedAtMs > 0);
  controller.releaseUiConsumer(foldedConsumer);
  assert.equal(controller.isActiveUiConsumer(foldedConsumer), false);
});

test('scroll writes from a panel bound to a previous session leave both sessions intact', async (t) => {
  const { controller, sessionId, focus } = controllerFixture(t, 'scroll-old-session');
  await controller.attach(sessionId);
  controller.saveUiScrollState(false, 2, true, 'old-anchor', 0.25, sessionId);
  focus.activeSessionId = 'other';
  focus.focusRevision++;
  await controller.attach('other');
  controller.saveUiScrollState(false, 8, false, 'late-anchor', 1, sessionId);
  assert.equal(controller.readSavedUiScrollState(sessionId), undefined);
  assert.equal(controller.readSavedUiScrollState(), undefined);
  focus.activeSessionId = sessionId;
  focus.focusRevision++;
  await controller.attach(sessionId);
  assert.equal(controller.readSavedUiScrollState()?.anchorRowKey, 'old-anchor');
});


test('session draft clones isolate per-quote and per-chip comments and retain session reference identity', () => {
  const { buildSessionChip } = loadEts(path.join(chat, 'models/ChatComposerModels.ets'));
  const store = new ComposerSessionDraftStore();
  const session = buildSessionChip('工作区', '会话', '参考会话', '项目名');
  const image = new ComposerChip('upload', '截图.png', 'file-1', 'upload-1');
  session.comment = '读这条会话';
  image.comment = '看左上角';
  const first = new QuoteRef('第一条', 'one.ets', '核对', '第一条');
  const second = new QuoteRef('第二条', 'two.ets', '确认', '第二条');
  store.set('session-key', { draftText: '检查', selectedFiles: [], chips: [session, image], quoteRefs: [first, second] });
  session.comment = '改动源对象';
  const restored = store.get('session-key');
  assert.deepEqual(restored.chips.map(({ kind, label, value, workspaceId, comment }) => [kind, label, value, workspaceId, comment]),
    [['session', '参考会话', '会话', '工作区', '读这条会话'], ['upload', '截图.png', 'file-1', '', '看左上角']]);
  assert.deepEqual(restored.quoteRefs.map(({ comment }) => comment), ['核对', '确认']);
  assert.notEqual(restored.quoteRefs[0], first);
  restored.chips[1].comment = '改动读回对象';
  assert.equal(store.get('session-key').chips[1].comment, '看左上角');
});

test('Smart UI classifies explicit code fences and surfaces read-only previews for future display and item types', () => {
  const { classifyCodeFenceForSmartUi, isKnownToolDisplayKind, extractSmartUiFromToolDisplay, decodeTurnItemState } = network;
  assert.equal(classifyCodeFenceForSmartUi('mermaid', 'graph TD; A-->B'), 'mermaid');
  assert.equal(classifyCodeFenceForSmartUi('SVG', '<svg/>'), 'svg');
  assert.equal(classifyCodeFenceForSmartUi('xml', '<?xml version="1.0"?><svg/>'), 'svg');
  assert.equal(classifyCodeFenceForSmartUi('html', '<div>text</div>'), 'html');
  assert.equal(classifyCodeFenceForSmartUi('js', 'const value = "<svg>"'), '');
  assert.equal(classifyCodeFenceForSmartUi('html', '  '), '');
  assert.equal(isKnownToolDisplayKind('todo'), true);
  assert.equal(extractSmartUiFromToolDisplay('todo', '{}', 'chat', ''), null);
  const plan = decodeTurnItemState({ type: 'tool_call', id: 'plan', interaction_id: 'plan-interaction',
    display: { kind: 'plan_review', plan: '# 实施计划', review: { state: 'pending' } } });
  const tool = decodeTurnItemState({ type: 'tool_call', id: 'tool', display: { kind: 'future_ui', card: { title: '示例' } } });
  const rawFuture = { type: 'future_card', id: 'future', text: 'unknown item', fields: { content: 'example' } };
  const unusual = decodeTurnItemState(rawFuture);
  const [planRow, toolRow, futureRow] = buildRows('chat', [turn(1, [plan]), turn(2, [tool]), turn(3, [unusual])]);
  assert.deepEqual([planRow.displayKind, planRow.smartUiPayload.kind, planRow.smartUiPayload.source, planRow.smartUiPayload.interactionId],
    ['plan_review', 'plan_review', '# 实施计划', 'plan-interaction']);
  assert.equal(toolRow.smartUiPayload.kind, 'unknown_display');
  assert.deepEqual(JSON.parse(toolRow.smartUiPayload.rawJson), { kind: 'future_ui', card: { title: '示例' } });
  assert.deepEqual([futureRow.kind, futureRow.rawType, futureRow.smartUiPayload.kind], ['system', 'future_card', 'unknown_turn_item']);
  assert.deepEqual(JSON.parse(futureRow.rawItemJson), rawFuture);
  assert.equal(futureRow.smartUiPayload.sessionId, 'chat');
  const frame = decodeWsServerFrame(JSON.stringify({ type: 'item.started', session_id: 'chat', agent_id: 'main', turn_id: 'turn-3',
    item: { ...rawFuture, display: { kind: 'future_display' } } }));
  assert.equal(frame.item.rawType, 'future_card');
  assert.equal(frame.item.displayKind, 'future_display');
});


test('a tool display arriving in item.updated can introduce or replace a Smart UI preview', () => {
  const { decodeTurnItemState } = network;
  const original = decodeTurnItemState({ type: 'tool_call', id: 'item', display: { kind: 'generic' } });
  const [row] = buildRows('chat', [turn(1, [original])]);
  assert.equal(row.smartUiPayload, undefined);
  const wire = { type: 'item.updated', session_id: 'chat', agent_id: 'main', turn_id: 'turn-1', item_id: 'item',
    set: { display: { kind: 'future_card', title: '新卡片' } } };
  const patch = decodeWsServerFrame(JSON.stringify(wire)).set;
  assert.equal(patch.displayKind, 'future_card');
  row.displayRawJson = patch.displayRawJson;
  assert.equal(row.smartUiPayload.kind, 'unknown_display');
  assert.equal(row.smartUiPayload.title, 'future_card');
  row.displayRawJson = '{"kind":"generic"}';
  assert.equal(row.smartUiPayload, undefined);
});

test('unknown interactions route to pendingUnsupportedInteractions without entering approval or question queues', async (t) => {
  const { controller, focus, sessionId, emit, setInteractions } = controllerFixture(t, 'unsupported-interactions');
  const futureRest = Object.assign(new network.InteractionState(), {
    interactionId: 'int-future-rest',
    sessionId,
    agentId: 'main',
    kind: 'unknown',
    rawKind: 'future_form',
    status: 'pending',
    rawPayloadJson: '{"kind":"future_form","title":"审批升级"}'
  });
  setInteractions([futureRest]);
  await controller.attach(sessionId);
  assert.equal(controller.pendingApprovals.length, 0);
  assert.equal(controller.pendingQuestions.length, 0);
  assert.deepEqual(controller.pendingUnsupportedInteractions.map((entry) => entry.interactionId), ['int-future-rest']);
  assert.equal(focus.isUnsupportedInteraction('int-future-rest'), true);

  const futureWs = Object.assign(new network.InteractionState(), {
    interactionId: 'int-future-ws',
    sessionId,
    agentId: 'main',
    kind: 'unknown',
    rawKind: 'future_signature',
    status: 'pending',
    rawPayloadJson: '{"kind":"future_signature","unknown_schema":true}'
  });
  emit({ type: 'interaction', interaction: futureWs });
  assert.equal(controller.pendingApprovals.length, 0);
  assert.equal(controller.pendingQuestions.length, 0);
  assert.deepEqual(
    controller.pendingUnsupportedInteractions.map((entry) => entry.interactionId),
    ['int-future-rest', 'int-future-ws']
  );
  assert.equal(focus.isUnsupportedInteraction('int-future-ws'), true);
});

test('lastCompletedTurnSeq ignores cold history hydration and increments once per normal turn completion', async (t) => {
  const { controller, sessionId, start, end, agent, setHistory } = controllerFixture(t, 'turn-completion-signal');
  setHistory([turn(1, [opener('u1', '历史问题'), item('a1', 'assistant_message', '历史答复')])]);
  await controller.attach(sessionId);
  assert.equal(controller.lastCompletedTurnSeq, 0);

  start(2);
  end(2, { status: 'ended', outcome: 'completed' });
  agent('idle');
  assert.equal(controller.lastCompletedTurnSeq, 1);
  assert.equal(controller.lastCompletedTurnNumber, 4);

  agent('idle');
  assert.equal(controller.lastCompletedTurnSeq, 1);
});

test('incomplete approval and question payloads route to unsupported fallback and block approval buttons', async (t) => {
  const { controller, focus, sessionId, setInteractions } = controllerFixture(t, 'malformed-interactions');
  let activeApprovalId = '';
  focus.hasPendingApproval = () => activeApprovalId.length > 0;
  focus.setPendingApproval = (id) => { activeApprovalId = id; };
  focus.clearPendingApproval = () => { activeApprovalId = ''; };
  const validApproval = Object.assign(new InteractionState(), {
    interactionId: 'valid-approval',
    sessionId,
    approvalRequest: { toolName: 'Bash', action: 'echo ok' }
  });
  setInteractions([validApproval]);
  await controller.attach(sessionId);
  assert.equal(activeApprovalId, 'valid-approval');

  const blankApproval = Object.assign(new InteractionState(), {
    interactionId: 'blank-approval',
    sessionId,
    approvalRequest: { toolName: '  ', action: '' }
  });
  const emptyQuestion = Object.assign(new InteractionState(), {
    interactionId: 'empty-question',
    sessionId,
    kind: 'question',
    questionRequest: { questions: [] }
  });
  setInteractions([blankApproval, emptyQuestion]);
  await controller.refreshPendingInteractions();
  assert.deepEqual(controller.pendingApprovals, []);
  assert.deepEqual(controller.pendingQuestions, []);
  assert.deepEqual(
    controller.pendingUnsupportedInteractions.map((entry) => entry.interactionId),
    ['blank-approval', 'empty-question']
  );
  assert.equal(activeApprovalId, '');

  const canApprove = componentMethod('components/chat/ApprovalDock.ets', 'canApprove', {
    DataSourceProvider: network.DataSourceProvider,
    ...interactionModels
  });
  assert.equal(canApprove.call({
    primaryApproval: () => blankApproval,
    decisionSent: false,
    submitting: false,
    primaryApprovalId: () => 'blank-approval',
    isInteractionEnded: () => false
  }), false);
});

test('known raw tool display kinds stay native and todo/agent/skill payloads parse consistently across history and live updates', async (t) => {
  const { decodeTurnItemState } = network;
  const bashHistory = decodeTurnItemState({
    type: 'tool_call',
    id: 'tool-bash',
    tool_name: 'Bash',
    status: 'ended',
    outcome: 'completed',
    display: { kind: 'command', command: 'hvigorw assembleHap', cwd: '/repo' }
  });
  const readHistory = decodeTurnItemState({
    type: 'tool_call',
    id: 'tool-read',
    tool_name: 'Read',
    status: 'ended',
    outcome: 'completed',
    display: { kind: 'file_io', operation: 'read', path: 'commons/core_design/MaterialGate.ets', detail: '第 1-30 行' }
  });
  const editHistory = decodeTurnItemState({
    type: 'tool_call',
    id: 'tool-edit',
    tool_name: 'Edit',
    status: 'ended',
    outcome: 'completed',
    display: { kind: 'file_io', operation: 'edit', path: 'features/feat_chat/ToolCallCard.ets', before: 'old', after: 'new' }
  });
  const todoHistory = decodeTurnItemState({
    type: 'tool_call',
    id: 'tool-todo',
    tool_name: 'TodoList',
    status: 'ended',
    outcome: 'completed',
    display: {
      kind: 'todo_list',
      items: [
        { title: '核对材质门禁', status: 'done' },
        { title: '检查任务五态', status: 'in_progress' },
        { title: '提交回归验证', status: 'pending' }
      ]
    }
  });
  const agentHistory = decodeTurnItemState({
    type: 'tool_call',
    id: 'tool-agent',
    tool_name: 'Agent',
    status: 'ended',
    outcome: 'completed',
    display: { kind: 'agent_call', agent_name: 'ArkTS Linter', prompt: '检查严格类型约束', background: true }
  });
  const skillHistory = decodeTurnItemState({
    type: 'tool_call',
    id: 'tool-skill',
    tool_name: 'Skill',
    status: 'ended',
    outcome: 'completed',
    display: { kind: 'skill_call', skill_name: 'harmonyos-audit', args: 'api26' }
  });
  const unknownHistory = decodeTurnItemState({
    type: 'tool_call',
    id: 'tool-unknown',
    tool_name: 'CustomWidget',
    status: 'ended',
    outcome: 'completed',
    display: { kind: 'future_widget', title: '未支持卡片' }
  });

  const rows = buildRows('chat', [
    turn(1, [bashHistory]),
    turn(2, [readHistory]),
    turn(3, [editHistory]),
    turn(4, [todoHistory]),
    turn(5, [agentHistory]),
    turn(6, [skillHistory]),
    turn(7, [unknownHistory])
  ]);
  const [bashRow, readRow, editRow, todoRow, agentRow, skillRow, unknownRow] = rows;

  assert.equal(bashRow.smartUiPayload, undefined);
  assert.equal(bashRow.displayKind, 'shell');
  assert.equal(bashRow.toolSummary, 'hvigorw assembleHap');

  assert.equal(readRow.smartUiPayload, undefined);
  assert.equal(readRow.displayKind, 'fileop');
  assert.equal(readRow.filePath, 'commons/core_design/MaterialGate.ets');
  assert.equal(readRow.hasFileCard, true);

  assert.equal(editRow.smartUiPayload, undefined);
  assert.equal(editRow.displayKind, 'diff');
  assert.equal(editRow.hasDiff, true);

  assert.equal(todoRow.smartUiPayload, undefined);
  assert.equal(todoRow.displayKind, 'todo');
  assert.equal(todoRow.todoItems.length, 3);
  assert.deepEqual(
    todoRow.todoItems.map((entry) => [entry.title, entry.status]),
    [['核对材质门禁', 'done'], ['检查任务五态', 'in_progress'], ['提交回归验证', 'pending']]
  );
  assert.equal(todoRow.toolSummary, '任务清单 1/3 · 检查任务五态');

  assert.equal(agentRow.smartUiPayload, undefined);
  assert.equal(agentRow.displayKind, 'invocation');
  assert.equal(agentRow.agentCall.agentName, 'ArkTS Linter');
  assert.equal(agentRow.agentCall.prompt, '检查严格类型约束');
  assert.equal(agentRow.agentCall.background, true);
  assert.equal(agentRow.toolSummary, 'ArkTS Linter · 后台 · 检查严格类型约束');

  assert.equal(skillRow.smartUiPayload, undefined);
  assert.equal(skillRow.displayKind, 'invocation');
  assert.equal(skillRow.skillCall.skillName, 'harmonyos-audit');
  assert.equal(skillRow.skillCall.args, 'api26');
  assert.equal(skillRow.toolSummary, 'harmonyos-audit · api26');

  assert.equal(unknownRow.smartUiPayload.kind, 'unknown_display');
  assert.equal(unknownRow.smartUiPayload.title, 'future_widget');

  const { controller, sessionId, emit } = controllerFixture(t, 'live-tool-display-parity');
  await controller.attach(sessionId);
  emit({
    type: 'turn.started',
    sessionId,
    agentId: 'main',
    turn: { turnId: 'turn-live', ordinal: 1, kind: 'user', status: 'running', startedAt: '2026-11-28T00:00:00Z', steps: [] }
  });
  emit({
    type: 'item.started',
    sessionId,
    agentId: 'main',
    turnId: 'turn-live',
    item: decodeTurnItemState({ type: 'tool_call', id: 'live-todo', tool_name: 'TodoList', status: 'running' })
  });
  const livePatch = decodeWsServerFrame(JSON.stringify({
    type: 'item.updated',
    session_id: sessionId,
    agent_id: 'main',
    turn_id: 'turn-live',
    item_id: 'live-todo',
    set: {
      status: 'ended',
      outcome: 'completed',
      display: {
        kind: 'todo_list',
        items: [
          { title: '核对材质门禁', status: 'done' },
          { title: '检查任务五态', status: 'in_progress' },
          { title: '提交回归验证', status: 'pending' }
        ]
      }
    }
  }));
  emit(livePatch);
  const liveRow = controller.rows.find((row) => row.itemId === 'live-todo');
  assert.ok(liveRow);
  assert.equal(liveRow.smartUiPayload, undefined);
  assert.equal(liveRow.displayKind, todoRow.displayKind);
  assert.equal(liveRow.toolSummary, todoRow.toolSummary);
  assert.deepEqual(
    liveRow.todoItems.map((entry) => [entry.title, entry.status]),
    todoRow.todoItems.map((entry) => [entry.title, entry.status])
  );
});

test('ThinkingSpec exposes all 7 Chinese labels and resolves efforts consistently across dense model catalog', () => {
  assert.deepEqual(
    THINKING_EFFORT_OPTIONS.map((option) => [option.key, option.label]),
    [
      ['off', '关'],
      ['on', '开启'],
      ['low', '低'],
      ['medium', '中'],
      ['high', '高'],
      ['xhigh', '超高'],
      ['max', '最大']
    ]
  );

  const gpt52 = new ModelOptionEntry({
    model: 'gpt-5.2',
    provider: 'openai',
    maxContextSize: 200000,
    capabilities: ['thinking'],
    supportEfforts: ['off', 'low', 'medium', 'high', 'xhigh'],
    defaultEffort: 'medium'
  }, 0);
  const k31Pro = new ModelOptionEntry({
    model: 'kimi-k3.1-pro',
    provider: 'kimi',
    maxContextSize: 262144,
    capabilities: ['always_thinking'],
    supportEfforts: ['low', 'high', 'max'],
    defaultEffort: 'high'
  }, 1);
  const k2Thinking = new ModelOptionEntry({
    model: 'kimi-k2-thinking',
    provider: 'kimi',
    maxContextSize: 262144,
    capabilities: ['always_thinking'],
    supportEfforts: []
  }, 2);
  const deepseek = new ModelOptionEntry({
    model: 'deepseek-v3.2',
    provider: 'deepseek',
    maxContextSize: 131072,
    capabilities: ['thinking'],
    supportEfforts: [],
    defaultEffort: 'off'
  }, 3);
  const toggleDefaultOn = new ModelOptionEntry({
    model: 'toggle-default-on',
    provider: 'deepseek',
    maxContextSize: 131072,
    capabilities: ['thinking'],
    supportEfforts: []
  }, 4);
  const gpt41 = new ModelOptionEntry({
    model: 'gpt-4.1',
    provider: 'openai',
    maxContextSize: 1000000,
    capabilities: [],
    supportEfforts: []
  }, 5);

  assert.deepEqual(
    resolveVisibleThinkingOptions(resolveAllowedEfforts(gpt52)).map((option) => option.label),
    ['关', '低', '中', '高', '超高']
  );
  assert.deepEqual(
    resolveVisibleThinkingOptions(resolveAllowedEfforts(k31Pro)).map((option) => option.label),
    ['低', '高', '最大']
  );
  assert.deepEqual(
    resolveVisibleThinkingOptions(resolveAllowedEfforts(k2Thinking)).map((option) => option.label),
    ['开启']
  );
  assert.deepEqual(
    resolveVisibleThinkingOptions(resolveAllowedEfforts(deepseek)).map((option) => option.label),
    ['关', '开启']
  );
  assert.deepEqual(
    resolveVisibleThinkingOptions(resolveAllowedEfforts(gpt41)).map((option) => option.label),
    ['关']
  );

  // Across current-session, new-session and post-compact switches, selectThinkingEffortForModel
  // keeps supported current efforts and falls back to ThinkingSpec.defaultEffort otherwise.
  assert.equal(selectThinkingEffortForModel(resolveModelThinkingSpec(gpt52), 'xhigh'), 'xhigh');
  assert.equal(selectThinkingEffortForModel(resolveModelThinkingSpec(gpt52), 'max'), 'medium');
  assert.equal(selectThinkingEffortForModel(resolveModelThinkingSpec(k31Pro), 'off'), 'high');
  assert.equal(selectThinkingEffortForModel(resolveModelThinkingSpec(k2Thinking), 'low'), 'on');
  assert.equal(selectThinkingEffortForModel(resolveModelThinkingSpec(deepseek), 'high'), 'off');
  assert.equal(selectThinkingEffortForModel(resolveModelThinkingSpec(deepseek), 'on'), 'on');
  assert.equal(selectThinkingEffortForModel(resolveModelThinkingSpec(toggleDefaultOn), 'high'), 'on');
  assert.equal(selectThinkingEffortForModel(resolveModelThinkingSpec(gpt41), 'high'), 'off');

  assert.equal(formatModelThinkingSummary('gpt-5.2', 'xhigh', resolveModelThinkingSpec(gpt52)), 'gpt-5.2 · 超高思考');
  assert.equal(formatModelThinkingSummary('gpt-5.2', 'medium', resolveModelThinkingSpec(gpt52)), 'gpt-5.2 · 中思考');
  assert.equal(formatModelThinkingSummary('kimi-k2-thinking', 'on', resolveModelThinkingSpec(k2Thinking)), 'kimi-k2-thinking · 开启思考');
  assert.equal(formatModelThinkingSummary('gpt-4.1', 'off', resolveModelThinkingSpec(gpt41)), 'gpt-4.1 · 思考关');

  const seedModels = loadEts(path.join(networkModels, '../datasource/MockSeedData.ets')).createDemoModels();
  assert.ok(seedModels.length >= 25);
  for (const model of seedModels) {
    const entry = new ModelOptionEntry(model, 0);
    const spec = resolveModelThinkingSpec(entry);
    const expected = resolveThinkingSpec(model);
    assert.deepEqual(spec, expected);
    assert.ok(spec.efforts.includes(spec.defaultEffort));
    assert.ok(spec.efforts.includes(selectThinkingEffortForModel(spec, 'off')));
    assert.ok(spec.efforts.includes(selectThinkingEffortForModel(spec, 'xhigh')));
    assert.equal(resolveVisibleThinkingOptions(spec.efforts).length, spec.efforts.length);
  }
});

test('ChatStreamController isolates frames and reconnects by sourceHostId and gates write actions on channel readiness', async (t) => {
  const { controller, sessionId, focus, calls, emit, ready, start, end, agent, setReadiness, setUndoResult } =
    controllerFixture(t, 'host-and-readiness');
  assert.equal(focus.activeHostId, 'ssh-a');
  await controller.attach(sessionId);

  // Frames and reconnects from main host ('') or another SSH host ('ssh-b') must be ignored.
  emit({ type: 'turn.started', turn: turn(1, [], { status: 'running', outcome: undefined }) }, '');
  emit({ type: 'turn.started', turn: turn(2, [], { status: 'running', outcome: undefined }) }, 'ssh-b');
  assert.equal(controller.turns.length, 0);
  ready(99, '');
  ready(100, 'ssh-b');
  assert.equal(controller.turns.length, 0);

  // Matching host ('ssh-a') and legacy undefined sourceHostId are accepted.
  emit({ type: 'turn.started', turn: turn(1, [opener('u1', '本机提问')], { status: 'running', outcome: undefined }) }, 'ssh-a');
  emit({ type: 'item.started', turnId: 'turn-1', item: item('a1', 'assistant_message', '已收到') }, undefined);
  assert.equal(controller.turns.length, 1);
  assert.equal(controller.rows.some((row) => row.itemId === 'a1'), true);

  // Channel unavailable blocks abort, queued send, steer and undo; restoring readiness resumes auto-send.
  controller.enqueueIfBusy(draft('queued-1'), sessionId, true);
  setReadiness({
    deviceId: 'dev-1',
    hostId: 'ssh-a',
    state: 'disconnected',
    canWrite: false,
    reason: 'WS_DISCONNECTED'
  });
  controller.refreshChannelReadiness();
  assert.equal(controller.channelCanWrite, false);
  assert.equal(controller.channelReadinessState, 'disconnected');
  assert.match(controller.channelBlockReason, /实时通道未就绪/);
  assert.equal(await controller.cancelCurrentTurn(), false);
  assert.equal(await controller.sendLocalQueued('queued-1'), false);
  assert.equal(await controller.steerQueued('queued-1', 'local'), false);
  setUndoResult(['turn-1']);
  assert.equal(await controller.undoTurn('turn-1'), 'failed');
  assert.deepEqual(calls, []);

  end(1);
  agent('idle');
  await nextTimer();
  assert.deepEqual(calls, []);

  setReadiness({ deviceId: 'dev-1', hostId: 'ssh-a', state: 'ready', canWrite: true, reason: '' });
  controller.refreshChannelReadiness();
  assert.equal(controller.channelCanWrite, true);
  assert.equal(controller.channelBlockReason, '');
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'queued-1', 'ssh-a', sessionId]]);
});

test('WorkspaceModels helpers filter sourceHostId, hide only fork_boundary in side chat, and humanize readiness reasons', () => {
  assert.equal(matchesWsSourceHost(undefined, ''), true);
  assert.equal(matchesWsSourceHost(undefined, 'ssh-a'), true);
  assert.equal(matchesWsSourceHost('', ''), true);
  assert.equal(matchesWsSourceHost('ssh-a', 'ssh-a'), true);
  assert.equal(matchesWsSourceHost('ssh-b', 'ssh-a'), false);
  assert.equal(matchesWsSourceHost('', 'ssh-a'), false);
  assert.equal(matchesChatSourceHost('ssh-a', 'ssh-a'), true);
  assert.equal(matchesChatSourceHost('ssh-b', 'ssh-a'), false);

  const forkItem = item('sys-fork', 'system', '', { systemKind: 'fork_boundary' });
  const compactionItem = item('sys-compact', 'system', '', { systemKind: 'compaction' });
  const genericSystemItem = item('sys-info', 'system', '状态提示', { systemKind: 'notice' });
  const userItem = opener('u-btw', '追问一下');
  assert.equal(isSideChatVisibleItem(forkItem), false);
  assert.equal(isSideChatVisibleItem(compactionItem), true);
  assert.equal(isSideChatVisibleItem(genericSystemItem), true);
  assert.equal(isSideChatVisibleItem(userItem), true);

  assert.equal(describeChannelReadinessReason({ deviceId: 'd', hostId: '', state: 'ready', canWrite: true, reason: '' }), '');
  assert.match(
    describeChannelReadinessReason({ deviceId: 'd', hostId: '', state: 'connecting', canWrite: false, reason: 'CONNECTING' }),
    /正在连接/
  );
  assert.match(
    describeChannelReadinessReason({ deviceId: 'd', hostId: '', state: 'unsupported', canWrite: false, reason: 'UNSUPPORTED' }),
    /不支持/
  );
  assert.equal(
    describeChatChannelReadiness({ deviceId: 'd', hostId: 'ssh-a', state: 'disconnected', canWrite: false, reason: 'SSH 通道重连中' }),
    'SSH 通道重连中'
  );
});

test('M25 scope enforces V2 architecture, no activeWorkspaceTab bypass, five-state tasks, and readiness hooks', () => {
  const repoRoot = path.resolve(__dirname, '../../..');
  const scopeDirs = [
    path.join(repoRoot, 'features/feat_chat/src/main/ets'),
    path.join(repoRoot, 'features/feat_workspace/src/main/ets'),
    path.join(repoRoot, 'products/default/src/main/ets/shells')
  ];
  const collectEts = (dir) => {
    const found = [];
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) found.push(...collectEts(full));
      else if (entry.name.endsWith('.ets')) found.push(full);
    }
    return found;
  };
  for (const dir of scopeDirs) {
    for (const file of collectEts(dir)) {
      const src = fs.readFileSync(file, 'utf8');
      assert.equal(/activeWorkspaceTab\s*=[^=]/.test(src), false, `Direct activeWorkspaceTab assignment in ${file}`);
      assert.equal(/@(?:Component|State|Prop|Link|Observed|ObjectLink|Provide|Consume)\b/.test(src), false,
        `Forbidden V1 decorator in ${file}`);
      if (file.includes('/features/feat_chat/')) {
        assert.equal(/@kimi\/feat_(?:devices|workspace|settings)/.test(src), false, `Cross-feature import in ${file}`);
      }
      if (file.includes('/features/feat_workspace/')) {
        assert.equal(/@kimi\/feat_(?:devices|chat|settings)/.test(src), false, `Cross-feature import in ${file}`);
      }
    }
  }

  const tasksTab = fs.readFileSync(
    path.join(repoRoot, 'features/feat_workspace/src/main/ets/components/TasksWorkbenchTab.ets'),
    'utf8'
  );
  assert.equal(tasksTab.includes('HYDRATE_TIMEOUT_MS'), false);
  assert.equal(tasksTab.includes('getSessionTasksSnapshot'), true);
  assert.equal(tasksTab.includes('listenerConfirmed'), true);
  assert.equal(tasksTab.includes("focus.realtimeChannelRevision"), true);
  assert.equal(tasksTab.includes('TaskNodeRowItem({'), true);
  assert.equal(tasksTab.includes('renderTaskRow('), false);
  const chatStage = fs.readFileSync(
    path.join(repoRoot, 'features/feat_chat/src/main/ets/components/ChatStagePanel.ets'),
    'utf8'
  );
  assert.equal(chatStage.includes('ChatStageRowView({'), true);
  assert.equal(chatStage.includes('renderRow(repeatItem.item)'), false);
  const unsupportedSection = tasksTab.slice(
    tasksTab.indexOf("this.taskLoadState === 'unsupported'"),
    tasksTab.indexOf("this.taskLoadState === 'disconnected'")
  );
  assert.equal(unsupportedSection.includes('onClick'), false);

  const sideChat = fs.readFileSync(
    path.join(repoRoot, 'features/feat_workspace/src/main/ets/components/SideChatBtwModal.ets'),
    'utf8'
  );
  const sideChatController = fs.readFileSync(
    path.join(repoRoot, 'features/feat_workspace/src/main/ets/components/SideChatKeepAliveController.ets'),
    'utf8'
  );
  const phoneShell = fs.readFileSync(
    path.join(repoRoot, 'products/default/src/main/ets/shells/PhoneSingleShell.ets'),
    'utf8'
  );
  const splitShell = fs.readFileSync(
    path.join(repoRoot, 'products/default/src/main/ets/shells/SplitBenchShell.ets'),
    'utf8'
  );
  assert.equal(sideChat.includes('focus.realtimeChannelRevision'), true);
  assert.equal(sideChat.includes('syncForRealtimeChannelChange'), true);
  assert.equal(sideChatController.includes('hasForkBoundaryItem'), true);
  assert.equal(sideChatController.includes('filterSideChatVisibleTurns'), true);
  assert.equal(sideChatController.includes('syncForRealtimeChannelChange'), true);
  assert.equal(sideChatController.includes('reconcileActiveSubscription'), true);
  assert.equal(phoneShell.includes('focus.realtimeChannelRevision'), true);
  assert.equal(phoneShell.includes('syncSideChatForRealtimeChannelChange'), true);
  assert.equal(splitShell.includes('focus.realtimeChannelRevision'), true);
  assert.equal(splitShell.includes('syncSideChatForRealtimeChannelChange'), true);

  const outerMini = fs.readFileSync(
    path.join(repoRoot, 'products/default/src/main/ets/shells/OuterMiniShell.ets'),
    'utf8'
  );
  assert.equal(outerMini.includes('focus.realtimeChannelRevision'), true);
  assert.equal(outerMini.includes('getRealtimeChannelReadiness'), true);
  assert.equal(outerMini.includes('sourceHostId'), true);

  const toolPresentationSrc = fs.readFileSync(
    path.join(repoRoot, 'features/feat_chat/src/main/ets/models/ChatToolPresentation.ets'),
    'utf8'
  );
  const rowModelsSrc = fs.readFileSync(
    path.join(repoRoot, 'features/feat_chat/src/main/ets/models/ChatRowModels.ets'),
    'utf8'
  );
  assert.equal(toolPresentationSrc.includes('normalizeKnownToolDisplayKind'), false);
  assert.equal(rowModelsSrc.includes('normalizeKnownToolDisplayKind'), false);
  assert.equal(rowModelsSrc.includes('readSmartUiDisplayKind'), true);
});

test('dense Mock demo turns use shared readSmartUiDisplayKind with native tool details and read-only unknown Smart UI', () => {
  const seed = loadEts(path.join(networkModels, '../datasource/MockSeedData.ets'));
  const turns = seed.createDemoBaseTurns(seed.DEMO_SESSION_ID);
  const rows = buildRows(seed.DEMO_SESSION_ID, turns);
  const allToolRows = [];
  for (const row of rows) {
    if (row.kind === 'tool_call') {
      allToolRows.push(row);
    } else if (row.kind === 'tool_group') {
      allToolRows.push(...row.groupChildren);
    }
  }
  const byToolName = (name) => allToolRows.find((row) => row.toolName === name);
  const bashRow = byToolName('Bash');
  const readRow = byToolName('Read');
  const editRow = byToolName('StrReplace');
  const writeRow = byToolName('WriteFile');
  const todoRow = byToolName('SetTodoList');
  const agentRow = byToolName('Agent');
  const skillRow = byToolName('Skill');
  const unknownRow = allToolRows.find((row) => row.displayKind === 'layout_snapshot_v2');

  assert.ok(bashRow && readRow && editRow && writeRow && todoRow && agentRow && skillRow && unknownRow);
  for (const nativeRow of [bashRow, readRow, editRow, writeRow, todoRow, agentRow, skillRow]) {
    assert.equal(nativeRow.smartUiPayload, undefined, `${nativeRow.toolName} must not fall back to read-only Smart UI`);
  }
  assert.equal(bashRow.displayKind, 'shell');
  assert.equal(readRow.displayKind, 'fileop');
  assert.equal(editRow.displayKind, 'diff');
  assert.equal(writeRow.displayKind, 'file');
  assert.equal(todoRow.displayKind, 'todo');
  assert.equal(todoRow.todoItems.length, 3);
  assert.equal(agentRow.displayKind, 'invocation');
  assert.ok(agentRow.agentCall && agentRow.agentCall.agentName.length > 0);
  assert.equal(skillRow.displayKind, 'invocation');
  assert.equal(skillRow.skillCall.skillName, 'harmonyos-audit');
  assert.equal(unknownRow.smartUiPayload.kind, 'unknown_display');
  assert.equal(unknownRow.smartUiPayload.title, 'layout_snapshot_v2');
});


test('warm history bridges cached 0–3 and latest 7–16 using the server boundary through concurrent undo', async (t) => {
  const fixture = controllerFixture(t, 'history-gap');
  const { controller, sessionId, focus, emit, setHistory, setListTurns } = fixture;
  const history = Array.from({ length: 18 }, (_value, ordinal) =>
    turn(ordinal, [opener(`opener-${ordinal}`, `消息 ${ordinal}`)], { turnId: `${ordinal}` }));
  setHistory(history.slice(0, 4));
  await controller.attach(sessionId);
  const original = controller.rows[0];
  emit({ type: 'turns.removed', turnIds: ['t7'] });
  focus.activeSessionId = 'other';
  focus.focusRevision++;
  setHistory([]);
  await controller.attach('other');

  focus.activeSessionId = sessionId;
  focus.focusRevision++;
  const bridge = deferred();
  const requested = [];
  setListTurns((before) => {
    requested.push(before);
    return before === undefined ? { turns: history.slice(7, 17), hasMore: true } : bridge.promise;
  });
  await controller.attach(sessionId);
  const refreshing = controller.refreshInPlace();
  assert.equal(controller.refreshInPlace(), refreshing);
  await nextTimer();
  assert.deepEqual(requested, [undefined, 7]);
  emit({ type: 'turns.removed', turnIds: ['t5'] });
  emit({ type: 'turn.started', turn: turn(17, [], { turnId: 't17', status: 'running', outcome: undefined }) });
  emit({ type: 'item.ended', turnId: '17', item: opener('opener-17', '并发新消息') });
  bridge.resolve({ turns: history.slice(0, 7).map((entry) => ({ ...entry, turnId: `t${entry.turnId}` })), hasMore: false });
  await refreshing;
  assert.deepEqual(controller.rows.map((row) => row.ordinal),
    Array.from({ length: 18 }, (_value, ordinal) => ordinal).filter((ordinal) => ordinal !== 5 && ordinal !== 7));
  assert.equal(controller.rows[0], original);
  assert.equal(controller.hasMoreHistory, false);
  assert.equal(await controller.loadEarlierHistory(), false);
  assert.deepEqual(requested, [undefined, 7]);
});

test('a non-advancing bridge can be retried and sparse server ordinals do not imply missing IDs', async (t) => {
  const { controller, sessionId, setHistory, setListTurns } = controllerFixture(t, 'stalled-bridge');
  const history = [0, 3, 14, 21, 42].map((ordinal) => turn(ordinal, [opener(`id-${ordinal}`, `${ordinal}`)]));
  setHistory(history.slice(0, 2));
  await controller.attach(sessionId);
  const requested = [];
  let stalled = true;
  setListTurns((before) => {
    requested.push(before);
    if (before === undefined || stalled) return { turns: history.slice(3), hasMore: true };
    return before === 21 ? { turns: [history[2]], hasMore: true } : { turns: history.slice(0, 2), hasMore: false };
  });
  await controller.refreshInPlace();
  assert.deepEqual(requested, [undefined, 21]);
  assert.match(controller.historySyncNotice, /同步失败.*重试/);
  assert.equal(controller.hasMoreHistory, true);
  stalled = false;
  await controller.refreshInPlace();
  assert.deepEqual(requested, [undefined, 21, undefined, 21, 14]);
  assert.deepEqual(controller.rows.map((row) => row.ordinal), [0, 3, 14, 21, 42]);
  assert.equal(controller.historySyncNotice, '');
  assert.equal(controller.hasMoreHistory, false);
});

test('a warm attach refresh failure exposes its retry and coalesces concurrent refreshes', async (t) => {
  const { controller, sessionId, focus, setHistory, setListTurns } = controllerFixture(t, 'warm-refresh-failure');
  setHistory([turn(0, [opener('cache', '缓存正文')])]);
  await controller.attach(sessionId);
  const cached = controller.rows[0];
  focus.activeSessionId = 'other';
  focus.focusRevision++;
  setHistory([]);
  await controller.attach('other');

  const pending = deferred();
  let reads = 0;
  setListTurns(() => { reads++; return pending.promise; });
  focus.activeSessionId = sessionId;
  focus.focusRevision++;
  await controller.attach(sessionId);
  const first = controller.refreshInPlace();
  assert.equal(controller.refreshInPlace(), first);
  assert.equal(reads, 1);
  pending.reject(new Error('offline'));
  await first;
  assert.equal(controller.loadState, 'ready');
  assert.equal(controller.isRefreshing, false);
  assert.equal(controller.rows[0], cached);
  assert.match(controller.historySyncNotice, /同步失败.*重试/);
  setListTurns(undefined);
  setHistory([turn(0, [opener('cache', '缓存正文和后续补充')])]);
  await controller.refreshInPlace();
  assert.equal(controller.historySyncNotice, '');
  assert.equal(controller.rows[0], cached);
  assert.equal(cached.text, '缓存正文和后续补充');
});

test('item.ended applies short and explicitly empty fields, preserves missing fields, and defeats a stale snapshot', async (t) => {
  const { controller, sessionId, focus, emit, setHistory, setListTurns } = controllerFixture(t, 'authoritative-item');
  setHistory([turn(1, [], { turnId: 't1', status: 'running', outcome: undefined })]);
  await controller.attach(sessionId);
  const wire = (type, value) => emit(decodeWsServerFrame(JSON.stringify({
    type, session_id: sessionId, turn_id: '1', item: value
  })));
  for (const id of ['short', 'empty', 'missing']) {
    wire('item.started', { id, type: 'assistant_message', status: 'running', text: '较长的流式正文' });
    emit({ type: 'item.delta', turnId: '1', itemId: id, field: 'text', delta: '和缓冲后缀' });
  }
  wire('item.started', { id: 'tool', type: 'tool_call', name: 'Bash', status: 'running', input_text: '旧输入', output: '旧输出' });
  emit({ type: 'item.delta', turnId: 't1', itemId: 'tool', field: 'output', delta: '缓冲输出' });
  wire('item.ended', { id: 'short', type: 'assistant_message', status: 'ended', text: '终稿' });
  wire('item.ended', { id: 'empty', type: 'assistant_message', status: 'ended', text: '' });
  wire('item.ended', { id: 'missing', type: 'assistant_message', status: 'ended' });
  wire('item.ended', { id: 'tool', type: 'tool_call', name: 'Bash', status: 'ended', input_text: '', output: '' });
  emit({ type: 'item.delta', turnId: '1', itemId: 'short', field: 'text', delta: '过期增量' });
  emit({ type: 'item.updated', turnId: '1', itemId: 'tool', set: { inputText: '迟到', output: '迟到' } });

  const stale = () => [turn(1, ['short', 'empty', 'missing'].map((id) =>
    item(id, 'assistant_message', '已经作废的旧服务器快照')), { turnId: '1' })];
  setListTurns((_before, id) => ({ turns: id === sessionId ? stale() : [], hasMore: false }));
  await controller.refreshInPlace();
  assert.deepEqual(controller.rows.slice(0, 3).map((row) => row.text), ['终稿', '', '较长的流式正文和缓冲后缀']);
  const tool = controller.rows.find((row) => row.itemId === 'tool');
  assert.equal(tool.toolInput, '');
  assert.equal(tool.combinedOutput, '');
  focus.activeSessionId = 'other';
  focus.focusRevision++;
  await controller.attach('other');
  focus.activeSessionId = sessionId;
  focus.focusRevision++;
  await controller.attach(sessionId);
  await controller.refreshInPlace();
  assert.deepEqual(controller.rows.slice(0, 2).map((row) => row.text), ['终稿', '']);
});

test('a background queue keeps one lease and sends successive heads to its original session exactly once', async (t) => {
  const { controller, sessionId, focus, calls, start, end, agent, emit, subscriptions, releases, setListTurns } =
    controllerFixture(t, 'queue-background');
  setListTurns((_before, id) => ({ turns: id === 'other' ? [turn(8, [opener('other', '其他会话')])] : [], hasMore: false }));
  await controller.attach(sessionId);
  start(1);
  controller.enqueueIfBusy(draft('first'), sessionId, true);
  controller.enqueueIfBusy(draft('second'), sessionId, true);
  focus.activeSessionId = 'other';
  focus.focusRevision++;
  await controller.attach('other');
  assert.deepEqual(subscriptions, [[sessionId, 'ssh-a'], ['other', 'ssh-a']]);
  assert.deepEqual(releases, []);
  emit({ type: 'turn.ended', turn: turn(1, []) }, 'ssh-other');
  agent('idle');
  await nextTimer();
  assert.deepEqual(calls, []);
  end(1);
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'first', 'ssh-a', sessionId]]);
  end(1);
  await nextTimer();
  assert.equal(calls.length, 1);
  start(2);
  end(2);
  agent('idle');
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'first', 'ssh-a', sessionId], ['submit', 'second', 'ssh-a', sessionId]]);
  assert.deepEqual(releases, [[sessionId, 'ssh-a']]);
  assert.equal(controller.rows[0].text, '其他会话');
});

test('background history recovers after two turns and retains drafts when the earlier turn failed', async (t) => {
  for (const outcome of ['completed', 'failed', 'interrupted']) {
    await t.test(outcome, async (subtest) => {
      const { controller, sessionId, focus, calls, start, agent, setListTurns } = controllerFixture(subtest, `two-${outcome}`);
      await controller.attach(sessionId);
      start(1);
      controller.enqueueIfBusy(draft('held'), sessionId, true);
      focus.activeSessionId = 'other';
      focus.focusRevision++;
      setListTurns((_before, id) => ({ turns: id === sessionId ? [turn(1, [], { outcome }), turn(2, [])] : [], hasMore: false }));
      agent('idle');
      await controller.attach('other');
      await nextTimer();
      if (outcome === 'completed') {
        assert.deepEqual(calls, [['submit', 'held', 'ssh-a', sessionId]]);
      } else {
        assert.deepEqual(calls, []);
        focus.activeSessionId = sessionId;
        focus.focusRevision++;
        await controller.attach(sessionId);
        await controller.refreshInPlace();
        assert.equal(controller.queueStripItems()[0].id, 'held');
        assert.equal(await controller.sendLocalQueued('held'), true);
      }
    });
  }
});

test('background dispatch rejects a pending queue confirmation after switching account, device, or SSH host', async (t) => {
  for (const dimension of ['accountId', 'activeDeviceId', 'activeHostId']) {
    await t.test(dimension, async (subtest) => {
      const fixture = controllerFixture(subtest, `background-target-${dimension}`);
      const { controller, sessionId, focus, calls, start, end, agent, setListPrompts } = fixture;
      await controller.attach(sessionId);
      start(1);
      controller.enqueueIfBusy(draft('hold'), sessionId, true);
      focus.activeSessionId = 'other';
      focus.focusRevision++;
      await controller.attach('other');
      const waiting = deferred();
      const reading = deferred();
      setListPrompts((id) => {
        if (id !== sessionId) return { queued: [] };
        reading.resolve();
        return waiting.promise;
      });
      end(1);
      agent('idle');
      await reading.promise;
      focus[dimension] = `different-${dimension}`;
      focus.focusRevision++;
      focus.sourceRevision++;
      await controller.attach('other');
      waiting.resolve({ queued: [] });
      await nextTimer();
      assert.deepEqual(calls, []);
    });
  }
});


test('a newer ended turn without an outcome revokes the previous normal completion until confirmed', async (t) => {
  const { controller, sessionId, calls, start, end, agent, setHistory } = controllerFixture(t, 'unknown-next');
  await controller.attach(sessionId);
  start(1);
  controller.enqueueIfBusy(draft('held'), sessionId, true);
  end(1);
  end(2, { outcome: undefined });
  setHistory([turn(1, []), turn(2, [], { outcome: undefined })]);
  agent('idle');
  await nextTimer();
  assert.deepEqual(calls, []);
  end(2);
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'held', 'ssh-a', sessionId]]);
});

test('returning to a session during background submit transfers the lease and never resends the in-flight head', async (t) => {
  const { controller, sessionId, focus, calls, start, end, agent, setListTurns, setSubmitResult, subscriptions } =
    controllerFixture(t, 'handoff-in-flight');
  await controller.attach(sessionId);
  start(1);
  controller.enqueueIfBusy(draft('first'), sessionId, true);
  controller.enqueueIfBusy(draft('second'), sessionId, true);
  focus.activeSessionId = 'other';
  focus.focusRevision++;
  await controller.attach('other');
  const pending = deferred();
  setSubmitResult(pending.promise);
  end(1);
  agent('idle');
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'first', 'ssh-a', sessionId]]);

  setListTurns((_before, id) => ({ turns: id === sessionId ? [turn(1, [])] : [], hasMore: false }));
  focus.activeSessionId = sessionId;
  focus.focusRevision++;
  await controller.attach(sessionId);
  await controller.refreshInPlace();
  assert.deepEqual(subscriptions, [[sessionId, 'ssh-a'], ['other', 'ssh-a']]);
  assert.equal(await controller.sendLocalQueued('second'), false);
  start(2);
  end(2);
  agent('idle');
  setSubmitResult(undefined);
  pending.resolve(prompt('first', 'running'));
  await nextTimer();
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'first', 'ssh-a', sessionId], ['submit', 'second', 'ssh-a', sessionId]]);
});

test('latest hasMore=false REST page merges new turns even after a concurrent WS turns frame and never blacklists them', async (t) => {
  const { controller, sessionId, emit, setHistory, setListTurns } = controllerFixture(t, 'late-latest-page');
  const firstThree = [1, 2, 3].map((n) => turn(n, [opener(`u${n}`, `问题 ${n}`), item(`a${n}`, 'assistant_message', `回复 ${n}`)]));
  const allSix = [1, 2, 3, 4, 5, 6].map((n) => turn(n, [
    opener(`u${n}`, `问题 ${n}`),
    item(`a${n}`, 'assistant_message', n === 6 ? '1.0.6 通知回跳最新正文' : `回复 ${n}`, { textPresent: true })
  ]));
  setHistory(firstThree, false);
  await controller.attach(sessionId);
  assert.equal(controller.turns.length, 3);

  const rest = deferred();
  setListTurns(() => rest.promise);
  const refresh = controller.refreshInPlace('jump');
  await nextTimer();
  // Concurrent WS replay frame delivers only turns 1-3 while REST is in flight.
  emit({ type: 'turns', turns: firstThree, hasMore: false });
  rest.resolve({ turns: allSix, hasMore: false });
  await refresh;

  assert.deepEqual(controller.turns.map((entry) => entry.turnId), ['turn-1', 'turn-2', 'turn-3', 'turn-4', 'turn-5', 'turn-6']);
  assert.equal(controller.rows.find((row) => row.itemId === 'a6')?.text, '1.0.6 通知回跳最新正文');
  emit({ type: 'turns', turns: firstThree, hasMore: false });
  assert.equal(controller.turns.length, 6);
  assert.equal(controller.rows.find((row) => row.itemId === 'a6')?.text, '1.0.6 通知回跳最新正文');
  setListTurns(() => ({ turns: allSix, hasMore: false }));
  await controller.refreshInPlace('jump');
  assert.deepEqual(controller.turns.map((entry) => entry.turnId), ['turn-1', 'turn-2', 'turn-3', 'turn-4', 'turn-5', 'turn-6']);
  assert.equal(controller.rows.find((row) => row.itemId === 'a6')?.text, '1.0.6 通知回跳最新正文');
});

test('cached session snapshot isolates turns/rows arrays and keeps them consistent across re-attach', async (t) => {
  const { controller, sessionId, focus, emit, setHistory, setListTurns } = controllerFixture(t, 'cache-sync');
  const initial = [1, 2, 3].map((n) => turn(n, [opener(`u${n}`, `第 ${n} 轮`)]));
  setHistory(initial, false);
  await controller.attach(sessionId);
  assert.equal(controller.rows.length, 3);

  const turnFour = turn(4, [], { status: 'running', outcome: undefined });
  emit({ type: 'turn.started', turn: turnFour });
  emit({ type: 'item.started', turnId: turnFour.turnId, item: opener('u4', '第 4 轮') });
  assert.equal(controller.turns.length, 4);

  focus.activeSessionId = 'other';
  focus.focusRevision++;
  await controller.attach('other');

  const pending = deferred();
  setListTurns(() => pending.promise);
  focus.activeSessionId = sessionId;
  focus.focusRevision++;
  await controller.attach(sessionId);
  assert.equal(controller.turns.length, 4);
  assert.equal(controller.rows.length, 4);
  assert.equal(controller.rows.some((row) => row.itemId === 'u4'), true);
  pending.resolve({ turns: controller.turns, hasMore: false });
  await nextTimer();
});

test('lost WS listener self-heals on refreshInPlace and re-attach so live frames still land in rows', async (t) => {
  const { controller, sessionId, emit, setHistory, listeners } = controllerFixture(t, 'listener-heal');
  setHistory([turn(1, [opener('u1', '初始')])], false);
  await controller.attach(sessionId);
  assert.equal(listeners.size, 1);

  listeners.clear();
  assert.equal(listeners.size, 0);
  await controller.refreshInPlace('jump');
  assert.equal(listeners.size, 1);

  const turnTwo = turn(2, [], { status: 'running', outcome: undefined });
  emit({ type: 'turn.started', turn: turnTwo });
  emit({ type: 'item.ended', turnId: turnTwo.turnId, item: item('a2', 'assistant_message', '自愈后实时帧') });
  assert.equal(controller.rows.find((row) => row.itemId === 'a2')?.text, '自愈后实时帧');

  listeners.clear();
  await controller.attach(sessionId);
  assert.equal(listeners.size, 1);
});


test('an older partial WS prefix adds history without moving the pagination cursor', async (t) => {
  const { controller, sessionId, emit, setHistory, setListTurns } = controllerFixture(t, 'old-ws-cursor');
  const history = [2, 3, 4, 5, 6].map(n => turn(n, [opener(`u${n}`, `消息 ${n}`)]));
  setHistory(history.slice(2), true);
  await controller.attach(sessionId);
  emit({ type: 'turns', turns: history.slice(1, 3), hasMore: true });
  assert.deepEqual(controller.turns.map(entry => entry.ordinal), [3, 4, 5, 6]);
  assert.equal(controller.hasMoreHistory, true);
  setListTurns(before => {
    assert.equal(before, 4);
    return { turns: history.slice(0, 2), hasMore: false };
  });
  assert.equal(await controller.loadEarlierHistory(), true);
  assert.deepEqual(controller.turns.map(entry => entry.ordinal), [2, 3, 4, 5, 6]);
});

test('past and current WS snapshots cannot revive an explicitly undone turn', async (t) => {
  const { controller, sessionId, emit, setHistory } = controllerFixture(t, 'ws-undo');
  const history = [1, 2, 3, 4].map(n => turn(n, [opener(`u${n}`, `消息 ${n}`)], { turnId: String(n) }));
  setHistory(history.slice(0, 3));
  await controller.attach(sessionId);
  emit({ type: 'turns.removed', turnIds: ['t2'] });
  for (const turns of [history.slice(0, 2), history]) {
    emit({ type: 'turns', turns, hasMore: false });
    assert.equal(controller.rows.some(row => row.itemId === 'u2'), false);
  }
  setHistory(history);
  await controller.refreshInPlace();
  assert.deepEqual(controller.turns.map(entry => entry.ordinal), [1, 3, 4]);
});

test('a stale WS prefix does not supersede an in-flight authoritative REST shrink', async (t) => {
  const { controller, sessionId, emit, setHistory, setListTurns } = controllerFixture(t, 'rest-shrink');
  const history = [1, 2, 3].map(n => turn(n, [opener(`u${n}`, `消息 ${n}`)]));
  setHistory(history);
  await controller.attach(sessionId);
  const rest = deferred();
  setListTurns(() => rest.promise);
  const refreshing = controller.refreshInPlace();
  emit({ type: 'turns', turns: history.slice(0, 2), hasMore: false });
  assert.equal(controller.turns.length, 3);
  rest.resolve({ turns: history.slice(0, 2), hasMore: false });
  await refreshing;
  assert.deepEqual(controller.turns.map(entry => entry.ordinal), [1, 2]);
});

for (const scenario of ['recovers', 'keeps failing', 'attachment changes']) {
  test(`history bridge retries after 300ms only for a current attachment when it ${scenario}`, async (t) => {
    t.mock.timers.enable({ apis: ['setTimeout'] });
    const { controller, sessionId, focus, setHistory, setListTurns } = controllerFixture(t, `bridge-${scenario}`);
    const history = [0, 1, 2].map(n => turn(n, [opener(`u${n}`, `消息 ${n}`)]));
    setHistory(history.slice(0, 1));
    await controller.attach(sessionId);
    const requested = [];
    let bridgeReads = 0;
    setListTurns((before, id) => {
      requested.push([id, before]);
      if (id !== sessionId) return { turns: [], hasMore: false };
      if (before === undefined) return { turns: history.slice(2), hasMore: true };
      bridgeReads++;
      return bridgeReads > 1 && scenario === 'recovers'
        ? { turns: history.slice(0, 2), hasMore: false }
        : { turns: [], hasMore: true };
    });
    await controller.refreshInPlace();
    assert.match(controller.historySyncNotice, /同步失败.*重试/);
    if (scenario === 'attachment changes') {
      focus.activeSessionId = 'other';
      focus.focusRevision++;
      await controller.attach('other');
    }
    const originalReads = () => requested.filter(([id]) => id === sessionId).map(([, cursor]) => cursor);
    t.mock.timers.tick(299);
    assert.deepEqual(originalReads(), [undefined, 2]);
    t.mock.timers.tick(1);
    if (scenario !== 'attachment changes') {
      assert.deepEqual(originalReads(), [undefined, 2, undefined]);
      await controller.refreshInPlace();
    }
    const expected = scenario === 'attachment changes' ? [undefined, 2] : [undefined, 2, undefined, 2];
    assert.deepEqual(originalReads(), expected);
    t.mock.timers.tick(900);
    assert.deepEqual(originalReads(), expected);
    if (scenario === 'keeps failing') {
      assert.match(controller.historySyncNotice, /同步失败.*重试/);
    } else {
      assert.equal(controller.historySyncNotice, '');
      assert.deepEqual(controller.turns.map(entry => entry.ordinal), scenario === 'recovers' ? [0, 1, 2] : []);
    }
  });
}

test('refreshInPlace preserves a live WS approval when REST fails with CAPABILITY_UNSUPPORTED or returns matching pending items', async (t) => {
  const { controller, sessionId, emit, setInteractions } = controllerFixture(t, 'approval-refresh-stability');
  await controller.attach(sessionId);
  const approval = Object.assign(new InteractionState(), {
    interactionId: 'ws-approval-1',
    sessionId,
    agentId: 'main',
    status: 'pending',
    kind: 'approval',
    approvalRequest: { toolName: 'Bash', action: 'npm test', expiresAt: '2026-12-04T00:00:00Z' }
  });
  emit({ type: 'interaction', sessionId, agentId: 'main', interaction: approval });
  assert.deepEqual(controller.pendingApprovals.map((entry) => entry.interactionId), ['ws-approval-1']);

  const unsupported = Promise.reject(new RemoteApiError({
    message: 'unsupported',
    httpStatus: 404,
    bizCode: network.RemoteErrorCode.CAPABILITY_UNSUPPORTED,
    recoverable: false
  }));
  unsupported.catch(() => {});
  setInteractions(unsupported);
  await controller.refreshInPlace('reconnect');
  assert.deepEqual(controller.pendingApprovals.map((entry) => entry.interactionId), ['ws-approval-1']);

  setInteractions([approval]);
  await controller.refreshInPlace('attach-cached');
  assert.deepEqual(controller.pendingApprovals.map((entry) => entry.interactionId), ['ws-approval-1']);
});

function unsupportedPromptQueue() {
  return new RemoteApiError({ message: 'missing prompts route', httpStatus: 404,
    bizCode: RemoteErrorCode.CAPABILITY_UNSUPPORTED });
}

test('a modern prompts route 404 preserves the remote strip and pauses foreground auto dispatch', async (t) => {
  const { controller, sessionId, calls, start, end, agent, setRemote, setListPrompts } =
    controllerFixture(t, 'modern-queue-404');
  setRemote([prompt('desktop', 'queued')]);
  await controller.attach(sessionId);
  await controller.syncQueue();
  assert.deepEqual(controller.queuedPrompts.map((item) => item.promptId), ['desktop']);
  start(1);
  controller.enqueueIfBusy(draft('local'), sessionId, true);
  setListPrompts(() => { throw unsupportedPromptQueue(); });
  end(1);
  agent('idle');
  await controller.syncQueue();
  await nextTimer();
  assert.deepEqual(calls, []);
  assert.deepEqual(controller.queuedPrompts.map((item) => item.promptId), ['desktop']);
  assert.equal(controller.localQueue.drafts[0].id, 'local');
});

test('normal completion after a legacy prompts fallback drains local drafts in the foreground and background', async (t) => {
  for (const background of [false, true]) {
    await t.test(background ? 'background' : 'foreground', async (subtest) => {
      const { controller, sessionId, focus, calls, start, end, agent, setListPrompts } =
        controllerFixture(subtest, `legacy-prompt-fallback-${background}`);
      setListPrompts(() => ({ active: undefined, queued: [] }));
      await controller.attach(sessionId);
      start(1);
      controller.enqueueIfBusy(draft('local'), sessionId, true);
      if (background) {
        focus.activeSessionId = 'other';
        focus.focusRevision++;
        await controller.attach('other');
      }
      agent('idle');
      await nextTimer();
      assert.deepEqual(calls, []);
      end(1);
      await nextTimer();
      assert.deepEqual(calls, [['submit', 'local', 'ssh-a', sessionId]]);
    });
  }
});

test('a modern prompts route 404 pauses background dispatch until queue reconciliation succeeds', async (t) => {
  const { controller, sessionId, focus, calls, start, end, agent, setListPrompts } =
    controllerFixture(t, 'modern-background-queue-404');
  const firstRead = deferred();
  let available = false;
  setListPrompts((id) => {
    if (id === sessionId && !available) {
      firstRead.resolve();
      throw unsupportedPromptQueue();
    }
    return { queued: [] };
  });
  await controller.attach(sessionId);
  start(1);
  controller.enqueueIfBusy(draft('local'), sessionId, true);
  focus.activeSessionId = 'other';
  focus.focusRevision++;
  await controller.attach('other');
  end(1);
  agent('idle');
  await firstRead.promise;
  await nextTimer();
  assert.deepEqual(calls, []);
  available = true;
  agent('idle');
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'local', 'ssh-a', sessionId]]);
});

test('empty host internal prompts stay hidden in queue strip without releasing local auto-send early', async (t) => {
  const { controller, sessionId, calls, start, end, agent, setRemote } =
    controllerFixture(t, 'hidden-internal-remote-queue');
  const hiddenGoal = { promptId: 'msg_goal_cont', status: 'queued', content: [] };
  const hiddenTask = {
    promptId: 'task:bash-1:killed',
    status: 'queued',
    content: [{ type: 'text', text: '<notification id="task:bash-1:killed" category="task" type="task.killed">stopped</notification>' }]
  };
  const realMeta = { promptId: 'desktop-skill', status: 'queued', content: [], metadataRawJson: '{"display_text":"/review"}' };
  setRemote([hiddenGoal, hiddenTask, realMeta]);
  await controller.attach(sessionId);
  await controller.syncQueue();
  assert.deepEqual(controller.queuedPrompts.map((entry) => entry.promptId), ['desktop-skill']);
  assert.deepEqual(controller.queueStripItems(), [{ id: 'desktop-skill', preview: '/review', origin: 'remote' }]);
  assert.deepEqual(buildQueueStripItems([], [hiddenGoal, hiddenTask, realMeta]), [
    { id: 'desktop-skill', preview: '/review', origin: 'remote' }
  ]);

  setRemote([hiddenGoal]);
  await controller.syncQueue();
  assert.deepEqual(controller.queuedPrompts, []);
  assert.deepEqual(controller.queueStripItems(), []);
  assert.equal(controller.hasQueuedPrompts, false);

  start(1);
  const skillOnly = new LocalPromptDraft('local-skill', { content: [], promptId: 'local-skill' }, '',
    [new ComposerChip('skill', 'review', 'review')], [], '', 'ssh-a');
  assert.equal(skillOnly.previewText, '/review');
  assert.equal(controller.enqueueIfBusy(skillOnly, sessionId, true), true);
  end(1);
  agent('idle');
  await controller.syncQueue();
  await nextTimer();
  assert.deepEqual(calls, []);

  setRemote([]);
  await controller.syncQueue();
  await nextTimer();
  assert.deepEqual(calls, [['submit', 'local-skill', 'ssh-a', sessionId]]);
});

test('goal continuation opener marks round boundary without user bubble body or fork action', () => {
  const rows = buildRows('chat', [
    turn(1, [opener('u1', '开始执行'), item('a1', 'assistant_message', '第一阶段')]),
    turn(2, [opener('g1', '', 'goal'), item('a2', 'assistant_message', '第二阶段')]),
    turn(3, [opener('g2', '', 'goal')])
  ]);
  const g1 = rows.find((row) => row.itemId === 'g1');
  const g2 = rows.find((row) => row.itemId === 'g2');
  assert.deepEqual([g1.originKind, g1.originLabel, g1.hasUserMessageBody, g1.isGoalContinuationMarker, g1.canForkFromTurn],
    ['goal', 'Goal 目标续跑', false, true, false]);
  assert.deepEqual([g2.originKind, g2.originLabel, g2.hasUserMessageBody, g2.isGoalContinuationMarker, g2.canForkFromTurn],
    ['goal', 'Goal 目标续跑', false, true, false]);
  assert.deepEqual(tails(rows).map((row) => [row.itemId, row.roundCopyText, row.canForkFromTurn]), [
    ['a1', '第一阶段', true],
    ['a2', '第二阶段', true]
  ]);
});
