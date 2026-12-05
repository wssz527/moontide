const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const sdkHome = process.env.DEVECO_SDK_HOME;
const ts = sdkHome
  ? require(path.join(sdkHome, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'))
  : require('typescript');
const repo = path.resolve(__dirname, '../../..');
const workspace = path.join(repo, 'features/feat_workspace/src/main/ets/components');
const networkModels = path.join(repo, 'commons/core_network/src/main/ets/models');
const sandbox = path.join(repo, 'products/default/src/main/ets/components/SmartUiSandboxSheet.ets');

function plainComponentSource(source, componentName) {
  const parsed = ts.createSourceFile('component.ets', source.replace(/\bstruct (\w+)\s*\{/g, 'class $1 {'),
    ts.ScriptTarget.Latest, true, ts.ScriptKind.TS);
  const target = parsed.statements.find((statement) => ts.isClassDeclaration(statement) &&
    statement.name?.text === componentName);
  assert.ok(target, componentName);
  const members = target.members.filter((member) => member.name?.getText(parsed) !== 'build' &&
    !member.decorators?.some((decorator) => decorator.getText(parsed) === '@Builder') &&
    !/@Builder\b/.test(member.getText(parsed).split('\n')[0]));
  const topLevel = parsed.statements.filter((statement) => !ts.isClassDeclaration(statement));
  return `${topLevel.map((statement) => statement.getText(parsed)).join('\n')}
    export class ${componentName} { ${members.map((member) => member.getText(parsed)).join('\n')} }`;
}

function execute(source, imports = {}) {
  const { outputText, diagnostics } = ts.transpileModule(source, {
    fileName: 'workbench.ts',
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, experimentalDecorators: true },
    reportDiagnostics: true
  });
  assert.deepEqual(diagnostics.map((diag) => diag.messageText), []);
  const mod = { exports: {} };
  const decorator = () => {};
  Function('require', 'exports', 'ObservedV2', 'Trace', 'Local', 'Param', 'Monitor', 'Scroller', outputText)(
    (specifier) => {
      assert.ok(Object.hasOwn(imports, specifier), `Missing test adapter for ${specifier}`);
      return imports[specifier];
    }, mod.exports, decorator, decorator, decorator, decorator, () => decorator, class {});
  return mod.exports;
}

const read = (folder, basename) => fs.readFileSync(path.join(folder, `${basename}.ets`), 'utf8');
const network = { '@kit.ArkTS': { JSON } };
Object.assign(network, execute(read(networkModels, 'ProtocolEnvelope')));
Object.assign(network, execute(read(networkModels, 'ConversationModels')));
Object.assign(network, execute(read(networkModels, 'InteractionAndTaskModels')));
Object.assign(network, execute(read(networkModels, 'DomainLabels')));
const models = execute(read(workspace, 'WorkspaceModels'), {
  '@kimi/core_network': network,
  '@kimi/core_design': {}
});

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((done, fail) => { resolve = done; reject = fail; });
  return { promise, resolve, reject };
}

const settle = () => new Promise((resolve) => setImmediate(resolve));

function createComponent(name, tab, source = {}, extraImports = {}) {
  const focus = {
    activeWorkspaceTab: tab,
    activeWorkspaceId: 'workspace',
    activeSessionId: 'session',
    activeHostId: 'host',
    activeDeviceId: 'device',
    remoteAccessState: 'target_selected',
    openedFilePath: '',
    geometryTransitionId: '',
    activeGitBranch: '—',
    activeGitChangedCount: 0
  };
  const captureRemoteSource = () => ({
    sessionId: focus.activeSessionId, hostId: focus.activeHostId, deviceId: focus.activeDeviceId,
    source, mode: 'live_relay'
  });
  const provider = {
    getRemoteAccessState: () => 'target_selected',
    getActiveDataSource: () => source,
    captureRemoteSource,
    isRemoteSourceCurrent: (snapshot) => snapshot.sessionId === focus.activeSessionId &&
      snapshot.hostId === focus.activeHostId,
    retainSessionSubscription: (...args) => source.retainSessionSubscription(...args)
  };
  const { [name]: Component } = execute(plainComponentSource(read(workspace, name), name), {
    '@kit.BasicServicesKit': {},
    '@kimi/core_design': { MotionCurves: { springMicro() {} } },
    '@kimi/core_network': { ...network, DataSourceProvider: provider, getWorkspaceFocusStore: () => focus },
    '@kimi/core_storage': { getAppPreferencesStore: () => ({}) },
    './WorkspaceModels': models,
    './WorkspaceFileActions': { WorkspaceDownload: class { reset() {} } },
    './WorkspaceUiKit': {},
    ...extraImports
  });
  const component = new Component();
  component.getUIContext = () => ({ animateTo: (_options, callback) => callback() });
  return { component, focus };
}

function entry(filePath, kind = 'file') {
  return { path: filePath, name: path.posix.basename(filePath), kind };
}

function listing(items, truncated = false) {
  return { items, truncated };
}

test('file refresh retains the current rows while loading, restores focused descendants, and prunes proven deletions', async () => {
  const requests = [];
  const root = deferred();
  const subdirectory = deferred();
  const branch = deferred();
  let refresh = 0;
  const { component: files, focus } = createComponent('FilesWorkbenchTab', 'files', {
    async getGitStatus() { return branch.promise; },
    async listSessionFiles(_sessionId, request) {
      requests.push(request.path);
      if (request.path === '.') {
        if (refresh === 1) return root.promise;
        return listing([entry('src', 'directory'), entry('README.md')]);
      }
      if (request.path === 'src') {
        if (refresh === 1) return subdirectory.promise;
        return listing([]);
      }
      assert.equal(request.path, 'src/nested');
      return listing([entry('keep.ets'), entry('remove.ets')]);
    }
  }, {
    './WorkspaceFileActions': {
      WorkspaceDownload: class { reset() {} },
      async readWorkspacePreview(_snapshot, selected) {
        return Object.assign(new models.PreviewDocument(), { path: selected, text: 'preview' });
      }
    }
  });
  files.entries = [entry('src', 'directory'), entry('src/nested', 'directory'),
    entry('src/nested/keep.ets'), entry('src/nested/remove.ets'), entry('old.txt')];
  files.scopePath = 'src/nested';
  files.expandedPaths = ['src/nested'];
  files.rebuildRows();
  focus.openedFilePath = 'src/nested/keep.ets';
  refresh = 1;
  files.onRefreshRequested();
  await settle();
  assert.equal(files.preview.path, 'src/nested/keep.ets');
  assert.deepEqual(files.rows.map((row) => row.path), ['src/nested/keep.ets', 'src/nested/remove.ets']);
  root.resolve(listing([entry('src', 'directory'), entry('README.md')]));
  await settle();
  assert.equal(files.scopePath, 'src/nested');
  assert.ok(files.rows.some((row) => row.path === 'src/nested/keep.ets'));
  subdirectory.resolve(listing([entry('nested', 'directory')]));
  await settle();
  assert.equal(files.treeLoading, false);
  assert.deepEqual(requests, ['.', 'src', 'src/nested']);
  assert.equal(focus.activeGitBranch, '—');
  branch.resolve({ branch: 'main', entries: {}, additions: 0, deletions: 0 });
  await settle();
  assert.equal(focus.activeGitBranch, 'main');

  refresh = 2;
  requests.length = 0;
  files.onRefreshRequested();
  await settle();
  assert.deepEqual(requests, ['.', 'src']);
  assert.equal(files.scopePath, 'src');
  assert.deepEqual(files.expandedPaths, []);
  assert.deepEqual(files.entries.map((item) => item.path).sort(), ['README.md', 'src']);
  assert.equal(focus.openedFilePath, '');
  assert.equal(files.preview.path, '');
});

test('truncated or failed directory reads retain known children and a subsequent complete read removes missing files', async () => {
  let subdirectoryRead = 0;
  const { component: files } = createComponent('FilesWorkbenchTab', 'files', {
    async getGitStatus() { throw new Error('Git unavailable'); },
    async listSessionFiles(_, request) {
      if (request.path === '.') return listing([entry('src', 'directory')]);
      subdirectoryRead += 1;
      if (subdirectoryRead === 1) return listing([], true);
      if (subdirectoryRead === 2) throw new Error('offline');
      return listing([]);
    }
  });
  files.entries = [entry('src', 'directory'), entry('src/known.ets')];
  files.expandedPaths = ['src'];
  files.loadState.markLoaded('src', 1);
  files.onRefreshRequested();
  await settle();
  assert.ok(files.rows.some((row) => row.path === 'src/known.ets'));
  files.onRefreshRequested();
  await settle();
  assert.ok(files.loadState.isFailed('src'));
  assert.ok(files.rows.some((row) => row.path === 'src/known.ets'));
  await files.ensureDirLoaded('src');
  assert.ok(files.loadState.isEmpty('src'));
  assert.ok(!files.rows.some((row) => row.path === 'src/known.ets'));
});

test('the workspace refreshes for the active session work and active workspace, ignoring unrelated metadata', () => {
  const { component: panel } = createComponent('WorkspaceWorkbenchPanel', 'files', {}, {
    './FilesWorkbenchTab': {}, './GitDiffWorkbenchTab': {}, './TasksWorkbenchTab': {}
  });
  const work = (id, updateKind = 'work', activity = 'idle') => ({
    type: 'session', updateKind, session: { id, activity }
  });
  const project = (id, hostId = 'host') => ({ type: 'workspace', workspace: { id, hostId } });
  panel.handleServerFrame(work('other'));
  panel.handleServerFrame(work('session', 'meta'));
  panel.handleServerFrame(work('other', 'work', 'turn'));
  panel.handleServerFrame(project('other'));
  panel.handleServerFrame(project('workspace', 'other'));
  assert.equal(panel.refreshSeq, 0);
  panel.handleServerFrame(work('session'));
  panel.handleServerFrame(project('workspace'));
  assert.equal(panel.refreshSeq, 2);
});

test('Turn Diff distinguishes history and changes request failures from a verified empty result and retries', async () => {
  let mode = 'history-failed';
  let changesCalls = 0;
  const { component: diff } = createComponent('GitDiffWorkbenchTab', 'diff', {
    async getGitStatus() { return { branch: 'main', entries: {}, additions: 0, deletions: 0 }; },
    async getPullRequest() { return undefined; },
    async listSessionFiles() { return listing([]); },
    async listAgentTurns() {
      if (mode === 'history-failed') throw new Error('history unavailable');
      return { turns: [{ kind: 'agent', turnNumber: 3 }], hasMore: false };
    },
    async getTurnFileChanges() {
      changesCalls += 1;
      if (mode === 'changes-failed') throw new Error('changes unavailable');
      return { changes: [], recorded: true };
    }
  });
  diff.sourceMode = 'turn';
  await diff.reloadOverview();
  assert.equal(diff.hasTurnOverviewError(), true);
  assert.match(diff.turnOverviewError.title, /本轮改动读取失败/);
  assert.equal(diff.overview.branch, 'main');
  assert.equal(changesCalls, 0);

  mode = 'changes-failed';
  await diff.reloadOverview();
  assert.equal(diff.hasTurnOverviewError(), true);
  assert.equal(changesCalls, 1);
  diff.sourceMode = 'git';
  assert.equal(diff.hasTurnOverviewError(), false);
  diff.sourceMode = 'turn';

  mode = 'success';
  await diff.reloadOverview();
  assert.equal(diff.hasTurnOverviewError(), false);
  assert.equal(diff.overview.turnNumber, 3);
  assert.equal(diff.overview.turnRecorded, true);
  assert.deepEqual(diff.overview.turnChanges, []);
  assert.equal(changesCalls, 2);
});

test('task list and Todo snapshot start without runtime subscription; live Todo data wins its race', async () => {
  const subscription = deferred();
  const todoSnapshot = deferred();
  const calls = [];
  const task = Object.assign(new network.TaskState(), { taskId: 'task-1', status: 'completed', title: 'Ready task' });
  const { component: tasks } = createComponent('TasksWorkbenchTab', 'tasks', {
    getRealtimeChannelReadiness() { return { canWrite: false, state: 'reconnecting' }; },
    async retainSessionSubscription() { calls.push('subscribe'); return subscription.promise; },
    async getAgentRuntimeSnapshot() { calls.push('todo'); return todoSnapshot.promise; },
    async getSessionTasksSnapshot() {
      calls.push('tasks');
      return { state: 'ready_nonempty', tasks: [task], listenerConfirmed: false };
    }
  });
  tasks.onRefreshRequested();
  await settle();
  assert.deepEqual(calls.slice(0, 3), ['tasks', 'subscribe', 'todo']);
  assert.equal(tasks.loading, false);
  assert.deepEqual(tasks.tasks.map((item) => item.taskId), ['task-1']);
  assert.equal(tasks.todosLoaded, false);

  tasks.signals.todoItems = [{ title: 'Realtime list', status: 'done' }];
  tasks.onTodoFrame();
  todoSnapshot.resolve({ todos: [{ title: 'Stale snapshot', status: 'pending' }] });
  await settle();
  assert.deepEqual(tasks.todos.map((item) => item.title), ['Realtime list']);
  assert.equal(tasks.todosLoaded, true);
  subscription.resolve({ release: async () => {} });
});

const sandboxMarkupPath = path.join(repo, 'commons/core_design/src/main/ets/utils/SandboxMarkup.ets');

function renderMermaid(diagram) {
  const markupExports = execute(fs.readFileSync(sandboxMarkupPath, 'utf8'));
  const source = fs.readFileSync(sandbox, 'utf8');
  const start = source.indexOf('const SANDBOX_MERMAID_CSP');
  const end = source.indexOf('@ComponentV2');
  assert.ok(start >= 0 && end > start);
  const preamble = `import { OFFLINE_SANDBOX_CSP, sanitizeHtmlMarkup, sanitizeSvgMarkup } from '@kimi/core_design';\n`;
  const { buildSandboxDocument } = execute(`${preamble}${source.slice(start, end)}\nexport { buildSandboxDocument };`, {
    '@kimi/core_design': markupExports
  });
  const html = buildSandboxDocument('mermaid', diagram, false, 100);
  const script = /<script>([\s\S]+)<\/script>/.exec(html)?.[1];
  assert.ok(script);
  const stage = { innerHTML: '' };
  vm.runInNewContext(script, { document: { getElementById: (id) => id === 'stage' ? stage : null } },
    { timeout: 1000 });
  return stage.innerHTML;
}

test('Mermaid chain renders every node and edge, ignoring the arrow inside a quoted node label', () => {
  const svg = renderMermaid('flowchart LR\nA["Start --> end"] -->|first| B -.-> C');
  assert.match(svg, /^<svg\b/);
  assert.match(svg, />Start --&gt; end<\/text>/);
  assert.match(svg, />B<\/text>/);
  assert.match(svg, />C<\/text>/);
  assert.match(svg, />first<\/text>/);
  assert.equal((svg.match(/marker-end="url\(#arr\)"/g) ?? []).length, 2);
});

test('Mermaid unsupported flowchart statements show an explicit source fallback', () => {
  const view = renderMermaid('graph TD\nA --> B\nB & C --> D');
  assert.match(view, /离线预览暂不支持/);
  assert.match(view, /B &amp; C --&gt; D/);
  assert.doesNotMatch(view, /<svg/);
});
