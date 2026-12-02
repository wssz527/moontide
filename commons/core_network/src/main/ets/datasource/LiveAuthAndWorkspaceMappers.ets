import {
  ConnectionHealthState,
  GitFileStatus,
  ProtocolTier
} from '../models/ProtocolEnvelope';
import {
  BuiltinCapabilityInstallProgress,
  BuiltinCapabilityItem,
  BuiltinCapabilityState,
  BuiltinCapabilityStep,
  BuiltinCapabilityStepState,
  DeviceOnlineStatus,
  DevicePlatform,
  EngineFeatureState,
  EngineFeatureStatus,
  ExtraUsageWallet,
  ManagedAuthStatus,
  ManagedProviderAuth,
  OAuthFlowStatus,
  OAuthLoginCancelResult,
  OAuthLoginFlow,
  OAuthLogoutResult,
  OAuthPhoneInfo,
  OAuthQuotaData,
  OAuthUsageResult,
  OAuthUserInfo,
  OAuthUserInfoResult,
  RcDevice,
  RelayUserProfile,
  RemoteControlTunnelStatus,
  RemoteTunnelConflict,
  RemoteTunnelState,
  ServerAuthSnapshot,
  ServerCapabilities,
  ServerMeta,
  parseProtocolMajorVersion,
  UsageWindowMetric,
  UsageWindows
} from '../models/AuthAndDeviceModels';
import {
  BatchSessionActionResult,
  BatchSessionItemResult,
  GlobalSearchHit,
  GlobalSearchIncompleteReason,
  GlobalSearchIndexState,
  GlobalSearchResponse,
  GlobalSearchRole,
  LocalSshConfigResponse,
  PendingInteractionKind,
  SearchIndexLifecycle,
  SessionActivity,
  SessionEnvironmentBinding,
  SessionEnvironmentInfo,
  SessionEnvironmentStatus,
  SessionEnvironmentType,
  SessionGitSummary,
  SessionListResponse,
  SessionPullRequestState,
  SessionPullRequestSummary,
  SessionSummary,
  SessionWarning,
  SessionWarningSeverity,
  SessionWorkspaceGroup,
  SshConfigAlias,
  SshHostItem,
  SshHostStatus,
  SshHostTestResult,
  UnavailableHostEntry,
  WorkspaceItem,
  WorkspaceKind
} from '../models/WorkspaceAndSessionModels';
import {
  FileDiffResponse,
  FsEntry,
  FsEntryKind,
  FsGrepFileResult,
  FsGrepLineMatch,
  FsGrepResponse,
  FsListResponse,
  FsReadResponse,
  FsSearchHit,
  FsSearchResponse,
  GitPullRequestInfo,
  GitPullRequestState,
  GitStatusResponse,
  HostBrowseEntry,
  HostBrowseResult,
  HostHomeResult,
  TurnFileChangeStatus,
  TurnFileHistoryChange,
  TurnFileHistoryChangesResponse,
  TurnFileHistoryContent,
  UploadedFileMeta
} from '../models/WorkspacePanelModels';
import {
  asJsonList,
  unwrapList,
  asJsonMap,
  getBoolean,
  getBooleanRecord,
  getList,
  getMap,
  getNumber,
  getNumberArray,
  getOptionalBoolean,
  getOptionalNumber,
  getOptionalString,
  getRawJsonString,
  getString,
  getStringArray,
  hasKey,
  JsonList,
  JsonMap,
  JsonRaw
} from '../transport/JsonCodec';

function toDevicePlatform(raw: string): DevicePlatform {
  if (raw === 'darwin' || raw === 'win32' || raw === 'linux') {
    return raw;
  }
  return 'unknown';
}

function toDeviceStatus(raw: string): DeviceOnlineStatus {
  if (raw === 'online' || raw === 'deactivated') {
    return raw;
  }
  return 'offline';
}

function toManagedAuthStatus(raw: string): ManagedAuthStatus {
  if (raw === 'authenticated' || raw === 'expired' || raw === 'revoked') {
    return raw;
  }
  return 'unauthenticated';
}

function toOAuthFlowStatus(raw: string): OAuthFlowStatus {
  if (raw === 'authenticated' || raw === 'denied' || raw === 'expired' || raw === 'cancelled') {
    return raw;
  }
  return 'pending';
}

function toRemoteTunnelState(raw: string): RemoteTunnelState {
  if (raw === 'starting' || raw === 'on' || raw === 'stopping') {
    return raw;
  }
  return 'off';
}

function toEngineFeatureState(raw: string): EngineFeatureState {
  if (raw === 'Pending' || raw === 'Activating' || raw === 'Active' || raw === 'Unloading' || raw === 'Failed') {
    return raw;
  }
  return 'Pending';
}

function toCapabilityState(raw: string): BuiltinCapabilityState {
  if (raw === 'partial' || raw === 'ready' || raw === 'unsupported') {
    return raw;
  }
  return 'not_installed';
}

function toCapabilityStepState(raw: string): BuiltinCapabilityStepState {
  if (raw === 'ok' || raw === 'failed') {
    return raw;
  }
  return 'missing';
}

export function toGitFileStatus(raw: string): GitFileStatus {
  if (
    raw === 'clean' ||
    raw === 'modified' ||
    raw === 'added' ||
    raw === 'deleted' ||
    raw === 'renamed' ||
    raw === 'untracked' ||
    raw === 'ignored' ||
    raw === 'conflicted'
  ) {
    return raw;
  }
  return 'modified';
}

function toSessionActivity(raw: string): SessionActivity {
  if (raw === 'turn' || raw === 'background') {
    return raw;
  }
  return 'idle';
}

function toPendingInteraction(raw: string): PendingInteractionKind {
  if (raw === 'approval' || raw === 'question') {
    return raw;
  }
  return 'none';
}

function toSessionPrState(raw: string): SessionPullRequestState {
  if (raw === 'closed' || raw === 'merged' || raw === 'draft') {
    return raw;
  }
  return 'open';
}

function toGitPrState(raw: string): GitPullRequestState {
  if (raw === 'merged' || raw === 'closed' || raw === 'draft') {
    return raw;
  }
  return 'open';
}

function toSshHostStatus(raw: string): SshHostStatus {
  if (raw === 'connecting' || raw === 'ready' || raw === 'disconnected') {
    return raw;
  }
  return 'pending';
}

function toFsEntryKind(raw: string): FsEntryKind {
  if (raw === 'directory' || raw === 'symlink') {
    return raw;
  }
  return 'file';
}

export function decodeRelayUserProfile(raw: JsonRaw): RelayUserProfile {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    userId: getString(m, 'user_id') || getString(m, 'userId'),
    nickname: getString(m, 'nickname', 'Kimi 开发者'),
    avatar: getString(m, 'avatar'),
    level: getNumber(m, 'level', 0),
    userLevelName: getString(m, 'user_level_name') || getString(m, 'userLevelName')
  };
}

export function decodeRcDevice(raw: JsonRaw): RcDevice {
  const m: JsonMap | undefined = asJsonMap(raw);
  const device: RcDevice = new RcDevice();
  device.deviceId = getString(m, 'device_id') || getString(m, 'deviceId');
  device.alias = getString(m, 'alias') || getString(m, 'name') || device.deviceId;
  device.clientVersion = getString(m, 'client_version') || getString(m, 'clientVersion');
  device.platform = toDevicePlatform(getString(m, 'platform'));
  device.status = toDeviceStatus(getString(m, 'status'));
  device.localBaseUrl = getString(m, 'local_base_url') || getString(m, 'localBaseUrl');
  device.createdAt = getString(m, 'created_at') || getString(m, 'createdAt');
  device.updatedAt = getString(m, 'updated_at') || getString(m, 'updatedAt');
  device.lastRemoteAccessAt = getString(m, 'last_remote_access_at') || getString(m, 'lastRemoteAccessAt');
  device.connectionHealth = device.status === 'online'
    ? ConnectionHealthState.ONLINE
    : (device.status === 'offline' ? ConnectionHealthState.HOST_SLEEPING : ConnectionHealthState.DISCONNECTED);
  device.isDemoDevice = false;
  return device;
}

export function decodeServerAuthSnapshot(raw: JsonRaw): ServerAuthSnapshot {
  const m: JsonMap | undefined = asJsonMap(raw);
  const managedMap: JsonMap | undefined = getMap(m, 'managed_provider');
  let managed: ManagedProviderAuth | undefined = undefined;
  if (managedMap !== undefined) {
    managed = {
      name: getString(managedMap, 'name'),
      status: toManagedAuthStatus(getString(managedMap, 'status'))
    };
  }
  return {
    modelsReady: getBoolean(m, 'models_ready', false),
    providersCount: getNumber(m, 'providers_count', 0),
    managedProvider: managed
  };
}

export function decodeOAuthLoginFlow(raw: JsonRaw): OAuthLoginFlow | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return undefined;
  }
  return {
    flowId: getString(m, 'flow_id') || getString(m, 'flowId'),
    provider: getString(m, 'provider', 'managed:kimi-code'),
    status: toOAuthFlowStatus(getString(m, 'status')),
    verificationUri: getOptionalString(m, 'verification_uri') ?? getOptionalString(m, 'verificationUri'),
    verificationUriComplete: getOptionalString(m, 'verification_uri_complete') ?? getOptionalString(m, 'verificationUriComplete'),
    userCode: getOptionalString(m, 'user_code') ?? getOptionalString(m, 'userCode'),
    expiresIn: getOptionalNumber(m, 'expires_in') ?? getOptionalNumber(m, 'expiresIn'),
    interval: getOptionalNumber(m, 'interval'),
    expiresAt: getOptionalString(m, 'expires_at') ?? getOptionalString(m, 'expiresAt'),
    resolvedAt: getOptionalString(m, 'resolved_at') ?? getOptionalString(m, 'resolvedAt'),
    errorMessage: getOptionalString(m, 'error_message') ?? getOptionalString(m, 'errorMessage')
  };
}

export function decodeOAuthLoginCancelResult(raw: JsonRaw): OAuthLoginCancelResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    cancelled: getBoolean(m, 'cancelled', true),
    status: toOAuthFlowStatus(getString(m, 'status', 'cancelled'))
  };
}

export function decodeOAuthLogoutResult(raw: JsonRaw): OAuthLogoutResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    loggedOut: getBoolean(m, 'logged_out', true),
    provider: getString(m, 'provider', 'managed:kimi-code')
  };
}

function decodeUsageWindowMetric(raw: JsonRaw): UsageWindowMetric | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return undefined;
  }
  const ratio: number = getNumber(m, 'usedRatio', getNumber(m, 'used_ratio', 0));
  const resetAt: string | undefined = getOptionalString(m, 'resetAt') ?? getOptionalString(m, 'reset_at');
  return {
    usedRatio: ratio,
    resetAt: resetAt
  };
}

export function decodeOAuthUsageResult(raw: JsonRaw): OAuthUsageResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  const kindStr: string = getString(m, 'kind', 'ok');
  if (kindStr !== 'ok') {
    return {
      kind: 'error',
      message: getOptionalString(m, 'message') ?? getOptionalString(m, 'msg') ?? '无法获取套餐额度',
      status: getOptionalNumber(m, 'status')
    };
  }
  const quotaMap: JsonMap | undefined = getMap(m, 'quota');
  const usagesMap: JsonMap | undefined = getMap(quotaMap, 'usages');
  const usages: UsageWindows = {
    limit5h: decodeUsageWindowMetric(usagesMap !== undefined ? (usagesMap['limit5h'] ?? usagesMap['limit_5h']) : undefined),
    limit7d: decodeUsageWindowMetric(usagesMap !== undefined ? (usagesMap['limit7d'] ?? usagesMap['limit_7d']) : undefined),
    monthTotal: decodeUsageWindowMetric(usagesMap !== undefined ? (usagesMap['monthTotal'] ?? usagesMap['month_total']) : undefined),
    monthCode: decodeUsageWindowMetric(usagesMap !== undefined ? (usagesMap['monthCode'] ?? usagesMap['month_code']) : undefined)
  };
  const extraMap: JsonMap | undefined = getMap(quotaMap, 'extraUsage') ?? getMap(quotaMap, 'extra_usage');
  let extraUsage: ExtraUsageWallet | undefined = undefined;
  if (extraMap !== undefined) {
    extraUsage = {
      balanceCents: getNumber(extraMap, 'balanceCents', getNumber(extraMap, 'balance_cents', 0)),
      totalCents: getNumber(extraMap, 'totalCents', getNumber(extraMap, 'total_cents', 0)),
      monthlyChargeLimitEnabled: getBoolean(extraMap, 'monthlyChargeLimitEnabled', getBoolean(extraMap, 'monthly_charge_limit_enabled', false)),
      monthlyChargeLimitCents: getNumber(extraMap, 'monthlyChargeLimitCents', getNumber(extraMap, 'monthly_charge_limit_cents', 0)),
      monthlyUsedCents: getNumber(extraMap, 'monthlyUsedCents', getNumber(extraMap, 'monthly_used_cents', 0)),
      currency: getString(extraMap, 'currency', 'CNY')
    };
  }
  const quota: OAuthQuotaData = {
    usages: usages,
    extraUsage: extraUsage
  };
  return {
    kind: 'ok',
    quota: quota
  };
}

export function decodeOAuthUserInfoResult(raw: JsonRaw): OAuthUserInfoResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  const kindStr: string = getString(m, 'kind', 'ok');
  if (kindStr !== 'ok') {
    return {
      kind: 'error',
      message: getOptionalString(m, 'message') ?? '无法获取用户信息',
      status: getOptionalNumber(m, 'status')
    };
  }
  const infoMap: JsonMap | undefined = getMap(m, 'userInfo') ?? getMap(m, 'user_info');
  if (infoMap === undefined) {
    return { kind: 'error', message: '用户信息为空' };
  }
  const phoneMap: JsonMap | undefined = getMap(infoMap, 'phone');
  let phone: OAuthPhoneInfo | undefined = undefined;
  if (phoneMap !== undefined) {
    phone = {
      countryCode: getString(phoneMap, 'countryCode') || getString(phoneMap, 'country_code'),
      number: getString(phoneMap, 'number')
    };
  }
  const userInfo: OAuthUserInfo = {
    userId: getString(infoMap, 'userId') || getString(infoMap, 'user_id'),
    nickname: getString(infoMap, 'nickname'),
    status: getString(infoMap, 'status'),
    region: getString(infoMap, 'region'),
    userLevel: getNumber(infoMap, 'userLevel', getNumber(infoMap, 'user_level', 0)),
    userLevelName: getString(infoMap, 'userLevelName') || getString(infoMap, 'user_level_name'),
    domain: getNumber(infoMap, 'domain', 0),
    domainName: getString(infoMap, 'domainName') || getString(infoMap, 'domain_name'),
    goodsVersion: getOptionalNumber(infoMap, 'goodsVersion') ?? getOptionalNumber(infoMap, 'goods_version'),
    globalId: getOptionalString(infoMap, 'globalId') ?? getOptionalString(infoMap, 'global_id'),
    bio: getOptionalString(infoMap, 'bio'),
    avatar: getOptionalString(infoMap, 'avatar'),
    username: getOptionalString(infoMap, 'username'),
    email: getOptionalString(infoMap, 'email'),
    phone: phone,
    createdTime: getOptionalString(infoMap, 'createdTime') ?? getOptionalString(infoMap, 'created_time'),
    lastLoginTime: getOptionalString(infoMap, 'lastLoginTime') ?? getOptionalString(infoMap, 'last_login_time')
  };
  return {
    kind: 'ok',
    userInfo: userInfo
  };
}

export function decodeRemoteControlTunnelStatus(raw: JsonRaw): RemoteControlTunnelStatus {
  const m: JsonMap | undefined = asJsonMap(raw);
  const conflictMap: JsonMap | undefined = getMap(m, 'conflict');
  let conflict: RemoteTunnelConflict | undefined = undefined;
  if (conflictMap !== undefined) {
    conflict = {
      pid: getNumber(conflictMap, 'pid', 0),
      localOrigin: getString(conflictMap, 'local_origin') || getString(conflictMap, 'localOrigin'),
      deviceId: getString(conflictMap, 'device_id') || getString(conflictMap, 'deviceId'),
      url: getString(conflictMap, 'url'),
      startedAt: getNumber(conflictMap, 'started_at', getNumber(conflictMap, 'startedAt', 0))
    };
  }
  return {
    enabled: getBoolean(m, 'enabled', false),
    state: toRemoteTunnelState(getString(m, 'state')),
    url: getOptionalString(m, 'url'),
    deviceId: getOptionalString(m, 'device_id') ?? getOptionalString(m, 'deviceId'),
    deviceName: getOptionalString(m, 'device_name') ?? getOptionalString(m, 'deviceName'),
    error: getOptionalString(m, 'error'),
    conflict: conflict
  };
}

export function decodeServerMeta(raw: JsonRaw): ServerMeta {
  const m: JsonMap | undefined = asJsonMap(raw);
  const capMap: JsonMap | undefined = getMap(m, 'capabilities');
  const featuresList: JsonList = getList(m, 'features');
  const features: EngineFeatureStatus[] = [];
  for (let i: number = 0; i < featuresList.length; i++) {
    const fm: JsonMap | undefined = asJsonMap(featuresList[i]);
    if (fm !== undefined) {
      features.push({
        name: getString(fm, 'name'),
        state: toEngineFeatureState(getString(fm, 'state')),
        metaRawJson: getRawJsonString(fm, 'meta')
      });
    }
  }
  const advertisedVersion: string = getOptionalString(m, 'kimi_agent_protocol_version')?.trim() ?? '';
  const serverVersion: string = getString(m, 'server_version');
  const version: string = advertisedVersion || '1.0.0';
  const experimentalFlags: Record<string, boolean> = getBooleanRecord(m, 'experimental_flags');
  const protocolTier: ProtocolTier = advertisedVersion.length > 0 || isVersionAtLeast27(serverVersion)
    ? 'v2_7' : serverVersion.length > 0 ? 'legacy_2_4' : 'unknown';
  return {
    kimiAgentProtocolVersion: version,
    protocolMajorVersion: parseProtocolMajorVersion(version),
    protocolTier: protocolTier,
    serverVersion: serverVersion,
    product: getString(m, 'product'),
    capabilities: {
      websocket: getBoolean(capMap, 'websocket', true),
      fileUpload: getBoolean(capMap, 'file_upload', true),
      fsQuery: getBoolean(capMap, 'fs_query', true),
      mcp: getBoolean(capMap, 'mcp', true),
      tasks: getBoolean(capMap, 'tasks', true),
      interactionsList: getBoolean(capMap, 'interactions_list', false),
      sessionWait: getBoolean(capMap, 'session_wait', false),
      agentClose: getBoolean(capMap, 'agent_close'),
      sessionContinue: getBoolean(capMap, 'session_continue'),
      feedback: getBoolean(capMap, 'feedback')
    },
    serverId: getString(m, 'server_id'),
    startedAt: getString(m, 'started_at'),
    openInApps: getStringArray(m, 'open_in_apps'),
    dangerousBypassAuth: getBoolean(m, 'dangerous_bypass_auth', false),
    webTitle: getOptionalString(m, 'web_title'),
    experimentalFlags: experimentalFlags,
    experimentalNotifyUser: experimentalFlags['notify_user'] === true,
    experimentalPromptPrediction: experimentalFlags['prompt_prediction'] === true,
    experimentalTower: experimentalFlags['tower'] === true,
    experimentalWaitFor: experimentalFlags['wait_for'] === true,
    activeFeatures: features.filter((feature: EngineFeatureStatus): boolean =>
      feature.state === 'Active' && feature.name.length > 0).map((feature: EngineFeatureStatus): string => feature.name),
    features: features
  };
}

function isVersionAtLeast27(version: string): boolean {
  const clean: string = version.trim().replace(/^v/i, '');
  if (clean.length === 0) {
    return false;
  }
  const parts: string[] = clean.split('.');
  const major: number = Number(parts[0] ?? '0');
  const minor: number = Number(parts[1] ?? '0');
  if (Number.isNaN(major) || Number.isNaN(minor)) {
    return false;
  }
  return major > 2 || (major === 2 && minor >= 7);
}

export function applyServerMetaToCapabilities(target: ServerCapabilities, meta: ServerMeta): void {
  target.serverVersion = meta.serverVersion;
  target.kimiAgentProtocolVersion = meta.kimiAgentProtocolVersion;
  target.product = meta.product;
  target.protocolMajorVersion = meta.protocolMajorVersion;
  target.experimentalNotifyUser = meta.experimentalNotifyUser;
  target.experimentalPromptPrediction = meta.experimentalPromptPrediction;
  target.experimentalTower = meta.experimentalTower;
  target.experimentalWaitFor = meta.experimentalWaitFor;
  target.activeFeatures = meta.activeFeatures.slice();
  target.protocolTier = meta.protocolTier;
  target.websocket = meta.capabilities.websocket;
  target.fileUpload = meta.capabilities.fileUpload;
  target.fsQuery = meta.capabilities.fsQuery;
  target.mcp = meta.capabilities.mcp;
  target.tasks = meta.capabilities.tasks;
  target.interactionsList = meta.capabilities.interactionsList;
  target.sessionWait = meta.capabilities.sessionWait;
  target.agentClose = meta.capabilities.agentClose;
  target.sessionContinue = meta.capabilities.sessionContinue;
  target.feedback = meta.capabilities.feedback;
  target.sideChatBtw = meta.activeFeatures.includes('btw') ? 'available' : 'unsupported_remote';
  target.sshHosts = meta.protocolTier === 'v2_7' ? 'available' : 'unsupported_remote';
  target.towerMode = meta.experimentalTower;
  target.taskOutputStream = meta.capabilities.tasks ? 'available' : 'unsupported_remote';
  target.interactiveTerminal = 'unsupported_remote';
  target.remoteBrowser = 'unsupported_remote';
}

export function decodeCapabilityInstallProgress(raw: JsonRaw): BuiltinCapabilityInstallProgress {
  const m: JsonMap | undefined = asJsonMap(raw);
  const confirmRaw: string | undefined = getOptionalString(m, 'confirmation_required') ?? getOptionalString(m, 'confirmationRequired');
  return {
    running: getBoolean(m, 'running', false),
    step: getOptionalString(m, 'step'),
    percent: getOptionalNumber(m, 'percent'),
    error: getOptionalString(m, 'error'),
    note: getOptionalString(m, 'note'),
    confirmationRequired: confirmRaw === 'stop-processes' ? 'stop-processes' : undefined
  };
}

export function decodeBuiltinCapabilityItem(raw: JsonRaw): BuiltinCapabilityItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  const item: BuiltinCapabilityItem = new BuiltinCapabilityItem();
  item.id = getString(m, 'id');
  item.pluginId = getString(m, 'plugin_id') || getString(m, 'pluginId');
  item.displayName = getString(m, 'display_name') || getString(m, 'displayName') || item.id;
  item.description = getString(m, 'description');
  item.supported = getBoolean(m, 'supported', false);
  item.state = toCapabilityState(getString(m, 'state'));
  item.version = getString(m, 'version');
  const rawSteps: JsonList = getList(m, 'steps');
  const steps: BuiltinCapabilityStep[] = [];
  for (let i: number = 0; i < rawSteps.length; i++) {
    const sm: JsonMap | undefined = asJsonMap(rawSteps[i]);
    if (sm !== undefined) {
      steps.push({
        id: getString(sm, 'id'),
        state: toCapabilityStepState(getString(sm, 'state')),
        detail: getOptionalString(sm, 'detail'),
        optional: getOptionalBoolean(sm, 'optional')
      });
    }
  }
  item.steps = steps;
  item.install = decodeCapabilityInstallProgress(getMap(m, 'install'));
  return item;
}

export function decodeWorkspaceItem(raw: JsonRaw): WorkspaceItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  const item: WorkspaceItem = new WorkspaceItem();
  item.id = getString(m, 'id');
  item.root = getString(m, 'root');
  item.name = getString(m, 'name') || item.root;
  const kindStr: string = getString(m, 'kind', 'managed');
  item.kind = (kindStr === 'implicit' ? 'implicit' : 'managed') as WorkspaceKind;
  item.additionalDirs = getStringArray(m, 'additional_dirs');
  item.createdAt = getString(m, 'created_at');
  item.lastOpenedAt = getString(m, 'last_opened_at');
  item.sessionCount = getNumber(m, 'session_count', 0);
  item.hostId = getString(m, 'host_id');
  item.trusted = getBoolean(m, 'trusted', false);
  return item;
}

function decodeSessionTimestamp(map: JsonMap | undefined, key: string): string {
  const epochMs: number | undefined = getOptionalNumber(map, key);
  if (epochMs === undefined) {
    return getString(map, key);
  }
  const date: Date = new Date(epochMs);
  return Number.isNaN(date.getTime()) ? '' : date.toISOString();
}

export function decodeSessionSummary(raw: JsonRaw): SessionSummary {
  const m: JsonMap | undefined = asJsonMap(raw);
  const s: SessionSummary = new SessionSummary();
  s.id = getString(m, 'id') || getString(m, 'session_id');
  const workspace: JsonMap | undefined = getMap(m, 'workspace');
  const meta: JsonMap | undefined = getMap(m, 'meta');
  const metadata: JsonMap | undefined = getMap(m, 'metadata');
  const activityStatus: string = getString(getMap(m, 'activity'), 'status');
  const hasMainTurn: boolean = hasKey(m, 'main_turn_active');
  const mainTurnActive: boolean = getBoolean(m, 'main_turn_active', false);
  const hasBusy: boolean = hasKey(m, 'busy');
  const busy: boolean = getBoolean(m, 'busy', false);
  s.workspaceId = getString(m, 'workspace_id') || getString(workspace, 'id');
  s.cwd = getString(m, 'cwd') || getString(workspace, 'cwd') || getString(metadata, 'cwd') || getString(meta, 'cwd');
  s.title = getString(m, 'title') || getString(meta, 'title');
  s.createdAt = decodeSessionTimestamp(m, 'created_at') || decodeSessionTimestamp(meta, 'created_at');
  s.updatedAt = decodeSessionTimestamp(m, 'updated_at') || decodeSessionTimestamp(meta, 'updated_at');
  const legacyTurn: boolean = mainTurnActive ||
    (!hasMainTurn && busy) ||
    activityStatus === 'running' ||
    activityStatus === 'approval' ||
    activityStatus === 'question';
  const legacyBackground: boolean = !legacyTurn && hasMainTurn && !mainTurnActive &&
    getOptionalBoolean(m, 'busy') === true && busy;
  const activity: string = getString(m, 'activity');
  s.activity = legacyTurn ? 'turn' : (legacyBackground ? 'background' : toSessionActivity(activity));
  s.activityReported = activity === 'idle' || activity === 'turn' || activity === 'background' ||
    hasMainTurn || hasBusy || legacyTurn;
  const pending: string = getString(m, 'pending_interaction', activityStatus);
  s.pendingInteraction = toPendingInteraction(pending);
  s.pendingInteractionReported = pending === 'none' || pending === 'approval' || pending === 'question';
  const rawReason: string = getString(m, 'last_turn_outcome') || getString(m, 'last_turn_reason');
  const outcomeStr: string = rawReason === 'cancelled'
    ? 'interrupted'
    : (rawReason.length > 0 ? rawReason : (activityStatus === 'failed' ? 'failed' : ''));
  if (outcomeStr === 'completed' || outcomeStr === 'interrupted' || outcomeStr === 'failed') {
    s.lastTurnOutcome = outcomeStr;
  }
  s.archived = getBoolean(m, 'archived', getBoolean(meta, 'archived', false));
  s.archivedAt = decodeSessionTimestamp(m, 'archived_at') || decodeSessionTimestamp(meta, 'archived_at');
  s.lastPrompt = getString(m, 'last_prompt') || getString(meta, 'last_prompt');
  s.metadataRawJson = getRawJsonString(m, 'metadata') ?? '';
  s.hostId = getString(m, 'host_id');
  const gitMap: JsonMap | undefined = getMap(m, 'git');
  if (gitMap !== undefined) {
    const prMap: JsonMap | undefined = getMap(gitMap, 'pull_request') ?? getMap(gitMap, 'pullRequest');
    let pr: SessionPullRequestSummary | undefined = undefined;
    if (prMap !== undefined) {
      pr = {
        number: getNumber(prMap, 'number', 0),
        state: toSessionPrState(getString(prMap, 'state')),
        url: getString(prMap, 'url')
      };
    }
    const gitSummary: SessionGitSummary = {
      branch: getOptionalString(gitMap, 'branch'),
      pullRequest: pr
    };
    s.git = gitSummary;
  }
  return s;
}

export function decodeSessionListResponse(raw: JsonRaw): SessionListResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  const items: SessionSummary[] = [];
  const rawItems: JsonList = unwrapList(raw, ['items', 'sessions', 'entries']);
  for (let i: number = 0; i < rawItems.length; i++) {
    items.push(decodeSessionSummary(rawItems[i]));
  }
  const groups: SessionWorkspaceGroup[] = [];
  const rawGroups: JsonList = getList(m, 'groups');
  for (let i: number = 0; i < rawGroups.length; i++) {
    const gm: JsonMap | undefined = asJsonMap(rawGroups[i]);
    if (gm !== undefined) {
      const groupSessions: SessionSummary[] = [];
      const workspace: JsonMap | undefined = getMap(gm, 'workspace');
      const workspaceId: string = getString(gm, 'workspace_id') || getString(workspace, 'id');
      const hostId: string = getString(gm, 'host_id') || getString(workspace, 'host_id');
      const gsList: JsonList = getList(gm, 'sessions');
      for (let j: number = 0; j < gsList.length; j++) {
        const sess: SessionSummary = decodeSessionSummary(gsList[j]);
        sess.workspaceId = sess.workspaceId || workspaceId;
        sess.hostId = sess.hostId || hostId;
        groupSessions.push(sess);
        if (rawItems.length === 0) {
          items.push(sess);
        }
      }
      groups.push({
        workspaceId: workspaceId,
        sessions: groupSessions,
        total: getNumber(gm, 'total', groupSessions.length)
      });
    }
  }
  const unavailableHosts: UnavailableHostEntry[] = [];
  const rawUnavailable: JsonList = getList(m, 'unavailable_hosts');
  for (let i: number = 0; i < rawUnavailable.length; i++) {
    const hm: JsonMap | undefined = asJsonMap(rawUnavailable[i]);
    if (hm !== undefined) {
      unavailableHosts.push({
        hostId: getString(hm, 'host_id') || getString(hm, 'id'),
        name: getOptionalString(hm, 'name'),
        error: getOptionalString(hm, 'error')
      });
    } else if (typeof rawUnavailable[i] === 'string') {
      unavailableHosts.push({ hostId: rawUnavailable[i] as string });
    }
  }
  const nextPageToken: string | undefined = getOptionalString(m, 'next_page_token');
  return {
    items: items,
    groups: groups,
    total: getNumber(m, 'total', items.length),
    hasMore: getBoolean(m, 'has_more', (nextPageToken?.length ?? 0) > 0),
    nextPageToken: nextPageToken,
    unavailableHosts: unavailableHosts
  };
}

export function decodeSessionWarnings(raw: JsonRaw): SessionWarning[] {
  const m: JsonMap | undefined = asJsonMap(raw);
  const list: JsonList = m !== undefined ? getList(m, 'warnings') : asJsonList(raw);
  const result: SessionWarning[] = [];
  for (let i: number = 0; i < list.length; i++) {
    const wm: JsonMap | undefined = asJsonMap(list[i]);
    if (wm !== undefined) {
      const sevStr: string = getString(wm, 'severity', 'warning');
      const sev: SessionWarningSeverity = sevStr === 'error' ? 'error' : (sevStr === 'info' ? 'info' : 'warning');
      result.push({
        code: getString(wm, 'code'),
        message: getString(wm, 'message'),
        severity: sev
      });
    }
  }
  return result;
}

export function decodeSessionEnvironmentBinding(raw: JsonRaw): SessionEnvironmentBinding {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    workspaceId: getString(m, 'workspace_id'),
    environmentId: getString(m, 'environment_id'),
    cwd: getOptionalString(m, 'cwd')
  };
}

export function decodeSessionEnvironments(raw: JsonRaw): SessionEnvironmentInfo[] {
  const m: JsonMap | undefined = asJsonMap(raw);
  const list: JsonList = m !== undefined ? getList(m, 'environments') : asJsonList(raw);
  const result: SessionEnvironmentInfo[] = [];
  for (let i: number = 0; i < list.length; i++) {
    const em: JsonMap | undefined = asJsonMap(list[i]);
    if (em !== undefined) {
      const typeStr: string = getString(em, 'type', 'local');
      const envType: SessionEnvironmentType = (typeStr === 'ssh' || typeStr === 'docker' || typeStr === 'command')
        ? typeStr
        : 'local';
      const statusStr: string = getString(em, 'status', 'ready');
      const envStatus: SessionEnvironmentStatus = (
        statusStr === 'pending' ||
        statusStr === 'connecting' ||
        statusStr === 'ready' ||
        statusStr === 'disconnected' ||
        statusStr === 'disposed'
      ) ? statusStr : 'ready';
      result.push({
        environmentId: getString(em, 'environment_id'),
        type: envType,
        status: envStatus,
        connectError: getOptionalString(em, 'connect_error')
      });
    }
  }
  return result;
}

export function decodeBatchSessionActionResult(raw: JsonRaw): BatchSessionActionResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  const list: JsonList = getList(m, 'results');
  const results: BatchSessionItemResult[] = [];
  for (let i: number = 0; i < list.length; i++) {
    const rm: JsonMap | undefined = asJsonMap(list[i]);
    if (rm !== undefined) {
      results.push({
        id: getString(rm, 'id'),
        ok: getBoolean(rm, 'ok', false),
        error: getOptionalString(rm, 'error')
      });
    }
  }
  return {
    results: results,
    succeeded: getNumber(m, 'succeeded', 0),
    failed: getNumber(m, 'failed', 0)
  };
}

export function decodeGlobalSearchResponse(raw: JsonRaw): GlobalSearchResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  const rawItems: JsonList = getList(m, 'items');
  const items: GlobalSearchHit[] = [];
  for (let i: number = 0; i < rawItems.length; i++) {
    const im: JsonMap | undefined = asJsonMap(rawItems[i]);
    if (im !== undefined) {
      const roleStr: string = getString(im, 'role', 'assistant');
      const role: GlobalSearchRole = (roleStr === 'user' || roleStr === 'title') ? roleStr : 'assistant';
      items.push({
        sessionId: getString(im, 'session_id'),
        workspaceId: getString(im, 'workspace_id'),
        sessionTitle: getString(im, 'session_title'),
        agentId: getString(im, 'agent_id', 'main'),
        role: role,
        snippet: getString(im, 'snippet'),
        time: getNumber(im, 'time', 0),
        turn: getOptionalNumber(im, 'turn'),
        stepId: getOptionalString(im, 'step_id'),
        score: getNumber(im, 'score', 0)
      });
    }
  }
  const idxMap: JsonMap | undefined = getMap(m, 'index_state');
  const lifeStr: string = getString(idxMap, 'state', 'ready');
  const life: SearchIndexLifecycle = (lifeStr === 'building' || lifeStr === 'readonly') ? lifeStr : 'ready';
  const indexState: GlobalSearchIndexState = {
    state: life,
    indexedSessions: getNumber(idxMap, 'indexed_sessions', 0),
    totalSessions: getNumber(idxMap, 'total_sessions', 0),
    documents: getNumber(idxMap, 'documents', 0),
    stale: getOptionalBoolean(idxMap, 'stale'),
    degraded: getOptionalString(idxMap, 'degraded')
  };
  const incompleteRaw: string = getString(m, 'incomplete');
  let incomplete: GlobalSearchIncompleteReason | undefined = undefined;
  if (incompleteRaw === 'candidate_cap' || incompleteRaw === 'postings_budget' || incompleteRaw === 'deadline') {
    incomplete = incompleteRaw;
  }
  return {
    items: items,
    hasMore: getBoolean(m, 'has_more', false),
    pageToken: getOptionalString(m, 'page_token'),
    incomplete: incomplete,
    indexState: indexState
  };
}

export function decodeSshHostItem(raw: JsonRaw): SshHostItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  const item: SshHostItem = new SshHostItem();
  item.id = getString(m, 'id');
  item.host = getString(m, 'host');
  item.identityFile = getString(m, 'identity_file');
  item.remoteBin = getString(m, 'remote_bin');
  item.name = getString(m, 'name') || item.host;
  item.enabled = getBoolean(m, 'enabled', true);
  item.status = toSshHostStatus(getString(m, 'status'));
  item.remoteVersion = getString(m, 'remote_version');
  item.connectError = getString(m, 'connect_error');
  item.connectFailure = getString(m, 'connect_failure');
  return item;
}

export function decodeLocalSshConfigResponse(raw: JsonRaw): LocalSshConfigResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  const rawHosts: JsonList = getList(m, 'hosts');
  const hosts: SshConfigAlias[] = [];
  for (let i: number = 0; i < rawHosts.length; i++) {
    const hm: JsonMap | undefined = asJsonMap(rawHosts[i]);
    if (hm !== undefined) {
      hosts.push({
        alias: getString(hm, 'alias'),
        hostName: getOptionalString(hm, 'host_name') ?? getOptionalString(hm, 'hostname'),
        user: getOptionalString(hm, 'user'),
        port: getOptionalNumber(hm, 'port')
      });
    }
  }
  return {
    configPath: getString(m, 'config_path'),
    exists: getBoolean(m, 'exists', false),
    hosts: hosts
  };
}

export function decodeSshHostTestResult(raw: JsonRaw): SshHostTestResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    connected: getBoolean(m, 'connected', false),
    remoteVersion: getOptionalString(m, 'remote_version'),
    connectError: getOptionalString(m, 'connect_error'),
    connectFailure: getOptionalString(m, 'connect_failure')
  };
}

export function decodeFsEntry(raw: JsonRaw): FsEntry {
  const m: JsonMap | undefined = asJsonMap(raw);
  const gitStatusRaw: string | undefined = getOptionalString(m, 'git_status');
  return {
    path: getString(m, 'path'),
    name: getString(m, 'name'),
    kind: toFsEntryKind(getString(m, 'kind')),
    size: getOptionalNumber(m, 'size'),
    modifiedAt: getString(m, 'modified_at'),
    etag: getOptionalString(m, 'etag'),
    mime: getOptionalString(m, 'mime'),
    languageId: getOptionalString(m, 'language_id'),
    isBinary: getOptionalBoolean(m, 'is_binary'),
    isDirectory: getOptionalBoolean(m, 'is_directory'),
    isSymlinkTo: getOptionalString(m, 'is_symlink_to'),
    gitStatus: gitStatusRaw !== undefined ? toGitFileStatus(gitStatusRaw) : undefined,
    childCount: getOptionalNumber(m, 'child_count')
  };
}

export function decodeFsListResponse(raw: JsonRaw): FsListResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  const rawItems: JsonList = getList(m, 'items');
  const items: FsEntry[] = [];
  for (let i: number = 0; i < rawItems.length; i++) {
    items.push(decodeFsEntry(rawItems[i]));
  }
  const childrenMap: JsonMap | undefined = getMap(m, 'children_by_path');
  let childrenByPath: Record<string, FsEntry[]> | undefined = undefined;
  if (childrenMap !== undefined) {
    childrenByPath = {};
    const keys: string[] = Object.keys(childrenMap);
    for (let i: number = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const childList: JsonList = asJsonList(childrenMap[k]);
      const decoded: FsEntry[] = [];
      for (let j: number = 0; j < childList.length; j++) {
        decoded.push(decodeFsEntry(childList[j]));
      }
      childrenByPath[k] = decoded;
    }
  }
  return {
    items: items,
    childrenByPath: childrenByPath,
    truncated: getBoolean(m, 'truncated', false)
  };
}

export function decodeFsReadResponse(raw: JsonRaw): FsReadResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  const encRaw: string = getString(m, 'encoding', 'utf-8');
  return {
    path: getString(m, 'path'),
    content: getString(m, 'content'),
    encoding: encRaw === 'base64' ? 'base64' : 'utf-8',
    size: getNumber(m, 'size', 0),
    truncated: getBoolean(m, 'truncated', false),
    etag: getString(m, 'etag'),
    mime: getString(m, 'mime', 'text/plain'),
    languageId: getOptionalString(m, 'language_id'),
    lineCount: getOptionalNumber(m, 'line_count'),
    isBinary: getBoolean(m, 'is_binary', false)
  };
}

export function decodeFsSearchResponse(raw: JsonRaw): FsSearchResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  const rawItems: JsonList = getList(m, 'items');
  const items: FsSearchHit[] = [];
  for (let i: number = 0; i < rawItems.length; i++) {
    const hm: JsonMap | undefined = asJsonMap(rawItems[i]);
    if (hm !== undefined) {
      items.push({
        path: getString(hm, 'path'),
        name: getString(hm, 'name'),
        kind: toFsEntryKind(getString(hm, 'kind')),
        score: getNumber(hm, 'score', 0),
        matchPositions: getNumberArray(hm, 'match_positions')
      });
    }
  }
  return {
    items: items,
    truncated: getBoolean(m, 'truncated', false)
  };
}

export function decodeFsGrepResponse(raw: JsonRaw): FsGrepResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  const rawFiles: JsonList = getList(m, 'files');
  const files: FsGrepFileResult[] = [];
  for (let i: number = 0; i < rawFiles.length; i++) {
    const fm: JsonMap | undefined = asJsonMap(rawFiles[i]);
    if (fm !== undefined) {
      const rawMatches: JsonList = getList(fm, 'matches');
      const matches: FsGrepLineMatch[] = [];
      for (let j: number = 0; j < rawMatches.length; j++) {
        const lm: JsonMap | undefined = asJsonMap(rawMatches[j]);
        if (lm !== undefined) {
          matches.push({
            line: getNumber(lm, 'line', 0),
            col: getNumber(lm, 'col', 0),
            text: getString(lm, 'text'),
            before: getStringArray(lm, 'before'),
            after: getStringArray(lm, 'after')
          });
        }
      }
      files.push({
        path: getString(fm, 'path'),
        matches: matches
      });
    }
  }
  return {
    files: files,
    filesScanned: getNumber(m, 'files_scanned', 0),
    truncated: getBoolean(m, 'truncated', false),
    elapsedMs: getNumber(m, 'elapsed_ms', 0)
  };
}

export function decodeGitPullRequestInfo(raw: JsonRaw): GitPullRequestInfo | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return undefined;
  }
  const num: number = getNumber(m, 'number', 0);
  const url: string = getString(m, 'url');
  if (num === 0 && url.length === 0) {
    return undefined;
  }
  return {
    number: num,
    state: toGitPrState(getString(m, 'state')),
    url: url
  };
}

export function decodeGitStatusResponse(raw: JsonRaw): GitStatusResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  const entriesMap: JsonMap | undefined = getMap(m, 'entries');
  const entries: Record<string, GitFileStatus> = {};
  if (entriesMap !== undefined) {
    const keys: string[] = Object.keys(entriesMap);
    for (let i: number = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const v: JsonRaw = entriesMap[k];
      if (typeof v === 'string') {
        entries[k] = toGitFileStatus(v);
      }
    }
  }
  return {
    branch: getString(m, 'branch'),
    ahead: getNumber(m, 'ahead', 0),
    behind: getNumber(m, 'behind', 0),
    entries: entries,
    additions: getNumber(m, 'additions', 0),
    deletions: getNumber(m, 'deletions', 0),
    pullRequest: decodeGitPullRequestInfo(getMap(m, 'pullRequest') ?? getMap(m, 'pull_request'))
  };
}

export function decodeFileDiffResponse(raw: JsonRaw): FileDiffResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    path: getString(m, 'path'),
    diff: getString(m, 'diff'),
    truncated: getBoolean(m, 'truncated', false)
  };
}

export function decodeTurnFileHistoryChanges(raw: JsonRaw): TurnFileHistoryChangesResponse {
  const m: JsonMap | undefined = asJsonMap(raw);
  const list: JsonList = getList(m, 'changes');
  const changes: TurnFileHistoryChange[] = [];
  for (let i: number = 0; i < list.length; i++) {
    const cm: JsonMap | undefined = asJsonMap(list[i]);
    if (cm !== undefined) {
      const stRaw: string = getString(cm, 'status', 'modified');
      const status: TurnFileChangeStatus = (stRaw === 'added' || stRaw === 'deleted') ? stRaw : 'modified';
      changes.push({
        path: getString(cm, 'path'),
        status: status,
        additions: getNumber(cm, 'additions', 0),
        deletions: getNumber(cm, 'deletions', 0),
        binary: getOptionalBoolean(cm, 'binary'),
        oversize: getOptionalBoolean(cm, 'oversize')
      });
    }
  }
  return {
    changes: changes,
    recorded: getBoolean(m, 'recorded', false)
  };
}

export function decodeTurnFileHistoryContent(raw: JsonRaw): TurnFileHistoryContent {
  const outer: JsonMap | undefined = asJsonMap(raw);
  const inner: JsonMap | undefined = getMap(outer, 'content') ?? outer;
  return {
    version: getNumber(inner, 'version', 0),
    content: getOptionalString(inner, 'content'),
    binary: getOptionalBoolean(inner, 'binary')
  };
}

export function decodeUploadedFileMeta(raw: JsonRaw): UploadedFileMeta {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    id: getString(m, 'id'),
    name: getString(m, 'name'),
    mediaType: getString(m, 'media_type', 'application/octet-stream'),
    size: getNumber(m, 'size', 0),
    createdAt: getString(m, 'created_at'),
    expiresAt: getOptionalString(m, 'expires_at')
  };
}

export function decodeHostHomeResult(raw: JsonRaw): HostHomeResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    home: getString(m, 'home'),
    recentRoots: getStringArray(m, 'recent_roots')
  };
}

export function decodeHostBrowseResult(raw: JsonRaw): HostBrowseResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  const list: JsonList = getList(m, 'entries');
  const entries: HostBrowseEntry[] = [];
  for (let i: number = 0; i < list.length; i++) {
    const em: JsonMap | undefined = asJsonMap(list[i]);
    if (em !== undefined) {
      entries.push({
        name: getString(em, 'name'),
        path: getString(em, 'path'),
        isDir: getBoolean(em, 'is_dir', true)
      });
    }
  }
  return {
    path: getString(m, 'path'),
    parent: getString(m, 'parent'),
    entries: entries
  };
}
