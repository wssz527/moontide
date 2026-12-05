import {
  RcDevice,
  RelayUserProfile,
  ServerCapabilities,
  ServerMeta
} from '../models/AuthAndDeviceModels';
import {
  AgentRuntimeState,
  ConversationTurnState,
  GoalState,
  PlanReviewDisplay,
  TodoItemState,
  TurnItemState
} from '../models/ConversationModels';
import {
  InteractionState,
  QuestionItem,
  QuestionRequestPayload,
  TaskState
} from '../models/InteractionAndTaskModels';
import {
  ConnectionHealthState,
  GitFileStatus
} from '../models/ProtocolEnvelope';
import {
  CatalogProviderItem,
  ConfigProviderEntry,
  GlobalConfigSnapshot,
  McpServerEntry,
  ModelAliasItem,
  ModelSwitchConfirmConfig,
  ProviderItem,
  ProviderModelSpec,
  ProviderWireType,
  SkillItem
} from '../models/SettingsAndCatalogModels';
import {
  SessionSummary,
  SshHostItem,
  WorkspaceItem
} from '../models/WorkspaceAndSessionModels';
import {
  FsEntry,
  GitStatusResponse,
  TurnFileHistoryChange
} from '../models/WorkspacePanelModels';

export const DEMO_DEVICE_ID: string = 'demo-macbook-pro-m4';
export const DEMO_SLEEPING_DEVICE_ID: string = 'demo-studio-m2-ultra';
export const DEMO_SSH_HOST_ID: string = 'ssh-shanghai-a100';
export const DEMO_WORKSPACE_ID: string = 'ws-kimi-harmony';
export const DEMO_SSH_WORKSPACE_ID: string = 'ws-gpu-trainer';
export const DEMO_SESSION_ID: string = 'sess-demo-harmony-shell';
export const DEMO_SESSION_SSH_ID: string = 'sess-demo-ssh-eval';

const DEMO_PROJECTS: string[] = [
  'release-dashboard', 'sync-engine', 'design-tokens', 'mobile-notifications', 'docs-site',
  'remote-gateway', 'test-fixtures', 'asset-pipeline', 'analytics-console', 'component-gallery'
];
const DEMO_PROJECT_SESSION_PREFIX: string = 'sess-demo-project-';
const DEMO_PROJECT_SESSION_TOPICS: string[] = [
  '检查 CI 中偶发失败的用例', '梳理配置校验和错误提示', '核对浅色与深色截图',
  '补齐缓存失效的回归用例', '比较冷启动与热恢复耗时', '汇总当前分支的改动', '归档上一轮的验收记录'
];
const DEMO_MATERIAL_REPORT_PATH: string = 'DOCS/material-verification.md';
const DEMO_MATERIAL_REPORT: string = '# 材质核验\n\n- API 26 使用系统光感\n- API 23 使用模糊降级\n';

const MS_PER_MINUTE: number = 60000;
const MS_PER_DAY: number = 24 * 60 * MS_PER_MINUTE;
const DEMO_INTERACTION_TTL_MINUTES: number = 10;
const DEMO_COMPLETED_SUBAGENT_DURATION_MS: number = 138000;

interface DemoQuestionRequestPayload extends QuestionRequestPayload {
  expiresAt: string;
}

function isoMinutesAgo(minutes: number, now: number = Date.now()): string {
  return new Date(now - minutes * MS_PER_MINUTE).toISOString();
}

function isoMinutesFromNow(minutes: number, now: number): string {
  return new Date(now + minutes * MS_PER_MINUTE).toISOString();
}

function isoHoursAgo(hours: number): string {
  return isoMinutesAgo(hours * 60);
}

function isoSecondsAfter(startedAt: number, seconds: number): string {
  return new Date(startedAt + seconds * 1000).toISOString();
}

function demoProjectSessionUpdatedAt(projectIndex: number, topicIndex: number): string {
  // Workspaces, sessions and their history are seeded separately and share the same UTC day anchor.
  const dayStart: number = Math.floor(Date.now() / MS_PER_DAY) * MS_PER_DAY;
  const daysAgo: number = DEMO_PROJECT_SESSION_TOPICS.length - topicIndex;
  return new Date(dayStart - daysAgo * MS_PER_DAY + (16 * 60 + projectIndex) * MS_PER_MINUTE).toISOString();
}

export function createDemoRelayUser(): RelayUserProfile {
  return {
    userId: 'usr-kimi-demo-001',
    nickname: 'Demo 开发者',
    avatar: '',
    level: 3,
    userLevelName: 'Pro'
  };
}

export function createDemoCapabilities(): ServerCapabilities {
  const caps: ServerCapabilities = new ServerCapabilities();
  caps.protocolTier = 'v2_7';
  caps.serverVersion = '2.8.0-demo';
  caps.kimiAgentProtocolVersion = '1.0.0';
  caps.product = 'kimi-code-desktop-demo';
  caps.websocket = true;
  caps.fileUpload = true;
  caps.fsQuery = true;
  caps.mcp = true;
  caps.tasks = true;
  caps.interactionsList = true;
  caps.sessionWait = true;
  caps.agentClose = true;
  caps.sessionContinue = true;
  caps.feedback = true;
  caps.experimentalNotifyUser = true;
  caps.experimentalPromptPrediction = true;
  caps.experimentalTower = true;
  caps.experimentalWaitFor = true;
  caps.activeFeatures = ['btw', 'tower', 'ssh'];
  caps.sideChatBtw = 'available';
  caps.sshHosts = 'available';
  caps.towerMode = true;
  caps.taskOutputStream = 'available';
  caps.interactiveTerminal = 'demo_only';
  caps.remoteBrowser = 'demo_only';
  caps.kimiWebBridgeState = 'ready';
  caps.kimiCuState = 'ready';
  return caps;
}

export function createDemoServerMeta(): ServerMeta {
  const flags: Record<string, boolean> = {
    'btw': true,
    'tower': true,
    'ssh_proxy': true,
    'notify_user': true,
    'prompt_prediction': true,
    'wait_for': true
  };
  return {
    kimiAgentProtocolVersion: '1.0.0',
    protocolMajorVersion: 1,
    protocolTier: 'v2_7',
    experimentalNotifyUser: true,
    experimentalPromptPrediction: true,
    experimentalTower: true,
    experimentalWaitFor: true,
    activeFeatures: ['btw', 'tower', 'ssh'],
    serverVersion: '2.8.0',
    product: 'kimi-code-desktop',
    capabilities: {
      websocket: true,
      fileUpload: true,
      fsQuery: true,
      mcp: true,
      tasks: true,
      interactionsList: true,
      sessionWait: true,
      agentClose: true,
      sessionContinue: true,
      feedback: true
    },
    serverId: 'srv-demo-macbook-m4',
    startedAt: isoHoursAgo(8),
    openInApps: ['DevEco Studio', 'Cursor', 'Terminal'],
    dangerousBypassAuth: false,
    webTitle: '示例演示电脑 (Demo MacBook Pro)',
    experimentalFlags: flags,
    features: [
      { name: 'btw', state: 'Active' },
      { name: 'tower', state: 'Active' },
      { name: 'ssh', state: 'Active' }
    ]
  };
}

export function createDemoDevices(): RcDevice[] {
  const primary: RcDevice = new RcDevice();
  primary.deviceId = DEMO_DEVICE_ID;
  primary.alias = '示例演示电脑 (Demo MacBook Pro)';
  primary.clientVersion = '1.5.0 / Server 2.8.0';
  primary.platform = 'darwin';
  primary.status = 'online';
  primary.localBaseUrl = 'http://127.0.0.1:5494';
  primary.createdAt = isoHoursAgo(24 * 42);
  primary.updatedAt = isoMinutesAgo(14);
  primary.lastRemoteAccessAt = isoMinutesAgo(4);
  primary.connectionHealth = ConnectionHealthState.ONLINE;
  primary.isDemoDevice = true;

  const secondary: RcDevice = new RcDevice();
  secondary.deviceId = DEMO_SLEEPING_DEVICE_ID;
  secondary.alias = '工作室 Mac Studio (合盖休眠演示)';
  secondary.clientVersion = '1.4.2 / Server 2.7.2';
  secondary.platform = 'darwin';
  secondary.status = 'offline';
  secondary.localBaseUrl = 'http://127.0.0.1:5494';
  secondary.createdAt = isoHoursAgo(24 * 65);
  secondary.updatedAt = isoHoursAgo(4);
  secondary.lastRemoteAccessAt = isoHoursAgo(4);
  secondary.connectionHealth = ConnectionHealthState.HOST_SLEEPING;
  secondary.isDemoDevice = true;

  return [primary, secondary];
}

export function createDemoSshHosts(): SshHostItem[] {
  const host: SshHostItem = new SshHostItem();
  host.id = DEMO_SSH_HOST_ID;
  host.host = 'dev@10.24.8.19';
  host.name = '上海研发机 A100 (SSH 代理)';
  host.identityFile = '~/.ssh/id_ed25519';
  host.remoteBin = '/usr/local/bin/kimi';
  host.enabled = true;
  host.status = 'ready';
  host.remoteVersion = '2.7.2';
  return [host];
}

export function createDemoWorkspaces(): WorkspaceItem[] {
  const ws1: WorkspaceItem = new WorkspaceItem();
  ws1.id = DEMO_WORKSPACE_ID;
  ws1.root = '/Users/demo/Projects/moontide';
  ws1.name = 'kimi-code-harmony';
  ws1.kind = 'managed';
  ws1.additionalDirs = [];
  ws1.createdAt = isoHoursAgo(24 * 7);
  ws1.lastOpenedAt = isoMinutesAgo(4);
  ws1.sessionCount = 4;
  ws1.hostId = '';
  ws1.trusted = true;

  const ws2: WorkspaceItem = new WorkspaceItem();
  ws2.id = DEMO_SSH_WORKSPACE_ID;
  ws2.root = '/srv/kimi/remote-eval-suite';
  ws2.name = 'remote-eval-suite (SSH)';
  ws2.kind = 'managed';
  ws2.additionalDirs = [];
  ws2.createdAt = isoHoursAgo(24 * 8);
  ws2.lastOpenedAt = isoMinutesAgo(45);
  ws2.sessionCount = 1;
  ws2.hostId = DEMO_SSH_HOST_ID;
  ws2.trusted = true;

  const workspaces: WorkspaceItem[] = [ws1, ws2];
  DEMO_PROJECTS.forEach((name: string, projectIndex: number): void => {
    const workspace: WorkspaceItem = new WorkspaceItem();
    workspace.id = `ws-demo-${name}`;
    workspace.name = name;
    workspace.root = `/Users/demo/Projects/${name}`;
    workspace.createdAt = isoHoursAgo(24 * 22);
    workspace.lastOpenedAt = demoProjectSessionUpdatedAt(projectIndex, DEMO_PROJECT_SESSION_TOPICS.length - 1);
    workspace.sessionCount = DEMO_PROJECT_SESSION_TOPICS.length;
    workspace.trusted = true;
    workspaces.push(workspace);
  });
  return workspaces;
}

export function createDemoSessions(): SessionSummary[] {
  const s1: SessionSummary = new SessionSummary();
  s1.id = DEMO_SESSION_ID;
  s1.workspaceId = DEMO_WORKSPACE_ID;
  s1.cwd = '/Users/demo/Projects/moontide';
  s1.title = 'HarmonyOS 7 多形态壳层与光感材质重构';
  s1.createdAt = isoHoursAgo(2);
  s1.updatedAt = isoMinutesAgo(4);
  s1.activity = 'turn';
  s1.pendingInteraction = 'none';
  s1.lastTurnOutcome = 'completed';
  s1.archived = false;
  s1.lastPrompt = '搭建 8 模块 HarmonyOS 7 工程并验证多形态自适应壳层';
  s1.git = {
    branch: 'main',
    pullRequest: {
      number: 42,
      state: 'open',
      url: 'https://git.example.com/kimi/kimi-code-harmony/pulls/42'
    }
  };
  s1.hostId = '';

  const s2: SessionSummary = new SessionSummary();
  s2.id = 'sess-demo-protocol-audit';
  s2.workspaceId = DEMO_WORKSPACE_ID;
  s2.cwd = '/Users/demo/Projects/moontide';
  s2.title = 'Desktop 2.7.2 WS 帧协议对齐与 504 休眠恢复';
  s2.createdAt = isoHoursAgo(24);
  s2.updatedAt = isoHoursAgo(5);
  s2.activity = 'idle';
  s2.pendingInteraction = 'none';
  s2.lastTurnOutcome = 'completed';
  s2.archived = false;
  s2.lastPrompt = '核对 28 种 WebSocket 帧及二进制 Cookie 下载约束';
  s2.git = { branch: 'main' };
  s2.hostId = '';

  const s3: SessionSummary = new SessionSummary();
  s3.id = DEMO_SESSION_SSH_ID;
  s3.workspaceId = DEMO_SSH_WORKSPACE_ID;
  s3.cwd = '/srv/kimi/remote-eval-suite';
  s3.title = '远端 A100 节点评测脚本并发优化';
  s3.createdAt = isoHoursAgo(6);
  s3.updatedAt = isoMinutesAgo(45);
  s3.activity = 'background';
  s3.pendingInteraction = 'none';
  s3.lastTurnOutcome = 'completed';
  s3.archived = false;
  s3.lastPrompt = '通过 SSH 代理持续监控远端基准日志流';
  s3.git = { branch: 'perf/batch-runner' };
  s3.hostId = DEMO_SSH_HOST_ID;

  const s4: SessionSummary = new SessionSummary();
  s4.id = 'sess-demo-completed-tokens';
  s4.workspaceId = DEMO_WORKSPACE_ID;
  s4.cwd = '/Users/demo/Projects/moontide';
  s4.title = '对齐官方月之亮面与月之暗面语义色板';
  s4.createdAt = isoHoursAgo(48);
  s4.updatedAt = isoHoursAgo(26);
  s4.activity = 'idle';
  s4.pendingInteraction = 'none';
  s4.lastTurnOutcome = 'completed';
  s4.archived = false;
  s4.metadataRawJson = '{"completed":true}';
  s4.lastPrompt = '移除冷蓝灰底色，切换纯白画布与碳黑深色色板';
  s4.git = { branch: 'main' };
  s4.hostId = '';

  const s5: SessionSummary = new SessionSummary();
  s5.id = 'sess-demo-archived-p1';
  s5.workspaceId = DEMO_WORKSPACE_ID;
  s5.cwd = '/Users/demo/Projects/moontide';
  s5.title = 'Phase 1 OpenAPI 3.0.3 协议样本采集归档';
  s5.createdAt = isoHoursAgo(24 * 6);
  s5.updatedAt = isoHoursAgo(24 * 5);
  s5.activity = 'idle';
  s5.pendingInteraction = 'none';
  s5.lastTurnOutcome = 'completed';
  s5.archived = true;
  s5.archivedAt = isoHoursAgo(24 * 4);
  s5.lastPrompt = '整理 101 条 REST 路径与 28 种 WS 帧规范文档';
  s5.git = { branch: 'main' };
  s5.hostId = '';

  const sessions: SessionSummary[] = [s1, s2, s3, s4, s5];
  DEMO_PROJECTS.forEach((project: string, projectIndex: number): void => {
    DEMO_PROJECT_SESSION_TOPICS.forEach((topic: string, topicIndex: number): void => {
      const session: SessionSummary = new SessionSummary();
      session.id = `${DEMO_PROJECT_SESSION_PREFIX}${project}-${topicIndex + 1}`;
      session.workspaceId = `ws-demo-${project}`;
      session.cwd = `/Users/demo/Projects/${project}`;
      session.title = `${project} · ${topic}`;
      session.lastPrompt = topic;
      session.updatedAt = demoProjectSessionUpdatedAt(projectIndex, topicIndex);
      session.createdAt = isoMinutesAgo(7 * 24 * 60, Date.parse(session.updatedAt));
      session.lastTurnOutcome = 'completed';
      session.archived = topicIndex === DEMO_PROJECT_SESSION_TOPICS.length - 1;
      if (session.archived) {
        session.archivedAt = session.updatedAt;
      }
      session.git = { branch: 'main' };
      sessions.push(session);
    });
  });
  return sessions;
}

export function createDemoAgentRuntime(sessionId: string): AgentRuntimeState {
  const agent: AgentRuntimeState = new AgentRuntimeState();
  agent.sessionId = sessionId;
  agent.agentId = 'main';
  agent.status = 'idle';
  agent.compacting = false;
  agent.model = 'kimi-k3.1-pro';
  agent.thinking = 'high';
  agent.permissionMode = 'manual';
  agent.planMode = false;
  agent.swarmMode = false;
  agent.towerMode = true;
  agent.contextTokens = 48200;
  agent.maxContextTokens = 256000;
  if (sessionId.startsWith(DEMO_PROJECT_SESSION_PREFIX)) {
    agent.contextTokens = 1024;
    agent.towerMode = false;
    return agent;
  }

  const goal: GoalState = new GoalState();
  goal.objective = '完成 Phase 2 正式 8 模块骨架编译并验证三形态自适应壳层';
  goal.status = 'active';
  goal.completionCriterion = 'ohpm install 与 hvigorw 全部 8 模块 0 error 通过';
  goal.turnsUsed = 3;
  goal.tokensUsed = 48200;
  goal.wallClockMs = 142000;
  agent.goal = goal;

  const t1: TodoItemState = new TodoItemState();
  t1.title = '搭建 8 模块单向依赖与 routerMap';
  t1.status = 'done';

  const t2: TodoItemState = new TodoItemState();
  t2.title = '实现 MaterialGate 双轨光感门禁与断点观察器';
  t2.status = 'done';

  const t3: TodoItemState = new TodoItemState();
  t3.title = '验证 OuterMini / PhoneSingle / SplitBench 三壳层联动';
  t3.status = 'in_progress';

  agent.todos = [t1, t2, t3];
  return agent;
}

function createDemoToolCall(itemId: string, createdAt: string, toolName: string, inputText: string,
  displayRawJson: string, output: string): TurnItemState {
  const item: TurnItemState = new TurnItemState();
  item.itemId = itemId;
  item.type = 'tool_call';
  item.status = 'ended';
  item.outcome = 'completed';
  item.createdAt = createdAt;
  item.toolName = toolName;
  item.stage = 'executing';
  item.inputText = inputText;
  item.displayRawJson = displayRawJson;
  item.output = output;
  return item;
}

export function createDemoBaseTurns(sessionId: string): ConversationTurnState[] {
  const turn1: ConversationTurnState = new ConversationTurnState();
  turn1.turnId = `${sessionId}:turn-demo-001`;
  turn1.ordinal = 1;
  turn1.kind = 'agent';
  turn1.status = 'ended';
  turn1.outcome = 'completed';
  turn1.turnNumber = 1;
  turn1.startedAt = isoMinutesAgo(12);
  const startedAt: number = Date.parse(turn1.startedAt);
  turn1.endedAt = isoSecondsAfter(startedAt, 28);
  turn1.durationMs = 28000;

  const u1: TurnItemState = new TurnItemState();
  u1.itemId = 'item-u-001';
  u1.type = 'user_message';
  u1.placement = 'opener';
  u1.status = 'ended';
  u1.outcome = 'completed';
  u1.createdAt = turn1.startedAt;
  if (sessionId.startsWith(DEMO_PROJECT_SESSION_PREFIX)) {
    const numberStart: number = sessionId.lastIndexOf('-');
    const project: string = sessionId.slice(DEMO_PROJECT_SESSION_PREFIX.length, numberStart);
    const projectIndex: number = DEMO_PROJECTS.indexOf(project);
    const topicIndex: number = Number(sessionId.slice(numberStart + 1)) - 1;
    turn1.endedAt = demoProjectSessionUpdatedAt(projectIndex, topicIndex);
    turn1.startedAt = new Date(Date.parse(turn1.endedAt) - turn1.durationMs).toISOString();
    u1.itemId = `${sessionId}:${u1.itemId}`;
    u1.createdAt = turn1.startedAt;
    u1.text = DEMO_PROJECT_SESSION_TOPICS[topicIndex];
    const summary: TurnItemState = new TurnItemState();
    summary.itemId = `${sessionId}:item-a-001`;
    summary.type = 'assistant_message';
    summary.status = 'ended';
    summary.outcome = 'completed';
    summary.createdAt = turn1.endedAt;
    summary.text = `已完成「${u1.text}」，并将结果记录在项目工作日志。`;
    turn1.items = [u1, summary];
    return [turn1];
  }
  u1.text = '请检查 `MaterialGate.ets` 的 API 26 双门禁与关闭材质逻辑，并运行 8 模块编译验证。';

  const r1: TurnItemState = new TurnItemState();
  r1.itemId = 'item-r-001';
  r1.type = 'reasoning';
  r1.status = 'ended';
  r1.outcome = 'completed';
  r1.createdAt = isoSecondsAfter(startedAt, 2);
  r1.durationMs = 1420;
  r1.text = '需要核对 `SystemCapability.ArkUI.ArkUI.Full` 在 API 23 与 API 26 均返回 true 的特性，因此叠加 `deviceInfo.sdkApiVersion >= 26` 检查，并确保关闭材质时传 `uiMaterial.Material.empty`。';

  const materialPath: string = 'commons/core_design/src/main/ets/material/MaterialGate.ets';
  const command: string = 'hvigorw assembleHap --mode module -p product=default';
  const tcRead: TurnItemState = createDemoToolCall('item-tc-read-01', isoSecondsAfter(startedAt, 3), 'Read', materialPath,
    `{"kind":"file_io","operation":"read","path":"${materialPath}","detail":"第 1–30 行"}`,
    '已读取材质门禁和 API 26 能力检查。');
  const tcFile: TurnItemState = createDemoToolCall('item-tc-file-01', isoSecondsAfter(startedAt, 4), 'StrReplace', materialPath,
    `{"kind":"file_io","operation":"edit","path":"${materialPath}",` +
      '"before":"return uiMaterial.ImmersiveMaterial.create();",' +
      '"after":"return enabled ? uiMaterial.ImmersiveMaterial.create() : uiMaterial.Material.empty;"}',
    '禁用光感时返回空材质。');
  const tcCommand: TurnItemState = createDemoToolCall('item-tc-001', isoSecondsAfter(startedAt, 5), 'Bash', command,
    `{"kind":"command","command":"${command}","cwd":"/Users/demo/Projects/moontide",` +
      '"description":"编译 8 模块","language":"bash"}',
    'BUILD SUCCESSFUL in 8 s 420 ms (8 modules compiled, 0 errors)');
  tcCommand.taskId = 'task-hvigor-build-01';
  const tcTodo: TurnItemState = createDemoToolCall('item-tc-todo-01', isoSecondsAfter(startedAt, 8), 'SetTodoList', '更新验收清单',
    '{"kind":"todo_list","items":[{"title":"核对材质门禁","status":"done"},' +
      '{"title":"复查 HAR 导出表","status":"in_progress"},{"title":"验证折叠屏","status":"pending"}]}',
    '已更新 3 项检查。');
  const agentPrompt: string = '扫描 ArkTS 严格类型规则和模块依赖边界。';
  const tcSub: TurnItemState = createDemoToolCall('item-tc-sub-01', isoSecondsAfter(startedAt, 10), 'Agent', agentPrompt,
    `{"kind":"agent_call","agent_name":"ArkTS Linter","prompt":"${agentPrompt}","background":true}`,
    '8 个模块静态扫描通过。');
  tcSub.taskId = 'task-subagent-audit-02';
  tcSub.agentRefs = [
    { agentId: 'agent-linter-sub-01', role: 'child', taskId: 'task-subagent-audit-02' }
  ];
  const tcSkill: TurnItemState = createDemoToolCall('item-tc-skill-01', isoSecondsAfter(startedAt, 12), 'Skill', 'harmonyos-audit',
    '{"kind":"skill_call","skill_name":"harmonyos-audit","args":"api26"}', '已读取 SDK 兼容性检查要点。');
  const tcWrite: TurnItemState = createDemoToolCall('item-tc-write-01', isoSecondsAfter(startedAt, 14), 'WriteFile',
    DEMO_MATERIAL_REPORT_PATH, `{"kind":"file_io","operation":"write","path":"${DEMO_MATERIAL_REPORT_PATH}",` +
      `"content":${JSON.stringify(DEMO_MATERIAL_REPORT)}}`, '已生成材质核验记录。');
  const tcUnknown: TurnItemState = createDemoToolCall('item-tc-unknown-01', isoSecondsAfter(startedAt, 16), 'InspectLayout',
    '读取构建报告', '{"kind":"layout_snapshot_v2","summary":"双栏布局检查完成","issues":[]}', '报告包含 0 条布局问题。');

  const a1: TurnItemState = new TurnItemState();
  a1.itemId = 'item-a-001';
  a1.type = 'assistant_message';
  a1.status = 'ended';
  a1.outcome = 'completed';
  a1.createdAt = isoSecondsAfter(startedAt, 18);
  a1.text = '已完成 `MaterialGate.ets` 双轨分流核验与 8 模块编译：HDS 导航层通过 `hdsMaterial` 分档，悬浮容器层在 API 26 使用 `uiMaterial.ImmersiveMaterial` 且关闭时显式传递 `uiMaterial.Material.empty`，在 HarmonyOS 6.1 自动回落 `BlurStyle`。';

  turn1.items = [u1, r1, tcRead, tcFile, tcCommand, tcTodo, tcSub, tcSkill, tcWrite, tcUnknown, a1];
  for (let i = 0; i < turn1.items.length; i++) {
    const item: TurnItemState = turn1.items[i];
    item.itemId = `${sessionId}:${item.itemId}`;
  }
  return [turn1];
}

export function createDemoSubagentTurns(agentId: string): ConversationTurnState[] {
  if (agentId === 'agent-linter-sub-01') {
    const turn: ConversationTurnState = new ConversationTurnState();
    turn.turnId = 'turn-sub-linter-01';
    turn.ordinal = 1;
    turn.turnNumber = 1;
    turn.kind = 'agent';
    turn.status = 'running';
    turn.startedAt = isoMinutesAgo(2);
    const startedAt: number = Date.parse(turn.startedAt);

    const promptItem: TurnItemState = new TurnItemState();
    promptItem.itemId = 'sub-linter-u-01';
    promptItem.type = 'user_message';
    promptItem.status = 'ended';
    promptItem.outcome = 'completed';
    promptItem.createdAt = turn.startedAt;
    promptItem.text = '扫描 8 个模块（core_design / core_network / core_storage / feat_* / default）的 ArkTS 严格类型规则与模块依赖边界，确认无 any / unknown 与横向 features 依赖。';

    const reasonItem: TurnItemState = new TurnItemState();
    reasonItem.itemId = 'sub-linter-r-01';
    reasonItem.type = 'reasoning';
    reasonItem.status = 'ended';
    reasonItem.outcome = 'completed';
    reasonItem.createdAt = isoSecondsAfter(startedAt, 1);
    reasonItem.text = '先核对 4 个业务模块 oh-package.json5 中的本地依赖声明，再对全部 .ets 源码执行 any / unknown / 索引签名静态匹配，最后复核 HAR 导出表。';

    const tcDeps: TurnItemState = new TurnItemState();
    tcDeps.itemId = 'sub-linter-tc-01';
    tcDeps.type = 'tool_call';
    tcDeps.status = 'ended';
    tcDeps.outcome = 'completed';
    tcDeps.createdAt = isoSecondsAfter(startedAt, 3);
    tcDeps.toolName = 'Grep';
    tcDeps.stage = 'executing';
    tcDeps.inputText = 'features/*/oh-package.json5 -> @kimi/feat_';
    tcDeps.output = '4 个业务模块均仅依赖 @kimi/core_design / @kimi/core_network / @kimi/core_storage，0 横向 features 依赖';

    const tcTypes: TurnItemState = new TurnItemState();
    tcTypes.itemId = 'sub-linter-tc-02';
    tcTypes.type = 'tool_call';
    tcTypes.status = 'ended';
    tcTypes.outcome = 'completed';
    tcTypes.createdAt = isoSecondsAfter(startedAt, 6);
    tcTypes.toolName = 'Grep';
    tcTypes.stage = 'executing';
    tcTypes.inputText = '**/*.ets -> \\b(any|unknown)\\b';
    tcTypes.output = '已扫描 78 个 ArkTS 源文件：0 any / 0 unknown / 0 索引签名违规';

    const tcHar: TurnItemState = new TurnItemState();
    tcHar.itemId = 'sub-linter-tc-03';
    tcHar.type = 'tool_call';
    tcHar.status = 'running';
    tcHar.createdAt = isoSecondsAfter(startedAt, 10);
    tcHar.toolName = 'Shell';
    tcHar.stage = 'executing';
    tcHar.inputText = 'hvigorw --mode module -p product=default assembleHar --no-daemon';
    tcHar.output = '[subagent] 正在复核 feat_workspace / feat_settings HAR 导出声明与资源表...';

    const ansItem: TurnItemState = new TurnItemState();
    ansItem.itemId = 'sub-linter-a-01';
    ansItem.type = 'assistant_message';
    ansItem.status = 'ended';
    ansItem.outcome = 'completed';
    ansItem.createdAt = isoSecondsAfter(startedAt, 13);
    ansItem.text = '8 个模块静态扫描通过：0 any / 0 unknown / 0 横向 features 依赖；正在完成最后一步 HAR 导出表核对。';

    turn.items = [promptItem, reasonItem, tcDeps, tcTypes, tcHar, ansItem];
    return [turn];
  }

  if (agentId === 'agent-protocol-sub-02') {
    const turn: ConversationTurnState = new ConversationTurnState();
    turn.turnId = 'turn-sub-protocol-01';
    turn.ordinal = 1;
    turn.turnNumber = 1;
    turn.kind = 'agent';
    turn.status = 'ended';
    turn.outcome = 'completed';
    turn.startedAt = isoMinutesAgo(6);
    const startedAt: number = Date.parse(turn.startedAt);
    turn.endedAt = new Date(startedAt + DEMO_COMPLETED_SUBAGENT_DURATION_MS).toISOString();

    const promptItem: TurnItemState = new TurnItemState();
    promptItem.itemId = 'sub-proto-u-01';
    promptItem.type = 'user_message';
    promptItem.status = 'ended';
    promptItem.outcome = 'completed';
    promptItem.createdAt = turn.startedAt;
    promptItem.text = '对照 Desktop 2.7.2 OpenAPI 与 AsyncAPI 样本，逐项核验 28 种 WebSocket 帧、无 subprotocol 握手与二进制流 Cookie 约束。';

    const reasonItem: TurnItemState = new TurnItemState();
    reasonItem.itemId = 'sub-proto-r-01';
    reasonItem.type = 'reasoning';
    reasonItem.status = 'ended';
    reasonItem.outcome = 'completed';
    reasonItem.createdAt = isoSecondsAfter(startedAt, 6);
    reasonItem.text = '比对 desktop-asyncapi.json 与 core_network 模型声明，确认 request_id 必填规则以及 5 个二进制下载/导出端点的 Cookie 鉴权标注无遗漏。';

    const tcSpec: TurnItemState = new TurnItemState();
    tcSpec.itemId = 'sub-proto-tc-01';
    tcSpec.type = 'tool_call';
    tcSpec.status = 'ended';
    tcSpec.outcome = 'completed';
    tcSpec.createdAt = isoSecondsAfter(startedAt, 22);
    tcSpec.toolName = 'Read';
    tcSpec.stage = 'executing';
    tcSpec.inputText = 'DOCS/samples/desktop-asyncapi.json';
    tcSpec.output = '已校验 28 种 WS 帧定义（turns / item.delta / task.output / interaction / agent / context / goal / todo）';

    const tcModel: TurnItemState = new TurnItemState();
    tcModel.itemId = 'sub-proto-tc-02';
    tcModel.type = 'tool_call';
    tcModel.status = 'ended';
    tcModel.outcome = 'completed';
    tcModel.createdAt = isoSecondsAfter(startedAt, 70);
    tcModel.toolName = 'Grep';
    tcModel.stage = 'executing';
    tcModel.inputText = 'commons/core_network/src/main/ets/models/WsProtocolFrames.ets';
    tcModel.output = '28/28 帧类型与 101 条 REST 路径全部对齐，0 缺失字段';

    const ansItem: TurnItemState = new TurnItemState();
    ansItem.itemId = 'sub-proto-a-01';
    ansItem.type = 'assistant_message';
    ansItem.status = 'ended';
    ansItem.outcome = 'completed';
    ansItem.createdAt = turn.endedAt;
    ansItem.text = '已核验全部 28 种 WS 帧与二进制 Cookie 强制约束：公网 WS 握手不携带 subprotocol，除 pong 外上行命令均强制带 request_id，5 个二进制流/导出端点均须经 RcpClient 携带 code-rc-session。';

    turn.items = [promptItem, reasonItem, tcSpec, tcModel, ansItem];
    return [turn];
  }

  return [];
}

export function createDemoPlanReviewDisplay(): PlanReviewDisplay {
  return {
    kind: 'plan_review',
    path: 'DOCS/phase3-ui-plan.md',
    plan: '## Phase 3 原生 UI 定稿计划\n1. `feat_devices`：多电脑在线/504 休眠卡 + 工作区聚合会话抽屉\n2. `feat_chat`：Repeat 120Hz 流式列表 + 底部光感审批条 + `@` 文件补全\n3. `feat_workspace`：文件树预览 + Git Diff Hunk + 远程任务日志流\n4. `feat_settings`：光感材质三档切换 + MCP/Skills/Hooks 管理',
    options: [
      {
        label: '按 4 个模块并行推进（推荐）',
        description: '保持零横向 import，优先验证手机单手与平板三栏体验'
      },
      {
        label: '先单点打磨对话流与审批条',
        description: '聚焦 feat_chat 动效与智感握姿，再展开工作区与设置'
      }
    ],
    review: {
      state: 'pending'
    }
  };
}

export function createDemoApprovalInteraction(
  sessionId: string,
  highRisk: boolean
): InteractionState {
  const inter: InteractionState = new InteractionState();
  inter.interactionId = highRisk ? 'inter-demo-high-risk-01' : 'inter-demo-approval-01';
  inter.sessionId = sessionId;
  inter.agentId = 'main';
  const now: number = Date.now();
  inter.createdAt = new Date(now).toISOString();
  inter.status = 'pending';
  inter.toolCallId = highRisk ? 'item-tc-high-risk' : 'item-tc-approval';
  inter.kind = 'approval';
  inter.approvalRequest = highRisk
    ? {
      toolName: 'Shell',
      action: 'rm -rf ./products/default/build && git reset --hard HEAD~1',
      toolInputDisplayRawJson: '{"risk":"high","reason":"将丢弃未提交改动并重置提交历史"}',
      expiresAt: isoMinutesFromNow(DEMO_INTERACTION_TTL_MINUTES, now)
    }
    : {
      toolName: 'Shell',
      action: 'hvigorw assembleHap --mode module -p product=default --analyze=normal',
      toolInputDisplayRawJson: '{"risk":"normal","cwd":"/Users/demo/Projects/moontide"}',
      expiresAt: isoMinutesFromNow(DEMO_INTERACTION_TTL_MINUTES, now)
    };
  return inter;
}

export function createDemoPlanInteraction(sessionId: string): InteractionState {
  const inter: InteractionState = new InteractionState();
  inter.interactionId = 'inter-demo-plan-01';
  inter.sessionId = sessionId;
  inter.agentId = 'main';
  const now: number = Date.now();
  inter.createdAt = new Date(now).toISOString();
  inter.status = 'pending';
  inter.toolCallId = 'item-tc-plan-review';
  inter.kind = 'approval';
  inter.approvalRequest = {
    toolName: 'ExitPlanMode',
    action: '审阅 Phase 3 原生 UI 实施计划并选择推进策略',
    toolInputDisplayRawJson: '{"kind":"plan_review","path":"DOCS/phase3-ui-plan.md"}',
    expiresAt: isoMinutesFromNow(DEMO_INTERACTION_TTL_MINUTES, now)
  };
  return inter;
}

export function createDemoQuestionInteraction(sessionId: string): InteractionState {
  const q1: QuestionItem = {
    id: 'q-shell-default',
    header: '多形态布局',
    question: '在 Pura X Max 展开内屏（939x664vp）下，右侧工作区默认应定位到哪个标签页？',
    options: [
      { id: 'opt-files', label: '电脑文件树', description: '方便随时浏览与 @ 引用代码文件' },
      { id: 'opt-diff', label: 'Git Diff 审阅', description: '优先查看每轮改动增量' },
      { id: 'opt-terminal', label: '远程终端日志', description: '持续紧盯远端构建输出流' }
    ],
    multiSelect: false,
    allowOther: true,
    otherLabel: '自定义策略'
  };
  const q2: QuestionItem = {
    id: 'q-haptic-events',
    header: '触感反馈',
    question: '以下哪些远程事件需要触发鸿蒙分级物理震动？（可多选）',
    options: [
      { id: 'h-approval', label: '弹出权限审批', description: '中等强度短震提醒' },
      { id: 'h-danger', label: '高危命令拦截', description: '双连强震警示' },
      { id: 'h-done', label: '长任务回复完成', description: '轻触完成反馈' }
    ],
    multiSelect: true,
    allowOther: false
  };

  const inter: InteractionState = new InteractionState();
  inter.interactionId = 'inter-demo-question-01';
  inter.sessionId = sessionId;
  inter.agentId = 'main';
  const now: number = Date.now();
  inter.createdAt = new Date(now).toISOString();
  inter.status = 'pending';
  inter.toolCallId = 'item-tc-question';
  inter.kind = 'question';
  const request: DemoQuestionRequestPayload = {
    questions: [q1, q2],
    expiresAt: isoMinutesFromNow(DEMO_INTERACTION_TTL_MINUTES, now)
  };
  inter.questionRequest = request;
  return inter;
}

export function createDemoTasks(sessionId: string): TaskState[] {
  if (sessionId.startsWith(DEMO_PROJECT_SESSION_PREFIX)) {
    return [];
  }
  const now: number = Date.now();
  const shellTask: TaskState = new TaskState();
  shellTask.taskId = 'task-hvigor-build-01';
  shellTask.sessionId = sessionId;
  shellTask.agentId = 'main';
  shellTask.kind = 'shell';
  shellTask.status = 'running';
  shellTask.detached = false;
  shellTask.description = 'hvigorw assembleHap 多模块构建验证';
  shellTask.command = 'hvigorw assembleHap --mode module -p product=default';
  shellTask.startedAt = isoMinutesAgo(3, now);
  const shellStartedAt: number = Date.parse(shellTask.startedAt);
  shellTask.outputText =
    `[${isoSecondsAfter(shellStartedAt, 0).slice(11, 19)}] > hvigor Finished :core_design:default@CompileArkTS (1.2s)\n` +
    `[${isoSecondsAfter(shellStartedAt, 2).slice(11, 19)}] > hvigor Finished :core_network:default@CompileArkTS (1.8s)\n` +
    `[${isoSecondsAfter(shellStartedAt, 4).slice(11, 19)}] > hvigor Finished :core_storage:default@CompileArkTS (0.7s)\n` +
    `[${isoSecondsAfter(shellStartedAt, 7).slice(11, 19)}] > hvigor Compiling :default@CompileArkTS ...\n`;
  shellTask.outputOffset = shellTask.outputText.length;

  const subTask: TaskState = new TaskState();
  subTask.taskId = 'task-subagent-audit-02';
  subTask.sessionId = sessionId;
  subTask.agentId = 'main';
  subTask.kind = 'subagent';
  subTask.status = 'running';
  subTask.phase = 'working';
  subTask.description = 'ArkTS Linter 静态规则扫描（0 any / 0 横向依赖）';
  subTask.childAgentId = 'agent-linter-sub-01';
  subTask.startedAt = isoMinutesAgo(2, now);
  subTask.model = 'deepseek-v4.1-flash';
  subTask.thinking = 'low';
  subTask.outputText = '[subagent] Scanning 8 modules for circular imports and strict ArkTS rules...\n';
  subTask.outputOffset = subTask.outputText.length;

  const subDone: TaskState = new TaskState();
  subDone.taskId = 'task-subagent-protocol-03';
  subDone.sessionId = sessionId;
  subDone.agentId = 'main';
  subDone.kind = 'subagent';
  subDone.status = 'ended';
  subDone.outcome = 'completed';
  subDone.phase = 'suspended';
  subDone.description = 'Desktop 2.7.2 WS 帧与 Cookie 约束核验';
  subDone.childAgentId = 'agent-protocol-sub-02';
  subDone.startedAt = isoMinutesAgo(6, now);
  subDone.endedAt = new Date(Date.parse(subDone.startedAt) + DEMO_COMPLETED_SUBAGENT_DURATION_MS).toISOString();
  subDone.model = 'magpie/auto/gemini-4-neon';
  subDone.thinking = 'high';
  subDone.resultSummary = '已核验全部 28 种 WS 帧与二进制 Cookie 强制约束';
  subDone.outputText = '[subagent] Verified 28 AsyncAPI frames and 101 OpenAPI paths.\n';
  subDone.outputOffset = subDone.outputText.length;

  return [shellTask, subTask, subDone];
}

export function createDemoFileTree(): FsEntry[] {
  return [
    {
      path: 'commons',
      name: 'commons',
      kind: 'directory',
      isDirectory: true,
      modifiedAt: isoMinutesAgo(5),
      childCount: 3
    },
    {
      path: 'commons/core_design/src/main/ets/material/MaterialGate.ets',
      name: 'MaterialGate.ets',
      kind: 'file',
      size: 6028,
      modifiedAt: isoMinutesAgo(6),
      etag: 'etag-material-gate-01',
      mime: 'text/plain',
      languageId: 'typescript',
      isBinary: false,
      gitStatus: 'added'
    },
    {
      path: 'commons/core_design/src/main/ets/tokens/DesignTokens.ets',
      name: 'DesignTokens.ets',
      kind: 'file',
      size: 2603,
      modifiedAt: isoMinutesAgo(7),
      etag: 'etag-design-tokens-01',
      mime: 'text/plain',
      languageId: 'typescript',
      isBinary: false,
      gitStatus: 'added'
    },
    {
      path: 'commons/core_network/src/main/ets/store/WorkspaceFocusStore.ets',
      name: 'WorkspaceFocusStore.ets',
      kind: 'file',
      size: 5727,
      modifiedAt: isoMinutesAgo(5),
      etag: 'etag-focus-store-01',
      mime: 'text/plain',
      languageId: 'typescript',
      isBinary: false,
      gitStatus: 'added'
    },
    {
      path: 'products',
      name: 'products',
      kind: 'directory',
      isDirectory: true,
      modifiedAt: isoMinutesAgo(4),
      childCount: 1
    },
    {
      path: 'products/default/src/main/ets/shells/AdaptiveRootShell.ets',
      name: 'AdaptiveRootShell.ets',
      kind: 'file',
      size: 3820,
      modifiedAt: isoMinutesAgo(4),
      etag: 'etag-root-shell-01',
      mime: 'text/plain',
      languageId: 'typescript',
      isBinary: false,
      gitStatus: 'modified'
    },
    {
      path: 'features',
      name: 'features',
      kind: 'directory',
      isDirectory: true,
      modifiedAt: isoMinutesAgo(4),
      childCount: 1
    },
    {
      path: 'features/feat_workspace/src/main/resources/base/profile/route_map.json',
      name: 'route_map.json',
      kind: 'file',
      size: 326,
      modifiedAt: isoMinutesAgo(8),
      etag: 'etag-route-map-01',
      mime: 'application/json',
      languageId: 'json',
      isBinary: false,
      gitStatus: 'clean'
    },
    {
      path: 'DOCS',
      name: 'DOCS',
      kind: 'directory',
      isDirectory: true,
      modifiedAt: isoHoursAgo(2.25),
      childCount: 3
    },
    {
      path: DEMO_MATERIAL_REPORT_PATH,
      name: 'material-verification.md',
      kind: 'file',
      modifiedAt: isoMinutesAgo(12),
      mime: 'text/markdown',
      languageId: 'markdown',
      isBinary: false
    },
    {
      path: 'DOCS/PROTOCOL.md',
      name: 'PROTOCOL.md',
      kind: 'file',
      size: 48947,
      modifiedAt: isoHoursAgo(2.25),
      etag: 'etag-protocol-01',
      mime: 'text/markdown',
      languageId: 'markdown',
      isBinary: false,
      gitStatus: 'clean'
    },
    {
      path: 'DOCS/harmonyos7-spec-summary.pdf',
      name: 'harmonyos7-spec-summary.pdf',
      kind: 'file',
      size: 184320,
      modifiedAt: isoHoursAgo(25),
      etag: 'etag-spec-pdf-01',
      mime: 'application/pdf',
      languageId: 'pdf',
      isBinary: false,
      gitStatus: 'clean'
    },
    {
      path: 'assets',
      name: 'assets',
      kind: 'directory',
      isDirectory: true,
      modifiedAt: isoMinutesAgo(35),
      childCount: 3
    },
    {
      path: 'assets/demo-browser-preview.html',
      name: 'demo-browser-preview.html',
      kind: 'file',
      size: 1240,
      modifiedAt: isoMinutesAgo(45),
      etag: 'etag-preview-html-01',
      mime: 'text/html',
      languageId: 'html',
      isBinary: false,
      gitStatus: 'untracked'
    },
    {
      path: 'assets/benchmark-120hz-metrics.csv',
      name: 'benchmark-120hz-metrics.csv',
      kind: 'file',
      size: 642,
      modifiedAt: isoMinutesAgo(40),
      etag: 'etag-metrics-csv-01',
      mime: 'text/csv',
      languageId: 'csv',
      isBinary: false,
      gitStatus: 'added'
    },
    {
      path: 'assets/kimi-harmony-preview.png',
      name: 'kimi-harmony-preview.png',
      kind: 'file',
      size: 52480,
      modifiedAt: isoMinutesAgo(35),
      etag: 'etag-preview-png-01',
      mime: 'image/png',
      languageId: 'image',
      isBinary: true,
      gitStatus: 'clean'
    }
  ];
}

export function createDemoFileContentMap(): Map<string, string> {
  const map: Map<string, string> = new Map<string, string>();
  map.set(DEMO_MATERIAL_REPORT_PATH, DEMO_MATERIAL_REPORT);
  map.set(
    'commons/core_design/src/main/ets/material/MaterialGate.ets',
    '// Dual-track HarmonyOS 7 material gate\n' +
    'import { uiMaterial } from "@kit.ArkUI";\n' +
    'export function resolveSurface(tier: string): uiMaterial.Material {\n' +
    '  if (tier === "NONE") {\n' +
    '    return uiMaterial.Material.empty;\n' +
    '  }\n' +
    '  return new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.THIN, applyShadow: true });\n' +
    '}\n'
  );
  map.set(
    'commons/core_design/src/main/ets/tokens/DesignTokens.ets',
    'export const LIGHT_PALETTE = {\n' +
    '  canvasBg: "#F2F3F7",\n' +
    '  surfaceCard: "#FFFFFF",\n' +
    '  primaryBrand: "#141518",\n' +
    '  accentBlue: "#2B6EF2",\n' +
    '  warningAmber: "#D96B08"\n' +
    '};\n'
  );
  map.set(
    'commons/core_network/src/main/ets/store/WorkspaceFocusStore.ets',
    '@ObservedV2\nexport class WorkspaceFocusStore {\n' +
    '  @Trace activeDeviceId: string = "demo-macbook-pro-m4";\n' +
    '  @Trace activeWorkspaceTab: WorkspaceTabKey = "files";\n' +
    '  @Trace geometryTransitionId: string = "";\n' +
    '  @Trace agentCollapsePolicy: AgentCollapsePolicy = "auto";\n' +
    '}\n'
  );
  map.set(
    'products/default/src/main/ets/shells/AdaptiveRootShell.ets',
    '// Routes OuterMiniShell (326x326) / PhoneSingleShell / SplitBenchShell (>=840vp)\n' +
    'if (this.bp.shellFormFactor === "outer_mini") {\n' +
    '  OuterMiniShell()\n' +
    '} else if (this.bp.isWideSplitLayout) {\n' +
    '  SplitBenchShell()\n' +
    '} else {\n' +
    '  PhoneSingleShell()\n' +
    '}\n'
  );
  map.set(
    'features/feat_workspace/src/main/resources/base/profile/route_map.json',
    '{\n' +
    '  "routerMap": [\n' +
    '    {\n' +
    '      "name": "feat_workspace/file_preview",\n' +
    '      "pageSourceFile": "src/main/ets/pages/FilePreviewRoutePage.ets",\n' +
    '      "buildFunction": "filePreviewRouteBuilder"\n' +
    '    }\n' +
    '  ]\n' +
    '}\n'
  );
  map.set(
    'DOCS/PROTOCOL.md',
    '# Kimi Code Remote Protocol (Desktop 2.7.2)\n\n' +
    '## 核心约定\n' +
    '- 101 条 REST 路径 / 28 种 WebSocket 帧\n' +
    '- 三层路由：中转层 + 单机透传层 + SSH 主机代理层\n' +
    '- 二进制文件预览必须携带 `Cookie: code-rc-session`\n'
  );
  map.set(
    'DOCS/harmonyos7-spec-summary.pdf',
    'PDF-1.7 文档摘要（共 12 页 · HarmonyOS 7.0 API 26 适配指南）\n' +
    '第 1 页：HdsNavigation 滚动渐变模糊与 HdsTabs 悬浮胶囊智感握姿规范\n' +
    '第 4 页：uiMaterial.ImmersiveMaterial 与关闭态 uiMaterial.Material.empty 铁律\n' +
    '第 8 页：Pura X 外屏 326x326 与 Pura X Max 内屏 939x664 布局避让建议\n' +
    '第 11 页：Repeat 120Hz 流式列表与 geometryTransition 一镜到底性能基线'
  );
  map.set(
    'assets/demo-browser-preview.html',
    '<!doctype html>\n<html lang="zh-CN">\n<head><title>Kimi Harmony Preview</title></head>\n<body>\n' +
    '  <main class="card">\n' +
    '    <h1>Kimi Code 远程审批面板预览</h1>\n' +
    '    <button data-testid="approve-cmd">批准执行</button>\n' +
    '  </main>\n' +
    '</body>\n</html>'
  );
  map.set(
    'assets/benchmark-120hz-metrics.csv',
    '设备形态,分辨率(vp),列表帧率(fps),丢帧率,材质档位\n' +
    '直板旗舰,390x844,120.0,0.0%,EXQUISITE\n' +
    'Pura X 外屏,326x326,119.8,0.1%,GENTLE\n' +
    'Pura X Max 展开,939x664,120.0,0.0%,EXQUISITE\n' +
    'MatePad Pro 三栏,1280x800,120.0,0.0%,EXQUISITE'
  );
  map.set(
    'assets/kimi-harmony-preview.png',
    'PNG Image · 1080x2340 · RGBA · HarmonyOS 7 原生沉浸审批与多形态工作台预览图'
  );
  return map;
}

export function createDemoGitStatus(): GitStatusResponse {
  const entries: Record<string, GitFileStatus> = {
    'commons/core_design/src/main/ets/tokens/DesignTokens.ets': 'modified',
    'commons/core_design/src/main/ets/material/MaterialGate.ets': 'modified',
    'commons/core_network/src/main/ets/store/WorkspaceFocusStore.ets': 'modified',
    'products/default/src/main/ets/shells/PhoneSingleShell.ets': 'modified',
    'features/feat_chat/src/main/ets/components/composer/ComposerCapsule.ets': 'modified',
    'features/feat_workspace/src/main/ets/components/SideChatBtwModal.ets': 'added'
  };
  return {
    branch: 'main',
    ahead: 2,
    behind: 0,
    entries: entries,
    additions: 618,
    deletions: 142,
    pullRequest: {
      number: 42,
      state: 'open',
      url: 'https://git.example.com/kimi/kimi-code-harmony/pulls/42'
    }
  };
}

export function createDemoUnifiedDiff(path: string): string {
  if (path.endsWith('AdaptiveRootShell.ets')) {
    return `diff --git a/${path} b/${path}\n` +
      `--- a/${path}\n` +
      `+++ b/${path}\n` +
      `@@ -22,9 +22,12 @@\n` +
      `     Stack({\n` +
      `-      alignContent: Alignment.BottomEnd\n` +
      `+      alignContent: this.bp.isSquareOuterScreen ? Alignment.TopEnd : Alignment.BottomEnd\n` +
      `     }) {\n` +
      `       if (this.bp.shellFormFactor === 'outer_mini') {\n` +
      `         OuterMiniShell()\n` +
      `       } else if (this.bp.isWideSplitLayout) {\n` +
      `         SplitBenchShell()\n` +
      `+      } else {\n` +
      `+        PhoneSingleShell()\n` +
      `       }\n` +
      `@@ -35,6 +38,9 @@\n` +
      `       if (this.focus.debugOverlayVisible) {\n` +
      `-        DebugScenarioOverlay()\n` +
      `+        DebugScenarioOverlay({ isOuterMini: this.bp.isSquareOuterScreen })\n` +
      `       }\n` +
      `     }\n`;
  }
  if (path.endsWith('WorkspaceFocusStore.ets')) {
    return `diff --git a/${path} b/${path}\n` +
      `--- a/${path}\n` +
      `+++ b/${path}\n` +
      `@@ -29,6 +29,11 @@\n` +
      `   @Trace activeAgentId: string = 'main';\n` +
      `   @Trace openedFilePath: string = 'commons/core_design/src/main/ets/material/MaterialGate.ets';\n` +
      `+  @Trace geometryTransitionId: string = 'kimi_file_commons/core_design/src/main/ets/material/MaterialGate.ets';\n` +
      `+  @Trace pendingBrowserAnnotationPrompt: string = '';\n` +
      `+  @Trace agentCollapsePolicy: AgentCollapsePolicy = 'auto';\n` +
      `   @Trace activeWorkspaceTab: WorkspaceTabKey = 'files';\n`;
  }
  return `diff --git a/${path} b/${path}\n` +
    `--- a/${path}\n` +
    `+++ b/${path}\n` +
    `@@ -12,6 +12,11 @@\n` +
    ` export class MaterialGate {\n` +
    `-  static resolveImmersiveMaterial(tier: MaterialTier) {\n` +
    `-    return undefined;\n` +
    `+  static resolveImmersiveMaterial(tier: MaterialTier): uiMaterial.Material | undefined {\n` +
    `+    if (!MaterialGate.isUiImmersiveMaterialSupported()) {\n` +
    `+      return undefined;\n` +
    `+    }\n` +
    `+    return tier === MaterialTier.NONE ? uiMaterial.Material.empty : new uiMaterial.ImmersiveMaterial();\n` +
    `   }\n` +
    ` }\n` +
    `@@ -95,5 +100,8 @@\n` +
    `   static resolveHdsMaterialParams(tier: MaterialTier): SystemMaterialParams | undefined {\n` +
    `-    return undefined;\n` +
    `+    if (tier === MaterialTier.NONE) {\n` +
    `+      return { materialType: hdsMaterial.MaterialType.NONE, materialLevel: hdsMaterial.MaterialLevel.SMOOTH };\n` +
    `+    }\n` +
    `+    return { materialType: hdsMaterial.MaterialType.ADAPTIVE, materialLevel: hdsMaterial.MaterialLevel.EXQUISITE };\n` +
    `   }\n`;
}

export function createDemoTurnFileBeforeContent(path: string): string {
  if (path.endsWith('MaterialGate.ets')) {
    return '// Legacy single-track HarmonyOS material gate\n' +
      'import { uiMaterial } from "@kit.ArkUI";\n' +
      'export function resolveSurface(tier: string): uiMaterial.Material | undefined {\n' +
      '  if (tier === "NONE") {\n' +
      '    return uiMaterial.Material.empty;\n' +
      '  }\n' +
      '  return undefined;\n' +
      '}\n';
  }
  if (path.endsWith('PhoneSingleShell.ets')) {
    return '// Phone shell with a persistent bottom tab bar\n' +
      'export const demoReady: boolean = false;\n';
  }
  return `// Previous demo content for ${path}\nexport const demoReady: boolean = false;\n`;
}

export function createDemoTurnFileChanges(): TurnFileHistoryChange[] {
  return [
    {
      path: 'commons/core_design/src/main/ets/material/MaterialGate.ets',
      status: 'modified',
      additions: 3,
      deletions: 3
    },
    {
      path: 'products/default/src/main/ets/shells/PhoneSingleShell.ets',
      status: 'modified',
      additions: 2,
      deletions: 2
    },
    {
      path: 'features/feat_workspace/src/main/ets/components/SideChatBtwModal.ets',
      status: 'added',
      additions: 2,
      deletions: 0
    }
  ];
}

function demoModel(provider: string, model: string, displayName: string, maxContextSize: number,
  supportEfforts: string[], defaultEffort: string, capabilities: string[] = ['thinking', 'tools']): ModelAliasItem {
  return {
    provider: provider,
    model: model,
    displayName: displayName,
    maxContextSize: maxContextSize,
    capabilities: capabilities,
    supportEfforts: supportEfforts,
    defaultEffort: defaultEffort
  };
}

export function createDemoModels(): ModelAliasItem[] {
  return [
    demoModel('kimi', 'kimi-k3.1-pro', 'Kimi K3.1 Pro', 256000, ['low', 'high', 'max'], 'high',
      ['always_thinking', 'thinking', 'vision', 'tools']),
    demoModel('kimi', 'kimi-k2.5-code', 'Kimi K2.5 Code', 128000, ['off', 'low', 'high'], 'low'),
    demoModel('kimi', 'kimi-k2-thinking', 'Kimi K2 Thinking', 256000, [], 'on', ['always_thinking', 'tools']),
    demoModel('kimi', 'kimi-k2-turbo-preview', 'Kimi K2 Turbo Preview', 256000, [], 'off', ['tools']),
    demoModel('kimi', 'moonshot-v1-32k', 'Moonshot V1 32K', 32000, [], 'off', ['tools']),
    demoModel('deepseek', 'deepseek-v4.1-flash', 'DeepSeek V4.1 Flash', 128000, ['off', 'low', 'high'], 'low'),
    demoModel('deepseek', 'deepseek-v3.2', 'DeepSeek V3.2', 128000, [], 'off'),
    demoModel('deepseek', 'deepseek-reasoner', 'DeepSeek Reasoner', 128000, [], 'on', ['always_thinking', 'tools']),
    demoModel('deepseek', 'deepseek-chat', 'DeepSeek Chat', 128000, [], 'off', ['tools']),
    demoModel('openai', 'gpt-5.2', 'GPT-5.2', 400000, ['off', 'low', 'medium', 'high', 'xhigh'], 'medium'),
    demoModel('openai', 'gpt-5.2-codex', 'GPT-5.2 Codex', 400000, ['low', 'medium', 'high', 'xhigh'], 'high'),
    demoModel('openai', 'gpt-5-mini', 'GPT-5 Mini', 400000, ['low', 'medium', 'high'], 'medium'),
    demoModel('openai', 'gpt-5-nano', 'GPT-5 Nano', 400000, ['low', 'medium', 'high'], 'low'),
    demoModel('openai', 'gpt-4.1', 'GPT-4.1', 1047576, [], 'off', ['vision', 'tools']),
    demoModel('anthropic', 'claude-opus-4-6', 'Claude Opus 4.6', 200000,
      ['off', 'low', 'medium', 'high', 'max'], 'high', ['thinking', 'vision', 'tools']),
    demoModel('anthropic', 'claude-sonnet-4-6', 'Claude Sonnet 4.6', 200000,
      ['off', 'low', 'medium', 'high'], 'medium', ['thinking', 'vision', 'tools']),
    demoModel('anthropic', 'claude-haiku-4-5', 'Claude Haiku 4.5', 200000, [], 'off', ['thinking', 'vision', 'tools']),
    demoModel('anthropic', 'claude-sonnet-4-5', 'Claude Sonnet 4.5', 200000, [], 'on', ['thinking', 'vision', 'tools']),
    demoModel('google', 'gemini-3-pro-preview', 'Gemini 3 Pro Preview', 1048576,
      ['low', 'high'], 'high', ['always_thinking', 'vision', 'tools']),
    demoModel('google', 'gemini-3-flash-preview', 'Gemini 3 Flash Preview', 1048576,
      ['low', 'medium', 'high'], 'medium', ['thinking', 'vision', 'tools']),
    demoModel('google', 'gemini-2.5-pro', 'Gemini 2.5 Pro', 1048576,
      ['low', 'high'], 'high', ['always_thinking', 'vision', 'tools']),
    demoModel('google', 'gemini-2.5-flash', 'Gemini 2.5 Flash', 1048576,
      ['off', 'low', 'high'], 'off', ['thinking', 'vision', 'tools']),
    demoModel('qwen', 'qwen3-max', 'Qwen3 Max', 262144, ['off', 'high', 'max'], 'high'),
    demoModel('qwen', 'qwen3-coder-plus', 'Qwen3 Coder Plus', 262144, [], 'off', ['tools']),
    demoModel('qwen', 'qwen3-coder-flash', 'Qwen3 Coder Flash', 262144, [], 'off', ['tools']),
    demoModel('qwen', 'qwen3-vl-plus', 'Qwen3 VL Plus', 262144, [], 'off', ['vision', 'tools']),
    demoModel('qwen', 'qwen-plus', 'Qwen Plus', 131072, ['off', 'low', 'medium'], 'off')
  ];
}

export function createDemoModelSwitchConfirmConfig(): ModelSwitchConfirmConfig {
  return {
    enable: true,
    rules: [
      {
        from: 'kimi-k3.1-pro',
        to: ['kimi-k2.5-code', 'deepseek-v4.1-flash'],
        sessionType: 'default',
        hint: {
          en: 'Switching across model generations may alter reasoning format.',
          zh: '跨代切换模型可能影响上下文推理格式，建议新建或压缩会话后再继续。'
        }
      },
      {
        from: 'kimi-k2.5-code',
        to: ['kimi-k3.1-pro'],
        sessionType: 'default',
        hint: {
          en: 'Upgrading to K3.1 Pro enables mandatory thinking mode.',
          zh: '升级至 Kimi K3.1 Pro 将强制开启思考模式，可选择新建、压缩或直接继续。'
        }
      }
    ]
  };
}

export function createDemoProviders(): ProviderItem[] {
  return createDemoCatalogProviders().map((provider: CatalogProviderItem): ProviderItem => {
    return {
      id: provider.id,
      type: provider.wireType,
      baseUrl: provider.baseUrl,
      defaultModel: provider.models[0].model,
      hasApiKey: true,
      status: 'connected',
      models: provider.models.map((item: ProviderModelSpec): string => item.model)
    };
  });
}

function demoCatalogProvider(id: string, name: string, wireType: ProviderWireType, baseUrl: string,
  envKey: string, models: ModelAliasItem[]): CatalogProviderItem {
  return {
    id: id,
    name: name,
    wireType: wireType,
    baseUrl: baseUrl,
    guessed: false,
    needsBaseUrl: false,
    rejected: false,
    rejectReason: '',
    envKey: envKey,
    models: models.filter((item: ModelAliasItem): boolean => item.provider === id)
      .map((item: ModelAliasItem): ProviderModelSpec => {
        return {
          model: item.model,
          maxContextSize: item.maxContextSize,
          displayName: item.displayName,
          capabilities: item.capabilities,
          supportEfforts: item.supportEfforts,
          defaultEffort: item.defaultEffort
        };
      })
  };
}

export function createDemoCatalogProviders(): CatalogProviderItem[] {
  const models: ModelAliasItem[] = createDemoModels();
  return [
    demoCatalogProvider('kimi', 'Kimi Coding Platform', 'kimi', 'https://api.kimi.com/coding', 'KIMI_API_KEY', models),
    demoCatalogProvider('deepseek', 'DeepSeek', 'openai', 'https://api.deepseek.com', 'DEEPSEEK_API_KEY', models),
    demoCatalogProvider('openai', 'OpenAI', 'openai_responses', 'https://api.openai.com/v1', 'OPENAI_API_KEY', models),
    demoCatalogProvider('anthropic', 'Anthropic', 'anthropic', 'https://api.anthropic.com', 'ANTHROPIC_API_KEY', models),
    demoCatalogProvider('google', 'Google Gemini', 'google-genai', 'https://generativelanguage.googleapis.com',
      'GEMINI_API_KEY', models),
    demoCatalogProvider('qwen', '阿里云百炼', 'openai', 'https://dashscope.aliyuncs.com/compatible-mode/v1',
      'DASHSCOPE_API_KEY', models)
  ];
}

export function createDemoGlobalConfig(): GlobalConfigSnapshot {
  const providers: Record<string, ConfigProviderEntry> = {};
  createDemoProviders().forEach((provider: ProviderItem): void => {
    const entry: ConfigProviderEntry = {
      type: provider.type,
      baseUrl: provider.baseUrl,
      defaultModel: provider.defaultModel,
      hasApiKey: provider.hasApiKey
    };
    providers[provider.id] = entry;
  });
  const secondaryModels: Record<string, string> = {
    'kimi-k3.1-pro': 'Kimi K3.1 Pro',
    'deepseek-v4.1-flash': 'DeepSeek V4.1 Flash',
    'gpt-5.2': 'GPT-5.2',
    'claude-sonnet-4-6': 'Claude Sonnet 4.6',
    'gemini-3-flash-preview': 'Gemini 3 Flash Preview',
    'qwen3-coder-plus': 'Qwen3 Coder Plus'
  };
  const experimental: Record<string, boolean> = {
    'btw': true,
    'tower': true,
    'notify_user': true,
    'prompt_prediction': true,
    'tool_select': false
  };
  return {
    providers: providers,
    defaultProvider: 'kimi',
    defaultModel: 'kimi-k3.1-pro',
    thinking: { enabled: true, effort: 'high' },
    planMode: false,
    yolo: false,
    defaultPermissionMode: 'manual',
    defaultPlanMode: false,
    autoSessionTitle: true,
    hooks: [
      {
        event: 'PreToolUse',
        matcher: 'Shell',
        command: 'echo "audit shell command"',
        enabled: true
      }
    ],
    mergeAllAvailableSkills: true,
    extraSkillDirs: ['~/.kimi-code/skills'],
    experimental: experimental,
    experimentalNotifyUser: true,
    experimentalPromptPrediction: true,
    experimentalTower: true,
    experimentalToolSelect: false,
    thinkingEnabled: true,
    thinkingEffort: 'high',
    secondaryModel: { defaultModel: 'kimi-k3.1-pro', models: secondaryModels },
    secondaryDefaultModel: 'kimi-k3.1-pro',
    secondaryModelsRawJson: JSON.stringify(secondaryModels),
    telemetry: false,
    disableFeedbackSurvey: false
  };
}

export function createDemoSkills(): SkillItem[] {
  return [
    {
      name: 'verification-before-completion',
      description: '交付前基于真实构建与命令证据核验完成状态',
      path: '~/.kimi-code/skills/verification-before-completion/SKILL.md',
      source: 'user'
    },
    {
      name: 'requesting-code-review',
      description: '针对实质性改动执行独立审查并追踪修复',
      path: '~/.kimi-code/skills/requesting-code-review/SKILL.md',
      source: 'user'
    }
  ];
}

export function createDemoMcpServers(): McpServerEntry[] {
  return [
    {
      name: 'chrome-devtools',
      config: {
        transport: 'stdio',
        command: 'npx',
        args: ['-y', 'chrome-devtools-mcp'],
        enabled: true
      },
      source: 'global',
      origin: 'global',
      mutable: true
    }
  ];
}
