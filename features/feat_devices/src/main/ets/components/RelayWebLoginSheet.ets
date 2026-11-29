import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceProvider,
  getWorkspaceFocusStore,
  ParsedPairingTarget,
  parsePairingPayload,
  RelayOAuthDeviceClient,
  RelayOAuthDeviceSession,
  RelayOAuthPollResult,
  RelayRegion,
  RemoteApiError,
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
  clearRelayLoginRequest,
  connectRelayAccount,
  consumeRelayLoginRequest,
  isTargetSelectionSuperseded,
  RelayLoginRequest,
  requestRelayLogin
} from '../models/RelayAccountConnection';
import { relayRegionHost, relayRegionLabel } from '../models/DevicesSidebarModels';

type DeviceLoginPhase =
  'idle' | 'starting' | 'pending' | 'exchanging' | 'connecting' | 'connected' | 'expired' | 'denied' | 'error';

interface RegionTab {
  region: RelayRegion;
  label: string;
}

class EmbeddedWebAuthSlot {
  readonly key: string;
  readonly url: string;
  readonly controller: webview.WebviewController;

  constructor(key: string, url: string) {
    this.key = key;
    this.url = url;
    this.controller = new webview.WebviewController();
  }
}

const REGION_TABS: RegionTab[] = [
  { region: 'mainland-cn', label: '国内 · kimi.com' },
  { region: 'global', label: '海外 · kimi.ai' }
];

const IN_APP_LOGIN_GUIDE: string = '在应用内安全完成 Kimi 账号授权，完成后将自动连接你的电脑';

function formatCountdown(seconds: number): string {
  const safe: number = seconds > 0 ? Math.floor(seconds) : 0;
  const mins: number = Math.floor(safe / 60);
  const secs: number = safe % 60;
  const mm: string = mins < 10 ? `0${mins}` : `${mins}`;
  const ss: string = secs < 10 ? `0${secs}` : `${secs}`;
  return `${mm}:${ss}`;
}

@ComponentV2
export struct RelayWebLoginSheet {
  @Param region: RelayRegion = 'mainland-cn';
  @Param onClose?: () => void = undefined;
  @Param onConnected?: () => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private activeRegion: RelayRegion = 'mainland-cn';
  @Local private flowPhase: DeviceLoginPhase = 'idle';
  @Local private session: RelayOAuthDeviceSession | undefined = undefined;
  @Local private remainingSec: number = 0;
  @Local private pollIntervalSec: number = 5;
  @Local private pollingNow: boolean = false;
  @Local private webAuthVisible: boolean = false;
  @Local private webSlots: EmbeddedWebAuthSlot[] = [];
  @Local private webLoadingProgress: number = 0;
  @Local private webLoadError: string = '';
  @Local private openWebPending: boolean = false;
  @Local private browserOpened: boolean = false;
  @Local private scanBusy: boolean = false;
  @Local private pendingDeviceId: string = '';
  @Local private pendingDeviceAlias: string = '';
  @Local private pendingFromScan: boolean = false;
  @Local private statusMessage: string = '';
  @Local private statusError: boolean = false;
  @Local private completed: boolean = false;
  @Local private connectionTrouble: boolean = false;
  @Local private copiedCodeHint: boolean = false;

  private readonly oauthClient: RelayOAuthDeviceClient = new RelayOAuthDeviceClient();
  private loginGeneration: number = 0;
  private pollSeq: number = 0;
  private webSlotSeq: number = 0;
  private loginRequest?: RelayLoginRequest;
  private expiresAtMs: number = 0;
  private pollTimer: number = -1;
  private webPollDebounceTimer: number = -1;
  private countdownTimer: number = -1;
  private copyHintTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.loginGeneration += 1;
    this.completed = false;
    this.connectionTrouble = false;
    this.pollingNow = false;
    this.webAuthVisible = false;
    this.webSlots = [];
    this.webLoadingProgress = 0;
    this.webLoadError = '';
    this.openWebPending = false;
    this.browserOpened = false;
    this.scanBusy = false;
    this.statusMessage = '';
    this.statusError = false;
    this.copiedCodeHint = false;
    this.loginRequest = consumeRelayLoginRequest();
    this.activeRegion = this.loginRequest?.region ?? this.region;
    const requestedDeviceId: string = this.loginRequest?.deviceId ?? '';
    this.pendingDeviceId = requestedDeviceId.length > 0 ? requestedDeviceId : this.focus.pendingLiveDeviceId;
    this.pendingDeviceAlias = this.pendingDeviceId.length > 0 ? this.focus.pendingLiveDeviceAlias : '';
    this.pendingFromScan = false;
    void this.beginDeviceAuthorization(this.activeRegion, false);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loginGeneration += 1;
    this.stopTimers();
    this.webSlots = [];
    this.webAuthVisible = false;
    this.oauthClient.dispose();
    if (this.completed) {
      clearRelayLoginRequest();
    } else if (!this.focus.authLoginSheetOpen && this.pendingDeviceId.length > 0 &&
      this.focus.pendingLiveDeviceId === this.pendingDeviceId) {
      this.focus.pendingLiveDeviceId = '';
      this.focus.pendingLiveDeviceAlias = '';
    }
  }

  @Monitor('focus.appInForeground')
  onAppForegroundChanged(): void {
    if (!this.focus.appInForeground || this.disposed || !this.focus.authLoginSheetOpen) {
      return;
    }
    if (this.completed || this.flowPhase !== 'pending' || this.session === undefined || this.pollingNow) {
      return;
    }
    void this.pollOnce(false, this.activeRegion, this.loginGeneration);
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private isBusyConnecting(): boolean {
    return this.flowPhase === 'exchanging' || this.flowPhase === 'connecting' || this.scanBusy;
  }

  private isLoginCurrent(region: RelayRegion, generation: number): boolean {
    return !this.disposed && this.focus.authLoginSheetOpen && this.activeRegion === region &&
      this.loginGeneration === generation;
  }

  private clearWebPollDebounceTimer(): void {
    if (this.webPollDebounceTimer >= 0) {
      clearTimeout(this.webPollDebounceTimer);
      this.webPollDebounceTimer = -1;
    }
  }

  private stopTimers(): void {
    if (this.pollTimer >= 0) {
      clearTimeout(this.pollTimer);
      this.pollTimer = -1;
    }
    this.clearWebPollDebounceTimer();
    if (this.countdownTimer >= 0) {
      clearInterval(this.countdownTimer);
      this.countdownTimer = -1;
    }
    if (this.copyHintTimer >= 0) {
      clearTimeout(this.copyHintTimer);
      this.copyHintTimer = -1;
    }
  }

  private clearPollTimer(): void {
    if (this.pollTimer >= 0) {
      clearTimeout(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private closeEmbeddedWebAuth(): void {
    this.clearWebPollDebounceTimer();
    this.webSlots = [];
    this.webLoadingProgress = 0;
    this.webLoadError = '';
    if (!this.webAuthVisible) {
      return;
    }
    if (this.disposed) {
      this.webAuthVisible = false;
      return;
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.webAuthVisible = false;
    });
  }

  private closeSheet(): void {
    this.loginGeneration += 1;
    this.stopTimers();
    this.webSlots = [];
    this.webAuthVisible = false;
    if (this.onClose !== undefined) {
      this.onClose();
    }
  }

  private goDeviceHall(): void {
    this.focus.openDeviceHall();
    this.closeSheet();
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (_err) {
    }
  }

  private switchRegion(region: RelayRegion): void {
    if (this.completed || this.isBusyConnecting() || this.activeRegion === region) {
      return;
    }
    this.stopTimers();
    this.closeEmbeddedWebAuth();
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.activeRegion = region;
      this.connectionTrouble = false;
      this.browserOpened = false;
      this.openWebPending = false;
      this.statusMessage = '';
      this.statusError = false;
    });
    void this.beginDeviceAuthorization(region, false);
  }

  private handlePrimaryLogin(): void {
    if (this.completed || this.isBusyConnecting()) {
      return;
    }
    if (this.flowPhase === 'pending' && this.session !== undefined) {
      this.openEmbeddedWebAuth();
      return;
    }
    if (this.flowPhase === 'starting') {
      this.openWebPending = true;
      return;
    }
    void this.beginDeviceAuthorization(this.activeRegion, true);
  }

  private openEmbeddedWebAuth(): void {
    const uri: string = this.authorizationUri();
    if (uri.length === 0) {
      return;
    }
    if (!uri.startsWith('https://')) {
      this.statusError = true;
      this.statusMessage = '登录链接不是安全 HTTPS 地址，已阻止打开。';
      return;
    }
    this.clearWebPollDebounceTimer();
    this.webSlotSeq += 1;
    const slot: EmbeddedWebAuthSlot = new EmbeddedWebAuthSlot(`auth-web-${this.webSlotSeq}`, uri);
    this.webLoadError = '';
    this.webLoadingProgress = 12;
    this.statusError = false;
    this.statusMessage = '';
    this.webSlots = [slot];
    this.getUIContext().animateTo({ curve: MotionCurves.springSheet() }, () => {
      this.webAuthVisible = true;
    });
  }

  private reloadEmbeddedWebAuth(): void {
    if (this.flowPhase === 'pending' && this.session !== undefined) {
      this.openEmbeddedWebAuth();
    }
  }

  private async beginDeviceAuthorization(region: RelayRegion, openOnReady: boolean): Promise<void> {
    this.stopTimers();
    this.closeEmbeddedWebAuth();
    this.loginGeneration += 1;
    const generation: number = this.loginGeneration;
    this.flowPhase = 'starting';
    this.session = undefined;
    this.remainingSec = 0;
    this.pollIntervalSec = 5;
    this.pollingNow = false;
    this.browserOpened = false;
    this.openWebPending = openOnReady;
    this.connectionTrouble = false;
    this.statusError = false;
    this.statusMessage = '';
    try {
      const nextSession: RelayOAuthDeviceSession = await this.oauthClient.startDeviceAuthorization(region);
      if (!this.isLoginCurrent(region, generation)) {
        return;
      }
      this.session = nextSession;
      this.expiresAtMs = Date.now() + nextSession.expiresIn * 1000;
      this.remainingSec = nextSession.expiresIn;
      this.pollIntervalSec = nextSession.intervalSec >= 3 ? nextSession.intervalSec : 5;
      this.flowPhase = 'pending';
      this.statusError = false;
      this.statusMessage = '';
      this.startCountdown(region, generation);
      this.scheduleNextPoll(region, generation, this.pollIntervalSec * 1000);
      if (this.openWebPending) {
        this.openWebPending = false;
        this.openEmbeddedWebAuth();
      }
    } catch (err) {
      if (!this.isLoginCurrent(region, generation)) {
        return;
      }
      this.openWebPending = false;
      const message: string = err instanceof RemoteApiError && err.message.length > 0
        ? err.message
        : '暂时无法连接登录服务，请检查网络连接后重试。';
      this.flowPhase = 'error';
      this.statusError = true;
      this.statusMessage = message;
    }
  }

  private startCountdown(region: RelayRegion, generation: number): void {
    if (this.countdownTimer >= 0) {
      clearInterval(this.countdownTimer);
      this.countdownTimer = -1;
    }
    this.countdownTimer = setInterval(() => {
      if (!this.isLoginCurrent(region, generation) || this.flowPhase !== 'pending') {
        if (this.countdownTimer >= 0) {
          clearInterval(this.countdownTimer);
          this.countdownTimer = -1;
        }
        return;
      }
      const left: number = Math.max(0, Math.ceil((this.expiresAtMs - Date.now()) / 1000));
      this.remainingSec = left;
      if (left <= 0) {
        this.stopTimers();
        this.closeEmbeddedWebAuth();
        this.flowPhase = 'expired';
        this.statusError = true;
        this.statusMessage = '本次登录会话已过期，请点击「重新发起登录」。';
      }
    }, 1000);
  }

  private scheduleNextPoll(region: RelayRegion, generation: number, delayMs: number): void {
    this.clearPollTimer();
    if (!this.isLoginCurrent(region, generation) || this.flowPhase !== 'pending' || this.completed) {
      return;
    }
    this.pollTimer = setTimeout(() => {
      this.pollTimer = -1;
      void this.pollOnce(false, region, generation);
    }, delayMs);
  }

  private scheduleAcceleratedPoll(): void {
    if (this.disposed || this.completed || !this.webAuthVisible ||
      this.flowPhase !== 'pending' || this.session === undefined) {
      return;
    }
    const region: RelayRegion = this.activeRegion;
    const generation: number = this.loginGeneration;
    this.clearWebPollDebounceTimer();
    this.webPollDebounceTimer = setTimeout(() => {
      this.webPollDebounceTimer = -1;
      if (!this.isLoginCurrent(region, generation) || this.completed || this.flowPhase !== 'pending') {
        return;
      }
      if (!this.pollingNow) {
        void this.pollOnce(false, region, generation);
      } else {
        this.scheduleNextPoll(region, generation, 600);
      }
    }, 500);
  }

  private async pollOnce(
    manual: boolean,
    region: RelayRegion = this.activeRegion,
    generation: number = this.loginGeneration
  ): Promise<void> {
    if (!this.isLoginCurrent(region, generation) || this.completed || this.pollingNow) {
      return;
    }
    const activeSession: RelayOAuthDeviceSession | undefined = this.session;
    if (activeSession === undefined || this.flowPhase !== 'pending') {
      return;
    }
    this.clearPollTimer();
    this.pollSeq += 1;
    const seq: number = this.pollSeq;
    this.pollingNow = true;
    if (manual) {
      this.statusError = false;
      this.statusMessage = '正在检查登录状态…';
    }
    const result: RelayOAuthPollResult = await this.oauthClient.pollDeviceToken(region, activeSession.deviceCode);
    if (seq === this.pollSeq) {
      this.pollingNow = false;
    }
    if (!this.isLoginCurrent(region, generation)) {
      return;
    }
    if (result.status === 'authenticated') {
      this.stopTimers();
      this.closeEmbeddedWebAuth();
      void this.exchangeAndConnect(
        region,
        generation,
        result.accessToken,
        result.refreshToken,
        result.expiresIn
      );
      return;
    }
    if (result.status === 'pending') {
      if (result.slowDown) {
        this.pollIntervalSec = Math.min(30, this.pollIntervalSec + 5);
      }
      if (manual) {
        this.statusError = false;
        this.statusMessage = this.webAuthVisible
          ? '尚未检测到确认结果，请在页面完成授权。'
          : '尚未检测到确认结果，请完成授权后稍候。';
      }
      this.scheduleNextPoll(region, generation, this.pollIntervalSec * 1000);
      return;
    }
    if (result.status === 'expired') {
      this.stopTimers();
      this.closeEmbeddedWebAuth();
      this.remainingSec = 0;
      this.flowPhase = 'expired';
      this.statusError = true;
      this.statusMessage = '本次登录会话已过期，请点击「重新发起登录」。';
      return;
    }
    if (result.status === 'denied') {
      this.stopTimers();
      this.closeEmbeddedWebAuth();
      this.flowPhase = 'denied';
      this.statusError = true;
      this.statusMessage = '登录授权已被取消或拒绝，请点击「重新发起登录」。';
      return;
    }
    this.statusError = true;
    this.statusMessage = result.message.length > 0 ? result.message : '检查登录状态时网络异常，稍后将自动重试。';
    if (this.remainingSec > 0) {
      const retrySec: number = this.pollIntervalSec > 6 ? this.pollIntervalSec : 6;
      this.scheduleNextPoll(region, generation, retrySec * 1000);
    }
  }

  private async writeClipboard(text: string): Promise<boolean> {
    if (text.length === 0) {
      return false;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      return true;
    } catch (_err) {
      return false;
    }
  }

  private async copyUserCode(): Promise<void> {
    const code: string = this.session?.userCode ?? '';
    if (code.length === 0) {
      return;
    }
    const ok: boolean = await this.writeClipboard(code);
    if (this.disposed) {
      return;
    }
    if (ok) {
      this.copiedCodeHint = true;
      if (this.copyHintTimer >= 0) {
        clearTimeout(this.copyHintTimer);
      }
      this.copyHintTimer = setTimeout(() => {
        this.copyHintTimer = -1;
        if (!this.disposed) {
          this.copiedCodeHint = false;
        }
      }, 2000);
      this.showToast('已复制设备码');
    } else {
      this.statusError = true;
      this.statusMessage = '复制失败，请手动核对设备码。';
    }
  }

  private authorizationUri(): string {
    const activeSession: RelayOAuthDeviceSession | undefined = this.session;
    if (activeSession === undefined) {
      return '';
    }
    return activeSession.verificationUriComplete.length > 0
      ? activeSession.verificationUriComplete
      : activeSession.verificationUri;
  }

  private async openBrowserAuthorization(): Promise<void> {
    const uri: string = this.authorizationUri();
    if (uri.length === 0) {
      return;
    }
    if (!uri.startsWith('https://')) {
      this.statusError = true;
      this.statusMessage = '登录链接不是安全 HTTPS 地址，已阻止打开。';
      return;
    }
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    try {
      if (host === undefined) {
        throw new Error('Missing UIAbilityContext');
      }
      await host.startAbility({
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: uri
      });
      if (!this.disposed) {
        this.closeEmbeddedWebAuth();
        this.browserOpened = true;
        this.statusError = false;
        this.statusMessage = '';
      }
    } catch (_err) {
      await this.writeClipboard(uri);
      if (!this.disposed) {
        this.closeEmbeddedWebAuth();
        this.browserOpened = true;
        this.statusError = false;
        this.statusMessage = '当前设备未检测到系统浏览器，已自动复制登录链接，可在电脑或任意浏览器打开完成授权。';
        this.showToast('已自动复制登录链接');
      }
    }
  }

  private handleWindowNew(slot: EmbeddedWebAuthSlot, event: OnWindowNewEvent): void {
    event.handler.setWebController(null);
    if (this.disposed || this.completed || !this.webAuthVisible) {
      return;
    }
    const targetUrl: string = event.targetUrl.trim();
    if (targetUrl.length === 0) {
      return;
    }
    if (targetUrl.startsWith('https://')) {
      try {
        slot.controller.loadUrl(targetUrl);
      } catch (_err) {
      }
      return;
    }
    this.statusError = true;
    this.statusMessage = '已拦截非安全 HTTPS 弹窗地址。';
  }

  private startPairingScan(): void {
    if (this.completed || this.isBusyConnecting()) {
      return;
    }
    if (canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      const host: common.Context | undefined = this.getUIContext().getHostContext();
      if (host === undefined) {
        this.statusError = true;
        this.statusMessage = '暂时无法打开扫码界面，请重试或点击「登录 Kimi 账号」。';
        return;
      }
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      };
      scanBarcode.startScanForResult(host, options).then((result: scanBarcode.ScanResult) => {
        if (result.originalValue.length > 0) {
          void this.handleScannedPairingPayload(result.originalValue);
        }
      }).catch((err: BusinessError) => {
        if (err.code === 1000500002) {
          return;
        }
        this.statusError = true;
        this.statusMessage = '系统扫码暂不可用，请重试或点击「登录 Kimi 账号」。';
      });
      return;
    }
    this.statusError = true;
    this.statusMessage = '当前设备不支持系统扫码，请点击「登录 Kimi 账号」完成连接。';
  }

  private prepareScannedDeviceLogin(target: ParsedPairingTarget): void {
    const regionChanged: boolean = this.activeRegion !== target.region;
    requestRelayLogin(target.region, target.deviceId, 'pairing');
    const req: RelayLoginRequest = new RelayLoginRequest();
    req.region = target.region;
    req.deviceId = target.deviceId;
    req.intent = 'pairing';
    this.loginRequest = req;
    this.focus.pendingLiveDeviceId = target.deviceId;
    this.focus.pendingLiveDeviceAlias = target.alias;
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.activeRegion = target.region;
      this.pendingDeviceId = target.deviceId;
      this.pendingDeviceAlias = target.alias;
      this.pendingFromScan = true;
      this.connectionTrouble = false;
      this.statusError = false;
      this.statusMessage = '';
    });
    if (regionChanged || (this.flowPhase !== 'pending' && this.flowPhase !== 'starting')) {
      void this.beginDeviceAuthorization(target.region, false);
    }
  }

  private async handleScannedPairingPayload(raw: string): Promise<void> {
    if (this.disposed || this.completed || this.isBusyConnecting()) {
      return;
    }
    const target: ParsedPairingTarget | undefined = parsePairingPayload(raw, this.activeRegion);
    if (target === undefined || (target.kind === 'relay_device' && target.deviceId.length === 0)) {
      this.statusError = true;
      this.statusMessage = '请扫描电脑端 Kimi Code 远程控制二维码（kimi rc 或桌面端远程控制）';
      return;
    }
    if (target.kind === 'local_server') {
      this.statusError = true;
      this.statusMessage = '局域网直连请前往 设置 → 关于（连点版本 5 次）→ 开发者选项 中连接';
      return;
    }

    const vault = getAuthVault();
    try {
      await vault.hydrate();
    } catch (_err) {
    }
    if (this.disposed || this.completed) {
      return;
    }

    if (target.sessionCookie.length > 0) {
      this.scanBusy = true;
      this.statusError = false;
      this.statusMessage = '已识别电脑，正在建立连接…';
      this.focus.pendingLiveDeviceId = target.deviceId;
      this.focus.pendingLiveDeviceAlias = target.alias;
      try {
        const account: RelayAccountSlot = await vault.addRelayAccount(target.region, target.sessionCookie);
        if (this.disposed) {
          return;
        }
        if (!account.persisted) {
          throw new Error('登录凭证未持久化。');
        }
        await connectRelayAccount(target.region, target.deviceId, account, (): boolean => !this.disposed);
        if (this.disposed) {
          return;
        }
        if (this.focus.connectionHealth === ConnectionHealthState.AUTH_EXPIRED ||
          DataSourceProvider.getRemoteAccessState() === 'signed_out') {
          this.scanBusy = false;
          this.prepareScannedDeviceLogin(target);
          return;
        }
        this.focus.pendingLiveDeviceId = '';
        this.focus.pendingLiveDeviceAlias = '';
        this.completed = true;
        clearRelayLoginRequest();
        this.showToast('已连接远程电脑');
        if (this.onConnected !== undefined) {
          this.onConnected();
        }
        this.closeSheet();
      } catch (err) {
        if (!this.disposed && !isTargetSelectionSuperseded(err as Error)) {
          this.statusError = true;
          this.statusMessage = '连接该电脑失败，请确认电脑在线后重试，或点击「登录 Kimi 账号」。';
        }
      } finally {
        this.scanBusy = false;
      }
      return;
    }

    if (vault.hasRelayCookie(target.region)) {
      this.scanBusy = true;
      this.statusError = false;
      this.statusMessage = '已识别电脑，正在连接…';
      this.focus.pendingLiveDeviceId = target.deviceId;
      this.focus.pendingLiveDeviceAlias = target.alias;
      try {
        await DataSourceProvider.switchToLiveRelay(target.region, target.deviceId);
        if (this.disposed) {
          return;
        }
        if (this.focus.connectionHealth === ConnectionHealthState.AUTH_EXPIRED ||
          DataSourceProvider.getRemoteAccessState() === 'signed_out') {
          this.scanBusy = false;
          this.prepareScannedDeviceLogin(target);
          return;
        }
        if (this.focus.activeDeviceId !== target.deviceId ||
          DataSourceProvider.getActiveDataSource().getRegion() !== target.region) {
          return;
        }
        const prefs: AppPreferencesStore = getAppPreferencesStore();
        prefs.relayRegion = target.region;
        prefs.dataSourceMode = 'live_relay';
        saveAppPreferences();
        this.focus.pendingLiveDeviceId = '';
        this.focus.pendingLiveDeviceAlias = '';
        this.completed = true;
        clearRelayLoginRequest();
        this.showToast('已连接远程电脑');
        if (this.onConnected !== undefined) {
          this.onConnected();
        }
        this.closeSheet();
      } catch (err) {
        if (!this.disposed && !isTargetSelectionSuperseded(err as Error)) {
          if (err instanceof RemoteApiError && err.isAuthExpired()) {
            this.scanBusy = false;
            this.prepareScannedDeviceLogin(target);
            return;
          }
          this.statusError = true;
          this.statusMessage = '连接该电脑失败，请确认电脑在线后重试，或切换账号后重新登录。';
        }
      } finally {
        this.scanBusy = false;
      }
      return;
    }

    this.prepareScannedDeviceLogin(target);
  }

  private async exchangeAndConnect(
    region: RelayRegion,
    generation: number,
    accessToken: string,
    refreshToken: string,
    expiresIn: number
  ): Promise<void> {
    if (!this.isLoginCurrent(region, generation)) {
      return;
    }
    this.flowPhase = 'exchanging';
    this.statusError = false;
    this.statusMessage = '已获取登录授权，正在建立中转会话…';
    let sessionCookie: string = '';
    try {
      sessionCookie = await this.oauthClient.exchangeOAuthTokenForSessionCookie(region, {
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresIn: expiresIn
      });
    } catch (err) {
      if (!this.isLoginCurrent(region, generation)) {
        return;
      }
      const msg: string = err instanceof RemoteApiError && err.message.length > 0
        ? err.message
        : '交换中转会话凭证失败，请重试。';
      this.flowPhase = 'error';
      this.statusError = true;
      this.statusMessage = msg;
      return;
    }
    if (!this.isLoginCurrent(region, generation)) {
      return;
    }
    await this.finishLoginWithCookie(sessionCookie, region, generation);
  }

  private async finishLoginWithCookie(
    cookieValue: string,
    region: RelayRegion,
    generation: number
  ): Promise<void> {
    const isCurrent = (): boolean => this.isLoginCurrent(region, generation);
    if (!isCurrent()) {
      return;
    }
    this.completed = true;
    this.flowPhase = 'connecting';
    this.statusError = false;
    this.statusMessage = '已建立中转会话，正在连接远程电脑…';

    const request: RelayLoginRequest | undefined = this.loginRequest;
    const requestedDevice: string = request !== undefined && request.region === region ? request.deviceId : '';
    const pendingDevice: string = requestedDevice.length > 0
      ? requestedDevice
      : (this.activeRegion === region ? this.pendingDeviceId : '');
    const vault = getAuthVault();
    let account: RelayAccountSlot;
    try {
      await vault.hydrate();
      if (!isCurrent()) {
        return;
      }
      account = await vault.addRelayAccount(region, cookieValue);
      if (!isCurrent()) {
        return;
      }
      if (!account.persisted) {
        throw new Error('登录凭证未持久化。');
      }
    } catch (_err) {
      if (isCurrent()) {
        this.completed = false;
        this.flowPhase = 'error';
        this.statusError = true;
        this.statusMessage = '登录态安全保存异常，请重试。';
      }
      return;
    }

    let connectFailed: boolean = false;
    try {
      await connectRelayAccount(region, pendingDevice, account, isCurrent);
    } catch (err) {
      if (!isCurrent()) {
        return;
      }
      connectFailed = true;
      if (isTargetSelectionSuperseded(err as Error)) {
        this.flowPhase = 'connected';
        this.connectionTrouble = true;
        this.statusMessage = '已登录，当前连接已更新。可前往设备大厅查看。';
        return;
      }
    }
    if (!isCurrent()) {
      return;
    }
    if (DataSourceProvider.getActiveDataSource().getRegion() !== region) {
      this.flowPhase = 'connected';
      this.connectionTrouble = true;
      this.statusMessage = '已登录，当前连接已更新。可前往设备大厅查看。';
      return;
    }
    if (this.focus.connectionHealth === ConnectionHealthState.AUTH_EXPIRED ||
      DataSourceProvider.getRemoteAccessState() === 'signed_out') {
      this.completed = false;
      this.flowPhase = 'error';
      this.statusError = true;
      this.statusMessage = '登录凭证无效或已失效，请重新发起登录。';
      return;
    }
    if (vault.getRelayAccountId(region) !== account.id) {
      this.flowPhase = 'connected';
      this.connectionTrouble = true;
      this.statusMessage = '已登录，当前账号已切换。可前往设备大厅查看。';
      return;
    }
    this.focus.pendingLiveDeviceId = '';
    this.focus.pendingLiveDeviceAlias = '';
    clearRelayLoginRequest();
    if (connectFailed || DataSourceProvider.getRemoteAccessState() !== 'target_selected') {
      this.flowPhase = 'connected';
      this.connectionTrouble = true;
      this.statusError = false;
      this.statusMessage = connectFailed
        ? '已登录，但目标电脑暂不可达。可前往设备大厅重试。'
        : '已登录，当前无可连接的在线电脑。可前往设备大厅查看。';
      return;
    }
    this.flowPhase = 'connected';
    this.showToast('已登录并连接电脑');
    if (this.onConnected !== undefined) {
      this.onConnected();
    }
    this.closeSheet();
  }

  private phaseBadgeLabel(): string {
    if (this.flowPhase === 'pending' && this.browserOpened) {
      return this.pollingNow ? '检查中…' : '等待确认';
    }
    if (this.flowPhase === 'exchanging') {
      return '建立会话…';
    }
    if (this.flowPhase === 'connecting') {
      return '连接电脑…';
    }
    if (this.flowPhase === 'connected') {
      return '已登录';
    }
    if (this.flowPhase === 'expired') {
      return '已过期';
    }
    if (this.flowPhase === 'denied') {
      return '已取消';
    }
    if (this.flowPhase === 'error') {
      return '连接异常';
    }
    return '';
  }

  private phaseBadgeTextColor(): string {
    if (this.flowPhase === 'connected') {
      return this.palette().successGreen;
    }
    if (this.flowPhase === 'expired') {
      return this.palette().warningAmber;
    }
    if (this.flowPhase === 'denied' || this.flowPhase === 'error') {
      return this.palette().dangerRed;
    }
    if (this.flowPhase === 'pending' || this.flowPhase === 'exchanging' || this.flowPhase === 'connecting') {
      return this.palette().accentBlue;
    }
    return this.palette().textSecondary;
  }

  private phaseBadgeFillColor(): string {
    if (this.flowPhase === 'connected') {
      return this.palette().successGreenSoft;
    }
    if (this.flowPhase === 'expired') {
      return this.palette().warningAmberSoft;
    }
    if (this.flowPhase === 'denied' || this.flowPhase === 'error') {
      return this.palette().dangerRedSoft;
    }
    if (this.flowPhase === 'pending' || this.flowPhase === 'exchanging' || this.flowPhase === 'connecting') {
      return this.palette().accentBlueSoft;
    }
    return this.palette().surfaceCard;
  }

  private pendingDeviceChipText(): string {
    if (this.pendingFromScan) {
      return this.pendingDeviceAlias.length > 0
        ? `已识别电脑「${this.pendingDeviceAlias}」，请登录同一 Kimi 账号完成连接`
        : '已识别电脑，请登录同一 Kimi 账号完成连接';
    }
    return this.pendingDeviceAlias.length > 0
      ? `已识别目标电脑「${this.pendingDeviceAlias}」，登录同一 Kimi 账号后将自动连接`
      : '已识别目标电脑，登录同一 Kimi 账号后将自动连接';
  }

  @Builder
  private renderHeader(): void {
    Row({ space: KimiSpacing.XS }) {
      Column({ space: 3 }) {
        Text('登录 Kimi 账号')
          .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
          .fontWeight(600)
          .fontColor(this.palette().textPrimary)
        Text(`${relayRegionHost(this.activeRegion)} · ${relayRegionLabel(this.activeRegion)}节点`)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(16)
          .fontColor([this.palette().textSecondary])
      }
      .width(36)
      .height(36)
      .padding(0)
      .backgroundColor(Color.Transparent)
      .accessibilityText('关闭登录')
      .onClick(() => {
        this.closeSheet();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderRegionSwitch(): void {
    Row({ space: 2 }) {
      ForEach(REGION_TABS, (item: RegionTab) => {
        Text(item.label)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
          .fontWeight(this.activeRegion === item.region ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.activeRegion === item.region
            ? this.palette().textPrimary
            : this.palette().textSecondary)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .layoutWeight(1)
          .constraintSize({ minHeight: 32 })
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.activeRegion === item.region
            ? this.palette().surfaceCard
            : Color.Transparent)
          .animation({ curve: MotionCurves.springMicro() })
          .onClick(() => {
            this.switchRegion(item.region);
          })
      }, (item: RegionTab) => item.region)
    }
    .width('100%')
    .padding(2)
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderPendingDeviceChip(): void {
    Row({ space: 6 }) {
      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(this.palette().accentBlue)
        .flexShrink(0)
      Text(this.pendingDeviceChipText())
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().accentBlue)
        .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().accentBlueSoft)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderGuideCard(): void {
    Column({ space: KimiSpacing.SM }) {
      Row({ space: KimiSpacing.XS }) {
        Text('账号授权连接')
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)

        if (this.phaseBadgeLabel().length > 0) {
          Text(this.phaseBadgeLabel())
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.phaseBadgeTextColor())
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.phaseBadgeFillColor())
        }
      }
      .width('100%')

      if (this.connectionTrouble) {
        Text(this.statusMessage)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')

        Row({ space: KimiSpacing.XS }) {
          Button('前往设备大厅')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primaryOnBrand)
            .backgroundColor(this.palette().primaryBrand)
            .borderRadius(KimiRadius.PILL)
            .constraintSize({ minHeight: 40 })
            .layoutWeight(1)
            .onClick(() => {
              this.goDeviceHall();
            })

          Button('关闭')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .backgroundColor(this.palette().surfaceCard)
            .borderRadius(KimiRadius.PILL)
            .constraintSize({ minHeight: 40 })
            .padding({ left: 18, right: 18 })
            .onClick(() => {
              this.closeSheet();
            })
        }
        .width('100%')
      } else if (this.flowPhase === 'exchanging' || this.flowPhase === 'connecting' || this.scanBusy) {
        Row({ space: KimiSpacing.XS }) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(this.palette().accentBlue)
          Text(this.statusMessage.length > 0 ? this.statusMessage : '正在建立远程连接…')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ top: KimiSpacing.XS, bottom: KimiSpacing.XS })
      } else if (this.flowPhase === 'expired' || this.flowPhase === 'denied' || this.flowPhase === 'error') {
        Text(this.statusMessage.length > 0 ? this.statusMessage : '登录流程已中断，请重新发起登录。')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.flowPhase === 'expired'
            ? this.palette().warningAmber
            : this.palette().dangerRed)
          .width('100%')

        Button('重新发起登录')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primaryOnBrand)
          .backgroundColor(this.palette().primaryBrand)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 44 })
          .width('100%')
          .onClick(() => {
            void this.beginDeviceAuthorization(this.activeRegion, true);
          })

        Button('扫码连接电脑')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentBlue)
          .backgroundColor(this.palette().accentBlueSoft)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 42 })
          .width('100%')
          .onClick(() => {
            this.startPairingScan();
          })
      } else {
        Text(IN_APP_LOGIN_GUIDE)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
          .width('100%')

        if (this.browserOpened && this.flowPhase === 'pending' && this.session !== undefined) {
          Row({ space: KimiSpacing.XS }) {
            LoadingProgress()
              .width(16)
              .height(16)
              .color(this.palette().accentBlue)
              .flexShrink(0)
            Column({ space: 2 }) {
              Text(`等待浏览器完成授权（${formatCountdown(this.remainingSec)}）`)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.remainingSec <= 60 ? this.palette().warningAmber : this.palette().textPrimary)
              Text('授权完成后切回本应用将自动登录')
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
                .fontColor(this.palette().textTertiary)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Button(this.pollingNow ? '检查中…' : '立即检查')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accentBlue)
              .constraintSize({ minHeight: 32 })
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(KimiRadius.PILL)
              .backgroundColor(this.palette().accentBlueSoft)
              .opacity(this.pollingNow ? 0.6 : 1)
              .onClick(() => {
                if (!this.pollingNow) {
                  void this.pollOnce(true, this.activeRegion, this.loginGeneration);
                }
              })
          }
          .width('100%')
          .padding(KimiSpacing.SM)
          .borderRadius(KimiRadius.SM)
          .backgroundColor(this.palette().surfaceCard)
          .border({ width: 1, color: this.palette().borderHairline })
          .alignItems(VerticalAlign.Center)
        }

        if (this.statusMessage.length > 0) {
          Text(this.statusMessage)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.statusError ? this.palette().dangerRed : this.palette().textSecondary)
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .width('100%')
        }

        Button() {
          Row({ space: 8 }) {
            if (this.flowPhase === 'starting' && this.openWebPending) {
              LoadingProgress()
                .width(16)
                .height(16)
                .color(this.palette().primaryOnBrand)
            }
            Text(this.flowPhase === 'starting' && this.openWebPending ? '正在准备授权页…' : '登录 Kimi 账号')
              .fontSize(scaleChromeFontSize(KimiTypography.BODY, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primaryOnBrand)
          }
          .alignItems(VerticalAlign.Center)
        }
        .backgroundColor(this.palette().primaryBrand)
        .borderRadius(KimiRadius.PILL)
        .constraintSize({ minHeight: 44 })
        .width('100%')
        .enabled(!(this.flowPhase === 'starting' && this.openWebPending))
        .opacity(this.flowPhase === 'starting' && this.openWebPending ? 0.72 : 1)
        .onClick(() => {
          this.handlePrimaryLogin();
        })

        Button('扫码连接电脑')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentBlue)
          .backgroundColor(this.palette().accentBlueSoft)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 42 })
          .width('100%')
          .onClick(() => {
            this.startPairingScan();
          })

        if (this.flowPhase === 'starting' && !this.openWebPending) {
          Row({ space: 6 }) {
            LoadingProgress()
              .width(14)
              .height(14)
              .color(this.palette().textTertiary)
            Text('正在准备登录连接…')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
    }
    .width('100%')
    .padding(KimiSpacing.MD)
    .borderRadius(KimiRadius.MD)
    .backgroundColor(this.palette().surfaceSubtle)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderWebAuthHeader(): void {
    Row({ space: KimiSpacing.XS }) {
      Row({ space: 3 }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(15)
          .fontColor([this.palette().textPrimary])
        Text('返回')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(16, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
      }
      .constraintSize({ minHeight: 34 })
      .padding({ left: 8, right: 10, top: 6, bottom: 6 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().surfaceSubtle)
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.closeEmbeddedWebAuth();
      })

      Column({ space: 1 }) {
        Text('Kimi 账号授权')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(16, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
        Text(formatCountdown(this.remainingSec))
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(14, this.prefs.appFontScale))
          .fontFamily('monospace')
          .fontColor(this.remainingSec <= 60 ? this.palette().warningAmber : this.palette().textTertiary)
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Center)

      Button('在浏览器打开')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().accentBlue)
        .constraintSize({ minHeight: 34 })
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(KimiRadius.PILL)
        .backgroundColor(this.palette().accentBlueSoft)
        .onClick(() => {
          void this.openBrowserAuthorization();
        })
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.XS, bottom: KimiSpacing.XS })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderWebAuthView(activeSession: RelayOAuthDeviceSession): void {
    Column({ space: 0 }) {
      this.renderWebAuthHeader()

      Divider()
        .strokeWidth(0.5)
        .color(this.palette().borderHairline)

      if (!activeSession.hasCompleteVerificationUri) {
        Row({ space: KimiSpacing.XS }) {
          Text(`如需验证，请输入设备码：${activeSession.userCode}`)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontFamily('monospace')
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Button(this.copiedCodeHint ? '已复制' : '复制')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.copiedCodeHint ? this.palette().successGreen : this.palette().accentBlue)
            .constraintSize({ minHeight: 30 })
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.copiedCodeHint ? this.palette().successGreenSoft : this.palette().accentBlueSoft)
            .flexShrink(0)
            .onClick(() => {
              void this.copyUserCode();
            })
        }
        .width('100%')
        .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 6, bottom: 6 })
        .backgroundColor(this.palette().surfaceSubtle)
        .alignItems(VerticalAlign.Center)

        Divider()
          .strokeWidth(0.5)
          .color(this.palette().borderHairline)
      }

      if (this.webLoadingProgress > 0 && this.webLoadingProgress < 100) {
        Progress({ value: this.webLoadingProgress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(2)
          .color(this.palette().accentBlue)
          .backgroundColor(Color.Transparent)
      }

      if (this.webLoadError.length > 0) {
        Row({ space: KimiSpacing.XS }) {
          Text(this.webLoadError)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().dangerRed)
            .layoutWeight(1)
          Button('重试')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentBlue)
            .constraintSize({ minHeight: 30 })
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().accentBlueSoft)
            .onClick(() => {
              this.reloadEmbeddedWebAuth();
            })
        }
        .width('100%')
        .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 6, bottom: 6 })
        .backgroundColor(this.palette().dangerRedSoft)
        .alignItems(VerticalAlign.Center)
      }

      Stack() {
        ForEach(this.webSlots, (slot: EmbeddedWebAuthSlot) => {
          Web({ src: slot.url, controller: slot.controller })
            .width('100%')
            .height('100%')
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .onlineImageAccess(true)
            .mixedMode(MixedMode.None)
            .allowWindowOpenMethod(true)
            .backgroundColor(this.palette().surfaceCard)
            .onProgressChange((event: OnProgressChangeEvent) => {
              if (!this.disposed) {
                this.webLoadingProgress = event.newProgress;
              }
            })
            .onPageBegin(() => {
              if (!this.disposed) {
                this.webLoadError = '';
              }
            })
            .onPageEnd(() => {
              if (!this.disposed) {
                this.webLoadingProgress = 100;
                this.scheduleAcceleratedPoll();
              }
            })
            .onLoadIntercept((event: OnLoadInterceptEvent): boolean => {
              if (!event.data.isMainFrame()) {
                return false;
              }
              const targetUrl: string = event.data.getRequestUrl().trim();
              if (targetUrl.startsWith('http://')) {
                this.webLoadError = '已拦截非安全 HTTP 页面跳转，可点右上角「在浏览器打开」。';
                return true;
              }
              if (targetUrl.length > 0 && targetUrl !== slot.url) {
                this.scheduleAcceleratedPoll();
              }
              return false;
            })
            .onWindowNew((event: OnWindowNewEvent) => {
              this.handleWindowNew(slot, event);
            })
            .onErrorReceive((event: OnErrorReceiveEvent) => {
              if (!event.request.isMainFrame() || this.disposed || this.completed) {
                return;
              }
              this.webLoadError = '授权页加载失败，可点右上角「在浏览器打开」或重试。';
            })
        }, (slot: EmbeddedWebAuthSlot) => slot.key)
      }
      .width('100%')
      .layoutWeight(1)
      .backgroundColor(this.palette().surfaceCard)

      Divider()
        .strokeWidth(0.5)
        .color(this.palette().borderHairline)

      Row({ space: KimiSpacing.XS }) {
        Text(this.statusMessage.length > 0 ? this.statusMessage : '授权完成后将自动登录并返回')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.statusError ? this.palette().dangerRed : this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Button(this.pollingNow ? '检查中…' : '立即检查')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentBlue)
          .constraintSize({ minHeight: 30 })
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().accentBlueSoft)
          .opacity(this.pollingNow ? 0.6 : 1)
          .flexShrink(0)
          .onClick(() => {
            if (!this.pollingNow) {
              void this.pollOnce(true, this.activeRegion, this.loginGeneration);
            }
          })
      }
      .width('100%')
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 8, bottom: 8 })
      .backgroundColor(this.palette().canvasBg)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
  }

  build() {
    Column({ space: 0 }) {
      if (this.webAuthVisible && this.session !== undefined) {
        this.renderWebAuthView(this.session)
      } else {
        Column({ space: KimiSpacing.SM }) {
          this.renderHeader()

          this.renderRegionSwitch()

          if (this.pendingDeviceId.length > 0) {
            this.renderPendingDeviceChip()
          }

          Scroll() {
            Column({ space: KimiSpacing.SM }) {
              this.renderGuideCard()
            }
            .width('100%')
            .padding({ bottom: KimiSpacing.MD })
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .align(Alignment.Top)
        }
        .width('100%')
        .height('100%')
        .padding(KimiSpacing.MD)
        .backgroundColor(this.palette().canvasBg)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
    .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springSheet() }))
  }
}
