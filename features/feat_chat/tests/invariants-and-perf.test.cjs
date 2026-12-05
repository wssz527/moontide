const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const sdkHome = process.env.DEVECO_SDK_HOME || '/Applications/DevEco-Studio.app/Contents/sdk';
const tsPath = path.join(sdkHome, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript');
const ts = fs.existsSync(tsPath) ? require(tsPath) : require('typescript');

const chatRoot = path.resolve(__dirname, '../src/main/ets');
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
  const mod = { exports: {} };
  cache.set(file, mod);
  const localRequire = (specifier) => {
    if (platform.has(specifier)) {
      return platform.get(specifier);
    }
    assert.ok(specifier.startsWith('.'), `Missing test adapter for ${specifier}`);
    const base = path.resolve(path.dirname(file), specifier);
    return loadEts(fs.existsSync(`${base}.ets`) ? `${base}.ets` : path.join(base, 'index.ets'));
  };
  const { outputText } = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    fileName: `${file}.ts`,
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, experimentalDecorators: true }
  });
  const noOp = () => {};
  Function('require', 'module', 'exports', 'ObservedV2', 'Trace', 'Computed', 'Monitor', outputText)(
    localRequire, mod, mod.exports, noOp, noOp, noOp, noOp
  );
  return mod.exports;
}

const network = {
  ...loadEts(path.join(networkModels, 'ProtocolEnvelope.ets')),
  ...loadEts(path.join(networkModels, 'ConversationModels.ets')),
  ...loadEts(path.join(networkModels, 'SmartUiModels.ets')),
  ...loadEts(path.join(networkModels, 'InteractionAndTaskModels.ets')),
  ...loadEts(path.join(networkModels, 'ChatQuoteModels.ets')),
  ...loadEts(path.join(networkModels, 'SettingsAndCatalogModels.ets')),
  ...loadEts(path.join(networkModels, 'DomainLabels.ets')),
  ...loadEts(path.join(networkModels, '../datasource/LiveConversationMappers.ets'))
};
platform.set('@kimi/core_network', network);

const { ConversationTurnState, TurnItemState } = network;
const {
  buildChatTextLines,
  parseChatMarkdownIncremental,
  splitChatText
} = loadEts(path.join(chatRoot, 'models/ChatTextSegments.ets'));
const {
  TransitionOwnerTracker,
  buildRows,
  patchTurnInRows
} = loadEts(path.join(chatRoot, 'models/ChatRowModels.ets'));
const {
  isVisibleRemotePrompt,
  promptPreview
} = loadEts(path.join(chatRoot, 'models/ChatComposerModels.ets'));
const {
  LocalPromptDraft,
  LocalSessionPromptQueue,
  buildQueueStripItems
} = loadEts(path.join(chatRoot, 'state/LocalPromptQueueStore.ets'));

function makePrng(seed) {
  let state = seed >>> 0;
  return () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 0x100000000;
  };
}

function fullAssignOwners(rows) {
  const lastFile = new Map();
  const lastDiff = new Map();
  const flat = [];
  for (const r of rows) {
    flat.push(r);
    for (const c of r.groupChildren) flat.push(c);
  }
  for (const r of flat) {
    if (r.hasFileCard) lastFile.set(r.filePath, r.rowKey);
    if (r.hasDiff) lastDiff.set(r.filePath, r.rowKey);
  }
  return flat.map((r) => ({
    key: r.rowKey,
    file: r.hasFileCard && lastFile.get(r.filePath) === r.rowKey,
    diff: r.hasDiff && lastDiff.get(r.filePath) === r.rowKey
  }));
}

test('parseChatMarkdownIncremental matches full splitChatText+buildChatTextLines on every 1-char streaming prefix', () => {
  const corpus = [
    '# Title\n\nParagraph with **bold** and `code` and <br/>line2.\nSetext Heading\n---\n\n```ts\nconst x = 1;\n```\n\n| A | B |\n| - | - |\n| 1 | 2 |\n\n$$\nx^2 + y^2 = z^2\n$$\n\n![img](file.png)\n\nTail with <a href="https://a.b">multi\nline</a> and `multi\nline code` end.\n',
    '~~~py\nprint("hi")\n~~~\nPlain line 1\nPlain line 2\n===\nNext line\n',
    'Unclosed `code\nspanning\nlines` then **bold** and path src/a/b.ets:12 done.\n',
    '````markdown\n```\nnested\n```\n````\nAfter nested fence with &mdash; and $a + b$.\n'
  ];
  let checked = 0;
  for (const sample of corpus) {
    let doc = undefined;
    for (let len = 0; len <= sample.length; len += 1) {
      const slice = sample.slice(0, len);
      doc = parseChatMarkdownIncremental(slice, 'msg', doc);
      const refSegs = splitChatText(slice);
      assert.equal(doc.segments.length, refSegs.length, `segment count mismatch at len=${len}`);
      for (let i = 0; i < refSegs.length; i++) {
        assert.equal(doc.segments[i].kind, refSegs[i].kind);
        assert.equal(doc.segments[i].key, refSegs[i].key);
        assert.equal(doc.segments[i].content, refSegs[i].content);
        assert.equal(doc.segments[i].language, refSegs[i].language);
        if (refSegs[i].kind === 'text') {
          const refLines = buildChatTextLines(refSegs[i].content, `msg-${refSegs[i].key}`);
          assert.deepEqual(
            doc.segmentLines[i].map((l) => ({
              k: l.key, m: l.listMarker, h: l.headingLevel, q: l.quoteDepth, g: l.isBlockGap, r: l.runs
            })),
            refLines.map((l) => ({
              k: l.key, m: l.listMarker, h: l.headingLevel, q: l.quoteDepth, g: l.isBlockGap, r: l.runs
            })),
            `line mismatch at len=${len} seg=${i}`
          );
        }
      }
      checked += 1;
    }
  }
  assert.ok(checked > 400);
});

test('patchTurnInRows and TransitionOwnerTracker match full buildRows across 500 randomized turn mutations', () => {
  const rand = makePrng(0x20261205);
  const turns = [];
  for (let t = 0; t < 40; t++) {
    const turn = new ConversationTurnState();
    turn.turnId = `turn-${t}`;
    turn.ordinal = t;
    turn.turnNumber = t + 1;
    turn.status = t === 39 ? 'running' : 'ended';
    const items = [];
    // Mix openers with multi-turn autonomous Goal continuations (every 4th turn has no user opener)
    if (t % 4 !== 2) {
      const u = new TurnItemState();
      u.itemId = `u-${t}`;
      u.type = 'user_message';
      u.placement = 'opener';
      u.text = `Prompt ${t}`;
      items.push(u);
    }
    const tc = new TurnItemState();
    tc.itemId = `tc-${t}`;
    tc.type = 'tool_call';
    tc.toolName = t % 2 === 0 ? 'ReadFile' : 'EditFile';
    tc.inputText = JSON.stringify({ path: `src/mod_${t % 8}.ets` });
    tc.inputTextPresent = true;
    tc.status = 'ended';
    tc.outcome = 'completed';
    items.push(tc);

    const a = new TurnItemState();
    a.itemId = `a-${t}`;
    a.type = 'assistant_message';
    a.text = `Assistant reply ${t}`;
    a.status = t === 39 ? 'running' : 'ended';
    items.push(a);

    turn.items = items;
    turns.push(turn);
  }

  const rowIndex = new Map();
  let rows = buildRows('sess-fuzz', turns, rowIndex, 'host-1');
  for (const r of rows) {
    rowIndex.set(r.rowKey, r);
    for (const c of r.groupChildren) rowIndex.set(c.rowKey, c);
  }
  const refRowIndex = new Map();
  let refRows = buildRows('sess-fuzz', turns, refRowIndex, 'host-1');
  for (const r of refRows) {
    refRowIndex.set(r.rowKey, r);
    for (const c of r.groupChildren) refRowIndex.set(c.rowKey, c);
  }
  const tracker = new TransitionOwnerTracker();
  tracker.rebuild(rows);

  let seq = 0;
  for (let step = 0; step < 500; step++) {
    const turnIdx = Math.floor(rand() * turns.length);
    const turn = turns[turnIdx];
    const op = Math.floor(rand() * 5);
    if (op === 0) {
      // Mutate assistant text (grows monotonically or explicitly marks textPresent)
      const asst = turn.items.find((it) => it.type === 'assistant_message');
      if (asst) {
        asst.text = rand() < 0.1 ? '' : `Mutated reply ${turnIdx} #${++seq}`;
        asst.textPresent = true;
      }
    } else if (op === 1) {
      // Toggle turn status
      turn.status = turn.status === 'ended' ? 'running' : 'ended';
    } else if (op === 2) {
      // Add a tool call to turn (tests tool_group formation)
      const tc = new TurnItemState();
      tc.itemId = `tc-dyn-${++seq}`;
      tc.type = 'tool_call';
      tc.toolName = rand() < 0.5 ? 'ReadFile' : 'EditFile';
      tc.inputText = JSON.stringify({ path: `src/mod_${seq % 8}.ets` });
      tc.inputTextPresent = true;
      tc.status = 'ended';
      tc.outcome = 'completed';
      turn.items.splice(Math.max(0, turn.items.length - 1), 0, tc);
    } else if (op === 3) {
      // Remove a dynamic tool call if present
      const dynIdx = turn.items.findIndex((it) => it.itemId.startsWith('tc-dyn-'));
      if (dynIdx >= 0) turn.items.splice(dynIdx, 1);
    } else {
      // Update a tool row's file path in place
      const tc = turn.items.find((it) => it.type === 'tool_call');
      if (tc) {
        tc.inputText = JSON.stringify({ path: `src/mod_${(++seq) % 8}.ets` });
        tc.inputTextPresent = true;
      }
    }

    rows = patchTurnInRows('sess-fuzz', turns, turnIdx, rows, rowIndex, 'host-1');
    tracker.rebuild(rows);

    const prevRef = new Map(refRowIndex);
    refRows = buildRows('sess-fuzz', turns, prevRef, 'host-1');
    refRowIndex.clear();
    for (const r of refRows) {
      refRowIndex.set(r.rowKey, r);
      for (const c of r.groupChildren) refRowIndex.set(c.rowKey, c);
    }

    // Every 5 steps (and final step) verify exact structural & metadata equivalence with full buildRows
    if (step % 5 === 0 || step === 499) {
      assert.equal(rows.length, refRows.length, `row length mismatch at step=${step}`);
      for (let i = 0; i < refRows.length; i++) {
        assert.equal(rows[i].rowKey, refRows[i].rowKey, `rowKey mismatch at step=${step} idx=${i}`);
        assert.equal(rows[i].kind, refRows[i].kind);
        assert.equal(rows[i].isTailAssistant, refRows[i].isTailAssistant, `isTailAssistant mismatch step=${step} idx=${i}`);
        assert.equal(rows[i].roundCopyText, refRows[i].roundCopyText, `roundCopyText mismatch step=${step} idx=${i}`);
        assert.equal(rows[i].turnCompleted, refRows[i].turnCompleted);
        assert.equal(rows[i].canForkFromTurn, refRows[i].canForkFromTurn);
        assert.equal(rows[i].groupChildren.length, refRows[i].groupChildren.length);
      }
      const expectedOwners = fullAssignOwners(rows);
      const actualOwners = [];
      for (const r of rows) {
        actualOwners.push({ key: r.rowKey, file: r.ownsFileTransition, diff: r.ownsDiffTransition });
        for (const c of r.groupChildren) {
          actualOwners.push({ key: c.rowKey, file: c.ownsFileTransition, diff: c.ownsDiffTransition });
        }
      }
      assert.deepEqual(actualOwners, expectedOwners, `transition owner mismatch at step=${step}`);
    }
  }
});

test('TransitionOwnerTracker.updateRow preserves last-row ownership when an earlier row acquires an already-owned path', () => {
  const mkTurn = (idx, path) => {
    const turn = new ConversationTurnState();
    turn.turnId = `turn-${idx}`;
    turn.ordinal = idx;
    turn.turnNumber = idx + 1;
    turn.status = 'ended';
    const tc = new TurnItemState();
    tc.itemId = `tc-${idx}`;
    tc.type = 'tool_call';
    tc.toolName = 'EditFile';
    tc.inputText = path ? JSON.stringify({ path }) : '';
    tc.inputTextPresent = Boolean(path);
    tc.status = 'ended';
    tc.outcome = 'completed';
    turn.items = [tc];
    return turn;
  };
  const turns = [mkTurn(0, ''), mkTurn(1, 'src/shared.ets')];
  const rows = buildRows('sess-own', turns, new Map(), 'host-1');
  const tracker = new TransitionOwnerTracker();
  tracker.rebuild(rows);
  assert.equal(rows[0].ownsFileTransition, false);
  assert.equal(rows[0].ownsDiffTransition, false);
  assert.equal(rows[1].ownsFileTransition, true);
  assert.equal(rows[1].ownsDiffTransition, true);

  // Earlier row acquires the same path without releasing any previous ownership
  const prevPath = rows[0].filePath;
  const prevHasFile = rows[0].hasFileCard;
  const prevHasDiff = rows[0].hasDiff;
  rows[0].toolInput = JSON.stringify({ path: 'src/shared.ets' });
  rows[0].refreshToolPresentation();
  tracker.updateRow(rows[0], prevPath, prevHasFile, prevHasDiff, rows);

  assert.equal(rows[0].ownsFileTransition, false, 'earlier row must not steal file transition ownership');
  assert.equal(rows[0].ownsDiffTransition, false, 'earlier row must not steal diff transition ownership');
  assert.equal(rows[1].ownsFileTransition, true, 'later row must keep file transition ownership');
  assert.equal(rows[1].ownsDiffTransition, true, 'later row must keep diff transition ownership');
});

test('10,000-step randomized prompt queue state-machine invariant fuzzer (no ghost attachment items, no resurrected cancels)', () => {
  const rand = makePrng(0x521c1aae);
  const queue = new LocalSessionPromptQueue();
  let remotePrompts = [];
  const permanentlyCancelled = new Set();
  const acknowledgedPromptIds = new Set();
  let seq = 0;

  for (let step = 0; step < 10000; step++) {
    const op = Math.floor(rand() * 7);
    if (op === 0 && queue.drafts.length < 8) {
      const id = `loc-${++seq}`;
      const promptId = `pid-${seq}`;
      const text = `User prompt ${seq}`;
      const draft = new LocalPromptDraft(
        id,
        { promptId, content: [{ type: 'text', text }], skills: [] },
        text,
        [],
        [],
        ''
      );
      queue.enqueue(draft);
    } else if (op === 1 && queue.drafts.length > 0) {
      const target = queue.drafts[Math.floor(rand() * queue.drafts.length)];
      if (target) {
        queue.remove(target.id);
        permanentlyCancelled.add(target.id);
      }
    } else if (op === 2 && queue.drafts.length > 0) {
      const target = queue.drafts[0];
      const item = new TurnItemState();
      item.itemId = `item-${++seq}`;
      item.type = 'user_message';
      item.text = target.editText;
      item.promptIds = [target.request.promptId];
      queue.acknowledgeItem(item);
      acknowledgedPromptIds.add(target.id);
    } else if (op === 3) {
      const count = Math.floor(rand() * 5);
      const nextRemote = [];
      for (let i = 0; i < count; i++) {
        const kindRoll = rand();
        const pid = `rem-${step}-${i}`;
        if (kindRoll < 0.35) {
          nextRemote.push({
            promptId: pid,
            status: 'queued',
            trigger: kindRoll < 0.2 ? 'goal_continuation' : 'retry',
            content: [],
            skills: []
          });
        } else if (kindRoll < 0.55) {
          nextRemote.push({
            promptId: pid,
            status: 'queued',
            trigger: 'task_notification',
            content: [{ type: 'text', text: '<notification id="t1" type="task.completed">done</notification>' }],
            skills: []
          });
        } else if (kindRoll < 0.8) {
          nextRemote.push({
            promptId: pid,
            status: 'queued',
            trigger: 'user',
            content: [{ type: 'text', text: `Remote user task ${pid}` }],
            skills: []
          });
        } else {
          nextRemote.push({
            promptId: pid,
            status: 'queued',
            trigger: 'user',
            content: [{ type: 'image_url', url: 'https://example.com/a.png' }],
            skills: []
          });
        }
      }
      remotePrompts = nextRemote;
    } else if (op === 4) {
      assert.equal(isVisibleRemotePrompt({ promptId: `empty-${step}`, status: 'queued', content: [], skills: [] }), false);
      assert.equal(
        isVisibleRemotePrompt({ promptId: `goal-${step}`, status: 'queued', trigger: 'goal_continuation', content: [], skills: [] }),
        false
      );
    } else if (op === 5 && queue.drafts.length > 0) {
      // Simulate observing random agent turns (running / ended / failed)
      const t = new ConversationTurnState();
      t.kind = 'agent';
      t.turnId = `t-${step}`;
      t.ordinal = step;
      t.status = rand() < 0.5 ? 'running' : 'ended';
      t.outcome = t.status === 'ended' ? (rand() < 0.8 ? 'completed' : 'failed') : undefined;
      queue.observeTurn(t);
    } else if (op === 6 && rand() < 0.05) {
      for (const d of queue.drafts.slice()) {
        queue.remove(d.id);
      }
      remotePrompts = [];
      permanentlyCancelled.clear();
      acknowledgedPromptIds.clear();
    }

    const visibleRemote = remotePrompts.filter((p) => isVisibleRemotePrompt(p));
    const stripItems = buildQueueStripItems(queue.drafts, visibleRemote);

    for (const d of queue.drafts) {
      assert.ok(!permanentlyCancelled.has(d.id), `Cancelled draft resurrected: ${d.id}`);
      assert.ok(!acknowledgedPromptIds.has(d.id), `Acknowledged draft resurrected: ${d.id}`);
    }

    for (const rp of visibleRemote) {
      assert.ok(rp.content.length > 0 || (rp.skills && rp.skills.length > 0) ||
        (rp.metadata && rp.metadata.displayText), `Invisible empty remote prompt leaked: ${rp.promptId}`);
      const preview = promptPreview(rp);
      if (preview === '（仅包含附件）') {
        const hasRealMedia = rp.content.some((c) => c.type !== 'text');
        assert.ok(hasRealMedia, `Ghost attachment-only label without media: ${JSON.stringify(rp)}`);
      }
    }

    const seenIds = new Set();
    for (const item of stripItems) {
      const scopedKey = `${item.origin}:${item.id}`;
      assert.ok(!seenIds.has(scopedKey), `Duplicate queue strip key: ${scopedKey}`);
      seenIds.add(scopedKey);
    }
  }
});
