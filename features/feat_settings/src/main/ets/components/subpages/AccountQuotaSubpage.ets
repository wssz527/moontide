import {
  formatQuotaResetHint,
  getKimiPalette,
  KimiColorPalette,
  KimiSpacing,
  KimiTypography,
  QuotaUsageCard,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceMode,
  DataSourceProvider,
  getWorkspaceFocusStore,
  IRemoteDataSource,
  OAuthQuotaData,
  OAuthUsageResult,
  OAuthUserInfo,
  OAuthUserInfoResult,
  RelayRegion,
  RelayUserProfile,
  RemoteSourceSnapshot,
  WorkspaceFocusStore
} from '@kimi/core_network';
import {
  AppPreferencesStore,
  getAppPreferencesStore,
  getAuthVault,
  RelayAccountSlot,
  saveAppPreferences
} from '@kimi/core_storage';
import {
  parseRelayRegion,
  REGION_OPTIONS,
  relayRegionLabel,
  SegmentedOption
} from '../../models/SettingsUiTypes';
import {
  AsyncSlot,
  SettingsLoadState,
  SettingsReloadCoalescer,
  SETTINGS_RELOAD_MERGE_WINDOW_MS
} from '../../models/SettingsLoadSupport';
import {
  restoreRelayTarget,
  selectOnlineRelayDevice,
  switchToSavedRelayAccount
} from '../../models/RelayAccountActions';
import { SettingsStatusBadge } from '../common/SettingsPrimitives';
import {
  SettingsGroupedCard,
  SettingsKeyValueRow,
  SettingsMenuItemRow,
  SettingsNavItemRow,
  SettingsRowDivider
} from '../common/SettingsNativeRows';
import { RelayAccountRow, RelayAccountRowItem, relayAccountKey } from './AccountQuotaRows';

function formatAmount(cents: number): string {
  return (cents / 100).toFixed(2);
}

function currencySymbol(currency: string): string {
  if (currency === 'CNY' || currency === 'RMB') {
    return '¥';
  }
  if (currency === 'USD') {
    return '$';
  }
  return `${currency} `;
}

@ComponentV2
export struct AccountQuotaSubpage {
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private signInName: string = '未登录';
  @Local private userLevel: string = '';
  @Local private email: string = '';
  @Local private statusDescription: string = '';
  @Local private region: RelayRegion = 'mainland-cn';

  @Local private accountRows: RelayAccountRow[] = [];
  @Local private switchingAccountKey: string = '';

  @Local private loading: boolean = false;
  @Local private accountFailed: boolean = false;
  @Local private quotaState: SettingsLoadState = 'loading';
  @Local private quotaReady: boolean = false;
  @Local private quotaMessage: string = '';
  @Local private has5h: boolean = false;
  @Local private ratio5h: number = 0;
  @Local private reset5h: string = '';
  @Local private has7d: boolean = false;
  @Local private ratio7d: number = 0;
  @Local private reset7d: string = '';
  @Local private hasMonth: boolean = false;
  @Local private ratioMonth: number = 0;

  @Local private hasWallet: boolean = false;
  @Local private walletBalance: string = '0.00';
  @Local private walletTotal: string = '0.00';
  @Local private walletCurrency: string = 'CNY';
  @Local private monthlyLimitEnabled: boolean = false;
  @Local private monthlyLimit: string = '0.00';
  @Local private monthlyUsed: string = '0.00';
  @Local private connectionMode: DataSourceMode = 'mock_demo';
  @Local private accessState: string = 'signed_out';
  @Local private connectionNotice: string = '';
  @Local private connectionBusy: boolean = false;
  @Local private displayedRelayAccountId: string = '';
  @Local private hasLocalConnection: boolean = false;

  private loadToken: number = 0;
  private disposed: boolean = false;
  private reload: SettingsReloadCoalescer = new SettingsReloadCoalescer(
    SETTINGS_RELOAD_MERGE_WINDOW_MS,
    (): void => {
      void this.loadAccount();
    }
  );

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private ds(): IRemoteDataSource {
    return DataSourceProvider.getActiveDataSource();
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.region = this.ds().getRegion();
    void this.hydrateConnectionState();
    void this.loadAccount();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadToken += 1;
    this.reload.cancel();
  }

  @Monitor('focus.connectionHealth', 'focus.activeDeviceId', 'focus.lastScenarioEventSeq',
    'focus.activeDataSourceMode', 'focus.activeLocalOrigin')
  onContextChanged(): void {
    this.loadToken += 1;
    if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
      this.refreshConnectionState();
      if (this.loading || this.quotaState === 'loading') {
        this.loading = false;
        this.clearQuota('电脑休眠中，唤醒后可点「刷新额度」重试');
        this.quotaState = 'failed';
      }
      return;
    }
    this.reload.schedule();
  }

  @Monitor('focus.remoteAccessState')
  onAccessStateChanged(): void {
    this.loadToken += 1;
    this.reload.schedule();
  }

  private beginLocalWrite(): void {
    this.loadToken += 1;
    this.reload.cancel();
  }

  private async hydrateConnectionState(): Promise<void> {
    await getAuthVault().hydrate();
    if (this.disposed) {
      return;
    }
    this.refreshConnectionState();
    this.refreshAccountRows();
  }

  private refreshConnectionState(): void {
    this.connectionMode = this.ds().getMode();
    this.accessState = DataSourceProvider.getRemoteAccessState();
    this.region = this.ds().getRegion();
    const vault = getAuthVault();
    this.displayedRelayAccountId = vault.getRelayAccountId(this.region);
    const summary = vault.getSummary();
    this.hasLocalConnection = summary.hasLocalConnection;
  }

  private isSignedOut(): boolean {
    return this.accessState === 'signed_out' &&
      this.connectionMode !== 'mock_demo' &&
      this.connectionMode !== 'live_local';
  }

  private openLogin(region: RelayRegion): void {
    this.focus.openAuthLoginSheet(region);
  }

  private isActiveAccount(account: RelayAccountSlot): boolean {
    return this.connectionMode === 'live_relay' &&
      this.accessState !== 'signed_out' &&
      account.region === this.region &&
      account.isCurrent;
  }

  private async switchLive(): Promise<void> {
    if (this.connectionBusy) {
      return;
    }
    this.beginLocalWrite();
    this.connectionBusy = true;
    const vault = getAuthVault();
    const region: RelayRegion = this.region;
    const prefs: AppPreferencesStore = getAppPreferencesStore();
    try {
      await vault.hydrate();
      let hasRelay: boolean = vault.hasRelayCookie(region);
      if (!hasRelay) {
        const saved: RelayAccountSlot[] = vault.listRelayAccounts(region);
        for (let i: number = 0; i < saved.length; i++) {
          if (await vault.selectRelayAccount(region, saved[i].id)) {
            hasRelay = true;
            break;
          }
        }
      }
      const localBaseUrl: string = vault.getLocalBaseUrl();
      if (!hasRelay && localBaseUrl.length === 0) {
        DataSourceProvider.switchToLoggedOutRelay(region, '请先登录账号，再连接你的电脑。');
        this.connectionNotice = '尚未登录真实账号，请点击「添加账号」。';
        this.openLogin(region);
      } else if (hasRelay) {
        prefs.dataSourceMode = 'live_relay';
        prefs.relayRegion = region;
        saveAppPreferences();
        const resolved: boolean = await restoreRelayTarget(region);
        if (!this.disposed) {
          this.connectionNotice = resolved
            ? '已切回真实远程连接'
            : '已切回真实远程，当前无可连接的在线电脑';
        }
      } else {
        prefs.dataSourceMode = 'live_local';
        prefs.localServerOrigin = localBaseUrl;
        saveAppPreferences();
        await DataSourceProvider.switchToLiveLocal(localBaseUrl);
        if (!this.disposed) {
          this.connectionNotice = '已切回本机直连服务';
        }
      }
    } catch (_err) {
      if (!this.disposed) {
        this.connectionNotice = '切换真实远程失败，请重试';
      }
    } finally {
      this.connectionBusy = false;
      if (!this.disposed) {
        this.refreshConnectionState();
        this.refreshAccountRows();
        void this.loadAccount();
      }
    }
  }

  private confirmLogout(): void {
    if (this.connectionBusy) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '退出当前账号',
      message: '退出后将清除该账号的本机登录凭证，如需连接受控电脑请重新登录。',
      autoCancel: true,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '退出登录',
        fontColor: this.palette().dangerRed,
        action: () => {
          void this.logout();
        }
      }
    });
  }

  private async logout(): Promise<void> {
    if (this.connectionBusy) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
    const targetRegion: RelayRegion = this.region;
    const targetAccountId: string = this.displayedRelayAccountId;
    this.beginLocalWrite();
    this.connectionBusy = true;
    try {
      if (source.mode === 'live_relay' && source.region === targetRegion &&
        DataSourceProvider.getRemoteAccessState() !== 'signed_out') {
        try {
          await source.source.logoutRelay();
        } catch (_err) {
        }
      }
      const vault = getAuthVault();
      if (targetAccountId.length > 0) {
        await vault.clearRelayCookie(targetRegion, targetAccountId);
      } else {
        await vault.clearRelayCookie(targetRegion);
      }
      if (this.disposed) {
        return;
      }
      if (this.ds().getMode() === 'live_relay' && this.ds().getRegion() === targetRegion) {
        DataSourceProvider.switchToLoggedOutRelay(targetRegion, '已退出登录，请重新登录。');
      }
      this.connectionNotice = '已退出当前账号';
    } catch (_err) {
      if (!this.disposed) {
        this.connectionNotice = '退出登录失败，请重试';
      }
    } finally {
      this.connectionBusy = false;
      if (!this.disposed) {
        this.refreshConnectionState();
        this.refreshAccountRows();
        void this.loadAccount();
      }
    }
  }

  private async disconnectLocalDirect(): Promise<void> {
    if (this.connectionBusy || (this.ds().getMode() !== 'live_local' && !getAuthVault().getSummary().hasLocalConnection)) {
      return;
    }
    this.beginLocalWrite();
    this.connectionBusy = true;
    try {
      await getAuthVault().clearLocalConnection();
      getAppPreferencesStore().clearLocalDirectPreference();
      if (this.disposed) {
        return;
      }
      if (this.ds().getMode() === 'live_local') {
        const fallbackRegion: RelayRegion = getAppPreferencesStore().relayRegion;
        const vault = getAuthVault();
        await vault.hydrate();
        if (vault.hasRelayCookie(fallbackRegion)) {
          await restoreRelayTarget(fallbackRegion);
        } else {
          DataSourceProvider.switchToLoggedOutRelay(fallbackRegion, '已断开本机直连，请登录 Kimi 账号或重新配置直连。');
        }
      }
      this.connectionNotice = '已断开并清除本机直连';
    } catch (_err) {
      if (!this.disposed) {
        this.connectionNotice = '断开本机直连失败，请重试';
      }
    } finally {
      this.connectionBusy = false;
      if (!this.disposed) {
        this.refreshConnectionState();
        this.refreshAccountRows();
        void this.loadAccount();
      }
    }
  }

  private async switchToQuotaTarget(): Promise<void> {
    if (this.connectionBusy) {
      return;
    }
    this.beginLocalWrite();
    this.connectionBusy = true;
    try {
      const picked: string = await selectOnlineRelayDevice();
      if (!this.disposed) {
        this.connectionNotice = picked.length > 0
          ? '已接管在线电脑，正在同步套餐额度'
          : '当前没有在线电脑，请先在电脑端运行 kimi rc';
      }
    } finally {
      this.connectionBusy = false;
      if (!this.disposed) {
        this.refreshConnectionState();
        this.refreshAccountRows();
        void this.loadAccount();
      }
    }
  }

  private refreshAccountRows(): void {
    const accounts: RelayAccountSlot[] = getAuthVault().listRelayAccounts();
    const previous: RelayAccountRow[] = this.accountRows;
    const next: RelayAccountRow[] = [];
    for (let i: number = 0; i < accounts.length; i++) {
      const account: RelayAccountSlot = accounts[i];
      const key: string = relayAccountKey(account);
      const active: boolean = this.isActiveAccount(account);
      const busy: boolean = this.switchingAccountKey === key;
      const existing: RelayAccountRow | undefined = previous.find(
        (item: RelayAccountRow): boolean => item.key === key
      );
      if (existing !== undefined) {
        existing.apply(account, active, busy);
        next.push(existing);
      } else {
        next.push(new RelayAccountRow(account, active, busy));
      }
    }
    this.accountRows = next;
  }

  private async switchAccount(account: RelayAccountSlot): Promise<void> {
    if (this.connectionBusy || this.isActiveAccount(account)) {
      return;
    }
    const key: string = relayAccountKey(account);
    this.beginLocalWrite();
    this.connectionBusy = true;
    this.switchingAccountKey = key;
    this.refreshAccountRows();
    this.clearQuota('切换账号后同步套餐额度');
    this.quotaState = 'loading';
    try {
      const vault = getAuthVault();
      const selected: boolean = await vault.selectRelayAccount(account.region, account.id);
      if (this.disposed) {
        return;
      }
      if (!selected) {
        this.connectionNotice = '该账号的登录凭证已失效，请重新添加账号';
        return;
      }
      this.region = account.region;
      const resolved: boolean = await switchToSavedRelayAccount(account);
      if (!this.disposed) {
        const name: string = account.displayName.length > 0 ? account.displayName : account.id;
        this.connectionNotice = resolved
          ? `已切换到账号「${name}」`
          : `已切换到账号「${name}」，当前无可连接的在线电脑`;
      }
    } catch (_err) {
      if (!this.disposed) {
        this.connectionNotice = '切换账号失败，请重试';
      }
    } finally {
      this.switchingAccountKey = '';
      this.connectionBusy = false;
      if (!this.disposed) {
        this.refreshConnectionState();
        this.refreshAccountRows();
        void this.loadAccount();
      }
    }
  }

  private async loadAccount(): Promise<void> {
    this.loadToken += 1;
    const token: number = this.loadToken;
    this.refreshConnectionState();
    this.refreshAccountRows();
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
    const ds: IRemoteDataSource = source.source;
    const demoMode: boolean = ds.getMode() === 'mock_demo';
    const localMode: boolean = ds.getMode() === 'live_local';
    const accessState: string = DataSourceProvider.getRemoteAccessState();

    if (!demoMode && !localMode && accessState === 'signed_out') {
      this.loading = false;
      this.accountFailed = false;
      this.signInName = '未登录';
      this.userLevel = '';
      this.email = '';
      this.statusDescription = '';
      this.clearQuota('登录 Kimi 账号并选择电脑后可查看套餐额度');
      this.quotaState = 'empty';
      return;
    }

    const quotaEligible: boolean = demoMode || localMode || accessState === 'target_selected';
    this.loading = true;
    this.accountFailed = false;
    this.quotaState = quotaEligible ? 'loading' : 'empty';
    const infoSlot: AsyncSlot<OAuthUserInfo> = new AsyncSlot<OAuthUserInfo>();
    const profileSlot: AsyncSlot<RelayUserProfile> = new AsyncSlot<RelayUserProfile>();
    const usageSlot: AsyncSlot<OAuthUsageResult> = new AsyncSlot<OAuthUsageResult>();

    const tasks: Promise<void>[] = [
      ds.getOAuthUserInfo(undefined, '')
        .then((result: OAuthUserInfoResult): void => {
          if (result.kind === 'error' || result.userInfo === undefined) {
            infoSlot.failed = true;
            return;
          }
          infoSlot.value = result.userInfo;
        })
        .catch((): void => {
          infoSlot.failed = true;
        })
    ];
    if (!localMode) {
      tasks.push(
        ds.getRelayUser()
          .then((value: RelayUserProfile): void => {
            profileSlot.value = value;
          })
          .catch((): void => {
            profileSlot.failed = true;
          })
      );
    }
    if (quotaEligible) {
      tasks.push(
        ds.getOAuthUsage(undefined, '')
          .then((value: OAuthUsageResult): void => {
            usageSlot.value = value;
          })
          .catch((): void => {
            usageSlot.failed = true;
          })
      );
    }

    await Promise.allSettled(tasks);
    if (this.disposed || token !== this.loadToken || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }

    const info: OAuthUserInfo | undefined = infoSlot.value;
    const profile: RelayUserProfile | undefined = profileSlot.value;
    const oauthName: string = info !== undefined ? info.nickname : '';
    const relayName: string = profile !== undefined ? profile.nickname : '';
    const oauthLevel: string = info !== undefined ? info.userLevelName : '';
    const relayLevel: string = profile !== undefined ? profile.userLevelName : '';
    if (localMode) {
      if (oauthName.length > 0) {
        this.signInName = oauthName;
        this.userLevel = oauthLevel;
        this.email = info !== undefined && info.email !== undefined ? info.email : '';
        this.statusDescription = '本机直连服务已连接';
      } else {
        this.signInName = '本机直连服务已连接';
        this.userLevel = '';
        this.email = '';
        this.statusDescription = '当前通过本机令牌直连，登录 Kimi 云端账号可跨公网连接多台电脑';
      }
      this.accountFailed = false;
    } else {
      this.signInName = oauthName.length > 0
        ? oauthName
        : (relayName.length > 0 ? relayName : (demoMode ? 'Demo 开发者' : '已登录'));
      this.userLevel = oauthLevel.length > 0 ? oauthLevel : (relayLevel.length > 0 ? relayLevel : (demoMode ? '演示' : ''));
      this.email = info !== undefined && info.email !== undefined ? info.email : '';
      this.statusDescription = '';
      this.accountFailed = infoSlot.failed && profileSlot.failed;
    }

    if (!quotaEligible) {
      this.clearQuota('选择电脑后读取套餐额度');
      this.quotaState = 'empty';
      this.loading = false;
      return;
    }

    const usage: OAuthUsageResult | undefined = usageSlot.value;
    if (usageSlot.failed || usage === undefined) {
      if (localMode && this.focus.connectionHealth !== ConnectionHealthState.HOST_SLEEPING) {
        this.clearQuota('当前通过本机令牌直连，登录 Kimi 云端账号或在本机完成 kimi login 后可查看 5h / 7d 套餐额度');
        this.quotaState = 'empty';
      } else {
        this.clearQuota('额度暂不可用，电脑休眠或网络中断时会出现，可点下方刷新重试');
        this.quotaState = 'failed';
      }
    } else if (usage.kind === 'error') {
      if (localMode) {
        this.clearQuota('当前通过本机令牌直连，登录 Kimi 云端账号或在本机完成 kimi login 后可查看 5h / 7d 套餐额度');
        this.quotaState = 'empty';
      } else {
        this.clearQuota(usage.message !== undefined && usage.message.length > 0 ? usage.message : '额度暂不可用');
        this.quotaState = 'failed';
      }
    } else {
      this.applyQuota(usage);
      this.quotaState = this.quotaReady ? 'ready' : 'empty';
    }
    this.loading = false;
  }

  private clearQuota(message: string): void {
    this.quotaReady = false;
    this.quotaMessage = message;
    this.has5h = false;
    this.has7d = false;
    this.hasMonth = false;
    this.hasWallet = false;
    this.reset5h = '';
    this.reset7d = '';
  }

  private applyQuota(result: OAuthUsageResult): void {
    if (result.kind !== 'ok' || result.quota === undefined) {
      const message: string = result.message !== undefined && result.message.length > 0
        ? result.message
        : '暂无窗口额度';
      this.clearQuota(message);
      return;
    }
    const quota: OAuthQuotaData = result.quota;
    this.quotaReady = true;
    this.quotaMessage = '';

    this.has5h = false;
    this.has7d = false;
    this.hasMonth = false;
    this.hasWallet = false;
    this.reset5h = '';
    this.reset7d = '';

    if (quota.usages.limit5h !== undefined) {
      this.has5h = true;
      this.ratio5h = quota.usages.limit5h.usedRatio;
      const reset: string = quota.usages.limit5h.resetAt ?? '';
      this.reset5h = formatQuotaResetHint(reset);
    }
    if (quota.usages.limit7d !== undefined) {
      this.has7d = true;
      this.ratio7d = quota.usages.limit7d.usedRatio;
      const reset: string = quota.usages.limit7d.resetAt ?? '';
      this.reset7d = formatQuotaResetHint(reset);
    }
    if (quota.usages.monthTotal !== undefined) {
      this.hasMonth = true;
      this.ratioMonth = quota.usages.monthTotal.usedRatio;
    } else if (quota.usages.monthCode !== undefined) {
      this.hasMonth = true;
      this.ratioMonth = quota.usages.monthCode.usedRatio;
    }

    if (quota.extraUsage !== undefined) {
      this.hasWallet = true;
      this.walletCurrency = quota.extraUsage.currency;
      this.walletBalance = formatAmount(quota.extraUsage.balanceCents);
      this.walletTotal = formatAmount(quota.extraUsage.totalCents);
      this.monthlyLimitEnabled = quota.extraUsage.monthlyChargeLimitEnabled;
      this.monthlyLimit = formatAmount(quota.extraUsage.monthlyChargeLimitCents);
      this.monthlyUsed = formatAmount(quota.extraUsage.monthlyUsedCents);
    }
  }

  private money(symbolSource: string, amount: string): string {
    return `${currencySymbol(symbolSource)}${amount}`;
  }

  private walletValueSummary(): string {
    if (!this.hasWallet) {
      return '';
    }
    return `${this.money(this.walletCurrency, this.walletBalance)} / ${this.money(this.walletCurrency, this.walletTotal)}`;
  }

  private quotaFootnoteText(): string {
    const parts: string[] = [];
    if (this.hasMonth) {
      parts.push(`月度已用 ${Math.round(this.ratioMonth * 100)}%`);
    }
    if (this.hasWallet) {
      parts.push(`本月额外已用 ${this.money(this.walletCurrency, this.monthlyUsed)}`);
      parts.push(this.monthlyLimitEnabled
        ? `月度扣费上限 ${this.money(this.walletCurrency, this.monthlyLimit)}`
        : '月度扣费上限未开启');
    }
    return parts.join(' · ');
  }

  @Builder
  private renderAddAccountRegionMenu(): void {
    Menu() {
      ForEach(REGION_OPTIONS, (opt: SegmentedOption) => {
        MenuItem({ content: `${opt.label}账号` })
          .onClick(() => {
            this.openLogin(parseRelayRegion(opt.value));
          })
      }, (opt: SegmentedOption) => `add-account-${opt.value}`)
    }
    .font({ size: scaleChromeFontSize(14, this.prefs.appFontScale), weight: FontWeight.Regular })
  }

  build() {
    Scroll() {
      Column({ space: KimiSpacing.MD }) {
        SettingsGroupedCard({
          groupTitle: '个人信息',
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          Row({ space: KimiSpacing.SM }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.person_crop_circle_fill_1'))
                .fontSize(scaleChromeFontSize(26, this.prefs.appFontScale))
                .fontColor([this.palette().textSecondary])
            }
            .width(42)
            .height(42)
            .borderRadius(21)
            .backgroundColor(this.palette().canvasBg)
            .flexShrink(0)

            Column({ space: 3 }) {
              Row({ space: 6 }) {
                Text(this.signInName)
                  .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
                  .fontWeight(600)
                  .fontColor(this.palette().textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(1)
                if (this.userLevel.length > 0) {
                  SettingsStatusBadge({
                    label: this.userLevel,
                    tone: 'brand',
                    isDark: this.focus.isDarkTheme()
                  })
                }
                if (this.connectionMode === 'live_local') {
                  SettingsStatusBadge({
                    label: '本机直连',
                    tone: 'success',
                    isDark: this.focus.isDarkTheme()
                  })
                }
              }
              .width('100%')
              if (this.email.length > 0) {
                Text(this.email)
                  .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                  .fontColor(this.palette().textTertiary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              if (this.statusDescription.length > 0) {
                Text(this.statusDescription)
                  .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                  .fontColor(this.palette().textSecondary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              if (this.accountFailed) {
                Text('账号资料加载失败，可点下方「刷新额度」重试')
                  .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                  .fontColor(this.palette().warningAmber)
                  .maxLines(2)
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14, bottom: 14 })
          .alignItems(VerticalAlign.Center)

          if (this.connectionMode === 'live_local' && this.focus.activeLocalOrigin.length > 0) {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: '本机服务地址',
              rowValue: this.focus.activeLocalOrigin,
              isDark: this.focus.isDarkTheme(),
              monospace: true
            })
          }
        }

        Column({ space: 6 }) {
          Text('套餐额度与钱包')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleChromeLineHeight(17, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .padding({ left: 12, right: 12 })

          QuotaUsageCard({
            compact: false,
            title: '',
            label5h: this.has5h ? '5h 窗口' : '',
            ratio5h: this.ratio5h,
            resetHint5h: this.reset5h,
            label7d: this.has7d ? '7d 窗口' : '',
            ratio7d: this.ratio7d,
            resetHint7d: this.reset7d,
            walletLabel: this.hasWallet ? '额外用量钱包' : '',
            walletValue: this.walletValueSummary(),
            footnote: this.quotaFootnoteText(),
            loading: this.quotaState === 'loading',
            unavailable: this.quotaState === 'failed' || (!this.quotaReady && this.quotaState !== 'loading') ||
              (this.quotaReady && !this.has5h && !this.has7d && !this.hasWallet),
            unavailableText: this.quotaMessage.length > 0 ? this.quotaMessage : '暂无窗口额度',
            isDark: this.focus.isDarkTheme(),
            fontScale: this.prefs.appFontScale
          })

          SettingsGroupedCard({
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            SettingsNavItemRow({
              rowTitle: this.loading ? '正在刷新…' : '刷新额度',
              titleTone: this.palette().accentLink,
              isDark: this.focus.isDarkTheme(),
              enabledState: !this.loading,
              showArrow: false,
              onTap: (): void => {
                void this.loadAccount();
              }
            })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        SettingsGroupedCard({
          groupTitle: '账号列表',
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          if (this.accountRows.length === 0) {
            Text(this.connectionMode === 'live_local'
              ? '当前通过本机令牌直连，登录云端账号可跨公网连接多台电脑，并随时一键切换。'
              : '还没有保存的账号。添加账号后可在这里一键切换，已保存的凭证不会互相覆盖。')
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
          } else {
            ForEach(this.accountRows, (row: RelayAccountRow, index: number) => {
              Column({ space: 0 }) {
                RelayAccountRowItem({
                  row: row,
                  isDark: this.focus.isDarkTheme(),
                  onTap: (target: RelayAccountRow): void => {
                    void this.switchAccount(target.account);
                  }
                })
                if (index < this.accountRows.length - 1) {
                  SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
                }
              }
              .width('100%')
            }, (row: RelayAccountRow) => row.key)
          }

          if (this.accountRows.length > 0) {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          }

          SettingsMenuItemRow({
            rowTitle: this.connectionBusy
              ? '处理中…'
              : (this.accountRows.length === 0 ? '登录 Kimi 云端账号' : '添加账号'),
            rowValue: '选择登录区域',
            titleTone: this.accountRows.length === 0 ? this.palette().accentLink : '',
            isDark: this.focus.isDarkTheme(),
            enabledState: !this.connectionBusy
          }) {
            this.renderAddAccountRegionMenu()
          }

          if (this.connectionMode === 'mock_demo') {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsNavItemRow({
              rowTitle: '返回真实远程',
              isDark: this.focus.isDarkTheme(),
              enabledState: !this.connectionBusy,
              showArrow: false,
              onTap: (): void => {
                void this.switchLive();
              }
            })
          }

          if (this.connectionMode === 'live_relay' && this.accessState === 'select_device') {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsNavItemRow({
              rowTitle: this.connectionBusy ? '处理中…' : '接管一台在线电脑',
              rowValue: '自动挑选在线电脑',
              isDark: this.focus.isDarkTheme(),
              enabledState: !this.connectionBusy,
              showArrow: false,
              onTap: (): void => {
                void this.switchToQuotaTarget();
              }
            })
          }

          if (this.connectionNotice.length > 0) {
            Text(this.connectionNotice)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
              .width('100%')
              .padding({ left: 16, right: 16, top: 6, bottom: 10 })
          }

          if (this.connectionMode === 'live_local' || this.hasLocalConnection) {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsNavItemRow({
              rowTitle: '断开并清除本机直连',
              titleTone: this.palette().dangerRed,
              isDark: this.focus.isDarkTheme(),
              enabledState: !this.connectionBusy,
              showArrow: false,
              onTap: (): void => {
                void this.disconnectLocalDirect();
              }
            })
          }

          if (this.connectionMode === 'live_relay' && !this.isSignedOut() &&
            this.displayedRelayAccountId.length > 0) {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsNavItemRow({
              rowTitle: '退出当前账号',
              rowValue: relayRegionLabel(this.region),
              titleTone: this.palette().dangerRed,
              isDark: this.focus.isDarkTheme(),
              enabledState: !this.connectionBusy,
              showArrow: false,
              onTap: (): void => {
                this.confirmLogout();
              }
            })
          }
        }
      }
      .width('100%')
      .padding({
        left: KimiSpacing.MD,
        right: KimiSpacing.MD,
        top: KimiSpacing.SM,
        bottom: this.bottomReserveVp
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Top)
  }
}
