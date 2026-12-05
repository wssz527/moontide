import { PermissionMode } from './ProtocolEnvelope';

export type ProviderWireType =
  | 'kimi'
  | 'openai'
  | 'openai_responses'
  | 'anthropic'
  | 'bedrock'
  | 'google-genai'
  | 'vertexai';

export type ProviderConnectionStatus = 'connected' | 'error' | 'unconfigured';

export type SkillSource = string;

export type McpExecutorKind = 'local' | 'kaos';

export interface LocalizedMessageText {
  en: string;
  zh: string;
}

export interface ModelUpgradeNotice {
  model: string;
  migrationMarkdown: string;
  retirementAt?: string;
}

export interface ModelAliasItem {
  provider: string;
  model: string;
  displayName?: string;
  maxContextSize: number;
  capabilities: string[];
  supportEfforts: string[];
  defaultEffort?: string;
  adaptiveThinking?: boolean;
  upgrade?: ModelUpgradeNotice;
}

export type ThinkingEffort = 'off' | 'on' | 'low' | 'medium' | 'high' | 'xhigh' | 'max';

export interface ThinkingSpec {
  efforts: ThinkingEffort[];
  defaultEffort: ThinkingEffort;
  canDisable: boolean;
}

const THINKING_EFFORT_ORDER: ThinkingEffort[] = ['off', 'on', 'low', 'medium', 'high', 'xhigh', 'max'];

function isThinkingEffort(value: string): boolean {
  return THINKING_EFFORT_ORDER.indexOf(value as ThinkingEffort) >= 0;
}

export function resolveThinkingSpec(item?: ModelAliasItem): ThinkingSpec {
  if (item === undefined) {
    return { efforts: ['off'], defaultEffort: 'off', canDisable: false };
  }
  const alwaysThinking: boolean = item.capabilities.indexOf('always_thinking') >= 0;
  const supportsThinking: boolean = alwaysThinking || item.adaptiveThinking === true ||
    item.capabilities.indexOf('thinking') >= 0;
  if (!supportsThinking) {
    return { efforts: ['off'], defaultEffort: 'off', canDisable: false };
  }

  const canDisable: boolean = !alwaysThinking;
  const concreteEfforts: ThinkingEffort[] = [];
  THINKING_EFFORT_ORDER.forEach((effort: ThinkingEffort): void => {
    if (effort !== 'off' && item.supportEfforts.indexOf(effort) >= 0) {
      concreteEfforts.push(effort);
    }
  });

  const efforts: ThinkingEffort[] = [];
  if (concreteEfforts.length === 0) {
    if (canDisable) {
      efforts.push('off');
    }
    efforts.push('on');
  } else {
    if (canDisable) {
      efforts.push('off');
    }
    concreteEfforts.forEach((effort: ThinkingEffort): void => {
      efforts.push(effort);
    });
  }

  const requestedDefault: string = item.defaultEffort ?? '';
  let defaultEffort: ThinkingEffort;
  if (isThinkingEffort(requestedDefault) && efforts.indexOf(requestedDefault as ThinkingEffort) >= 0) {
    defaultEffort = requestedDefault as ThinkingEffort;
  } else if (item.supportEfforts.length > 0) {
    const medianCandidate: string = item.supportEfforts[Math.floor(item.supportEfforts.length / 2)];
    if (isThinkingEffort(medianCandidate) && efforts.indexOf(medianCandidate as ThinkingEffort) >= 0) {
      defaultEffort = medianCandidate as ThinkingEffort;
    } else {
      defaultEffort = efforts[Math.floor(efforts.length / 2)];
    }
  } else {
    defaultEffort = efforts[Math.floor(efforts.length / 2)];
  }
  return { efforts: efforts, defaultEffort: defaultEffort, canDisable: canDisable };
}

export interface SetDefaultModelResult {
  defaultModel: string;
  model: ModelAliasItem;
}

export interface ModelSwitchConfirmRule {
  from: string;
  to: string[];
  sessionType: string;
  hint: LocalizedMessageText;
  warning?: LocalizedMessageText;
}

export interface ModelSwitchConfirmConfig {
  enable: boolean;
  rules: ModelSwitchConfirmRule[];
}

export interface ProviderItem {
  id: string;
  type: string;
  baseUrl?: string;
  defaultModel?: string;
  apiKeyEnv?: string;
  hasApiKey: boolean;
  status: ProviderConnectionStatus;
  models: string[];
  apiKey?: string;
}

export interface ProviderModelSpec {
  model: string;
  maxContextSize: number;
  displayName?: string;
  capabilities?: string[];
  supportEfforts?: string[];
  defaultEffort?: string;
}

export interface ProviderSaveRequest {
  id?: string;
  newId?: string;
  type: ProviderWireType;
  apiKey?: string;
  apiKeyEnv?: string;
  baseUrl?: string;
  defaultModel?: string;
  models: ProviderModelSpec[];
}

export interface ProviderRefreshChangedItem {
  providerId: string;
  providerName: string;
  added: string[];
  removed: string[];
}

export interface ProviderRefreshFailedItem {
  provider: string;
  reason: string;
}

export interface ProviderRetiredDefault {
  from: string;
  to: string;
  fromDisplayName: string;
}

export interface ProviderRefreshResult {
  changed: ProviderRefreshChangedItem[];
  unchanged: string[];
  failed: ProviderRefreshFailedItem[];
  retiredDefault?: ProviderRetiredDefault;
}

export interface CatalogProviderItem {
  id: string;
  name: string;
  wireType: ProviderWireType;
  baseUrl: string;
  guessed: boolean;
  needsBaseUrl: boolean;
  rejected: boolean;
  rejectReason: string;
  envKey: string;
  models: ProviderModelSpec[];
}

export interface ConfigProviderEntry {
  type: string;
  baseUrl?: string;
  defaultModel?: string;
  apiKeyEnv?: string;
  hasApiKey: boolean;
}

export interface ConfigThinkingSetting {
  enabled?: boolean;
  effort?: string;
}

export interface ConfigSecondaryModelSetting {
  defaultModel?: string;
  models?: Record<string, string>;
}

export interface ConfigHookRule {
  event?: string;
  matcher?: string;
  command?: string;
  timeoutMs?: number;
  enabled?: boolean;
  rawJson?: string;
}

export interface ConfigWarningItem {
  domain?: string;
  message: string;
}

export interface GlobalConfigSnapshot {
  providers: Record<string, ConfigProviderEntry>;
  defaultProvider?: string;
  defaultModel?: string;
  modelsRawJson?: string;
  thinking?: ConfigThinkingSetting;
  planMode?: boolean;
  yolo?: boolean;
  defaultPermissionMode?: PermissionMode;
  defaultPlanMode: boolean;
  autoSessionTitle: boolean;
  permissionRawJson?: string;
  hooks: ConfigHookRule[];
  servicesRawJson?: string;
  mergeAllAvailableSkills?: boolean;
  extraSkillDirs: string[];
  loopControlRawJson?: string;
  backgroundRawJson?: string;
  subagentRawJson?: string;
  secondaryModel?: ConfigSecondaryModelSetting;
  experimental: Record<string, boolean>;
  experimentalNotifyUser: boolean;
  experimentalPromptPrediction: boolean;
  experimentalTower: boolean;
  experimentalToolSelect: boolean;
  thinkingEnabled: boolean;
  thinkingEffort: string;
  secondaryDefaultModel: string;
  secondaryModelsRawJson: string;
  telemetry: boolean;
  disableFeedbackSurvey: boolean;
  rawConfigJson?: string;
}

export interface GlobalConfigPatch {
  providersRawJson?: string;
  defaultProvider?: string;
  defaultModel?: string;
  modelsRawJson?: string;
  thinking?: ConfigThinkingSetting;
  planMode?: boolean;
  yolo?: boolean;
  defaultPermissionMode?: PermissionMode;
  defaultPlanMode?: boolean;
  autoSessionTitle?: boolean;
  permissionRawJson?: string;
  hooks?: ConfigHookRule[];
  servicesRawJson?: string;
  mergeAllAvailableSkills?: boolean;
  extraSkillDirs?: string[];
  loopControlRawJson?: string;
  backgroundRawJson?: string;
  subagentRawJson?: string;
  secondaryModel?: ConfigSecondaryModelSetting;
  secondaryDefaultModel?: string;
  secondaryModelsRawJson?: string;
  experimental?: Record<string, boolean>;
  experimentalNotifyUser?: boolean;
  experimentalPromptPrediction?: boolean;
  thinkingEnabled?: boolean;
  thinkingEffort?: string;
  telemetry?: boolean;
  disableFeedbackSurvey?: boolean;
}

export interface SkillItem {
  name: string;
  description: string;
  path: string;
  source: SkillSource;
  workspaceDir?: string;
  type?: string;
  disableModelInvocation?: boolean;
  scopes?: string[];
}

export interface ActivateSkillRequest {
  path?: string;
  args?: string;
  promptId?: string;
  metadataRawJson?: string;
}

export interface ActivateSkillResult {
  activated: boolean;
  skillName: string;
}

export interface McpStdioServerConfig {
  transport: 'stdio';
  command: string;
  args?: string[];
  env?: Record<string, string>;
  cwd?: string;
  executor?: McpExecutorKind;
  environmentId?: string;
  runtimeId?: string;
  enabled?: boolean;
  deferred?: boolean;
  startupTimeoutMs?: number;
  toolTimeoutMs?: number;
  enabledTools?: string[];
  disabledTools?: string[];
  envKeys?: string[];
}

export interface McpRemoteServerConfig {
  transport: 'http' | 'sse';
  url: string;
  headers?: Record<string, string>;
  auth?: 'oauth';
  bearerTokenEnvVar?: string;
  enabled?: boolean;
  deferred?: boolean;
  startupTimeoutMs?: number;
  toolTimeoutMs?: number;
  enabledTools?: string[];
  disabledTools?: string[];
  headerKeys?: string[];
}

export type McpServerConfig = McpStdioServerConfig | McpRemoteServerConfig;

export interface McpServerEntry {
  name: string;
  config: McpServerConfig;
  source: string;
  origin: string;
  mutable: boolean;
}

export interface McpServerCreateRequest {
  name: string;
  config: McpServerConfig;
}
