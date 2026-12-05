import {
  DataSourceProvider,
  GlobalConfigPatch,
  GlobalConfigSnapshot,
  IRemoteDataSource,
  OAuthUserInfo,
  OAuthUserInfoResult,
  RelayUserProfile,
  RemoteSourceSnapshot,
  WorkspaceFocusStore
} from '@kimi/core_network';
import {
  AsyncSlot,
  SettingsLoadState,
  SettingsReloadCoalescer,
  SETTINGS_RELOAD_MERGE_WINDOW_MS
} from '../../models/SettingsLoadSupport';
import {
  buildSettingsScopeKey,
  updateCachedSettingsScope
} from '../../models/SettingsSubpageSessionCache';

export function fillAsyncSlot<T>(promise: Promise<T>, slot: AsyncSlot<T>): Promise<void> {
  return promise
    .then((value: T): void => {
      slot.value = value;
    })
    .catch((): void => {
      slot.failed = true;
    });
}

export interface ResolvedAccountIdentity {
  nickname: string;
  userLevel: string;
  email: string;
  subtitleHint: string;
  failed: boolean;
}

export function fillOAuthUserInfoSlot(ds: IRemoteDataSource, slot: AsyncSlot<OAuthUserInfo>): Promise<void> {
  return ds.getOAuthUserInfo(undefined, '')
    .then((result: OAuthUserInfoResult): void => {
      if (result.kind === 'error' || result.userInfo === undefined) {
        slot.failed = true;
        return;
      }
      slot.value = result.userInfo;
    })
    .catch((): void => {
      slot.failed = true;
    });
}

export async function fetchAccountIdentity(
  ds: IRemoteDataSource,
  demoMode: boolean,
  localMode: boolean,
  localEmptySubtitle: string
): Promise<ResolvedAccountIdentity> {
  const infoSlot: AsyncSlot<OAuthUserInfo> = new AsyncSlot<OAuthUserInfo>();
  const profileSlot: AsyncSlot<RelayUserProfile> = new AsyncSlot<RelayUserProfile>();
  const tasks: Promise<void>[] = [fillOAuthUserInfoSlot(ds, infoSlot)];
  if (!localMode) {
    tasks.push(fillAsyncSlot(ds.getRelayUser(), profileSlot));
  }
  await Promise.allSettled(tasks);
  return resolveAccountIdentityFromSlots(infoSlot, profileSlot, demoMode, localMode, localEmptySubtitle);
}

export function resolveAccountIdentityFromSlots(
  infoSlot: AsyncSlot<OAuthUserInfo>,
  profileSlot: AsyncSlot<RelayUserProfile>,
  demoMode: boolean,
  localMode: boolean,
  localEmptySubtitle: string
): ResolvedAccountIdentity {
  const info: OAuthUserInfo | undefined = infoSlot.value;
  const profile: RelayUserProfile | undefined = profileSlot.value;
  const oauthName: string = info !== undefined ? info.nickname : '';
  const relayName: string = profile !== undefined ? profile.nickname : '';
  const oauthLevel: string = info !== undefined ? info.userLevelName : '';
  const relayLevel: string = profile !== undefined ? profile.userLevelName : '';
  const email: string = info !== undefined && info.email !== undefined ? info.email : '';

  if (localMode) {
    if (oauthName.length > 0) {
      return {
        nickname: oauthName,
        userLevel: oauthLevel,
        email: email,
        subtitleHint: '本机直连服务已连接',
        failed: false
      };
    }
    return {
      nickname: '本机直连服务已连接',
      userLevel: '',
      email: '',
      subtitleHint: localEmptySubtitle,
      failed: false
    };
  }
  return {
    nickname: oauthName.length > 0
      ? oauthName
      : (relayName.length > 0 ? relayName : (demoMode ? 'Demo 开发者' : '已登录')),
    userLevel: oauthLevel.length > 0
      ? oauthLevel
      : (relayLevel.length > 0 ? relayLevel : (demoMode ? '演示' : '')),
    email: email,
    subtitleHint: '',
    failed: infoSlot.failed && profileSlot.failed
  };
}

@ObservedV2
export class SettingsPageState {
  @Trace loadState: SettingsLoadState = 'loading';
  @Trace busyKey: string = '';
  @Trace savingText: string = '';
  @Trace noticeText: string = '';
  @Trace noticeError: boolean = false;

  private loadToken: number = 0;
  private disposed: boolean = false;
  private pageSource: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
  private readonly reload: SettingsReloadCoalescer;
  private readonly onReloadCallback: (silent: boolean) => void;

  constructor(onReload: (silent: boolean) => void, mergeWindowMs: number = SETTINGS_RELOAD_MERGE_WINDOW_MS) {
    this.onReloadCallback = onReload;
    this.reload = new SettingsReloadCoalescer(mergeWindowMs, (): void => {
      this.onReloadCallback(true);
    });
  }

  get isDisposed(): boolean {
    return this.disposed;
  }

  get isBusy(): boolean {
    return this.busyKey.length > 0;
  }

  get source(): RemoteSourceSnapshot {
    return this.pageSource;
  }

  isCurrent(source: RemoteSourceSnapshot): boolean {
    return !this.disposed && this.pageSource === source && DataSourceProvider.isRemoteSourceCurrent(source, false);
  }

  isTokenCurrent(source: RemoteSourceSnapshot, token: number): boolean {
    return this.isCurrent(source) && token === this.loadToken;
  }

  refreshSource(): RemoteSourceSnapshot {
    this.pageSource = DataSourceProvider.captureRemoteSource(undefined, '');
    return this.pageSource;
  }

  appear(hydrate?: (source: RemoteSourceSnapshot) => boolean): void {
    this.disposed = false;
    this.pageSource = DataSourceProvider.captureRemoteSource(undefined, '');
    const hydrated: boolean = hydrate !== undefined ? hydrate(this.pageSource) : false;
    this.onReloadCallback(hydrated);
  }

  disappear(): void {
    this.disposed = true;
    this.loadToken += 1;
    this.reload.cancel();
  }

  handleContextChanged(
    hydrate?: (source: RemoteSourceSnapshot) => boolean,
    onSourceReset?: () => void,
    onCacheMiss?: () => void
  ): void {
    if (!this.isCurrent(this.pageSource)) {
      this.pageSource = DataSourceProvider.captureRemoteSource(undefined, '');
      this.busyKey = '';
      this.savingText = '';
      this.clearNotice();
      if (onSourceReset !== undefined) {
        onSourceReset();
      }
      const hydrated: boolean = hydrate !== undefined ? hydrate(this.pageSource) : false;
      if (!hydrated && onCacheMiss !== undefined) {
        onCacheMiss();
      }
    }
    this.loadToken += 1;
    this.reload.schedule();
  }

  beginLoad(silent: boolean, manageLoadState: boolean = true): number {
    this.loadToken += 1;
    if (manageLoadState && !silent && this.loadState !== 'ready') {
      this.loadState = 'loading';
    }
    return this.loadToken;
  }

  beginLocalWrite(): void {
    this.loadToken += 1;
    this.reload.cancel();
  }

  scheduleReload(): void {
    this.loadToken += 1;
    this.reload.schedule();
  }

  reloadIfStillLoading(): void {
    if (this.loadState === 'loading') {
      this.onReloadCallback(false);
    }
  }

  setNotice(text: string, isError: boolean = false): void {
    this.noticeText = text;
    this.noticeError = isError;
  }

  clearNotice(): void {
    this.noticeText = '';
    this.noticeError = false;
  }
}

export interface ConfigMutationSpec {
  busyKey: string;
  savingText?: string;
  patch: GlobalConfigPatch;
  refetchOnUnconfirmed?: boolean;
  applyOptimistic: () => void;
  confirm: (updated: GlobalConfigSnapshot) => boolean;
  applyConfirmed: (updated: GlobalConfigSnapshot) => void;
  rollback: () => void;
  successText: (updated: GlobalConfigSnapshot) => string;
  unconfirmedText: (updated: GlobalConfigSnapshot) => string;
  failureText: string;
  onFinally?: () => void;
}

export async function runConfigMutation(
  page: SettingsPageState,
  focus: WorkspaceFocusStore,
  spec: ConfigMutationSpec
): Promise<void> {
  const source: RemoteSourceSnapshot = page.source;
  if (!page.isCurrent(source) || page.isBusy) {
    return;
  }
  page.beginLocalWrite();
  spec.applyOptimistic();
  page.busyKey = spec.busyKey;
  page.savingText = spec.savingText ?? '';
  page.clearNotice();
  try {
    let updated: GlobalConfigSnapshot = await source.source.updateConfig(spec.patch, '');
    if (!page.isCurrent(source)) {
      return;
    }
    const shouldRefetch: boolean = spec.refetchOnUnconfirmed !== false;
    if (shouldRefetch && !spec.confirm(updated)) {
      updated = await source.source.getConfig('');
    }
    if (!page.isCurrent(source)) {
      return;
    }
    spec.applyConfirmed(updated);
    updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, updated);
    focus.bumpConfigMutation();
    const confirmed: boolean = spec.confirm(updated);
    page.setNotice(confirmed ? spec.successText(updated) : spec.unconfirmedText(updated), !confirmed);
  } catch (_err) {
    if (page.isCurrent(source)) {
      spec.rollback();
      page.setNotice(spec.failureText, true);
    }
  } finally {
    if (page.isCurrent(source)) {
      page.busyKey = '';
      page.savingText = '';
      if (spec.onFinally !== undefined) {
        spec.onFinally();
      }
      page.reloadIfStillLoading();
    }
  }
}
