import { JSON as ArkJson } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { getAppPreferencesStore } from '../preferences/AppPreferencesStore';
import { ProtectedCredentialStore } from './ProtectedCredentialStore';

export type VaultRelayRegion = 'mainland-cn' | 'global';

export interface SavedCredentialSummary {
  hasMainlandCookie: boolean;
  hasGlobalCookie: boolean;
  hasLocalConnection: boolean;
  localOrigin: string;
  assetStoreAvailable: boolean;
  keystoreAvailable: boolean;
  hasUnpersistedCredentials: boolean;
  credentialRestoreFailed: boolean;
}

export interface RelayAccountSlot {
  id: string;
  region: VaultRelayRegion;
  userId: string;
  displayName: string;
  isCurrent: boolean;
  persisted: boolean;
  lastDeviceId: string;
  lastDeviceAlias: string;
}

interface StoredRelayAccount {
  id: string;
  userId: string;
  displayName: string;
  cookie: string;
  lastDeviceId: string;
  lastDeviceAlias: string;
}

interface StoredRelayRegion {
  accounts: StoredRelayAccount[];
  currentId: string;
  nextId: number;
}

interface StoredLocalConnection {
  origin: string;
  token: string;
}

const LOG_TAG: string = 'KimiAuthVault';
const ALIAS_LOCAL_TOKEN: string = 'kimi.rc.local.token';
const ALIAS_LOCAL_ORIGIN: string = 'kimi.rc.local.origin';
const ALIAS_LOCAL_CONNECTION: string = 'kimi.rc.vault.local.v1';
const RELAY_REGIONS: VaultRelayRegion[] = ['mainland-cn', 'global'];

function relayAlias(region: VaultRelayRegion): string {
  return `kimi.rc.vault.relay.v1.${region}`;
}

function legacyCookieAlias(region: VaultRelayRegion): string {
  return `kimi.rc.cookie.${region}`;
}

function createRelayAccount(id: string, cookie: string, userId: string = '', displayName: string = ''): StoredRelayAccount {
  return { id: id, userId: userId, displayName: displayName, cookie: cookie, lastDeviceId: '', lastDeviceAlias: '' };
}

export class AuthVault {
  private readonly secureStore: ProtectedCredentialStore = new ProtectedCredentialStore();
  private readonly relay: Map<VaultRelayRegion, StoredRelayRegion> = new Map<VaultRelayRegion, StoredRelayRegion>();
  private readonly unpersisted: Set<string> = new Set<string>();
  private readonly restoreFailures: Set<string> = new Set<string>();
  private local: StoredLocalConnection | undefined = undefined;
  private queue: Promise<void> = Promise.resolve();

  private enqueue<T>(operation: () => Promise<T>): Promise<T> {
    const next: Promise<T> = this.queue.then(operation);
    this.queue = next.then((): void => {}, (): void => {});
    return next;
  }

  async hydrate(): Promise<void> {
    await this.enqueue(async (): Promise<void> => {
      for (let i: number = 0; i < RELAY_REGIONS.length; i++) {
        try {
          await this.hydrateRegion(RELAY_REGIONS[i]);
        } catch (_err) {
        }
      }
      try {
        await this.hydrateLocal();
      } catch (_err) {
      }
    });
  }

  private async hydrateRegion(region: VaultRelayRegion): Promise<StoredRelayRegion> {
    const existing: StoredRelayRegion | undefined = this.relay.get(region);
    if (existing !== undefined) {
      return existing;
    }
    const alias: string = relayAlias(region);
    try {
      const raw: string | undefined = await this.secureStore.read(alias);
      const state: StoredRelayRegion = raw !== undefined
        ? ArkJson.parse(raw) as StoredRelayRegion
        : { accounts: [], currentId: '', nextId: 1 };
      if (raw === undefined) {
        const legacy: string | undefined = await this.secureStore.readAsset(legacyCookieAlias(region));
        if (legacy !== undefined && legacy.length > 0) {
          const account: StoredRelayAccount = createRelayAccount('1', legacy);
          state.accounts.push(account);
          state.currentId = account.id;
          state.nextId = 2;
          if (await this.persist(alias, ArkJson.stringify(state))) {
            await this.secureStore.removeLegacyAsset(legacyCookieAlias(region));
          }
        }
      }
      this.relay.set(region, state);
      this.restoreFailures.delete(alias);
      return state;
    } catch (_err) {
      this.restoreFailures.add(alias);
      throw new Error('中转账号凭证读取失败。');
    }
  }

  private async hydrateLocal(): Promise<StoredLocalConnection> {
    if (this.local !== undefined) {
      return this.local;
    }
    try {
      const raw: string | undefined = await this.secureStore.read(ALIAS_LOCAL_CONNECTION);
      const state: StoredLocalConnection = raw !== undefined ? ArkJson.parse(raw) as StoredLocalConnection : {
        origin: await this.secureStore.readAsset(ALIAS_LOCAL_ORIGIN) ?? '',
        token: await this.secureStore.readAsset(ALIAS_LOCAL_TOKEN) ?? ''
      };
      if (raw === undefined && state.origin.length > 0 &&
        await this.persist(ALIAS_LOCAL_CONNECTION, ArkJson.stringify(state))) {
        await this.removeLegacyLocalAssets();
      }
      this.local = state;
      this.restoreFailures.delete(ALIAS_LOCAL_CONNECTION);
      return state;
    } catch (_err) {
      this.restoreFailures.add(ALIAS_LOCAL_CONNECTION);
      throw new Error('本机直连凭证读取失败。');
    }
  }

  private currentAccount(region: VaultRelayRegion): StoredRelayAccount | undefined {
    const state: StoredRelayRegion | undefined = this.relay.get(region);
    if (state === undefined) {
      return undefined;
    }
    const currentId: string = state.currentId;
    return state.accounts.find((account: StoredRelayAccount): boolean => account.id === currentId);
  }

  private accountSummary(region: VaultRelayRegion, account: StoredRelayAccount, currentId: string): RelayAccountSlot {
    return {
      id: account.id,
      region: region,
      userId: account.userId,
      displayName: account.displayName,
      isCurrent: account.id === currentId,
      persisted: !this.unpersisted.has(relayAlias(region)),
      lastDeviceId: account.lastDeviceId,
      lastDeviceAlias: account.lastDeviceAlias
    };
  }

  listRelayAccounts(region?: VaultRelayRegion): RelayAccountSlot[] {
    const result: RelayAccountSlot[] = [];
    const regions: VaultRelayRegion[] = region === undefined ? RELAY_REGIONS : [region];
    for (let i: number = 0; i < regions.length; i++) {
      const selectedRegion: VaultRelayRegion = regions[i];
      const state: StoredRelayRegion | undefined = this.relay.get(selectedRegion);
      if (state !== undefined) {
        for (let j: number = 0; j < state.accounts.length; j++) {
          result.push(this.accountSummary(selectedRegion, state.accounts[j], state.currentId));
        }
      }
    }
    return result;
  }

  getCurrentRelayAccount(region: VaultRelayRegion): RelayAccountSlot | undefined {
    const account: StoredRelayAccount | undefined = this.currentAccount(region);
    return account === undefined ? undefined : this.accountSummary(region, account, account.id);
  }

  getRelayAccountId(region: VaultRelayRegion): string {
    return this.currentAccount(region)?.id ?? '';
  }

  getRememberedRelayDeviceId(region: VaultRelayRegion): string {
    return this.currentAccount(region)?.lastDeviceId ?? '';
  }

  async addRelayAccount(region: VaultRelayRegion, cookieValue: string, userId: string = '',
    displayName: string = ''): Promise<RelayAccountSlot> {
    const cookie: string = cookieValue.trim();
    if (cookie.length === 0) {
      throw new Error('中转账号凭证为空。');
    }
    return await this.enqueue(async (): Promise<RelayAccountSlot> => {
      const state: StoredRelayRegion = await this.hydrateRegion(region);
      let account: StoredRelayAccount | undefined = state.accounts.find((candidate: StoredRelayAccount): boolean =>
        (userId.length > 0 && candidate.userId === userId) || candidate.cookie === cookie);
      if (account === undefined) {
        account = createRelayAccount(String(state.nextId), cookie, userId, displayName);
        state.nextId += 1;
        state.accounts.push(account);
      } else {
        account.cookie = cookie;
        account.userId = userId || account.userId;
        account.displayName = displayName || account.displayName;
      }
      state.currentId = account.id;
      await this.persist(relayAlias(region), ArkJson.stringify(state));
      return this.accountSummary(region, account, state.currentId);
    });
  }

  async identifyRelayAccount(region: VaultRelayRegion, accountId: string, userId: string,
    displayName: string): Promise<void> {
    if (userId.length === 0) {
      return;
    }
    await this.enqueue(async (): Promise<void> => {
      const state: StoredRelayRegion = await this.hydrateRegion(region);
      const account: StoredRelayAccount | undefined = this.currentAccount(region);
      if (account === undefined || account.id !== accountId) {
        return;
      }
      const duplicate: StoredRelayAccount | undefined = state.accounts.find((candidate: StoredRelayAccount): boolean =>
        candidate.id !== accountId && candidate.userId === userId);
      if (duplicate !== undefined) {
        if (account.lastDeviceId.length === 0) {
          account.lastDeviceId = duplicate.lastDeviceId;
          account.lastDeviceAlias = duplicate.lastDeviceAlias;
        }
        state.accounts = state.accounts.filter((candidate: StoredRelayAccount): boolean => candidate.id !== duplicate.id);
      }
      account.userId = userId;
      account.displayName = displayName;
      await this.persist(relayAlias(region), ArkJson.stringify(state));
    });
  }

  async selectRelayAccount(region: VaultRelayRegion, accountId: string): Promise<boolean> {
    return await this.enqueue(async (): Promise<boolean> => {
      const state: StoredRelayRegion = await this.hydrateRegion(region);
      if (!state.accounts.some((account: StoredRelayAccount): boolean => account.id === accountId)) {
        return false;
      }
      state.currentId = accountId;
      await this.persist(relayAlias(region), ArkJson.stringify(state));
      return true;
    });
  }

  async rememberRelayDevice(region: VaultRelayRegion, accountId: string, deviceId: string,
    alias: string = ''): Promise<void> {
    if (deviceId.length === 0 || deviceId === 'demo-macbook-pro-m4' || deviceId === 'demo-studio-m2-ultra' ||
      deviceId === 'local-direct-host') {
      return;
    }
    await this.enqueue(async (): Promise<void> => {
      const state: StoredRelayRegion = await this.hydrateRegion(region);
      const account: StoredRelayAccount | undefined = this.currentAccount(region);
      if (account === undefined || account.id !== accountId ||
        (account.lastDeviceId === deviceId && account.lastDeviceAlias === alias)) {
        return;
      }
      account.lastDeviceId = deviceId;
      account.lastDeviceAlias = alias;
      await this.persist(relayAlias(region), ArkJson.stringify(state));
    });
  }

  getRelayCookie(region: VaultRelayRegion): string {
    return this.currentAccount(region)?.cookie ?? '';
  }

  hasRelayCookie(region: VaultRelayRegion): boolean {
    return this.getRelayCookie(region).length > 0;
  }

  async setRelayCookie(region: VaultRelayRegion, cookieValue: string, expectedAccountId?: string): Promise<void> {
    const cookie: string = cookieValue.trim();
    if (cookie.length === 0) {
      await this.clearRelayCookie(region, expectedAccountId);
      return;
    }
    await this.enqueue(async (): Promise<void> => {
      const state: StoredRelayRegion = await this.hydrateRegion(region);
      const current: StoredRelayAccount | undefined = this.currentAccount(region);
      if (expectedAccountId !== undefined && expectedAccountId !== state.currentId) {
        return;
      }
      if (current === undefined) {
        const account: StoredRelayAccount = createRelayAccount(String(state.nextId), cookie);
        state.nextId += 1;
        state.accounts.push(account);
        state.currentId = account.id;
      } else {
        current.cookie = cookie;
      }
      await this.persist(relayAlias(region), ArkJson.stringify(state));
    });
  }

  async clearRelayCookie(region: VaultRelayRegion, expectedAccountId?: string): Promise<void> {
    await this.enqueue(async (): Promise<void> => {
      const state: StoredRelayRegion = await this.hydrateRegion(region);
      const accountId: string = expectedAccountId ?? state.currentId;
      state.accounts = state.accounts.filter((account: StoredRelayAccount): boolean => account.id !== accountId);
      if (state.currentId === accountId) {
        state.currentId = '';
      }
      if (!await this.persist(relayAlias(region), ArkJson.stringify(state))) {
        throw new Error('安全存储未能保存退出状态。');
      }
      await this.secureStore.removeLegacyAsset(legacyCookieAlias(region));
    });
  }

  async clearAllRelayCookies(): Promise<void> {
    await this.enqueue(async (): Promise<void> => {
      for (let i: number = 0; i < RELAY_REGIONS.length; i++) {
        const region: VaultRelayRegion = RELAY_REGIONS[i];
        const state: StoredRelayRegion = await this.hydrateRegion(region);
        state.accounts = [];
        state.currentId = '';
        if (!await this.persist(relayAlias(region), ArkJson.stringify(state))) {
          throw new Error('安全存储未能保存账号清理状态。');
        }
        await this.secureStore.removeLegacyAsset(legacyCookieAlias(region));
      }
    });
  }

  getLocalBaseUrl(): string {
    return this.local?.origin ?? '';
  }

  getLocalBearerToken(): string {
    return this.local?.token ?? '';
  }

  async setLocalConnection(baseUrl: string, bearerToken: string): Promise<void> {
    const origin: string = baseUrl.trim().replace(/\/+$/, '');
    const token: string = origin.length > 0 ? bearerToken.trim() : '';
    await this.enqueue(async (): Promise<void> => {
      const previous: StoredLocalConnection = await this.hydrateLocal();
      if (previous.origin === origin && previous.token === token && !this.unpersisted.has(ALIAS_LOCAL_CONNECTION)) {
        return;
      }
      const state: StoredLocalConnection = { origin: origin, token: token };
      const persisted: boolean = await this.persist(ALIAS_LOCAL_CONNECTION, ArkJson.stringify(state));
      if (!persisted && origin.length === 0) {
        throw new Error('安全存储未能清除本机直连凭证。');
      }
      this.local = state;
      if (persisted) {
        await this.removeLegacyLocalAssets();
      }
    });
  }

  async clearLocalConnection(): Promise<void> {
    getAppPreferencesStore().clearLocalDirectPreference();
    await this.setLocalConnection('', '');
  }

  getSummary(): SavedCredentialSummary {
    const localOrigin: string = this.getLocalBaseUrl();
    return {
      hasMainlandCookie: this.hasRelayCookie('mainland-cn'),
      hasGlobalCookie: this.hasRelayCookie('global'),
      hasLocalConnection: localOrigin.length > 0,
      localOrigin: localOrigin,
      assetStoreAvailable: this.secureStore.canUseAssetStore(),
      keystoreAvailable: this.secureStore.canUseKeystore(),
      hasUnpersistedCredentials: this.unpersisted.size > 0,
      credentialRestoreFailed: this.restoreFailures.size > 0
    };
  }

  private async persist(alias: string, value: string): Promise<boolean> {
    try {
      await this.secureStore.write(alias, value);
      this.unpersisted.delete(alias);
      return true;
    } catch (_err) {
      this.unpersisted.add(alias);
      hilog.warn(0x0000, LOG_TAG, 'Secure credential snapshot was not persisted');
      return false;
    }
  }

  private async removeLegacyLocalAssets(): Promise<void> {
    await this.secureStore.removeLegacyAsset(ALIAS_LOCAL_ORIGIN);
    await this.secureStore.removeLegacyAsset(ALIAS_LOCAL_TOKEN);
  }
}

let sharedAuthVault: AuthVault | undefined = undefined;

export function getAuthVault(): AuthVault {
  if (sharedAuthVault === undefined) {
    sharedAuthVault = new AuthVault();
  }
  return sharedAuthVault;
}
