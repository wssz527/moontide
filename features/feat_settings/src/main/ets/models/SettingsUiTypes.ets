import {
  AgentCollapsePolicy,
  BuiltinCapabilityState,
  CapabilityAvailability,
  DataSourceMode,
  DeviceOnlineStatus,
  DevicePlatform,
  FocusColorModePreference,
  FocusHoldingHandSide,
  McpRemoteServerConfig,
  McpServerConfig,
  McpStdioServerConfig,
  PermissionMode,
  ProviderConnectionStatus,
  RelayRegion,
  RemoteTunnelState,
  SettingsSectionAnchor,
  SshHostStatus,
  ThinkingEffort
} from '@kimi/core_network';
import { AppFontScale, RunningSendBehavior } from '@kimi/core_storage';

export {
  permissionModeLabel,
  relayRegionHost,
  relayRegionLabel,
  thinkingEffortLabel
} from '@kimi/core_network';

export type SettingsSubpageId =
  | 'account'
  | 'about'
  | 'feedback'
  | 'user_agreement'
  | 'privacy_policy'
  | 'developer'
  | 'defaults'
  | 'default_model'
  | 'secondary_model'
  | 'providers'
  | 'devices'
  | 'ssh_host_editor'
  | 'archived_sessions'
  | 'cleanup_sessions';

export type ThinkingEffortChoice = ThinkingEffort;

export type SettingsTone = 'neutral' | 'brand' | 'success' | 'warning' | 'danger' | 'info';

export interface SegmentedOption {
  value: string;
  label: string;
}

export const COLOR_MODE_OPTIONS: SegmentedOption[] = [
  { value: 'system', label: '跟随系统' },
  { value: 'light', label: '月之亮面' },
  { value: 'dark', label: '月之暗面' }
];

export const COLLAPSE_POLICY_OPTIONS: SegmentedOption[] = [
  { value: 'auto', label: '自动' },
  { value: 'always_collapse', label: '始终折叠' },
  { value: 'always_expand', label: '始终展开' }
];

export const RUNNING_SEND_BEHAVIOR_OPTIONS: SegmentedOption[] = [
  { value: 'queue', label: '排队' },
  { value: 'steer', label: '插队' }
];

export const APP_FONT_SCALE_OPTIONS: SegmentedOption[] = [
  { value: 'small', label: '小' },
  { value: 'standard', label: '标准' },
  { value: 'large', label: '大' },
  { value: 'xlarge', label: '特大' }
];

export const THINKING_EFFORT_OPTIONS: SegmentedOption[] = [
  { value: 'off', label: '关' },
  { value: 'on', label: '开启' },
  { value: 'low', label: '低' },
  { value: 'medium', label: '中' },
  { value: 'high', label: '高' },
  { value: 'xhigh', label: '超高' },
  { value: 'max', label: '最大' }
];

export const PERMISSION_MODE_OPTIONS: SegmentedOption[] = [
  { value: 'manual', label: '始终询问' },
  { value: 'yolo', label: '必要时询问' },
  { value: 'auto', label: '完全自动' }
];

export const REGION_OPTIONS: SegmentedOption[] = [
  { value: 'mainland-cn', label: '国内' },
  { value: 'global', label: '海外' }
];

export const HOLDING_HAND_OPTIONS: SegmentedOption[] = [
  { value: 'left', label: '左手' },
  { value: 'right', label: '右手' },
  { value: 'both', label: '双手' },
  { value: 'unknown', label: '跟随传感器' }
];

export function parseSettingsSubpageId(raw: string): SettingsSubpageId | undefined {
  switch (raw) {
    case 'account':
    case 'about':
    case 'feedback':
    case 'user_agreement':
    case 'privacy_policy':
    case 'developer':
    case 'defaults':
    case 'default_model':
    case 'secondary_model':
    case 'providers':
    case 'devices':
    case 'ssh_host_editor':
    case 'archived_sessions':
    case 'cleanup_sessions':
      return raw;
    default:
      return undefined;
  }
}

export function settingsSubpageTitle(page: SettingsSubpageId): string {
  switch (page) {
    case 'account':
      return '账号与额度';
    case 'about':
      return '关于与反馈';
    case 'feedback':
      return '问题反馈';
    case 'user_agreement':
      return '用户协议';
    case 'privacy_policy':
      return '隐私政策';
    case 'developer':
      return '开发者选项';
    case 'defaults':
      return '智能体与会话';
    case 'default_model':
      return '默认模型';
    case 'secondary_model':
      return '子代理默认模型';
    case 'providers':
      return '模型供应商';
    case 'devices':
      return '设备与 SSH';
    case 'ssh_host_editor':
      return 'SSH 主机';
    case 'archived_sessions':
      return '已归档会话';
    case 'cleanup_sessions':
      return '批量归档';
  }
}

export function settingsSubpageRoute(page: SettingsSubpageId): string {
  return `feat_settings/${page}`;
}

export function anchorToSubpage(anchor: SettingsSectionAnchor): SettingsSubpageId | undefined {
  if (anchor === 'account') {
    return 'account';
  }
  if (anchor === 'models') {
    return 'defaults';
  }
  if (anchor === 'devices') {
    return 'devices';
  }
  return undefined;
}

export function parseColorMode(raw: string): FocusColorModePreference {
  if (raw === 'light') {
    return 'light';
  }
  if (raw === 'dark') {
    return 'dark';
  }
  return 'system';
}

export function parseCollapsePolicy(raw: string): AgentCollapsePolicy {
  if (raw === 'always_collapse') {
    return 'always_collapse';
  }
  if (raw === 'always_expand') {
    return 'always_expand';
  }
  return 'auto';
}

export function parsePermissionMode(raw: string): PermissionMode {
  if (raw === 'auto') {
    return 'auto';
  }
  if (raw === 'yolo') {
    return 'yolo';
  }
  return 'manual';
}

export function parseRelayRegion(raw: string): RelayRegion {
  if (raw === 'global') {
    return 'global';
  }
  return 'mainland-cn';
}

export function parseHoldingHand(raw: string): FocusHoldingHandSide {
  if (raw === 'left') {
    return 'left';
  }
  if (raw === 'right') {
    return 'right';
  }
  if (raw === 'both') {
    return 'both';
  }
  return 'unknown';
}

export function colorModeLabel(mode: FocusColorModePreference): string {
  if (mode === 'light') {
    return '月之亮面';
  }
  if (mode === 'dark') {
    return '月之暗面';
  }
  return '跟随系统';
}

export function holdingHandLabel(side: FocusHoldingHandSide): string {
  if (side === 'left') {
    return '左手';
  }
  if (side === 'right') {
    return '右手';
  }
  if (side === 'both') {
    return '双手';
  }
  if (side === 'not_held') {
    return '未握持';
  }
  return '跟随传感器';
}

export function collapsePolicyLabel(policy: AgentCollapsePolicy): string {
  if (policy === 'always_collapse') {
    return '始终折叠';
  }
  if (policy === 'always_expand') {
    return '始终展开';
  }
  return '自动';
}

export function dataSourceModeLabel(mode: DataSourceMode | string): string {
  if (mode === 'live_relay') {
    return '公网中转';
  }
  if (mode === 'live_local') {
    return '局域网直连';
  }
  return '示例演示';
}

export function nextSshHostId(raw: string, existingIds: string[]): string {
  let base: string = '';
  const source: string = raw.trim().toLowerCase();
  for (let i: number = 0; i < source.length; i++) {
    const code: number = source.charCodeAt(i);
    const valid: boolean = (code >= 97 && code <= 122) || (code >= 48 && code <= 57) || code === 45 || code === 95;
    base += valid ? source.charAt(i) : '-';
  }
  base = base.length > 0 ? base : 'host';
  let candidate: string = `ssh-${base}`;
  let suffix: number = 2;
  while (existingIds.indexOf(candidate) >= 0) {
    candidate = `ssh-${base}-${suffix}`;
    suffix += 1;
  }
  return candidate;
}

export function formatContextSize(size: number): string {
  if (size >= 1000000) {
    return `${Math.round(size / 100000) / 10}M`;
  }
  if (size >= 1000) {
    return `${Math.round(size / 1000)}K`;
  }
  return `${size}`;
}

export function platformLabel(platform: DevicePlatform): string {
  if (platform === 'darwin') {
    return 'macOS';
  }
  if (platform === 'win32') {
    return 'Windows';
  }
  if (platform === 'linux') {
    return 'Linux';
  }
  return '未知平台';
}

export function deviceStatusLabel(status: DeviceOnlineStatus): string {
  if (status === 'online') {
    return '在线';
  }
  if (status === 'deactivated') {
    return '已下线';
  }
  return '离线';
}

export function deviceStatusTone(status: DeviceOnlineStatus): SettingsTone {
  if (status === 'online') {
    return 'success';
  }
  if (status === 'deactivated') {
    return 'neutral';
  }
  return 'warning';
}

export function sshStatusLabel(status: SshHostStatus): string {
  if (status === 'ready') {
    return '已连接';
  }
  if (status === 'connecting') {
    return '连接中';
  }
  if (status === 'pending') {
    return '待连接';
  }
  return '未连接';
}

export function sshStatusTone(status: SshHostStatus): SettingsTone {
  if (status === 'ready') {
    return 'success';
  }
  if (status === 'connecting') {
    return 'info';
  }
  if (status === 'pending') {
    return 'warning';
  }
  return 'neutral';
}

export function tunnelStateLabel(state: RemoteTunnelState): string {
  if (state === 'on') {
    return '已开启';
  }
  if (state === 'starting') {
    return '正在启动';
  }
  if (state === 'stopping') {
    return '正在停止';
  }
  return '已关闭';
}

export function providerStatusLabel(status: ProviderConnectionStatus): string {
  if (status === 'connected') {
    return '已连接';
  }
  if (status === 'error') {
    return '连接异常';
  }
  return '未配置';
}

export function providerStatusTone(status: ProviderConnectionStatus): SettingsTone {
  if (status === 'connected') {
    return 'success';
  }
  if (status === 'error') {
    return 'danger';
  }
  return 'warning';
}

export function capabilityStateLabel(state: BuiltinCapabilityState): string {
  if (state === 'ready') {
    return '已就绪';
  }
  if (state === 'partial') {
    return '部分可用';
  }
  if (state === 'unsupported') {
    return '不支持';
  }
  return '未安装';
}

export function capabilityStateTone(state: BuiltinCapabilityState): SettingsTone {
  if (state === 'ready') {
    return 'success';
  }
  if (state === 'partial') {
    return 'warning';
  }
  if (state === 'unsupported') {
    return 'neutral';
  }
  return 'info';
}

export function availabilityLabel(state: CapabilityAvailability): string {
  if (state === 'available') {
    return '可用';
  }
  if (state === 'demo_only') {
    return '仅演示';
  }
  return '远端不支持';
}

export function availabilityTone(state: CapabilityAvailability): SettingsTone {
  if (state === 'available') {
    return 'success';
  }
  if (state === 'demo_only') {
    return 'info';
  }
  return 'warning';
}

export function mcpEndpointLabel(config: McpServerConfig): string {
  if (config.transport === 'stdio') {
    const args: string[] = config.args ?? [];
    if (args.length === 0) {
      return config.command;
    }
    return `${config.command} ${args.join(' ')}`;
  }
  return config.url;
}

export function cloneMcpConfigWithEnabled(config: McpServerConfig, enabled: boolean): McpServerConfig {
  if (config.transport === 'stdio') {
    const stdio: McpStdioServerConfig = {
      transport: 'stdio',
      command: config.command,
      enabled: enabled,
      enabledTools: config.enabledTools,
      disabledTools: config.disabledTools,
      envKeys: config.envKeys
    };
    if (config.args !== undefined) {
      stdio.args = config.args;
    }
    if (config.env !== undefined) {
      stdio.env = config.env;
    }
    if (config.cwd !== undefined) {
      stdio.cwd = config.cwd;
    }
    if (config.executor !== undefined) {
      stdio.executor = config.executor;
    }
    if (config.environmentId !== undefined) {
      stdio.environmentId = config.environmentId;
    }
    if (config.runtimeId !== undefined) {
      stdio.runtimeId = config.runtimeId;
    }
    if (config.deferred !== undefined) {
      stdio.deferred = config.deferred;
    }
    if (config.startupTimeoutMs !== undefined) {
      stdio.startupTimeoutMs = config.startupTimeoutMs;
    }
    if (config.toolTimeoutMs !== undefined) {
      stdio.toolTimeoutMs = config.toolTimeoutMs;
    }
    return stdio;
  }
  const remote: McpRemoteServerConfig = {
    transport: config.transport,
    url: config.url,
    enabled: enabled,
    enabledTools: config.enabledTools,
    disabledTools: config.disabledTools,
    headerKeys: config.headerKeys
  };
  if (config.headers !== undefined) {
    remote.headers = config.headers;
  }
  if (config.auth !== undefined) {
    remote.auth = config.auth;
  }
  if (config.bearerTokenEnvVar !== undefined) {
    remote.bearerTokenEnvVar = config.bearerTokenEnvVar;
  }
  if (config.deferred !== undefined) {
    remote.deferred = config.deferred;
  }
  if (config.startupTimeoutMs !== undefined) {
    remote.startupTimeoutMs = config.startupTimeoutMs;
  }
  if (config.toolTimeoutMs !== undefined) {
    remote.toolTimeoutMs = config.toolTimeoutMs;
  }
  return remote;
}

export function mcpEnabled(config: McpServerConfig): boolean {
  return config.enabled !== false;
}

export function parseRunningSendBehavior(raw: string): RunningSendBehavior {
  return raw === 'steer' ? 'steer' : 'queue';
}

export function runningSendBehaviorLabel(value: RunningSendBehavior): string {
  return value === 'steer' ? '插队' : '排队';
}

export function parseAppFontScale(raw: string): AppFontScale {
  if (raw === 'small') {
    return 'small';
  }
  if (raw === 'large') {
    return 'large';
  }
  if (raw === 'xlarge') {
    return 'xlarge';
  }
  return 'standard';
}

export function appFontScaleLabel(scale: AppFontScale): string {
  if (scale === 'small') {
    return '小';
  }
  if (scale === 'large') {
    return '大';
  }
  if (scale === 'xlarge') {
    return '特大';
  }
  return '标准';
}

export function parseThinkingEffortChoice(raw: string): ThinkingEffortChoice | undefined {
  const normalized: string = raw.trim().toLowerCase();
  if (normalized === 'off' || normalized === 'on' || normalized === 'low' ||
    normalized === 'medium' || normalized === 'high' || normalized === 'xhigh' || normalized === 'max') {
    return normalized as ThinkingEffortChoice;
  }
  return undefined;
}
