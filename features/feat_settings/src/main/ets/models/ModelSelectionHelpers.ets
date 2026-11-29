import { GroupedSearchListGroup, GroupedSearchListItem } from '@kimi/core_design';
import {
  ConfigThinkingSetting,
  GlobalConfigPatch,
  GlobalConfigSnapshot,
  ModelAliasItem,
  ThinkingEffort,
  ThinkingSpec
} from '@kimi/core_network';
import {
  formatContextSize,
  parseThinkingEffortChoice,
  SegmentedOption,
  thinkingEffortLabel
} from './SettingsUiTypes';

export type ModelSelectionMode = 'default' | 'secondary';

export interface ThinkingDisplayState {
  selectedValue: string;
  badgeLabel: string;
  caption: string;
  isConfigured: boolean;
  isModelSupported: boolean;
}

export function buildThinkingEffortOptions(spec: ThinkingSpec): SegmentedOption[] {
  const options: SegmentedOption[] = [];
  for (let i: number = 0; i < spec.efforts.length; i++) {
    const effort: ThinkingEffort = spec.efforts[i];
    options.push({
      value: effort,
      label: thinkingEffortLabel(effort)
    });
  }
  return options;
}

export function resolveThinkingWriteTarget(picked: ThinkingEffort, spec: ThinkingSpec): ThinkingEffort {
  if (picked === 'on') {
    return spec.defaultEffort;
  }
  return picked;
}

export function buildThinkingConfigPatch(target: ThinkingEffort): GlobalConfigPatch {
  if (target === 'off') {
    return {
      thinking: { enabled: false },
      thinkingEnabled: false,
      thinkingEffort: 'off'
    };
  }
  if (target === 'on') {
    return {
      thinking: { enabled: true },
      thinkingEnabled: true,
      thinkingEffort: 'on'
    };
  }
  return {
    thinking: { enabled: true, effort: target },
    thinkingEnabled: true,
    thinkingEffort: target
  };
}

export function doesRawThinkingConfirmTarget(
  snapshot: GlobalConfigSnapshot,
  target: ThinkingEffort,
  spec: ThinkingSpec
): boolean {
  const raw: ConfigThinkingSetting | undefined = snapshot.thinking;
  if (raw === undefined) {
    return false;
  }
  if (target === 'off') {
    return raw.enabled === false;
  }
  if (raw.enabled !== true) {
    return false;
  }
  const rawEffort: string = (raw.effort ?? '').trim().toLowerCase();
  if (target === 'on') {
    return spec.defaultEffort === 'on' && (rawEffort.length === 0 || rawEffort === 'on');
  }
  return rawEffort === target;
}

export function resolveThinkingDisplayState(
  snapshot: GlobalConfigSnapshot | undefined,
  spec: ThinkingSpec
): ThinkingDisplayState {
  const modelSupportsThinking: boolean = spec.efforts.some((effort: ThinkingEffort): boolean => effort !== 'off');
  if (!modelSupportsThinking) {
    return {
      selectedValue: 'off',
      badgeLabel: '不支持',
      caption: '当前默认模型不支持思考模式。',
      isConfigured: snapshot?.thinking !== undefined,
      isModelSupported: false
    };
  }

  const raw: ConfigThinkingSetting | undefined = snapshot?.thinking;
  if (raw === undefined) {
    return {
      selectedValue: '',
      badgeLabel: '未设置',
      caption: `电脑尚未写入默认思考强度（模型默认 ${thinkingEffortLabel(spec.defaultEffort)}）；点选下方档位后将保存配置。`,
      isConfigured: false,
      isModelSupported: true
    };
  }

  if (raw.enabled === false) {
    if (spec.efforts.indexOf('off') >= 0) {
      return {
        selectedValue: 'off',
        badgeLabel: '关',
        caption: '新建会话默认关闭思考；点选其他档位可开启并写入具体强度。',
        isConfigured: true,
        isModelSupported: true
      };
    }
    return {
      selectedValue: '',
      badgeLabel: '关（模型强制思考）',
      caption: '电脑配置为关闭思考，但当前默认模型始终开启思考；点选下方档位可写入支持的强度。',
      isConfigured: true,
      isModelSupported: true
    };
  }

  if (raw.enabled === true) {
    const rawEffort: string = (raw.effort ?? '').trim();
    const normalized: string = rawEffort.toLowerCase();
    if (normalized.length === 0 || normalized === 'on') {
      if (spec.efforts.indexOf('on') >= 0) {
        return {
          selectedValue: 'on',
          badgeLabel: '开启',
          caption: '控制新建会话的默认思考开关；当前默认模型仅支持开关模式。',
          isConfigured: true,
          isModelSupported: true
        };
      }
      return {
        selectedValue: '',
        badgeLabel: '开启（未指定档位）',
        caption: '电脑当前仅配置为开启思考（on），未指定具体档位；点选下方档位将写入具体思考强度。',
        isConfigured: true,
        isModelSupported: true
      };
    }

    const parsed: ThinkingEffort | undefined = parseThinkingEffortChoice(normalized);
    if (parsed !== undefined && parsed !== 'off' && parsed !== 'on') {
      if (spec.efforts.indexOf(parsed) >= 0) {
        return {
          selectedValue: parsed,
          badgeLabel: thinkingEffortLabel(parsed),
          caption: '控制新建会话的默认推理深度；可选档位随当前默认模型能力变化。',
          isConfigured: true,
          isModelSupported: true
        };
      }
      return {
        selectedValue: '',
        badgeLabel: `${thinkingEffortLabel(parsed)}（当前模型不支持）`,
        caption: `电脑配置为「${thinkingEffortLabel(parsed)}」，但当前默认模型不支持该档位；点选下方档位可更新配置。`,
        isConfigured: true,
        isModelSupported: true
      };
    }

    return {
      selectedValue: '',
      badgeLabel: `未知（${rawEffort}）`,
      caption: '电脑返回了未识别的思考强度值；点选下方档位可覆盖为有效配置。',
      isConfigured: true,
      isModelSupported: true
    };
  }

  return {
    selectedValue: '',
    badgeLabel: '未确认',
    caption: '电脑返回的思考配置缺少开关字段；点选下方档位可写入明确配置。',
    isConfigured: false,
    isModelSupported: true
  };
}

export function extractSecondaryModelPool(snapshot: GlobalConfigSnapshot | undefined): Record<string, string> {
  const result: Record<string, string> = {};
  const source: Record<string, string> | undefined = snapshot?.secondaryModel?.models;
  if (source === undefined) {
    return result;
  }
  const keys: string[] = Object.keys(source);
  for (let i: number = 0; i < keys.length; i++) {
    const rawKey: string = keys[i];
    const trimmedKey: string = rawKey.trim();
    if (trimmedKey.length === 0 || trimmedKey === '__proto__') {
      continue;
    }
    const rawDesc: string = source[rawKey] ?? '';
    result[trimmedKey] = rawDesc.trim();
  }
  return result;
}

export function resolveSecondaryDefaultModelId(snapshot: GlobalConfigSnapshot | undefined): string {
  if (snapshot === undefined) {
    return '';
  }
  const rawDefault: string = (snapshot.secondaryModel?.defaultModel ?? '').trim();
  if (rawDefault.length > 0) {
    return rawDefault;
  }
  return snapshot.secondaryDefaultModel.trim();
}

export function isModelInSecondaryPool(pool: Record<string, string>, modelId: string): boolean {
  const trimmed: string = modelId.trim();
  if (trimmed.length === 0) {
    return false;
  }
  return Object.keys(pool).indexOf(trimmed) >= 0;
}

export function resolveSecondaryModelDisplayName(
  models: ModelAliasItem[],
  pool: Record<string, string>,
  modelId: string
): string {
  const trimmed: string = modelId.trim();
  if (trimmed.length === 0) {
    return '';
  }
  const matched: ModelAliasItem | undefined = models.find(
    (item: ModelAliasItem): boolean => item.model === trimmed
  );
  if (matched !== undefined) {
    const display: string = (matched.displayName ?? '').trim();
    if (display.length > 0) {
      return display;
    }
  }
  const poolKeys: string[] = Object.keys(pool);
  if (poolKeys.indexOf(trimmed) >= 0) {
    const desc: string = (pool[trimmed] ?? '').trim();
    if (desc.length > 0 && desc.length <= 28) {
      return desc;
    }
  }
  return trimmed;
}

interface ProviderBucket {
  key: string;
  title: string;
  items: GroupedSearchListItem[];
}

function inferProviderFromModelId(modelId: string): string {
  const slash: number = modelId.indexOf('/');
  if (slash > 0) {
    const prefix: string = modelId.substring(0, slash).trim();
    if (prefix.length > 0) {
      return prefix;
    }
  }
  return '模型池';
}

function assembleGroupedModelList(
  buckets: ProviderBucket[],
  favorites: GroupedSearchListItem[],
  selectedProviderKey: string
): GroupedSearchListGroup[] {
  const groups: GroupedSearchListGroup[] = [];
  if (favorites.length > 0) {
    groups.push({
      key: 'favorites',
      title: '收藏',
      items: favorites,
      initiallyExpanded: true
    });
  }
  for (let i: number = 0; i < buckets.length; i++) {
    const bucket: ProviderBucket = buckets[i];
    const isSelectedProvider: boolean = selectedProviderKey.length > 0 && bucket.key === selectedProviderKey;
    const expandFirstFallback: boolean = selectedProviderKey.length === 0 && favorites.length === 0 && i === 0;
    groups.push({
      key: `provider:${bucket.key}`,
      title: bucket.title,
      items: bucket.items,
      initiallyExpanded: isSelectedProvider || expandFirstFallback
    });
  }
  return groups;
}

export function buildDefaultModelGroups(
  models: ModelAliasItem[],
  selectedModelId: string,
  favoriteModelIds: string[],
  disabled: boolean = false
): GroupedSearchListGroup[] {
  const selectedTrimmed: string = selectedModelId.trim();
  const favoriteSet: Set<string> = new Set<string>(favoriteModelIds);
  const bucketMap: Map<string, ProviderBucket> = new Map<string, ProviderBucket>();
  const buckets: ProviderBucket[] = [];
  const favorites: GroupedSearchListItem[] = [];
  let selectedProviderKey: string = '';

  for (let i: number = 0; i < models.length; i++) {
    const model: ModelAliasItem = models[i];
    const providerKey: string = model.provider.trim().length > 0 ? model.provider.trim() : '其他供应商';
    let bucket: ProviderBucket | undefined = bucketMap.get(providerKey);
    if (bucket === undefined) {
      bucket = { key: providerKey, title: providerKey, items: [] };
      bucketMap.set(providerKey, bucket);
      buckets.push(bucket);
    }
    const display: string = (model.displayName ?? '').trim();
    const title: string = display.length > 0 ? display : model.model;
    const contextText: string = formatContextSize(model.maxContextSize);
    const subtitle: string = title !== model.model ? `${contextText} · ${model.model}` : contextText;
    const selected: boolean = model.model === selectedTrimmed;
    const favorite: boolean = favoriteSet.has(model.model);
    if (selected) {
      selectedProviderKey = providerKey;
    }
    const item: GroupedSearchListItem = {
      key: model.model,
      title: title,
      subtitle: subtitle,
      searchText: `${providerKey} ${model.model} ${display} ${model.capabilities.join(' ')} ${model.supportEfforts.join(' ')}`,
      selected: selected,
      favorite: favorite,
      disabled: disabled
    };
    bucket.items.push(item);
    if (favorite) {
      favorites.push(item);
    }
  }

  return assembleGroupedModelList(buckets, favorites, selectedProviderKey);
}

export function buildSecondaryModelGroups(
  models: ModelAliasItem[],
  pool: Record<string, string>,
  selectedModelId: string,
  favoriteModelIds: string[],
  disabled: boolean = false
): GroupedSearchListGroup[] {
  const poolKeys: string[] = Object.keys(pool);
  if (poolKeys.length === 0) {
    return [];
  }
  const selectedTrimmed: string = selectedModelId.trim();
  const favoriteSet: Set<string> = new Set<string>(favoriteModelIds);
  const modelById: Map<string, ModelAliasItem> = new Map<string, ModelAliasItem>();
  for (let i: number = 0; i < models.length; i++) {
    modelById.set(models[i].model, models[i]);
  }

  const bucketMap: Map<string, ProviderBucket> = new Map<string, ProviderBucket>();
  const buckets: ProviderBucket[] = [];
  const favorites: GroupedSearchListItem[] = [];
  let selectedProviderKey: string = '';

  for (let i: number = 0; i < poolKeys.length; i++) {
    const poolModelId: string = poolKeys[i];
    const poolDesc: string = (pool[poolModelId] ?? '').trim();
    const matched: ModelAliasItem | undefined = modelById.get(poolModelId);
    const providerKey: string = matched !== undefined && matched.provider.trim().length > 0
      ? matched.provider.trim()
      : inferProviderFromModelId(poolModelId);
    let bucket: ProviderBucket | undefined = bucketMap.get(providerKey);
    if (bucket === undefined) {
      bucket = { key: providerKey, title: providerKey, items: [] };
      bucketMap.set(providerKey, bucket);
      buckets.push(bucket);
    }

    const display: string = matched !== undefined ? (matched.displayName ?? '').trim() : '';
    const title: string = display.length > 0 ? display : poolModelId;
    const subtitleParts: string[] = [];
    if (poolDesc.length > 0 && poolDesc !== title) {
      subtitleParts.push(poolDesc);
    }
    if (matched !== undefined) {
      subtitleParts.push(formatContextSize(matched.maxContextSize));
    }
    if (subtitleParts.length === 0 && title !== poolModelId) {
      subtitleParts.push(poolModelId);
    }

    const selected: boolean = poolModelId === selectedTrimmed;
    const favorite: boolean = favoriteSet.has(poolModelId);
    if (selected) {
      selectedProviderKey = providerKey;
    }
    const item: GroupedSearchListItem = {
      key: poolModelId,
      title: title,
      subtitle: subtitleParts.join(' · '),
      searchText: `${providerKey} ${poolModelId} ${display} ${poolDesc}`,
      selected: selected,
      favorite: favorite,
      disabled: disabled
    };
    bucket.items.push(item);
    if (favorite) {
      favorites.push(item);
    }
  }

  return assembleGroupedModelList(buckets, favorites, selectedProviderKey);
}
