import {
  getKimiPalette,
  KimiColorPalette,
  KimiSpacing,
  KimiTypography,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceProvider,
  DeviceListResponse,
  getWorkspaceFocusStore,
  GlobalConfigSnapshot,
  IRemoteDataSource,
  ModelAliasItem,
  OAuthUsageResult,
  OAuthUserInfo,
  OAuthUserInfoResult,
  RcDevice,
  RelayUserProfile,
  RemoteSourceSnapshot,
  SettingsSectionAnchor,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  anchorToSubpage,
  parseSettingsSubpageId,
  SettingsSubpageId,
  settingsSubpageRoute,
  settingsSubpageTitle,
  SettingsTone
} from '../models/SettingsUiTypes';
import { readInstalledAppVersion } from '../models/AppUpdate';
import { AsyncSlot, SettingsReloadCoalescer, SETTINGS_RELOAD_MERGE_WINDOW_MS } from '../models/SettingsLoadSupport';
import { buildSettingsScopeKey, updateCachedSettingsScope } from '../models/SettingsSubpageSessionCache';
import { SettingsStatusBadge } from './common/SettingsPrimitives';
import {
  SETTINGS_CARD_RADIUS,
  settingsCardBackground,
  SettingsGroupedCard,
  SettingsModalBackHeader,
  SettingsNavItemRow,
  SettingsRowDivider
} from './common/SettingsNativeRows';
import { SettingsPhonePreferencesSections } from './SettingsPhonePreferencesSections';
import { SettingsMcpFoldCard } from './SettingsMcpFoldCard';
import { AccountQuotaSubpage } from './subpages/AccountQuotaSubpage';
import { AboutSubpage } from './subpages/AboutSubpage';
import { FeedbackSubpage } from './subpages/FeedbackSubpage';
import { LegalDocumentSubpage } from './subpages/LegalDocumentSubpage';
import { DeveloperOptionsSubpage } from './subpages/DeveloperOptionsSubpage';
import { NewSessionDefaultsSubpage } from './subpages/NewSessionDefaultsSubpage';
import { ModelSelectionSubpage } from './subpages/ModelSelectionSubpage';
import { ProvidersSubpage } from './subpages/ProvidersSubpage';
import { DevicesSshSubpage } from './subpages/DevicesSshSubpage';
import { SshHostEditorSubpage } from './subpages/SshHostEditorSubpage';
import { SessionMaintenanceSubpage } from './subpages/SessionMaintenanceSubpage';

type SettingsModalPopHandler = () => boolean;
let activeSettingsModalPopHandler: SettingsModalPopHandler | undefined = undefined;

export function popActiveSettingsModalSubpage(): boolean {
  return activeSettingsModalPopHandler !== undefined ? activeSettingsModalPopHandler() : false;
}

class SettingsCenterSummary {
  nickname: string = '未登录';
  userLevel: string = '';
  connectionBadge: string = '';
  connectionBadgeTone: SettingsTone = 'neutral';
  subtitleHint: string = '';
  quotaSummary: string = '';
  defaultModelLabel: string = '';
  devicesSummary: string = '';
  accountFailed: boolean = false;
  quotaFailed: boolean = false;
  modelsFailed: boolean = false;
  devicesFailed: boolean = false;
  loading: boolean = false;

  clone(): SettingsCenterSummary {
    const copy: SettingsCenterSummary = new SettingsCenterSummary();
    copy.nickname = this.nickname;
    copy.userLevel = this.userLevel;
    copy.connectionBadge = this.connectionBadge;
    copy.connectionBadgeTone = this.connectionBadgeTone;
    copy.subtitleHint = this.subtitleHint;
    copy.quotaSummary = this.quotaSummary;
    copy.defaultModelLabel = this.defaultModelLabel;
    copy.devicesSummary = this.devicesSummary;
    copy.accountFailed = this.accountFailed;
    copy.quotaFailed = this.quotaFailed;
    copy.modelsFailed = this.modelsFailed;
    copy.devicesFailed = this.devicesFailed;
    copy.loading = this.loading;
    return copy;
  }
}

@ComponentV2
export struct SettingsCenterPanel {
  @Param bottomReserveVp: number = 24;
  @Param isModalMode: boolean = false;
  @Param onOpenRoute?: (routeName: string) => void = undefined;
  @Param onRequestClose?: () => void = undefined;
  @Param onRequestBack?: () => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private directSubpageRoot: boolean = false;
  @Local private summary: SettingsCenterSummary = new SettingsCenterSummary();
  @Local private mcpExpandSignal: number = 0;

  private readonly modalNavStack: NavPathStack = new NavPathStack();
  private readonly homeScroller: Scroller = new Scroller();
  private readonly versionName: string = readInstalledAppVersion().versionName;
  private readonly modalPopHandler: SettingsModalPopHandler = (): boolean => this.popModalSubpage();
  private loadToken: number = 0;
  private disposed: boolean = false;
  private summaryReload: SettingsReloadCoalescer = new SettingsReloadCoalescer(
    SETTINGS_RELOAD_MERGE_WINDOW_MS,
    (): void => {
      void this.loadSummaries();
    }
  );

  private extensionsScrollTimer: number = -1;
  private appearanceScrollTimer: number = -1;
  private deferredSubpageTimer: number = -1;
  private accountCardHeightVp: number = 0;

  private clearNavigationTimers(): void {
    if (this.extensionsScrollTimer >= 0) {
      clearTimeout(this.extensionsScrollTimer);
      this.extensionsScrollTimer = -1;
    }
    if (this.appearanceScrollTimer >= 0) {
      clearTimeout(this.appearanceScrollTimer);
      this.appearanceScrollTimer = -1;
    }
    if (this.deferredSubpageTimer >= 0) {
      clearTimeout(this.deferredSubpageTimer);
      this.deferredSubpageTimer = -1;
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  aboutToAppear(): void {
    this.disposed = false;
    if (this.isModalMode) {
      activeSettingsModalPopHandler = this.modalPopHandler;
    }
    void this.loadSummaries();
    this.consumeTargetSection(true);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearNavigationTimers();
    if (activeSettingsModalPopHandler === this.modalPopHandler) {
      activeSettingsModalPopHandler = undefined;
    }
    this.loadToken += 1;
    this.summaryReload.cancel();
  }

  @Monitor('focus.settingsTargetSection')
  onTargetSectionChanged(): void {
    this.consumeTargetSection(false);
  }

  @Monitor('focus.activeDeviceId', 'focus.connectionHealth', 'focus.lastConfigMutationSeq',
    'focus.lastScenarioEventSeq', 'focus.lastHostMutationSeq', 'focus.lastCapabilityMutationSeq',
    'focus.activeRelayRegion', 'focus.activeDataSourceMode', 'focus.remoteAccessState', 'focus.activeLocalOrigin')
  onSummaryDependencyChanged(): void {
    this.loadToken += 1;
    this.summaryReload.schedule();
  }

  private consumeTargetSection(deferredForRoute: boolean): void {
    const target: SettingsSectionAnchor = this.focus.settingsTargetSection;
    if (target.length === 0) {
      return;
    }
    this.focus.settingsTargetSection = '';
    const subpage: SettingsSubpageId | undefined = anchorToSubpage(target);
    if (subpage === undefined) {
      if (this.isModalMode && this.modalNavStack.size() > 0) {
        this.directSubpageRoot = false;
        this.modalNavStack.clear(false);
      }
      if (target === 'extensions') {
        this.mcpExpandSignal += 1;
        if (this.extensionsScrollTimer >= 0) {
          clearTimeout(this.extensionsScrollTimer);
        }
        this.extensionsScrollTimer = setTimeout(() => {
          this.extensionsScrollTimer = -1;
          if (!this.disposed) {
            this.homeScroller.scrollEdge(Edge.Bottom);
          }
        }, 60);
      } else if (target === 'appearance') {
        if (this.appearanceScrollTimer >= 0) {
          clearTimeout(this.appearanceScrollTimer);
        }
        this.appearanceScrollTimer = setTimeout(() => {
          this.appearanceScrollTimer = -1;
          if (!this.disposed) {
            const offset: number = this.accountCardHeightVp > 0
              ? this.accountCardHeightVp + KimiSpacing.MD
              : 88;
            this.homeScroller.scrollTo({ xOffset: 0, yOffset: offset, animation: { duration: 220 } });
          }
        }, 60);
      }
      return;
    }
    if (this.isModalMode) {
      this.directSubpageRoot = true;
      this.modalNavStack.clear(false);
      this.modalNavStack.pushPathByName(subpage, undefined, false);
      return;
    }
    if (deferredForRoute) {
      if (this.deferredSubpageTimer >= 0) {
        clearTimeout(this.deferredSubpageTimer);
      }
      this.deferredSubpageTimer = setTimeout(() => {
        this.deferredSubpageTimer = -1;
        if (!this.disposed) {
          this.openSubpage(subpage);
        }
      }, 0);
      return;
    }
    this.openSubpage(subpage);
  }

  private openSubpage(page: SettingsSubpageId): void {
    if (this.isModalMode) {
      this.modalNavStack.pushPathByName(page, undefined, true);
      return;
    }
    if (this.onOpenRoute !== undefined) {
      this.onOpenRoute(settingsSubpageRoute(page));
    }
  }

  popModalSubpage(): boolean {
    const depth: number = this.modalNavStack.size();
    if (depth === 0) {
      return false;
    }
    if (this.directSubpageRoot && depth === 1) {
      if (this.onRequestBack !== undefined) {
        this.onRequestBack();
        return true;
      }
      if (this.onRequestClose !== undefined) {
        this.onRequestClose();
        return true;
      }
      return false;
    }
    this.modalNavStack.pop(true);
    if (depth <= 1) {
      this.directSubpageRoot = false;
      void this.loadSummaries();
    }
    return true;
  }

  private async loadSummaries(): Promise<void> {
    this.loadToken += 1;
    const token: number = this.loadToken;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
    const ds: IRemoteDataSource = source.source;
    const demoMode: boolean = ds.getMode() === 'mock_demo';
    const localMode: boolean = ds.getMode() === 'live_local';
    const accessState: string = DataSourceProvider.getRemoteAccessState();

    if (!demoMode && !localMode && accessState === 'signed_out') {
      this.applySignedOutSummary();
      return;
    }

    const pending: SettingsCenterSummary = this.summary.clone();
    pending.loading = true;
    if (localMode && (pending.nickname.length === 0 || pending.nickname === '未登录')) {
      pending.nickname = '本机直连服务已连接';
      pending.connectionBadge = '本机直连';
      pending.connectionBadgeTone = 'success';
    }
    this.summary = pending;
    const summary: SettingsCenterSummary = new SettingsCenterSummary();
    const tasks: Promise<void>[] = [
      this.collectIdentitySummary(ds, demoMode, localMode, summary),
      this.collectQuotaSummary(ds, demoMode, localMode, accessState, summary),
      this.collectDefaultsSummary(source, summary),
      this.collectDevicesSummary(ds, summary)
    ];
    await Promise.allSettled(tasks);
    if (this.disposed || token !== this.loadToken || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }
    this.summary = summary;
  }

  private applySignedOutSummary(): void {
    const signedOut: SettingsCenterSummary = new SettingsCenterSummary();
    signedOut.subtitleHint = '应用内账号授权登录，连接多台受控电脑';
    this.summary = signedOut;
  }

  private async collectIdentitySummary(ds: IRemoteDataSource, demoMode: boolean, localMode: boolean,
    summary: SettingsCenterSummary): Promise<void> {
    const infoSlot: AsyncSlot<OAuthUserInfo> = new AsyncSlot<OAuthUserInfo>();
    const profileSlot: AsyncSlot<RelayUserProfile> = new AsyncSlot<RelayUserProfile>();
    await Promise.allSettled([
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
        }),
      localMode ? Promise.resolve() : ds.getRelayUser()
        .then((value: RelayUserProfile): void => {
          profileSlot.value = value;
        })
        .catch((): void => {
          profileSlot.failed = true;
        })
    ]);
    const info: OAuthUserInfo | undefined = infoSlot.value;
    const profile: RelayUserProfile | undefined = profileSlot.value;
    const oauthName: string = info !== undefined ? info.nickname : '';
    const relayName: string = profile !== undefined ? profile.nickname : '';
    const oauthLevel: string = info !== undefined ? info.userLevelName : '';
    const relayLevel: string = profile !== undefined ? profile.userLevelName : '';
    if (localMode) {
      summary.connectionBadge = '本机直连';
      summary.connectionBadgeTone = 'success';
      if (oauthName.length > 0) {
        summary.nickname = oauthName;
        summary.userLevel = oauthLevel;
        summary.subtitleHint = '本机直连服务已连接';
      } else {
        summary.nickname = '本机直连服务已连接';
        summary.userLevel = '';
        summary.subtitleHint = '当前通过本机令牌直连，登录云端账号可跨公网连接多台电脑';
      }
      summary.accountFailed = false;
      return;
    }
    summary.nickname = oauthName.length > 0
      ? oauthName
      : (relayName.length > 0 ? relayName : (demoMode ? 'Demo 开发者' : '已登录'));
    summary.userLevel = oauthLevel.length > 0
      ? oauthLevel
      : (relayLevel.length > 0 ? relayLevel : (demoMode ? '演示' : ''));
    summary.accountFailed = infoSlot.failed && profileSlot.failed;
  }

  private async collectQuotaSummary(ds: IRemoteDataSource, demoMode: boolean, localMode: boolean,
    accessState: string, summary: SettingsCenterSummary): Promise<void> {
    if (!demoMode && !localMode && accessState !== 'target_selected') {
      summary.quotaSummary = '';
      return;
    }
    try {
      const usage: OAuthUsageResult = await ds.getOAuthUsage(undefined, '');
      if (usage.kind === 'error') {
        summary.quotaFailed = !localMode;
        summary.quotaSummary = '';
        return;
      }
      summary.quotaSummary = this.formatQuotaSummary(usage);
    } catch (_err) {
      summary.quotaFailed = !localMode;
      summary.quotaSummary = '';
    }
  }

  private async collectDefaultsSummary(source: RemoteSourceSnapshot, summary: SettingsCenterSummary): Promise<void> {
    const ds: IRemoteDataSource = source.source;
    const snapshotSlot: AsyncSlot<GlobalConfigSnapshot> = new AsyncSlot<GlobalConfigSnapshot>();
    const modelsSlot: AsyncSlot<ModelAliasItem[]> = new AsyncSlot<ModelAliasItem[]>();
    await Promise.allSettled([
      ds.getConfig('')
        .then((value: GlobalConfigSnapshot): void => {
          snapshotSlot.value = value;
        })
        .catch((): void => {
          snapshotSlot.failed = true;
        }),
      ds.listModels('')
        .then((value: ModelAliasItem[]): void => {
          modelsSlot.value = value;
        })
        .catch((): void => {
          modelsSlot.failed = true;
        })
    ]);
    const snapshot: GlobalConfigSnapshot | undefined = snapshotSlot.value;
    const models: ModelAliasItem[] | undefined = modelsSlot.value;
    if (snapshot !== undefined || models !== undefined) {
      updateCachedSettingsScope(buildSettingsScopeKey(source), models, snapshot);
    }
    if (snapshot === undefined && models === undefined) {
      summary.modelsFailed = snapshotSlot.failed || modelsSlot.failed;
      return;
    }
    const modelId: string = snapshot?.defaultModel ?? (models !== undefined && models.length > 0 ? models[0].model : '');
    if (modelId.length === 0) {
      summary.defaultModelLabel = '';
      return;
    }
    const matched: ModelAliasItem | undefined = models?.find((item: ModelAliasItem): boolean => item.model === modelId);
    const display: string = matched?.displayName ?? '';
    summary.defaultModelLabel = display.length > 0 ? display : modelId;
  }

  private async collectDevicesSummary(ds: IRemoteDataSource, summary: SettingsCenterSummary): Promise<void> {
    if (ds.getMode() === 'live_local') {
      summary.devicesSummary = this.focus.connectionHealth === ConnectionHealthState.ONLINE ? '直连在线' : '本机直连';
      return;
    }
    try {
      const response: DeviceListResponse = await ds.listDevices();
      const online: number = response.devices.filter((d: RcDevice): boolean => d.status === 'online').length;
      summary.devicesSummary = this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING
        ? '休眠'
        : `${online}/${response.devices.length} 在线`;
    } catch (_err) {
      summary.devicesFailed = true;
      summary.devicesSummary = this.focus.connectionHealth === ConnectionHealthState.ONLINE ? '在线' : '';
    }
  }

  private defaultsRowValue(): string {
    if (this.summary.modelsFailed) {
      return '加载失败';
    }
    if (this.summary.loading && this.summary.defaultModelLabel.length === 0) {
      return '同步中…';
    }
    return this.summary.defaultModelLabel;
  }

  private devicesRowValue(): string {
    if (this.summary.devicesFailed) {
      return '加载失败';
    }
    if (this.summary.loading && this.summary.devicesSummary.length === 0) {
      return '同步中…';
    }
    return this.summary.devicesSummary;
  }

  private failureTone(failed: boolean): string {
    return failed ? this.palette().warningAmber : '';
  }

  private formatQuotaSummary(result: OAuthUsageResult): string {
    if (result.kind !== 'ok' || result.quota === undefined) {
      return '';
    }
    const parts: string[] = [];
    if (result.quota.usages.limit5h !== undefined) {
      parts.push(`5h ${Math.round(result.quota.usages.limit5h.usedRatio * 100)}%`);
    }
    if (result.quota.usages.limit7d !== undefined) {
      parts.push(`7d ${Math.round(result.quota.usages.limit7d.usedRatio * 100)}%`);
    }
    return parts.join(' · ');
  }

  private accountSubtitleText(): string {
    if (this.summary.quotaSummary.length > 0) {
      return this.summary.subtitleHint.length > 0
        ? `${this.summary.subtitleHint} · ${this.summary.quotaSummary}`
        : this.summary.quotaSummary;
    }
    return this.summary.subtitleHint;
  }

  private computerGroupTitle(): string {
    if (this.focus.activeDeviceName.length > 0) {
      return `受控电脑本机 · ${this.focus.activeDeviceName}`;
    }
    if (this.focus.activeDataSourceMode === 'live_local') {
      return '受控电脑本机 · 本机直连服务';
    }
    return '受控电脑本机';
  }

  @Builder
  private renderAccountCard(): void {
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
          Text(this.summary.nickname)
            .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
            .fontWeight(600)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (this.summary.userLevel.length > 0) {
            SettingsStatusBadge({
              label: this.summary.userLevel,
              tone: 'brand',
              isDark: this.focus.isDarkTheme()
            })
          }
          if (this.summary.connectionBadge.length > 0) {
            SettingsStatusBadge({
              label: this.summary.connectionBadge,
              tone: this.summary.connectionBadgeTone,
              isDark: this.focus.isDarkTheme()
            })
          }
        }
        .width('100%')

        if (this.summary.quotaSummary.length > 0) {
          Text(this.accountSubtitleText())
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else if (this.summary.loading) {
          Text('正在同步账号与额度…')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
        } else if (this.summary.subtitleHint.length > 0) {
          Text(this.summary.subtitleHint)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else if (this.summary.quotaFailed) {
          Text('额度读取失败')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().warningAmber)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        if (this.summary.accountFailed) {
          Text('账号资料加载失败')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().warningAmber)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([this.palette().textTertiary])
        .flexShrink(0)
    }
    .width('100%')
    .constraintSize({ minHeight: 68 })
    .padding({ left: 16, right: 14, top: 12, bottom: 12 })
    .borderRadius(SETTINGS_CARD_RADIUS)
    .attributeModifier(new RowPressFeedback(
      this.focus.isDarkTheme(),
      settingsCardBackground(this.focus.isDarkTheme(), this.isModalMode),
      this.palette().surfacePressed
    ))
    .alignItems(VerticalAlign.Center)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      if (typeof newArea.height === 'number' && newArea.height > 0) {
        this.accountCardHeightVp = newArea.height;
      }
    })
    .onClick(() => {
      this.openSubpage('account');
    })
  }

  @Builder
  private renderSectionHeading(title: string): void {
    Text(title)
      .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
      .fontWeight(FontWeight.Medium)
      .fontColor(this.palette().textSecondary)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .width('100%')
      .padding({ left: 4, right: 4, top: 2 })
  }

  @Builder
  private renderHome(): void {
    Scroll(this.homeScroller) {
      Column({ space: KimiSpacing.MD }) {
        this.renderSectionHeading('这台手机')

        this.renderAccountCard()

        SettingsPhonePreferencesSections({
          isModalMode: this.isModalMode
        })

        SettingsGroupedCard({
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          SettingsNavItemRow({
            rowTitle: '关于与反馈',
            rowValue: `v${this.versionName}`,
            symbol: $r('sys.symbol.info_circle'),
            isDark: this.focus.isDarkTheme(),
            onTap: (): void => {
              this.openSubpage('about');
            }
          })
        }

        SettingsGroupedCard({
          groupTitle: this.computerGroupTitle(),
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          SettingsNavItemRow({
            rowTitle: '智能体与会话',
            rowValue: this.defaultsRowValue(),
            valueTone: this.failureTone(this.summary.modelsFailed),
            symbol: $r('sys.symbol.star_fill'),
            isDark: this.focus.isDarkTheme(),
            onTap: (): void => {
              this.openSubpage('defaults');
            }
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme(), insetLeading: 48 })
          SettingsMcpFoldCard({
            isModalMode: this.isModalMode,
            expandSignal: this.mcpExpandSignal
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme(), insetLeading: 48 })
          SettingsNavItemRow({
            rowTitle: '设备与 SSH',
            rowValue: this.devicesRowValue(),
            valueTone: this.failureTone(this.summary.devicesFailed),
            symbol: $r('sys.symbol.desktop'),
            isDark: this.focus.isDarkTheme(),
            onTap: (): void => {
              this.openSubpage('devices');
            }
          })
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

  @Builder
  private renderModalSubpageContent(page: SettingsSubpageId): void {
    if (page === 'account') {
      AccountQuotaSubpage({
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (page === 'about') {
      AboutSubpage({
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp,
        onOpenDeveloper: (): void => {
          this.openSubpage('developer');
        },
        onOpenSubpage: (target: SettingsSubpageId): void => {
          this.openSubpage(target);
        }
      })
    } else if (page === 'feedback') {
      FeedbackSubpage({
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (page === 'user_agreement') {
      LegalDocumentSubpage({
        kind: 'user_agreement',
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (page === 'privacy_policy') {
      LegalDocumentSubpage({
        kind: 'privacy_policy',
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (page === 'developer') {
      DeveloperOptionsSubpage({
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (page === 'defaults') {
      NewSessionDefaultsSubpage({
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp,
        onOpenSubpage: (target: SettingsSubpageId): void => {
          this.openSubpage(target);
        }
      })
    } else if (page === 'default_model') {
      ModelSelectionSubpage({
        mode: 'default',
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (page === 'secondary_model') {
      ModelSelectionSubpage({
        mode: 'secondary',
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (page === 'providers') {
      ProvidersSubpage({
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (page === 'ssh_host_editor') {
      SshHostEditorSubpage({
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp,
        onDone: (): void => {
          this.popModalSubpage();
        }
      })
    } else if (page === 'archived_sessions') {
      SessionMaintenanceSubpage({
        kind: 'archived',
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (page === 'cleanup_sessions') {
      SessionMaintenanceSubpage({
        kind: 'cleanup',
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp
      })
    } else {
      DevicesSshSubpage({
        isModalMode: true,
        bottomReserveVp: this.bottomReserveVp,
        onOpenRoute: this.onOpenRoute,
        onOpenSubpage: (target: SettingsSubpageId): void => {
          this.openSubpage(target);
        },
        onRequestClose: this.onRequestClose
      })
    }
  }

  @Builder
  private renderModalNavDestination(name: string): void {
    NavDestination() {
      Column({ space: 0 }) {
        SettingsModalBackHeader({
          title: settingsSubpageTitle(parseSettingsSubpageId(name) ?? 'account'),
          isDark: this.focus.isDarkTheme(),
          onBack: (): void => {
            this.popModalSubpage();
          }
        })

        Column() {
          this.renderModalSubpageContent(parseSettingsSubpageId(name) ?? 'account')
        }
        .layoutWeight(1)
        .width('100%')
        .backgroundColor(this.palette().canvasBg)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().canvasBg)
    }
    .hideTitleBar(true)
    .backgroundColor(this.palette().canvasBg)
    .onBackPressed((): boolean => {
      return this.popModalSubpage();
    })
  }

  build() {
    Column({ space: 0 }) {
      if (this.isModalMode) {
        Navigation(this.modalNavStack) {
          Column({ space: 0 }) {
            this.renderHome()
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.palette().canvasBg)
        }
        .mode(NavigationMode.Stack)
        .hideTitleBar(true)
        .hideToolBar(true)
        .navDestination(this.renderModalNavDestination)
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette().canvasBg)
      } else {
        this.renderHome()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
  }
}
