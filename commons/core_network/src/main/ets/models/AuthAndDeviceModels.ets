import { ConnectionHealthState, ProtocolTier, RelayRegion } from './ProtocolEnvelope';

export type DevicePlatform = 'darwin' | 'win32' | 'linux' | 'unknown';

export type DeviceOnlineStatus = 'online' | 'offline' | 'deactivated';

export type ManagedAuthStatus = 'authenticated' | 'expired' | 'revoked' | 'unauthenticated';

export type OAuthFlowStatus = 'pending' | 'authenticated' | 'denied' | 'expired' | 'cancelled';

export type RemoteTunnelState = 'off' | 'starting' | 'on' | 'stopping';

export type EngineFeatureState = 'Pending' | 'Activating' | 'Active' | 'Unloading' | 'Failed';

export type BuiltinCapabilityState = 'not_installed' | 'partial' | 'ready' | 'unsupported';

export type BuiltinCapabilityStepState = 'ok' | 'missing' | 'failed';

export type CapabilityAvailability = 'available' | 'demo_only' | 'unsupported_remote';

export interface RelayUserProfile {
  userId: string;
  nickname: string;
  avatar: string;
  level: number;
  userLevelName: string;
}

export interface RelayOAuthExchangeRequest {
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
}

@ObservedV2
export class RcDevice {
  @Trace deviceId: string = '';
  @Trace alias: string = '';
  @Trace clientVersion: string = '';
  @Trace platform: DevicePlatform = 'unknown';
  @Trace status: DeviceOnlineStatus = 'offline';
  @Trace localBaseUrl: string = '';
  @Trace createdAt: string = '';
  @Trace updatedAt: string = '';
  @Trace lastRemoteAccessAt: string = '';
  @Trace connectionHealth: ConnectionHealthState = ConnectionHealthState.DISCONNECTED;
  @Trace isDemoDevice: boolean = false;
}

export interface DeviceListResponse {
  devices: RcDevice[];
  maxDevices: number;
}

export interface ManagedProviderAuth {
  name: string;
  status: ManagedAuthStatus;
}

export interface ServerAuthSnapshot {
  modelsReady: boolean;
  providersCount: number;
  managedProvider?: ManagedProviderAuth;
}

export interface OAuthLoginStartRequest {
  provider?: string;
  region?: RelayRegion;
}

export interface OAuthLoginFlow {
  flowId: string;
  provider: string;
  status: OAuthFlowStatus;
  verificationUri?: string;
  verificationUriComplete?: string;
  userCode?: string;
  expiresIn?: number;
  interval?: number;
  expiresAt?: string;
  resolvedAt?: string;
  errorMessage?: string;
}

export interface OAuthLoginCancelResult {
  cancelled: boolean;
  status: OAuthFlowStatus;
}

export interface OAuthLogoutResult {
  loggedOut: boolean;
  provider: string;
}

export interface UsageWindowMetric {
  usedRatio: number;
  resetAt?: string;
}

export interface UsageWindows {
  limit5h?: UsageWindowMetric;
  limit7d?: UsageWindowMetric;
  monthTotal?: UsageWindowMetric;
  monthCode?: UsageWindowMetric;
}

export interface ExtraUsageWallet {
  balanceCents: number;
  totalCents: number;
  monthlyChargeLimitEnabled: boolean;
  monthlyChargeLimitCents: number;
  monthlyUsedCents: number;
  currency: string;
}

export interface OAuthQuotaData {
  usages: UsageWindows;
  extraUsage?: ExtraUsageWallet;
}

export interface OAuthUsageResult {
  kind: 'ok' | 'error';
  quota?: OAuthQuotaData;
  message?: string;
  status?: number;
}

export interface OAuthPhoneInfo {
  countryCode: string;
  number: string;
}

export interface OAuthUserInfo {
  userId: string;
  nickname: string;
  status: string;
  region: string;
  userLevel: number;
  userLevelName: string;
  domain: number;
  domainName: string;
  goodsVersion?: number;
  globalId?: string;
  bio?: string;
  avatar?: string;
  username?: string;
  email?: string;
  phone?: OAuthPhoneInfo;
  createdTime?: string;
  lastLoginTime?: string;
}

export interface OAuthUserInfoResult {
  kind: 'ok' | 'error';
  userInfo?: OAuthUserInfo;
  message?: string;
  status?: number;
}

export interface RemoteTunnelConflict {
  pid: number;
  localOrigin: string;
  deviceId: string;
  url: string;
  startedAt: number;
}

export interface RemoteControlTunnelStatus {
  enabled: boolean;
  state: RemoteTunnelState;
  url?: string;
  deviceId?: string;
  deviceName?: string;
  error?: string;
  conflict?: RemoteTunnelConflict;
}

export interface MetaCapabilitiesFlags {
  websocket: boolean;
  fileUpload: boolean;
  fsQuery: boolean;
  mcp: boolean;
  tasks: boolean;
  interactionsList: boolean;
  sessionWait: boolean;
  agentClose: boolean;
  sessionContinue: boolean;
  feedback: boolean;
}

export interface EngineFeatureStatus {
  name: string;
  state: EngineFeatureState;
  metaRawJson?: string;
}

export interface ServerMeta {
  kimiAgentProtocolVersion: string;
  protocolMajorVersion: number;
  protocolTier: ProtocolTier;
  experimentalNotifyUser: boolean;
  experimentalPromptPrediction: boolean;
  experimentalTower: boolean;
  experimentalWaitFor: boolean;
  activeFeatures: string[];
  serverVersion: string;
  product: string;
  capabilities: MetaCapabilitiesFlags;
  serverId: string;
  startedAt: string;
  openInApps: string[];
  dangerousBypassAuth: boolean;
  webTitle?: string;
  experimentalFlags: Record<string, boolean>;
  features: EngineFeatureStatus[];
}

export type ServerMetaInfo = ServerMeta;

export function parseProtocolMajorVersion(version: string): number {
  const match: RegExpExecArray | null = /^v?(\d+)(?:\.\d+){0,2}(?:[-+][0-9A-Za-z.+-]+)?$/i.exec(version.trim());
  const major: number = match === null ? 1 : Number(match[1]);
  return Number.isSafeInteger(major) ? major : 1;
}

export function isProtocolMajorNewer(version: string, supportedMajor: number = 1): boolean {
  return parseProtocolMajorVersion(version) > supportedMajor;
}

export interface BuiltinCapabilityStep {
  id: string;
  state: BuiltinCapabilityStepState;
  detail?: string;
  optional?: boolean;
}

export interface BuiltinCapabilityInstallProgress {
  running: boolean;
  step?: string;
  percent?: number;
  error?: string;
  note?: string;
  confirmationRequired?: 'stop-processes';
}

@ObservedV2
export class BuiltinCapabilityItem {
  @Trace id: string = '';
  @Trace pluginId: string = '';
  @Trace displayName: string = '';
  @Trace description: string = '';
  @Trace supported: boolean = false;
  @Trace state: BuiltinCapabilityState = 'not_installed';
  @Trace version: string = '';
  @Trace steps: BuiltinCapabilityStep[] = [];
  @Trace install: BuiltinCapabilityInstallProgress = { running: false };
}

export type RealtimeChannelState = 'connecting' | 'ready' | 'disconnected' | 'unsupported';

export interface RealtimeChannelReadiness {
  deviceId: string;
  hostId: string;
  state: RealtimeChannelState;
  canWrite: boolean;
  reason?: string;
}

@ObservedV2
export class ServerCapabilities {
  @Trace protocolTier: ProtocolTier = 'unknown';
  @Trace serverVersion: string = '';
  @Trace kimiAgentProtocolVersion: string = '1.0.0';
  @Trace protocolMajorVersion: number = 1;
  @Trace experimentalNotifyUser: boolean = false;
  @Trace experimentalPromptPrediction: boolean = false;
  @Trace experimentalTower: boolean = false;
  @Trace experimentalWaitFor: boolean = false;
  @Trace activeFeatures: string[] = [];
  @Trace product: string = '';
  @Trace websocket: boolean = true;
  @Trace fileUpload: boolean = true;
  @Trace fsQuery: boolean = true;
  @Trace mcp: boolean = true;
  @Trace tasks: boolean = true;
  @Trace interactionsList: boolean = true;
  @Trace sessionWait: boolean = true;
  @Trace agentClose: boolean = false;
  @Trace sessionContinue: boolean = false;
  @Trace feedback: boolean = false;
  @Trace sideChatBtw: CapabilityAvailability = 'available';
  @Trace sshHosts: CapabilityAvailability = 'available';
  @Trace towerMode: boolean = false;
  @Trace taskOutputStream: CapabilityAvailability = 'available';
  @Trace interactiveTerminal: CapabilityAvailability = 'unsupported_remote';
  @Trace remoteBrowser: CapabilityAvailability = 'unsupported_remote';
  @Trace kimiWebBridgeState: BuiltinCapabilityState = 'not_installed';
  @Trace kimiCuState: BuiltinCapabilityState = 'not_installed';

  needsHostUpgrade(): boolean {
    return this.protocolTier === 'legacy_2_4';
  }
}
