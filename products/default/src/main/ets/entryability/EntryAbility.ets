import {
  AbilityConstant,
  Configuration,
  ConfigurationConstant,
  UIAbility,
  Want
} from '@kit.AbilityKit';
import { privacyManager } from '@kit.AppGalleryKit';
import { display, KeyboardAvoidMode, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BreakpointObserver, BreakpointState, getBreakpointState, ShellFormFactor } from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceProvider,
  FocusColorModePreference,
  getWorkspaceFocusStore,
  IAuthCredentialProvider,
  RelayRegion,
  RelayTargetSelection,
  RemoteSourceSnapshot,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, AuthVault, getAppPreferencesStore, getAuthVault, saveAppPreferences } from '@kimi/core_storage';
import { getSharedChatStreamController } from '@kimi/feat_chat';
import { closeAllActiveSideChats } from '@kimi/feat_workspace';
import { focusNotificationSession, NotificationSessionRoute, readNotificationRoute } from '../services/NotificationSessionRoute';
import { privacyConsentBridge, PrivacyConsentActions } from '../services/PrivacyConsentBridge';
import { RemoteNotificationCoordinator } from '../services/RemoteNotificationCoordinator';
import { applySystemBarTheme, resolveExplicitSystemIsDark } from '../shells/ShellControls';

const LOG_DOMAIN: number = 0x0000;
const LOG_TAG: string = 'KimiEntryAbility';
const PRIVACY_MANAGER_CAPABILITY: string = 'SystemCapability.AppGalleryService.PrivacyManager';
const WINDOW_SESSION_CAPABILITY: string = 'SystemCapability.Window.SessionManager';
const FOLD_METRICS_RECHECK_DELAYS_MS: number[] = [60, 220];
const RELAY_REGIONS: RelayRegion[] = ['mainland-cn', 'global'];

type FoldMetricsSource = 'foldDisplayModeChange' | 'foldStatusChange';
type WindowMetricsSource = FoldMetricsSource | 'windowSizeChange' | 'windowRect';

function hasHostedPrivacyConsent(requireCurrentVersion: boolean = true): boolean {
  if (!canIUse(PRIVACY_MANAGER_CAPABILITY)) {
    return false;
  }
  try {
    const info: privacyManager.AppPrivacyMgmtInfo = privacyManager.getAppPrivacyMgmtInfo();
    if (info.type !== privacyManager.AppPrivacyMgmtType.FULL_MODE) {
      return false;
    }
    const results: privacyManager.AppPrivacyResult[] = privacyManager.getAppPrivacyResult();
    return results.some((record: privacyManager.AppPrivacyResult): boolean =>
      record.type === privacyManager.AppPrivacyType.PRIVACY_AGREEMENT &&
      record.result === privacyManager.AppPrivacyResultType.FULL_MODE_AGREED &&
      (!requireCurrentVersion || (record.id.length > 0 && Number.isSafeInteger(record.versionCode) &&
        info.privacyInfo.some((link: privacyManager.AppPrivacyLink): boolean =>
          link.type === privacyManager.AppPrivacyLinkType.PRIVACY_STATEMENT_LINK &&
          link.id === record.id && link.versionCode === record.versionCode))));
  } catch (_error) {
    return false;
  }
}

class EntryAuthCredentialProvider implements IAuthCredentialProvider {
  private readonly vault: AuthVault;
  private readonly canPersist: () => boolean;

  constructor(vault: AuthVault, canPersist: () => boolean) {
    this.vault = vault;
    this.canPersist = canPersist;
  }

  getRelayCookie(region: RelayRegion): string {
    return this.vault.getRelayCookie(region);
  }

  getRelayAccountId(region: RelayRegion): string {
    return this.vault.getRelayAccountId(region);
  }

  getRememberedRelayDeviceId(region: RelayRegion): string {
    return this.vault.getRememberedRelayDeviceId(region);
  }

  async rememberRelayDevice(region: RelayRegion, accountId: string, deviceId: string, alias?: string): Promise<void> {
    if (this.canPersist()) {
      await this.vault.rememberRelayDevice(region, accountId, deviceId, alias ?? '');
    }
  }

  async setRelayCookie(region: RelayRegion, cookieValue: string, expectedAccountId?: string): Promise<void> {
    if (this.canPersist()) {
      await this.vault.setRelayCookie(region, cookieValue, expectedAccountId);
    }
  }

  async clearRelayCookie(region: RelayRegion, expectedAccountId?: string): Promise<void> {
    await this.vault.clearRelayCookie(region, expectedAccountId);
  }

  getLocalBaseUrl(): string {
    return this.vault.getLocalBaseUrl();
  }

  getLocalBearerToken(): string {
    return this.vault.getLocalBearerToken();
  }

  async setLocalConnection(baseUrl: string, bearerToken: string): Promise<void> {
    if (this.canPersist()) {
      await this.vault.setLocalConnection(baseUrl, bearerToken);
    }
  }

  async clearLocalConnection(): Promise<void> {
    await this.vault.clearLocalConnection();
  }
}

export default class EntryAbility extends UIAbility {
  private windowStage?: window.WindowStage;
  private mainWindow?: window.Window;
  private windowSizeChangeCb?: (size: window.Size) => void;
  private avoidAreaChangeCb?: (data: window.AvoidAreaOptions) => void;
  private windowStatusChangeCb?: (status: window.WindowStatusType) => void;
  private foldDisplayModeChangeCb?: (mode: display.FoldDisplayMode) => void;
  private foldStatusChangeCb?: (status: display.FoldStatus) => void;
  private foldMetricsRecheckTimers: number[] = [];
  private foldMetricsSeq: number = 0;
  private notificationCoordinator?: RemoteNotificationCoordinator;
  private pendingNotificationRoute?: NotificationSessionRoute;
  private notificationRouteSeq: number = 0;
  private notificationDeviceSelectionSeq: number = 0;
  private remoteSessionRestored: boolean = false;
  private remoteSessionRestoring: boolean = false;
  private postConsentServicesStarted: boolean = false;
  private privacyAgreementPending: boolean = false;
  private privacyExitRequested: boolean = false;
  private releasePrivacyBridge?: () => void;
  private destroyed: boolean = false;

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const initialDark: boolean | undefined = resolveExplicitSystemIsDark(this.context.config.colorMode);
    if (initialDark !== undefined) {
      focus.systemIsDark = initialDark;
    }
    focus.appInForeground = false;
    focus.privacyConsentAccepted = false;
    focus.privacyConsentCheckReady = false;
    this.receiveNotificationWant(want);
    hilog.info(LOG_DOMAIN, LOG_TAG, 'EntryAbility onCreate complete.');
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.receiveNotificationWant(want);
  }

  onForeground(): void {
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.appInForeground = true;
    if (focus.colorModePreference === 'system') {
      const liveDark: boolean | undefined = resolveExplicitSystemIsDark(this.context.config.colorMode);
      if (liveDark !== undefined) {
        focus.systemIsDark = liveDark;
      }
    }
    if (this.mainWindow !== undefined) {
      this.syncWindowMetrics(this.mainWindow);
      this.syncSystemBarTheme(this.mainWindow, focus.isDarkTheme());
    }
    if (!this.canUseRemoteServices()) {
      return;
    }
    void DataSourceProvider.notifyAppForeground().catch((error: BusinessError): void => {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'Remote foreground recovery failed (%{public}d)', error.code ?? -1);
    });
  }

  onBackground(): void {
    getWorkspaceFocusStore().appInForeground = false;
  }

  onDestroy(): void {
    this.destroyed = true;
    closeAllActiveSideChats();
    this.unregisterWindowListeners();
    this.notificationRouteSeq += 1;
    this.releasePrivacyBridge?.();
    this.releasePrivacyBridge = undefined;
    this.stopNotificationCoordinator();
  }

  private stopNotificationCoordinator(): void {
    this.notificationCoordinator?.dispose();
    this.notificationCoordinator = undefined;
  }

  private canUseRemoteServices(): boolean {
    return !this.destroyed && !this.privacyExitRequested && getWorkspaceFocusStore().privacyConsentAccepted;
  }

  private receiveNotificationWant(want: Want): void {
    const route: NotificationSessionRoute | undefined = readNotificationRoute(want);
    if (route !== undefined) {
      this.notificationRouteSeq += 1;
      const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
      focus.clearPendingJump();
      focus.notificationSessionLoading = this.remoteSessionRestoring;
      this.pendingNotificationRoute = route;
      if (this.canUseRemoteServices() && this.remoteSessionRestored && !this.remoteSessionRestoring) {
        void this.openNotificationSession();
      }
    }
  }

  private async openNotificationSession(coldLocal: boolean = false): Promise<void> {
    const route: NotificationSessionRoute | undefined = this.pendingNotificationRoute;
    if (!this.canUseRemoteServices() || !this.remoteSessionRestored || route === undefined) {
      return;
    }
    const seq: number = this.notificationRouteSeq;
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const isLatest = (): boolean => seq === this.notificationRouteSeq && this.canUseRemoteServices();
    try {
      const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(route.sessionId, route.hostId);
      if (!route.matchesConnection(snapshot, focus.activeLocalOrigin)) {
        throw new Error('Notification is from another connection');
      }
      const switchDevice: boolean = route.deviceId !== snapshot.deviceId || this.notificationDeviceSelectionSeq > 0;
      if (switchDevice && snapshot.mode !== 'live_relay' && !coldLocal) {
        throw new Error('Notification is from another computer');
      }
      this.pendingNotificationRoute = undefined;
      if (switchDevice) {
        focus.notificationSessionLoading = true;
        this.notificationDeviceSelectionSeq = seq;
        try {
          await snapshot.source.selectTarget(route.deviceId, '');
        } finally {
          if (this.notificationDeviceSelectionSeq === seq) {
            this.notificationDeviceSelectionSeq = 0;
          }
        }
      }
      if (isLatest()) {
        await focusNotificationSession(focus, route, isLatest);
      }
    } catch (_error) {
      if (isLatest()) {
        this.pendingNotificationRoute = route;
        void this.mainWindow?.getUIContext().getPromptAction()
          .showToast({ message: '无法打开通知中的会话，请确认账号和电脑后重试。' });
      }
    } finally {
      if (isLatest()) {
        focus.notificationSessionLoading = false;
      }
    }
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    if (focus.colorModePreference === 'system') {
      const explicitDark: boolean | undefined = resolveExplicitSystemIsDark(newConfig.colorMode);
      if (explicitDark !== undefined) {
        focus.systemIsDark = explicitDark;
      }
    }
    if (this.mainWindow !== undefined) {
      this.syncWindowMetrics(this.mainWindow);
      this.syncSystemBarTheme(this.mainWindow, focus.isDarkTheme());
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.unregisterWindowListeners();
    this.mainWindow = undefined;
    this.windowStage = windowStage;
    windowStage.getMainWindow((winErr, mainWin) => {
      if (this.destroyed || this.windowStage !== windowStage) {
        return;
      }
      if (winErr !== undefined && winErr !== null && winErr.code !== 0) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'Failed to obtain main window: %{public}s', JSON.stringify(winErr));
      } else if (mainWin !== undefined) {
        this.mainWindow = mainWin;
        this.enableImmersiveWindow(mainWin);
      }

      windowStage.loadContent('pages/Index', (loadErr) => {
        if (this.destroyed || this.windowStage !== windowStage) {
          return;
        }
        if (loadErr !== undefined && loadErr !== null && loadErr.code !== 0) {
          hilog.error(LOG_DOMAIN, LOG_TAG, 'Failed to load pages/Index: %{public}s', JSON.stringify(loadErr));
          return;
        }
        // PersistenceV2 必须在 UIContext 就绪（loadContent 回调内）后才能连接到磁盘存储。
        const prefs: AppPreferencesStore = getAppPreferencesStore();
        this.hydratePersistedPreferences(prefs);
        this.initializePrivacyConsent(prefs);
        if (this.canUseRemoteServices()) {
          this.startPostConsentServices(prefs);
        }
        if (this.mainWindow !== undefined) {
          this.syncSystemBarTheme(this.mainWindow, getWorkspaceFocusStore().isDarkTheme());
          this.syncWindowMetrics(this.mainWindow);
          this.applyKeyboardAvoidMode(this.mainWindow);
          this.registerWindowListeners(this.mainWindow);
        }
      });
    });
  }

  private initializePrivacyConsent(prefs: AppPreferencesStore): void {
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const actions: PrivacyConsentActions = {
      agree: (): Promise<boolean> => this.agreeToPrivacy(prefs),
      decline: (): Promise<void> => this.declinePrivacy(),
      revoke: (): Promise<void> => this.revokePrivacy(prefs)
    };
    this.releasePrivacyBridge?.();
    this.releasePrivacyBridge = privacyConsentBridge.bind(actions);
    if (!prefs.privacyCredentialCleanupPending && !prefs.privacyLocallyRevoked && prefs.privacyAgreedVersion.length === 0 &&
      hasHostedPrivacyConsent()) {
      prefs.agreePrivacyPolicy();
    }
    focus.privacyConsentAccepted = !prefs.privacyCredentialCleanupPending && !prefs.privacyLocallyRevoked &&
      prefs.hasAgreedPrivacyPolicy();
    focus.privacyConsentCheckReady = true;
  }

  private async agreeToPrivacy(prefs: AppPreferencesStore): Promise<boolean> {
    if (this.privacyAgreementPending || this.privacyExitRequested || this.destroyed) {
      return false;
    }
    if (this.canUseRemoteServices()) {
      return true;
    }
    this.privacyAgreementPending = true;
    try {
      if (prefs.privacyCredentialCleanupPending && !await this.clearPrivacyCredentials()) {
        return false;
      }
      if (this.privacyExitRequested || this.destroyed) {
        return false;
      }
      prefs.privacyCredentialCleanupPending = false;
      prefs.agreePrivacyPolicy();
      getWorkspaceFocusStore().privacyConsentAccepted = true;
      this.startPostConsentServices(prefs);
      return true;
    } finally {
      this.privacyAgreementPending = false;
    }
  }

  private startPostConsentServices(prefs: AppPreferencesStore): void {
    if (!this.canUseRemoteServices() || this.postConsentServicesStarted) {
      return;
    }
    this.postConsentServicesStarted = true;
    const vault: AuthVault = getAuthVault();
    DataSourceProvider.bindCredentialProvider(new EntryAuthCredentialProvider(vault, () => this.canUseRemoteServices()));
    this.notificationCoordinator = new RemoteNotificationCoordinator(this.context, getWorkspaceFocusStore(), prefs);
    void this.restoreRemoteSession(prefs).catch((error: BusinessError): void => {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'Remote session restore failed (%{public}d)', error.code ?? -1);
    }).finally((): void => {
      if (this.canUseRemoteServices() && !this.destroyed) {
        this.notificationCoordinator?.start();
        if (!this.remoteSessionRestored) {
          this.remoteSessionRestored = true;
          void this.openNotificationSession();
        }
      }
    });
  }

  private async declinePrivacy(): Promise<void> {
    if (this.privacyExitRequested || this.destroyed || this.canUseRemoteServices()) {
      return;
    }
    this.privacyExitRequested = true;
    this.pendingNotificationRoute = undefined;
    await this.terminateForPrivacy();
  }

  private async revokePrivacy(prefs: AppPreferencesStore): Promise<void> {
    if (!this.canUseRemoteServices()) {
      return;
    }
    this.privacyExitRequested = true;
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.privacyConsentCheckReady = false;
    focus.privacyConsentAccepted = false;
    focus.notificationSessionLoading = false;
    this.remoteSessionRestored = false;
    this.notificationRouteSeq += 1;
    this.pendingNotificationRoute = undefined;

    prefs.privacyCredentialCleanupPending = true;
    prefs.dataSourceMode = 'live_relay';
    prefs.localServerOrigin = '';
    prefs.lastSelectedDeviceId = '';
    prefs.lastSelectedSessionId = '';
    prefs.lastLiveDeviceId = '';
    prefs.lastLiveDeviceAlias = '';
    prefs.revokePrivacyPolicy();
    try {
      this.stopNotificationCoordinator();
    } finally {
      try {
        DataSourceProvider.switchToLoggedOutRelay(prefs.relayRegion, '隐私授权已撤回。');
        getSharedChatStreamController().resetForSourceChange();
        this.revokeHostedPrivacyConsent();
      } finally {
        prefs.privacyCredentialCleanupPending = !await this.clearPrivacyCredentials();
        saveAppPreferences();
        await this.terminateForPrivacy();
      }
    }
  }

  private revokeHostedPrivacyConsent(): void {
    if (!hasHostedPrivacyConsent(false)) {
      return;
    }
    try {
      privacyManager.disableService();
    } catch (_error) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'Hosted privacy consent could not be revoked.');
    }
  }

  private async clearPrivacyCredentials(): Promise<boolean> {
    const vault: AuthVault = getAuthVault();
    let relayCleared: boolean = true;
    let localCleared: boolean = true;
    try {
      await vault.clearAllRelayCookies();
    } catch (_error) {
      for (const region of RELAY_REGIONS) {
        for (const account of vault.listRelayAccounts(region)) {
          await vault.clearRelayCookie(region, account.id).catch((): void => {});
        }
        try {
          await vault.clearRelayCookie(region);
        } catch (_regionError) {
          relayCleared = false;
        }
      }
    }
    try {
      await vault.clearLocalConnection();
    } catch (_error) {
      localCleared = false;
    }
    if (!relayCleared || !localCleared) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'Privacy credential cleanup needs to be retried.');
    }
    return relayCleared && localCleared;
  }

  private async terminateForPrivacy(): Promise<void> {
    try {
      await this.context.terminateSelf();
    } catch (error) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'Privacy exit failed (%{public}d)', (error as BusinessError).code ?? -1);
    }
  }

  onWindowStageDestroy(): void {
    this.windowStage = undefined;
    this.unregisterWindowListeners();
    this.mainWindow = undefined;
  }

  private enableImmersiveWindow(mainWin: window.Window): void {
    try {
      void mainWin.setWindowLayoutFullScreen(true);
      this.syncSystemBarTheme(mainWin, getWorkspaceFocusStore().isDarkTheme());
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'setWindowLayoutFullScreen fallback: %{public}s', String(err));
    }
  }

  private syncSystemBarTheme(mainWin: window.Window, isDark: boolean): void {
    applySystemBarTheme(mainWin, isDark);
  }

  private applyKeyboardAvoidMode(mainWin: window.Window): void {
    try {
      const uiContext = mainWin.getUIContext();
      // RESIZE 让根页面高度随软键盘收缩，底部 32vp 输入浮卡与 :btw 小窗输入行都能保持可见；
      // 弹窗类浮层由各自 SheetKeyboardAvoidMode 处理。
      uiContext.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'setKeyboardAvoidMode fallback: %{public}s', String(err));
    }
  }

  private syncApplicationColorMode(preference: FocusColorModePreference): void {
    try {
      const appCtx = this.context.getApplicationContext();
      if (preference === 'dark') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else if (preference === 'light') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'setColorMode fallback: %{public}s', String(err));
    }
  }

  private hydratePersistedPreferences(prefs: AppPreferencesStore): void {
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    focus.colorModePreference = prefs.colorModePreference;
    focus.materialTier = prefs.materialTier;
    focus.smartHoldingHandEnabled = prefs.smartHoldingHandEnabled;
    focus.edgeFlowLightEnabled = prefs.edgeFlowLightEnabled;
    focus.debugOverlayVisible = prefs.mockDebugOverlayEnabled;
    focus.agentCollapsePolicy = prefs.agentCollapsePolicy;
    focus.activeDataSourceMode = prefs.dataSourceMode;
    focus.activeRelayRegion = prefs.relayRegion;
    focus.activeLocalOrigin = prefs.localServerOrigin;
    focus.isDemoMode = prefs.dataSourceMode === 'mock_demo';
    this.syncApplicationColorMode(focus.colorModePreference);
  }

  private async restoreRemoteSession(prefs: AppPreferencesStore): Promise<void> {
    if (!this.canUseRemoteServices()) {
      return;
    }
    const vault: AuthVault = getAuthVault();
    await vault.hydrate();
    if (!this.canUseRemoteServices()) {
      return;
    }
    const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
    const route: NotificationSessionRoute | undefined = this.pendingNotificationRoute;
    const localOrigin: string = prefs.dataSourceMode === 'live_local' ?
      vault.getLocalBaseUrl().trim().replace(/\/+$/, '') : '';
    const localDeviceId: string = (prefs.lastLiveDeviceId ?? '').trim() || 'local-direct-host';
    const relayReady: boolean = prefs.dataSourceMode === 'live_relay' && vault.hasRelayCookie(prefs.relayRegion);
    const localReady: boolean = prefs.dataSourceMode === 'live_local' && localOrigin.length > 0;
    const preferRelayNotice: boolean = route !== undefined && relayReady && route.mode === 'live_relay' &&
      route.region === prefs.relayRegion && route.accountId.length > 0 &&
      route.accountId === vault.getRelayAccountId(prefs.relayRegion);
    const preferLocalNotice: boolean = route !== undefined && localReady && route.mode === 'live_local' &&
      route.region === prefs.relayRegion && route.localOrigin === localOrigin && route.deviceId === localDeviceId;
    if (preferRelayNotice || preferLocalNotice) {
      const live = DataSourceProvider.getLiveDataSource();
      live.configureMode(prefs.dataSourceMode, prefs.relayRegion, preferLocalNotice ? localOrigin : '');
      DataSourceProvider.setActiveDataSource(live);
      this.remoteSessionRestored = true;
      await this.openNotificationSession(preferLocalNotice);
      return;
    }

    const originalWant: number = this.notificationRouteSeq;
    this.remoteSessionRestoring = true;
    try {
      let restoration: Promise<void> = Promise.resolve();
      if (relayReady) {
        const accountId: string = vault.getRelayAccountId(prefs.relayRegion);
        const target: RelayTargetSelection | undefined = DataSourceProvider.getRememberedRelayTarget(prefs.relayRegion,
          accountId);
        const deviceId: string = DataSourceProvider.resolveRelayDeviceId(
          target?.deviceId ?? vault.getRememberedRelayDeviceId(prefs.relayRegion), prefs.lastLiveDeviceId);
        restoration = DataSourceProvider.switchToLiveRelay(prefs.relayRegion, deviceId);
      } else if (localReady) {
        restoration = DataSourceProvider.switchToLiveLocal(localOrigin, vault.getLocalBearerToken(), prefs.lastLiveDeviceId);
      } else if (prefs.dataSourceMode === 'mock_demo') {
        restoration = DataSourceProvider.switchToDemoMode();
      } else {
        const reason: string = prefs.dataSourceMode === 'live_local' ? '本机直连凭证已清除，请重新配对或登录。' :
          '当前未登录，请登录后连接真实电脑。';
        DataSourceProvider.switchToLoggedOutRelay(prefs.relayRegion, reason);
      }
      this.remoteSessionRestored = true;
      if (route !== undefined) {
        focus.notificationSessionLoading = true;
      }
      await restoration;
    } catch (_err) {
      if (!this.canUseRemoteServices()) {
        return;
      }
      focus.notificationSessionLoading = false;
      if (originalWant !== this.notificationRouteSeq) {
        return;
      }
      if (focus.connectionHealth === ConnectionHealthState.AUTH_EXPIRED) {
        // 凭证失效时保持干净的未登录引导态，不自动弹出登录层；用户可从侧栏或账号页主动登录。
        focus.clearRemoteFocus('登录后选择会话');
        focus.remoteAccessState = 'signed_out';
      } else if (DataSourceProvider.getRemoteAccessState() === 'target_selected' &&
        focus.connectionHealth === ConnectionHealthState.DISCONNECTED) {
        focus.connectionHealth = ConnectionHealthState.HOST_SLEEPING;
        focus.connectionHealthReason = '上次连接暂不可用，可在设备大厅重新探活或切换演示模式。';
      }
      return;
    } finally {
      this.remoteSessionRestoring = false;
    }
    if (!this.canUseRemoteServices()) {
      return;
    }
    const latestRoute: NotificationSessionRoute | undefined = originalWant === this.notificationRouteSeq ? route :
      this.pendingNotificationRoute;
    if (latestRoute !== undefined) {
      await this.openNotificationSession(latestRoute.mode === 'live_local');
    }
  }

  private detectFloatingWindow(mainWin: window.Window): boolean {
    try {
      if (canIUse(WINDOW_SESSION_CAPABILITY)) {
        return mainWin.getWindowStatus() === window.WindowStatusType.FLOATING;
      }
    } catch (_err) {
    }
    return false;
  }

  private syncWindowMetrics(mainWin: window.Window, explicitSizePx?: window.Size,
    explicitFloating?: boolean, source: WindowMetricsSource = 'windowRect'): void {
    try {
      let widthPx: number;
      let heightPx: number;
      if (explicitSizePx !== undefined && explicitSizePx.width > 0 && explicitSizePx.height > 0) {
        widthPx = explicitSizePx.width;
        heightPx = explicitSizePx.height;
      } else {
        const rect: window.Rect = mainWin.getWindowProperties().windowRect;
        if (rect.width <= 0 || rect.height <= 0) {
          return;
        }
        widthPx = rect.width;
        heightPx = rect.height;
      }
      const uiContext = mainWin.getUIContext();
      const widthVp: number = uiContext.px2vp(widthPx);
      const heightVp: number = uiContext.px2vp(heightPx);
      const isFloating: boolean = explicitFloating ?? this.detectFloatingWindow(mainWin);
      const systemArea = mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea = mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      let topSafeAreaVp: number = uiContext.px2vp(systemArea.topRect.height);
      if (isFloating) {
        try {
          if (canIUse(WINDOW_SESSION_CAPABILITY)) {
            topSafeAreaVp = Math.max(topSafeAreaVp, mainWin.getWindowDecorHeight());
          }
        } catch (_err) {
        }
      }
      const bottomSafeAreaVp: number = uiContext.px2vp(navArea.bottomRect.height);

      const previous: BreakpointState = getBreakpointState();
      const sizeChanged: boolean = widthVp !== previous.widthVp || heightVp !== previous.heightVp;
      const previousFormFactor: ShellFormFactor = previous.shellFormFactor;
      const next: BreakpointState = BreakpointObserver.updateWindowMetrics({
        widthVp: widthVp,
        heightVp: heightVp,
        topSafeAreaVp: topSafeAreaVp,
        bottomSafeAreaVp: bottomSafeAreaVp,
        isFloatingWindow: isFloating
      });
      if (sizeChanged || next.shellFormFactor !== previousFormFactor) {
        hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s %{public}dx%{public}d px -> %{public}sx%{public}s vp -> %{public}s',
          source, widthPx, heightPx, next.widthVp.toFixed(2), next.heightVp.toFixed(2), next.shellFormFactor);
      }
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'syncWindowMetrics fallback: %{public}s', String(err));
    }
  }

  private clearFoldMetricsRechecks(): void {
    this.foldMetricsSeq += 1;
    for (const timer of this.foldMetricsRecheckTimers) {
      clearTimeout(timer);
    }
    this.foldMetricsRecheckTimers = [];
  }

  private recheckFoldWindowMetrics(mainWin: window.Window, source: FoldMetricsSource): void {
    this.clearFoldMetricsRechecks();
    const seq: number = this.foldMetricsSeq;
    this.syncSystemBarTheme(mainWin, getWorkspaceFocusStore().isDarkTheme());
    this.syncWindowMetrics(mainWin, undefined, undefined, source);
    for (const delayMs of FOLD_METRICS_RECHECK_DELAYS_MS) {
      const timer: number = setTimeout((): void => {
        if (seq !== this.foldMetricsSeq) {
          return;
        }
        this.foldMetricsRecheckTimers = this.foldMetricsRecheckTimers.filter((id: number): boolean => id !== timer);
        this.syncSystemBarTheme(mainWin, getWorkspaceFocusStore().isDarkTheme());
        this.syncWindowMetrics(mainWin, undefined, undefined, source);
      }, delayMs);
      this.foldMetricsRecheckTimers.push(timer);
    }
  }

  private registerWindowListeners(mainWin: window.Window): void {
    const windowStage: window.WindowStage | undefined = this.windowStage;
    const isCurrentWindow = (): boolean => !this.destroyed && this.windowStage === windowStage &&
      this.mainWindow === mainWin;
    const sizeListener = (newSize: window.Size): void => {
      if (isCurrentWindow()) {
        this.syncWindowMetrics(mainWin, newSize, undefined, 'windowSizeChange');
      }
    };
    const avoidListener = (_data: window.AvoidAreaOptions): void => {
      if (isCurrentWindow()) {
        this.syncWindowMetrics(mainWin);
      }
    };
    const statusListener = (status: window.WindowStatusType): void => {
      if (isCurrentWindow()) {
        this.syncWindowMetrics(mainWin, undefined, status === window.WindowStatusType.FLOATING);
        this.syncSystemBarTheme(mainWin, getWorkspaceFocusStore().isDarkTheme());
      }
    };

    try {
      mainWin.on('windowSizeChange', sizeListener);
      this.windowSizeChangeCb = sizeListener;
      mainWin.on('avoidAreaChange', avoidListener);
      this.avoidAreaChangeCb = avoidListener;
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'registerWindowListeners failed: %{public}s', String(err));
    }
    if (!canIUse(WINDOW_SESSION_CAPABILITY)) {
      return;
    }
    try {
      mainWin.on('windowStatusChange', statusListener);
      this.windowStatusChangeCb = statusListener;
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'register windowStatusChange fallback: %{public}s', String(err));
    }
    try {
      if (!display.isFoldable()) {
        return;
      }
      const foldDisplayModeListener = (_mode: display.FoldDisplayMode): void => {
        if (isCurrentWindow()) {
          this.recheckFoldWindowMetrics(mainWin, 'foldDisplayModeChange');
        }
      };
      display.on('foldDisplayModeChange', foldDisplayModeListener);
      this.foldDisplayModeChangeCb = foldDisplayModeListener;

      const foldStatusListener = (_status: display.FoldStatus): void => {
        if (isCurrentWindow()) {
          this.recheckFoldWindowMetrics(mainWin, 'foldStatusChange');
        }
      };
      display.on('foldStatusChange', foldStatusListener);
      this.foldStatusChangeCb = foldStatusListener;
    } catch (err) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'register fold display listeners fallback: %{public}s', String(err));
    }
  }

  private unregisterWindowListeners(): void {
    this.clearFoldMetricsRechecks();
    try {
      if (this.foldDisplayModeChangeCb !== undefined) {
        display.off('foldDisplayModeChange', this.foldDisplayModeChangeCb);
      }
    } catch (_err) {
    } finally {
      this.foldDisplayModeChangeCb = undefined;
    }
    try {
      if (this.foldStatusChangeCb !== undefined) {
        display.off('foldStatusChange', this.foldStatusChangeCb);
      }
    } catch (_err) {
    } finally {
      this.foldStatusChangeCb = undefined;
    }

    if (this.mainWindow === undefined) {
      return;
    }
    try {
      if (this.windowSizeChangeCb !== undefined) {
        this.mainWindow.off('windowSizeChange', this.windowSizeChangeCb);
      }
      if (this.avoidAreaChangeCb !== undefined) {
        this.mainWindow.off('avoidAreaChange', this.avoidAreaChangeCb);
      }
      if (this.windowStatusChangeCb !== undefined) {
        this.mainWindow.off('windowStatusChange', this.windowStatusChangeCb);
      }
    } catch (_err) {
      // Ignore release errors during window teardown.
    } finally {
      this.windowSizeChangeCb = undefined;
      this.avoidAreaChangeCb = undefined;
      this.windowStatusChangeCb = undefined;
    }
  }
}
