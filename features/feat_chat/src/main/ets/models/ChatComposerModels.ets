import {
  InjectedChatPrompt,
  ModelAliasItem,
  ModelSwitchConfirmConfig,
  ModelSwitchConfirmRule,
  PermissionMode,
  PromptContentPart,
  PromptQueueItem,
  QuoteRef,
  RealtimeChannelReadiness,
  ThinkingEffort,
  ThinkingSpec,
  composerAttachmentId,
  describeChannelReadiness,
  extractComposerDisplayText,
  matchesSourceHost,
  normalizeChatMarkdownTarget,
  parseQuoteRefs,
  permissionModeLabel,
  quoteChipLabel,
  resolveThinkingSpec,
  sanitizeComposerProtocolText,
  scanChatMarkdownLinks,
  stripQuoteMarkers,
  thinkingEffortLabel,
  unwrapInjectedChatPrompt
} from '@kimi/core_network';

export { permissionModeLabel, thinkingEffortLabel };

export type ComposerChipKind = 'file' | 'upload' | 'skill' | 'session';

export type ThinkingEffortKey = ThinkingEffort;

export type ComposerSheetView =
  | 'root'
  | 'computer_files'
  | 'phone_upload'
  | 'model'
  | 'thinking'
  | 'permission';

export type ComputerFileTab = 'recent' | 'browse' | 'search';

export interface ThinkingEffortOption {
  key: ThinkingEffortKey;
  label: string;
  hint: string;
}

export const THINKING_EFFORT_OPTIONS: ThinkingEffortOption[] = [
  { key: 'off', label: '关', hint: '最快响应，仅适用于可关闭思考的模型' },
  { key: 'on', label: '开启', hint: '启用模型内置思考能力' },
  { key: 'low', label: '低', hint: '轻量推理，适合简单问答与格式调整' },
  { key: 'medium', label: '中', hint: '均衡推理，适合常规代码修改与排查' },
  { key: 'high', label: '高', hint: '深度推理，兼顾质量与速度' },
  { key: 'xhigh', label: '超高', hint: '更高深度推理，适合多步骤复杂改动' },
  { key: 'max', label: '最大', hint: '最强推理预算，适合复杂重构与架构决策' }
];

const FALLBACK_THINKING_SPEC: ThinkingSpec = {
  efforts: ['off', 'low', 'high', 'max'],
  defaultEffort: 'high',
  canDisable: true
};

export function matchesChatSourceHost(sourceHostId: string | undefined, expectedHostId: string): boolean {
  return matchesSourceHost(sourceHostId, expectedHostId);
}

export function describeChatChannelReadiness(readiness: RealtimeChannelReadiness): string {
  return describeChannelReadiness(readiness);
}

export interface PermissionModeOption {
  mode: PermissionMode;
  label: string;
  hint: string;
}

// Protocol semantics: manual = 始终询问, yolo = 必要时询问, auto = 完全自动.
export const PERMISSION_MODE_OPTIONS: PermissionModeOption[] = [
  { mode: 'manual', label: '始终询问', hint: '仅自动读取，其余操作逐一向你确认' },
  { mode: 'yolo', label: '必要时询问', hint: '自动完成常规修改和命令；高危操作、提问和计划仍会问你' },
  { mode: 'auto', label: '完全自动', hint: '所有操作和判断自动完成；只有计划模式下的计划仍会等你审阅' }
];

export function formatModelThinkingSummary(modelLabel: string, thinking: string, spec?: ThinkingSpec): string {
  const resolved: string = thinking.length > 0 ? thinking : (spec !== undefined ? spec.defaultEffort : '');
  if (resolved.length === 0) {
    return modelLabel;
  }
  const label: string = thinkingEffortLabel(resolved);
  if (resolved === 'off') {
    return `${modelLabel} · 思考${label}`;
  }
  return `${modelLabel} · ${label}思考`;
}

@ObservedV2
export class ComposerChip {
  @Trace chipId: string = '';
  @Trace kind: ComposerChipKind = 'file';
  @Trace label: string = '';
  @Trace value: string = '';
  @Trace badge: string = '';
  @Trace size: number = 0;
  @Trace comment: string = '';
  @Trace workspaceId: string = '';

  constructor(
    kind: ComposerChipKind,
    label: string,
    value: string,
    chipId: string,
    badge: string = '',
    size: number = 0,
    comment: string = '',
    workspaceId: string = ''
  ) {
    this.kind = kind;
    this.label = label;
    this.value = value;
    this.chipId = chipId;
    this.badge = badge;
    this.size = size;
    this.comment = comment;
    this.workspaceId = workspaceId;
  }
}

export function fileBaseName(path: string): string {
  const segments: string[] = path.split('/');
  return segments.length > 0 && segments[segments.length - 1].length > 0
    ? segments[segments.length - 1]
    : path;
}

export function buildFileChip(path: string): ComposerChip {
  return new ComposerChip('file', fileBaseName(path), path, `file-${path}`);
}

export function buildSessionChip(workspaceId: string, sessionId: string, title: string, workspaceName: string): ComposerChip {
  return new ComposerChip('session', title || sessionId, sessionId, JSON.stringify(['session', workspaceId, sessionId]),
    workspaceName, 0, '', workspaceId);
}

export class ModelOptionEntry {
  readonly modelId: string;
  readonly displayName: string;
  readonly provider: string;
  readonly maxContextSize: number;
  readonly thinkingSpec: ThinkingSpec;
  readonly supportEfforts: ThinkingEffort[];
  readonly defaultEffort: ThinkingEffort;

  constructor(item: ModelAliasItem) {
    this.modelId = item.model;
    this.displayName = item.displayName !== undefined && item.displayName.length > 0
      ? item.displayName
      : item.model;
    this.provider = item.provider;
    this.maxContextSize = item.maxContextSize;
    this.thinkingSpec = resolveThinkingSpec(item);
    this.supportEfforts = this.thinkingSpec.efforts.slice();
    this.defaultEffort = this.thinkingSpec.defaultEffort;
  }

  get contextLabel(): string {
    if (this.maxContextSize >= 1000) {
      return `${Math.round(this.maxContextSize / 1000)}K`;
    }
    return `${this.maxContextSize}`;
  }

  // Compact label for the single quiet text line in the composer control row.
  get shortName(): string {
    let name: string = this.displayName;
    name = name.replace('Kimi ', '');
    name = name.replace('DeepSeek ', '');
    return name;
  }
}

export function findModelOption(options: ModelOptionEntry[], modelId: string): ModelOptionEntry | undefined {
  for (let i = 0; i < options.length; i++) {
    if (options[i].modelId === modelId) {
      return options[i];
    }
  }
  return undefined;
}

// One rendered block of the model picker: the favorites block first, then one block per provider.
export class ModelGroupSection {
  readonly key: string;
  readonly title: string;
  readonly isFavorites: boolean;
  readonly models: ModelOptionEntry[];
  readonly totalCount: number;

  constructor(key: string, title: string, isFavorites: boolean, models: ModelOptionEntry[],
    totalCount: number) {
    this.key = key;
    this.title = title;
    this.isFavorites = isFavorites;
    this.models = models;
    this.totalCount = totalCount;
  }
}

// Provider ids arrive lowercase from the protocol; the picker shows a readable brand name.
export function providerDisplayName(provider: string): string {
  if (provider.length === 0) {
    return '其他';
  }
  if (provider === 'kimi') {
    return 'Kimi';
  }
  if (provider === 'deepseek') {
    return 'DeepSeek';
  }
  return provider.charAt(0).toUpperCase() + provider.substring(1);
}

export function modelMatchesQuery(model: ModelOptionEntry, query: string): boolean {
  const needle: string = query.trim().toLowerCase();
  if (needle.length === 0) {
    return true;
  }
  return model.displayName.toLowerCase().indexOf(needle) >= 0
    || model.modelId.toLowerCase().indexOf(needle) >= 0
    || model.provider.toLowerCase().indexOf(needle) >= 0;
}

// Favorites keep the user's own order and are never duplicated in their provider block.
export function buildModelSections(
  models: ModelOptionEntry[],
  favoriteIds: string[],
  query: string
): ModelGroupSection[] {
  const favoriteEntries: ModelOptionEntry[] = [];
  const providerEntries: ModelOptionEntry[] = [];
  for (let i = 0; i < models.length; i++) {
    const model: ModelOptionEntry = models[i];
    if (!modelMatchesQuery(model, query)) {
      continue;
    }
    if (favoriteIds.indexOf(model.modelId) >= 0) {
      favoriteEntries.push(model);
    } else {
      providerEntries.push(model);
    }
  }
  favoriteEntries.sort((left: ModelOptionEntry, right: ModelOptionEntry) =>
    favoriteIds.indexOf(left.modelId) - favoriteIds.indexOf(right.modelId));

  const sections: ModelGroupSection[] = [];
  if (favoriteEntries.length > 0) {
    sections.push(new ModelGroupSection('favorites', '收藏', true, favoriteEntries,
      favoriteEntries.length));
  }
  const providerNames: string[] = [];
  for (let i = 0; i < providerEntries.length; i++) {
    const provider: string = providerEntries[i].provider;
    if (providerNames.indexOf(provider) < 0) {
      providerNames.push(provider);
    }
  }
  for (let i = 0; i < providerNames.length; i++) {
    const provider: string = providerNames[i];
    const grouped: ModelOptionEntry[] = [];
    for (let m = 0; m < providerEntries.length; m++) {
      if (providerEntries[m].provider === provider) {
        grouped.push(providerEntries[m]);
      }
    }
    sections.push(new ModelGroupSection(`provider:${provider}`, providerDisplayName(provider), false,
      grouped, grouped.length));
  }
  return sections;
}

export function resolveModelThinkingSpec(
  option: ModelOptionEntry | undefined,
  overrideSpec?: ThinkingSpec
): ThinkingSpec {
  if (overrideSpec !== undefined) {
    return overrideSpec;
  }
  if (option !== undefined) {
    return option.thinkingSpec;
  }
  return FALLBACK_THINKING_SPEC;
}

export function resolveAllowedEfforts(
  option: ModelOptionEntry | undefined,
  overrideSpec?: ThinkingSpec
): ThinkingEffort[] {
  return resolveModelThinkingSpec(option, overrideSpec).efforts.slice();
}

export function resolveVisibleThinkingOptions(allowedEfforts: string[]): ThinkingEffortOption[] {
  if (allowedEfforts.length === 0) {
    return THINKING_EFFORT_OPTIONS.slice();
  }
  const result: ThinkingEffortOption[] = [];
  for (let i: number = 0; i < THINKING_EFFORT_OPTIONS.length; i++) {
    const option: ThinkingEffortOption = THINKING_EFFORT_OPTIONS[i];
    if (allowedEfforts.indexOf(option.key) >= 0) {
      result.push(option);
    }
  }
  return result.length > 0 ? result : THINKING_EFFORT_OPTIONS.slice();
}

export function selectThinkingEffortForModel(spec: ThinkingSpec, currentEffort: string): ThinkingEffort {
  if (currentEffort.length > 0 && spec.efforts.indexOf(currentEffort as ThinkingEffort) >= 0) {
    return currentEffort as ThinkingEffort;
  }
  if (spec.efforts.indexOf(spec.defaultEffort) >= 0) {
    return spec.defaultEffort;
  }
  return spec.efforts.length > 0 ? spec.efforts[0] : 'off';
}

export function promoteEffortForModel(
  option: ModelOptionEntry | undefined,
  currentEffort: string,
  overrideSpec?: ThinkingSpec
): ThinkingEffort {
  return selectThinkingEffortForModel(resolveModelThinkingSpec(option, overrideSpec), currentEffort);
}

export function findSwitchRule(
  config: ModelSwitchConfirmConfig,
  fromModel: string,
  toModel: string
): ModelSwitchConfirmRule | undefined {
  if (!config.enable) {
    return undefined;
  }
  for (let i = 0; i < config.rules.length; i++) {
    const rule: ModelSwitchConfirmRule = config.rules[i];
    if (rule.from === fromModel && rule.to.indexOf(toModel) >= 0) {
      return rule;
    }
  }
  return undefined;
}

export function promptTextOf(parts: PromptContentPart[]): string {
  const chunks: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    const part: PromptContentPart = parts[i];
    if (part.type === 'text') {
      chunks.push(part.text);
    } else if (part.type === 'file') {
      chunks.push(`[附件] ${part.name}`);
    } else if (part.type === 'image') {
      chunks.push(`[图片] ${part.name ?? 'image'}`);
    } else if (part.type === 'video') {
      chunks.push(`[视频] ${part.name ?? 'video'}`);
    }
  }
  return chunks.join('\n').trim();
}

function promptTextPartsRaw(content: PromptContentPart[]): string {
  const chunks: string[] = [];
  for (const part of content) {
    if (part.type === 'text') {
      chunks.push(part.text);
    }
  }
  return chunks.join('\n');
}

function hasPromptAttachments(content: PromptContentPart[]): boolean {
  for (const part of content) {
    if (part.type === 'file' || part.type === 'image' || part.type === 'video') {
      return true;
    }
    if (part.type === 'text' && part.text.indexOf('](') >= 0) {
      for (const link of scanChatMarkdownLinks(part.text)) {
        if (composerAttachmentId(normalizeChatMarkdownTarget(link.target)).length > 0) {
          return true;
        }
      }
    }
  }
  return false;
}

function promptMetadataPreview(metadataRawJson?: string): string {
  if (metadataRawJson === undefined || metadataRawJson.length === 0) {
    return '';
  }
  const extracted: string = extractComposerDisplayText(metadataRawJson);
  if (extracted.length === 0) {
    return '';
  }
  const cleaned: string = sanitizeComposerProtocolText(stripQuoteMarkers(extracted));
  if (cleaned.length > 0) {
    return cleaned;
  }
  const quotes: QuoteRef[] = parseQuoteRefs(extracted);
  return quotes.length > 0 ? `引用：${quoteChipLabel(quotes[0], 36)}` : '';
}

export function promptContentPreview(content: PromptContentPart[], quoteRefs: QuoteRef[] = []): string {
  const raw: string = promptTextPartsRaw(content);
  const hasAttachments: boolean = hasPromptAttachments(content);
  const injected: InjectedChatPrompt | undefined = unwrapInjectedChatPrompt(raw);
  if (injected !== undefined && (injected.kind === 'injection' || injected.kind === 'task')) {
    if (quoteRefs.length > 0) {
      return `引用：${quoteChipLabel(quoteRefs[0], 36)}`;
    }
    return hasAttachments ? '（仅包含附件）' : '';
  }
  const source: string = injected !== undefined ? injected.text : raw;
  const cleaned: string = sanitizeComposerProtocolText(stripQuoteMarkers(source));
  if (cleaned.length > 0) {
    return cleaned;
  }
  const quotes: QuoteRef[] = quoteRefs.length > 0 ? quoteRefs : parseQuoteRefs(source);
  if (quotes.length > 0) {
    return `引用：${quoteChipLabel(quotes[0], 36)}`;
  }
  return hasAttachments ? '（仅包含附件）' : '';
}

export function promptPreview(item: PromptQueueItem): string {
  const preferred: string = promptMetadataPreview(item.metadataRawJson);
  const body: string = preferred.length > 0 ? preferred : promptContentPreview(item.content);
  const flattened: string = body.replace(/\s+/g, ' ').trim();
  return flattened.length > 48 ? `${flattened.substring(0, 48)}…` : flattened;
}

export function isVisibleRemotePrompt(item: PromptQueueItem): boolean {
  return promptPreview(item).length > 0;
}
