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
const harmonyModules = {
  '@kit.ArkTS': 'export const JSON = globalThis.JSON; export const util = {};',
  '@kit.ArkUI': 'export const AppStorageV2 = { connect: (_type, _key, init) => init() };'
};
globalThis.ObservedV2 = (target) => target;
globalThis.Trace = () => {};

const hooks = registerHooks({
  resolve(specifier, context, nextResolve) {
    if (harmonyModules[specifier] !== undefined) {
      return { url: `data:text/javascript,${encodeURIComponent(harmonyModules[specifier])}`, shortCircuit: true };
    }
    if (context.parentURL?.startsWith(sourceRoot.href) && specifier.startsWith('.')) {
      const url = new URL(`${specifier}.ets`, context.parentURL);
      if (existsSync(url)) {
        return { url: url.href, shortCircuit: true };
      }
    }
    return nextResolve(specifier, context);
  },
  load(url, context, nextLoad) {
    if (url.startsWith(sourceRoot.href) && url.endsWith('.ets')) {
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

const { MockRemoteDataSource } = await import(new URL('datasource/MockRemoteDataSource.ets', sourceRoot));
const {
  createDemoApprovalInteraction, createDemoPlanInteraction, createDemoQuestionInteraction, createDemoTasks, DEMO_SESSION_ID
} = await import(new URL('datasource/MockSeedData.ets', sourceRoot));
const { MOCK_SLOW_TASK_SYNC_DELAY_MS, MockDebugScenario } =
  await import(new URL('datasource/MockDebugScenario.ets', sourceRoot));
const { extractSmartUiFromTurnItem } = await import(new URL('models/SmartUiModels.ets', sourceRoot));
hooks.deregister();

test('demo model selection, provider catalogs and secondary pool use the same dense catalog', async () => {
  const source = new MockRemoteDataSource();
  const models = await source.listModels();
  const providers = await source.listProviders();
  const catalog = await source.listCatalogProviders();
  const config = await source.getConfig();
  const byId = new Map(models.map((model) => [model.model, model]));

  assert.ok(models.length >= 25);
  assert.equal(byId.size, models.length);
  assert.ok(providers.length > 1);
  assert.deepEqual(new Set(providers.map((provider) => provider.id)), new Set(models.map((model) => model.provider)));
  for (const provider of providers) {
    const group = models.filter((model) => model.provider === provider.id);
    assert.deepEqual(provider.models, group.map((model) => model.model));
    assert.ok(provider.models.includes(config.providers[provider.id].defaultModel));
    assert.deepEqual(catalog.find((item) => item.id === provider.id).models,
      group.map(({ provider: _provider, ...entry }) => entry));
  }
  assert.ok(byId.has(config.defaultModel));
  assert.deepEqual(await source.getThinkingSpec('gpt-5.2'), {
    efforts: ['off', 'low', 'medium', 'high', 'xhigh'], defaultEffort: 'medium', canDisable: true
  });
  assert.deepEqual(await source.getThinkingSpec('kimi-k3.1-pro'), {
    efforts: ['low', 'high', 'max'], defaultEffort: 'high', canDisable: false
  });
  assert.deepEqual(await source.getThinkingSpec('kimi-k2-thinking'), {
    efforts: ['on'], defaultEffort: 'on', canDisable: false
  });
  assert.deepEqual(await source.getThinkingSpec('deepseek-v3.2'), {
    efforts: ['off', 'on'], defaultEffort: 'off', canDisable: true
  });
  assert.deepEqual(await source.getThinkingSpec('gpt-4.1'), {
    efforts: ['off'], defaultEffort: 'off', canDisable: false
  });
  assert.ok(Object.hasOwn(config.secondaryModel.models, config.secondaryModel.defaultModel));
  assert.deepEqual(JSON.parse(config.secondaryModelsRawJson), config.secondaryModel.models);
  const secondaryProviders = new Set(Object.keys(config.secondaryModel.models).map((id) => byId.get(id).provider));
  assert.ok(secondaryProviders.size > 1);
});

test('demo projects contain uniquely identified and selectable sessions with matching history', async () => {
  const source = new MockRemoteDataSource();
  const projects = await source.listWorkspaces(false);
  const query = { archived: 'false', hasPrompt: true, sort: 'updated_at_desc', includeHosts: true };
  const pageQuery = { ...query, pageSize: 50 };
  const first = await source.listSessions(pageQuery);
  assert.equal(first.items.length, 50);
  assert.equal(first.items[0].id, DEMO_SESSION_ID);
  assert.equal(first.hasMore, true);
  assert.equal(typeof first.nextPageToken, 'string');
  assert.ok(first.nextPageToken.length > 0);

  const second = await source.loadMoreSessions(pageQuery, first.nextPageToken);
  const active = await source.listSessions(query);
  const activeSessions = [...first.items, ...second.items];
  assert.ok(second.items.length > 0);
  assert.equal(second.hasMore, false);
  assert.equal(second.nextPageToken, undefined);
  assert.equal(first.total, active.items.length);
  assert.equal(second.total, first.total);
  assert.equal(new Set(activeSessions.map((session) => session.id)).size, activeSessions.length);
  assert.deepEqual(activeSessions.map((session) => session.id), active.items.map((session) => session.id));
  assert.ok(activeSessions.every((session) => !session.archived && session.lastPrompt.length > 0));

  const archived = await source.listSessions({ archived: 'true', hasPrompt: true });
  const allSessions = [...activeSessions, ...archived.items];
  assert.ok(projects.length >= 10);
  assert.equal(new Set(allSessions.map((session) => session.id)).size, allSessions.length);
  for (const project of projects) {
    const sessions = allSessions.filter((session) => session.workspaceId === project.id);
    assert.equal(sessions.length, project.sessionCount);
    assert.ok(sessions.every((session) => session.cwd === project.root));
  }
  const session = await source.getSession(second.items[0].id);
  const history = await source.listAgentTurns(session.id, 'main');
  const opener = history.turns[0].items.find((item) => item.type === 'user_message');
  assert.equal(opener.text, session.lastPrompt);
  assert.equal(history.turns[0].endedAt, session.updatedAt);
  assert.deepEqual(await source.listSessionTasks(session.id), []);
});

test('demo running tasks start within the past hour on each seed', (t) => {
  t.mock.timers.enable({ apis: ['Date'], now: Date.now() });
  for (const days of [0, 2]) {
    t.mock.timers.tick(days * 86400000);
    const tasks = createDemoTasks(DEMO_SESSION_ID);
    const running = tasks.filter((task) => task.status === 'running');
    assert.equal(running.length, 2);
    for (const task of running) {
      const age = Date.now() - Date.parse(task.startedAt);
      assert.ok(age >= 0 && age <= 3600000, `${task.taskId} has an age of ${age} ms`);
    }
    const completed = tasks.find((task) => task.outcome === 'completed');
    assert.equal(Date.parse(completed.endedAt) - Date.parse(completed.startedAt), 138000);
  }
});

test('demo approvals, plan review and questions expire ten minutes after each seed', (t) => {
  t.mock.timers.enable({ apis: ['Date'], now: Date.now() });
  for (const days of [0, 2]) {
    t.mock.timers.tick(days * 86400000);
    const interactions = [
      createDemoApprovalInteraction(DEMO_SESSION_ID, false),
      createDemoApprovalInteraction(DEMO_SESSION_ID, true),
      createDemoPlanInteraction(DEMO_SESSION_ID),
      createDemoQuestionInteraction(DEMO_SESSION_ID)
    ];
    for (const interaction of interactions) {
      const request = interaction.kind === 'question' ? interaction.questionRequest : interaction.approvalRequest;
      assert.equal(Date.parse(request.expiresAt) - Date.now(), 600000, interaction.interactionId);
    }
  }
});

test('a new demo side chat is visibly empty while raw history retains the fork boundary', async () => {
  const source = new MockRemoteDataSource();
  const { agentId } = await source.startSideChatBtw(DEMO_SESSION_ID);

  const raw = await source.listAgentTurns(DEMO_SESSION_ID, agentId);
  assert.equal(raw.turns.length, 1);
  assert.equal(raw.turns[0].kind, 'system');
  assert.equal(raw.turns[0].items.length, 1);
  const [boundary] = raw.turns[0].items;
  assert.equal(boundary.type, 'system');
  assert.equal(boundary.systemKind, 'fork_boundary');
  assert.equal(boundary.forkSource, 'btw');
  assert.equal(boundary.forkedFromAgentId, 'main');
  await source.closeAgent(DEMO_SESSION_ID, agentId);
});

test('slow demo task sync confirms populated and empty seeded sessions after 1200 ms', async (t) => {
  const source = new MockRemoteDataSource();
  const query = { archived: 'false', hasPrompt: true, sort: 'updated_at_desc', pageSize: 50 };
  const first = await source.listSessions(query);
  const second = await source.loadMoreSessions(query, first.nextPageToken);
  const emptySessionId = second.items[0].id;
  const sessionIds = [DEMO_SESSION_ID, emptySessionId];
  const initialTasks = await source.getSessionTasksSnapshot(DEMO_SESSION_ID, 'main');
  assert.equal(initialTasks.state, 'ready');
  assert.equal(initialTasks.listenerConfirmed, true);
  assert.ok(initialTasks.tasks.length > 0);
  assert.deepEqual(await source.getSessionTasksSnapshot(emptySessionId, 'main'), {
    state: 'ready_empty', listenerConfirmed: true, tasks: []
  });

  const taskLists = [];
  const listener = { onFrame(frame) {
    if (frame.type === 'task.list') taskLists.push(frame);
  } };
  assert.equal(MOCK_SLOW_TASK_SYNC_DELAY_MS, 1200);
  t.mock.timers.enable({ apis: ['setTimeout'] });
  source.addWsListener(listener);
  t.after(() => {
    source.removeWsListener(listener);
    source.suspendDemo();
  });

  await source.applyScenario(MockDebugScenario.SLOW_TASK_SYNC);
  for (const sessionId of sessionIds) {
    await source.subscribeSession(sessionId, ['main']);
  }
  t.mock.timers.tick(1199);
  for (const sessionId of sessionIds) {
    assert.deepEqual(await source.getSessionTasksSnapshot(sessionId, 'main'), {
      state: 'syncing', listenerConfirmed: false, tasks: []
    });
  }
  assert.deepEqual(taskLists, []);

  t.mock.timers.tick(1);
  assert.equal(taskLists.length, 2);
  for (const [index, sessionId] of sessionIds.entries()) {
    const frame = taskLists.find((entry) => entry.sessionId === sessionId);
    const expectedTasks = index === 0 ? initialTasks.tasks : [];
    assert.equal(frame.agentId, 'main');
    assert.deepEqual(frame.tasks.map((task) => task.taskId), expectedTasks.map((task) => task.taskId));
    const snapshot = await source.getSessionTasksSnapshot(sessionId, 'main');
    assert.equal(snapshot.listenerConfirmed, true);
    assert.equal(snapshot.state, index === 0 ? 'ready' : 'ready_empty');
    assert.deepEqual(snapshot.tasks.map((task) => task.taskId), expectedTasks.map((task) => task.taskId));
  }
});

test('demo history serves protocol tool displays and keeps an unknown display read-only', async () => {
  const source = new MockRemoteDataSource();
  const { turns } = await source.listAgentTurns(DEMO_SESSION_ID, 'main');
  const tools = turns.flatMap((turn) => turn.items).filter((item) => item.type === 'tool_call');
  const displays = tools.map((item) => ({ item, display: JSON.parse(item.displayRawJson) }));
  const command = displays.find(({ display }) => display.kind === 'command');
  assert.equal(command.item.toolName, 'Bash');
  assert.equal(command.display.command, command.item.inputText);
  assert.equal(command.display.language, 'bash');
  assert.ok(command.display.cwd.startsWith('/'));

  const files = displays.filter(({ display }) => display.kind === 'file_io');
  assert.deepEqual(new Set(files.map(({ display }) => display.operation)), new Set(['read', 'edit', 'write']));
  for (const { display } of files) {
    assert.ok(display.path.endsWith('.ets') || display.path.endsWith('.md'));
    if (display.operation === 'edit') {
      assert.ok(display.before);
      assert.ok(display.after);
      assert.notEqual(display.before, display.after);
    }
    if (display.operation === 'write') {
      assert.equal((await source.readSessionFile(DEMO_SESSION_ID, { path: display.path })).content, display.content);
    }
  }

  const todo = displays.find(({ display }) => display.kind === 'todo_list').display;
  assert.deepEqual(todo.items.map((item) => item.status), ['done', 'in_progress', 'pending']);
  assert.ok(todo.items.every((item) => item.title.length > 0));
  const agent = displays.find(({ display }) => display.kind === 'agent_call');
  assert.ok(agent.display.agent_name);
  assert.equal(agent.display.prompt, agent.item.inputText);
  const tasks = await source.listSessionTasks(DEMO_SESSION_ID);
  assert.ok(tasks.some((task) => task.taskId === command.item.taskId && task.kind === 'shell'));
  assert.ok(tasks.some((task) => task.taskId === agent.item.taskId && task.childAgentId === agent.item.agentRefs[0].agentId));
  assert.equal(displays.find(({ display }) => display.kind === 'skill_call').display.skill_name, 'harmonyos-audit');

  const future = displays.find(({ display }) => display.kind === 'layout_snapshot_v2');
  assert.equal(future.item.interactionId, '');
  assert.deepEqual(extractSmartUiFromTurnItem(future.item, DEMO_SESSION_ID), {
    kind: 'unknown_display', title: future.display.kind, source: '', rawJson: future.item.displayRawJson,
    sessionId: DEMO_SESSION_ID, interactionId: ''
  });
});
