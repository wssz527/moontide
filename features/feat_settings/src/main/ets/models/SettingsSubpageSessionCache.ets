import {
  CatalogProviderItem,
  GlobalConfigSnapshot,
  McpServerEntry,
  ModelAliasItem,
  ProviderItem,
  RemoteSourceSnapshot,
  SshHostItem
} from '@kimi/core_network';

export interface CachedSettingsScopeSnapshot {
  scopeKey: string;
  models?: ModelAliasItem[];
  config?: GlobalConfigSnapshot;
  providers?: ProviderItem[];
  catalog?: CatalogProviderItem[];
  mcpServers?: McpServerEntry[];
  updatedAt: number;
}

export interface PendingSshHostDraft {
  host?: SshHostItem;
  existingIds: string[];
}

const MAX_CACHE_AGE_MS: number = 10 * 60 * 1000;
const scopeSnapshots: Map<string, CachedSettingsScopeSnapshot> = new Map<string, CachedSettingsScopeSnapshot>();
let pendingSshDraft: PendingSshHostDraft | undefined = undefined;

export function buildSettingsScopeKey(source: RemoteSourceSnapshot): string {
  return `${source.mode}|${source.region}|${source.accountId}|${source.deviceId}|${source.hostId}`;
}

export function getCachedSettingsScope(scopeKey: string): CachedSettingsScopeSnapshot | undefined {
  const entry: CachedSettingsScopeSnapshot | undefined = scopeSnapshots.get(scopeKey);
  if (entry === undefined) {
    return undefined;
  }
  if (Date.now() - entry.updatedAt > MAX_CACHE_AGE_MS) {
    scopeSnapshots.delete(scopeKey);
    return undefined;
  }
  return entry;
}

export function updateCachedSettingsScope(
  scopeKey: string,
  models?: ModelAliasItem[],
  config?: GlobalConfigSnapshot,
  providers?: ProviderItem[],
  catalog?: CatalogProviderItem[],
  mcpServers?: McpServerEntry[]
): void {
  const existing: CachedSettingsScopeSnapshot | undefined = scopeSnapshots.get(scopeKey);
  const next: CachedSettingsScopeSnapshot = {
    scopeKey: scopeKey,
    models: models !== undefined ? models.slice() : existing?.models,
    config: config !== undefined ? config : existing?.config,
    providers: providers !== undefined ? providers.slice() : existing?.providers,
    catalog: catalog !== undefined ? catalog.slice() : existing?.catalog,
    mcpServers: mcpServers !== undefined ? mcpServers.slice() : existing?.mcpServers,
    updatedAt: Date.now()
  };
  scopeSnapshots.set(scopeKey, next);
}

export function invalidateCachedSettingsScope(scopeKey: string): void {
  scopeSnapshots.delete(scopeKey);
}

export function setPendingSshHostDraft(host: SshHostItem | undefined, existingIds: string[]): void {
  pendingSshDraft = {
    host: host,
    existingIds: existingIds.slice()
  };
}

export function takePendingSshHostDraft(): PendingSshHostDraft {
  const current: PendingSshHostDraft = pendingSshDraft !== undefined
    ? { host: pendingSshDraft.host, existingIds: pendingSshDraft.existingIds.slice() }
    : { host: undefined, existingIds: [] };
  pendingSshDraft = undefined;
  return current;
}
