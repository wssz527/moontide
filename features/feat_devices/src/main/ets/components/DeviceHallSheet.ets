import { common } from '@kit.AbilityKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  fontScaleFactor,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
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
  DeviceListResponse,
  IRemoteDataSource,
  ParsedPairingTarget,
  parsePairingPayload,
  RcDevice,
  RelayRegion,
  RemoteApiError,
  RemoteSourceSnapshot,
  SshHostItem,
  WorkspaceFocusStore,
  getWorkspaceFocusStore
} from '@kimi/core_network';
import {
  AppPreferencesStore,
  getAppPreferencesStore,
  getAuthVault,
  RelayAccountSlot,
  saveAppPreferences
} from '@kimi/core_storage';
import {
  countOnlineDevices,
  describeDeviceTone,
  describePlatform,
  describeSshStatus,
  findDeviceById,
  hostDevicesOnly,
  isDemoRelayDeviceId,
  isSshStatusHealthy,
  mergeDevices,
  mergeSshHosts,
  resolveDeviceTone
} from '../models/DevicesSidebarModels';
import {
  clearRelayTarget,
  connectRelayAccount,
  isTargetSelectionSuperseded,
  pickOnlineRelayDevice,
  RelayDevicePick,
  requestRelayLogin,
  syncActiveDeviceFriendlyName
} from '../models/RelayAccountConnection';
import { DevicesBadge, DevicesSectionLabel, DevicesStatusDot } from './DevicesUiAtoms';
import { HallBusyState, HallDeviceRow, HallSshRow } from './DeviceHallRows';

type HallOverlayKind = 'none' | 'rename' | 'deactivate' | 'delete';

@ComponentV2
export struct DeviceHallSheet {
  @Param onClose?: () => void = undefined;
  @Param onOpenRoute?: (routeName: string) => void = undefined;
  // 整卡上限（视口 90% 内）与内容区滚动上限：短内容自适应收紧，长列表由滚动区兜住。
  @Param maxPanelHeightVp: number = 560;
  @Param maxContentHeightVp: number = 456;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private devices: RcDevice[] = [];
  @Local private sshHosts: SshHostItem[] = [];
  @Local private filteredHostDevices: RcDevice[] = [];
  @Local private filteredSshHosts: SshHostItem[] = [];
  @Local private searchQuery: string = '';
  @Local private maxDevices: number = 5;
  @Local private loading: boolean = true;
  @Local private devicesLoadFailed: boolean = false;
  @Local private rowState: HallBusyState = new HallBusyState();
  @Local private noticeText: string = '';
  @Local private noticeTone: 'info' | 'success' | 'error' = 'info';
  @Local private pairingHintVisible: boolean = false;
  @Local private pairingBusy: boolean = false;
  @Local private pairingMessage: string = '';
  @Local private pairingMessageError: boolean = false;

  @Local private overlayKind: HallOverlayKind = 'none';
  @Local private overlayDeviceId: string = '';
  @Local private overlayDraft: string = '';
  @Local private overlaySecondStep: boolean = false;
  @Local private overlayBusy: boolean = false;
  @Local private overlayError: string = '';

  private noticeTimer: number = -1;
  private loadToken: number = 0;
  private devicesSource?: RemoteSourceSnapshot;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    void this.reloadAll();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadToken = this.loadToken + 1;
    if (this.noticeTimer >= 0) {
      clearTimeout(this.noticeTimer);
      this.noticeTimer = -1;
    }
  }

  @Monitor('focus.lastScenarioEventSeq')
  onScenarioEvent(): void {
    void this.reloadAll();
  }

  @Monitor('focus.activeDeviceId', 'focus.activeHostId')
  onActiveTargetChanged(): void {
    // 侧栏或设备详情切换目标后，设备大厅的「当前」标记要同步刷新。
    void this.reloadAll();
  }

  private showNotice(text: string, tone: 'info' | 'success' | 'error' = 'info', autoDismissMs: number = 0): void {
    if (this.disposed) {
      return;
    }
    this.noticeText = text;
    this.noticeTone = tone;
    if (this.noticeTimer >= 0) {
      clearTimeout(this.noticeTimer);
      this.noticeTimer = -1;
    }
    if (autoDismissMs > 0) {
      this.noticeTimer = setTimeout(() => {
        this.noticeTimer = -1;
        if (!this.disposed) {
          this.noticeText = '';
        }
      }, autoDismissMs);
    }
  }

  private noticeColor(): string {
    if (this.noticeTone === 'success') {
      return this.palette().successGreen;
    }
    if (this.noticeTone === 'error') {
      return this.palette().dangerRed;
    }
    return this.palette().textSecondary;
  }

  private noticeFill(): string {
    if (this.noticeTone === 'success') {
      return this.palette().successGreenSoft;
    }
    if (this.noticeTone === 'error') {
      return this.palette().dangerRedSoft;
    }
    return this.palette().surfaceSubtle;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private dataSource(): IRemoteDataSource {
    return DataSourceProvider.getActiveDataSource();
  }

  private pairingRegion(): RelayRegion {
    return this.dataSource().getRegion();
  }

  private async applyPairingPayload(raw: string): Promise<void> {
    if (this.pairingBusy || this.rowState.busy || this.disposed) {
      return;
    }
    const target: ParsedPairingTarget | undefined = parsePairingPayload(raw, this.pairingRegion());
    if (target === undefined || (target.kind === 'relay_device' && target.deviceId.length === 0)) {
      this.pairingMessageError = true;
      this.pairingMessage = '请扫描电脑端 Kimi Code 远程控制二维码（kimi rc 或桌面端远程控制）。';
      return;
    }
    if (target.kind === 'local_server') {
      this.pairingMessageError = true;
      this.pairingMessage = '局域网直连请前往 设置 → 关于（连点版本 5 次）→ 开发者选项 中使用。';
      return;
    }
    this.pairingBusy = true;
    this.pairingMessageError = false;
    this.pairingMessage = '正在建立远程连接…';
    try {
      const prefs: AppPreferencesStore = getAppPreferencesStore();
      const vault = getAuthVault();
      await vault.hydrate();
      if (this.disposed) {
        return;
      }
      this.focus.pendingLiveDeviceId = target.deviceId;
      this.focus.pendingLiveDeviceAlias = target.alias;
      const pairedCookie: string = target.sessionCookie;
      if (pairedCookie.length > 0) {
        const account: RelayAccountSlot = await vault.addRelayAccount(target.region, pairedCookie);
        if (this.disposed) {
          return;
        }
        if (!account.persisted) {
          this.pairingMessageError = true;
          this.pairingMessage = '登录态保存异常，请重试。';
          return;
        }
        await connectRelayAccount(target.region, target.deviceId, account, (): boolean => !this.disposed);
        if (this.disposed || this.focus.activeDeviceId !== target.deviceId) {
          return;
        }
        this.focus.pendingLiveDeviceId = '';
        this.pairingMessage = '远程电脑已连接。';
        this.closeAfterSwitch();
        await this.reloadAll();
        return;
      }
      if (!vault.hasRelayCookie(target.region)) {
        requestRelayLogin(target.region, target.deviceId, 'pairing');
        this.pairingMessage = '已识别电脑，请登录同一 Kimi 账号完成连接。';
        this.focus.openAuthLoginSheet(target.region);
        return;
      }
      await DataSourceProvider.switchToLiveRelay(target.region, target.deviceId);
      if (this.disposed || this.focus.activeDeviceId !== target.deviceId || this.dataSource().getRegion() !== target.region) {
        return;
      }
      prefs.relayRegion = target.region;
      prefs.dataSourceMode = 'live_relay';
      saveAppPreferences();
      this.focus.pendingLiveDeviceId = '';
      this.pairingMessage = '远程电脑已连接。';
      this.closeAfterSwitch();
      await this.reloadAll();
    } catch (err) {
      if (this.disposed || isTargetSelectionSuperseded(err as Error)) {
        return;
      }
      this.pairingMessageError = true;
      this.pairingMessage = '连接失败，请确认电脑在线后重试，或先完成 Kimi 账号登录。';
    } finally {
      this.pairingBusy = false;
    }
  }

  private openAccountLogin(): void {
    const region: RelayRegion = this.pairingRegion();
    requestRelayLogin(region, '', 'add_account');
    this.focus.openAuthLoginSheet(region);
  }

  private startPairingScan(): void {
    if (this.pairingBusy) {
      return;
    }
    if (canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      const host: common.Context | undefined = this.getUIContext().getHostContext();
      if (host === undefined) {
        this.pairingMessageError = true;
        this.pairingMessage = '暂时无法打开扫码界面，请稍后重试或点击「登录 Kimi 账号」。';
        return;
      }
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      };
      scanBarcode.startScanForResult(host, options).then((result: scanBarcode.ScanResult) => {
        if (result.originalValue.length > 0) {
          void this.applyPairingPayload(result.originalValue);
        }
      }).catch((err: BusinessError) => {
        if (err.code === 1000500002) {
          return;
        }
        this.pairingMessageError = true;
        this.pairingMessage = '系统扫码暂不可用，请稍后重试或点击「登录 Kimi 账号」。';
      });
      return;
    }
    this.pairingMessageError = true;
    this.pairingMessage = '当前设备不支持系统扫码，请点击「登录 Kimi 账号」自动发现电脑。';
  }

  private hostDevices(): RcDevice[] {
    return hostDevicesOnly(this.devices);
  }

  private syncFilteredEntries(): void {
    const hosts: RcDevice[] = this.hostDevices();
    const q: string = this.searchQuery.trim().toLowerCase();
    if (q.length === 0) {
      this.filteredHostDevices = hosts.slice();
      this.filteredSshHosts = this.sshHosts.slice();
      return;
    }
    const nextDevices: RcDevice[] = [];
    for (let i: number = 0; i < hosts.length; i++) {
      const device: RcDevice = hosts[i];
      const tone: string = describeDeviceTone(resolveDeviceTone(device));
      const platform: string = describePlatform(device.platform);
      const hay: string = `${device.alias} ${device.deviceId} ${platform} ${tone}`.toLowerCase();
      if (hay.indexOf(q) >= 0) {
        nextDevices.push(device);
      }
    }
    this.filteredHostDevices = nextDevices;

    const nextSsh: SshHostItem[] = [];
    for (let i: number = 0; i < this.sshHosts.length; i++) {
      const host: SshHostItem = this.sshHosts[i];
      const statusText: string = describeSshStatus(host.status);
      const hay: string = `${host.name} ${host.host} ${host.id} ${statusText}`.toLowerCase();
      if (hay.indexOf(q) >= 0) {
        nextSsh.push(host);
      }
    }
    this.filteredSshHosts = nextSsh;
  }

  private hallListHeightVp(): number {
    if (this.focus.isDemoMode) {
      return Math.min(this.maxContentHeightVp, 220);
    }
    const deviceCount: number = this.filteredHostDevices.length;
    const sshCount: number = this.filteredSshHosts.length;
    const baseHeight: number = this.focus.activeDataSourceMode === 'live_local' ? 140 : 44;
    const scale: number = fontScaleFactor(this.prefs.appFontScale);
    const estimated: number = baseHeight +
      (deviceCount > 0 ? Math.ceil(deviceCount * 108 * scale) : 48) +
      (sshCount > 0 ? 36 + Math.ceil(sshCount * 62 * scale) : 0) +
      (this.pairingHintVisible ? Math.ceil(210 * scale) : 92) +
      (this.onOpenRoute !== undefined ? 44 : 0);
    return Math.min(this.maxContentHeightVp, Math.max(160, estimated));
  }

  private onlineCount(): number {
    return countOnlineDevices(this.hostDevices());
  }

  private async reloadAll(): Promise<void> {
    if (this.disposed) {
      return;
    }
    this.loadToken = this.loadToken + 1;
    const token: number = this.loadToken;
    this.loading = true;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
    const ds: IRemoteDataSource = source.source;
    const previous: RemoteSourceSnapshot | undefined = this.devicesSource;
    if (previous === undefined || previous.source !== source.source || previous.mode !== source.mode ||
      previous.region !== source.region || previous.accountId !== source.accountId) {
      this.devices = [];
      this.sshHosts = [];
      this.syncFilteredEntries();
      this.maxDevices = 0;
      this.devicesLoadFailed = false;
    } else if (previous.deviceId !== source.deviceId) {
      this.sshHosts = [];
      this.syncFilteredEntries();
    }
    this.devicesSource = source;
    if (source.mode !== 'live_local') {
      try {
        const response: DeviceListResponse = await ds.listDevices();
        if (token !== this.loadToken || this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
          return;
        }
        this.devices = mergeDevices(this.devices, response.devices);
        syncActiveDeviceFriendlyName(this.devices);
        this.syncFilteredEntries();
        this.maxDevices = response.maxDevices;
        this.devicesLoadFailed = false;
      } catch (_err) {
        if (token !== this.loadToken || this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
          return;
        }
        this.devicesLoadFailed = true;
        this.showNotice(this.devices.length > 0 ? '设备列表暂不可用，已显示最近一次缓存。'
          : '设备列表加载失败，请重试', 'error');
      }
    }
    try {
      const hosts: SshHostItem[] = await ds.listSshHosts();
      if (token !== this.loadToken || this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      this.sshHosts = mergeSshHosts(this.sshHosts, hosts);
      this.syncFilteredEntries();
    } catch (_err) {
      // Keep the previously loaded SSH hosts when the relay refuses the request.
    }
    if (token !== this.loadToken || this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }
    this.loading = false;
  }

  // SSH 行的动作分派留在大厅：行组件只负责显示与忙态，路由切换仍由这里统一处理。
  private onSshRowTap(host: SshHostItem): void {
    if (this.focus.activeHostId === host.id) {
      void this.returnToLocalRoute();
      return;
    }
    if (isSshStatusHealthy(host.status)) {
      void this.selectSshHost(host);
      return;
    }
    void this.connectSshHost(host);
  }

  private isActiveDevice(deviceId: string): boolean {
    return this.focus.activeDeviceId === deviceId && this.focus.activeHostId.length === 0;
  }

  private async switchDevice(device: RcDevice): Promise<void> {
    if (this.rowState.busy) {
      return;
    }
    this.rowState.busy = true;
    this.rowState.switchingDeviceId = device.deviceId;
    let switched: boolean = false;
    try {
      await this.dataSource().selectTarget(device.deviceId, '');
      if (this.disposed || !this.isActiveDevice(device.deviceId)) {
        return;
      }
      syncActiveDeviceFriendlyName([device]);
      switched = true;
      const label: string = device.alias.length > 0 ? device.alias : device.deviceId;
      this.showNotice(`已切换到「${label}」`, 'success', 2600);
    } catch (err) {
      if (isTargetSelectionSuperseded(err as Error)) {
        return;
      }
      this.showNotice('切换目标电脑失败，请稍后重试。', 'error');
    } finally {
      this.rowState.switchingDeviceId = '';
      this.rowState.busy = false;
    }
    if (switched) {
      // 切换成功的反馈已固定在顶部；直接收起大厅，避免用户误以为没生效。
      this.closeAfterSwitch();
    }
    await this.reloadAll();
  }

  private async returnToLiveRemote(): Promise<void> {
    if (this.rowState.busy) {
      return;
    }
    this.rowState.busy = true;
    const prefs: AppPreferencesStore = getAppPreferencesStore();
    const vault = getAuthVault();
    const region: RelayRegion = prefs.relayRegion;
    try {
      if (!vault.hasRelayCookie(region) && vault.getLocalBaseUrl().length > 0) {
        prefs.dataSourceMode = 'live_local';
        saveAppPreferences();
        await DataSourceProvider.switchToLiveLocal(vault.getLocalBaseUrl(), vault.getLocalBearerToken(), '');
      } else {
        prefs.dataSourceMode = 'live_relay';
        saveAppPreferences();
        try {
          await DataSourceProvider.switchToLiveRelay(region);
        } catch (err) {
          if (isTargetSelectionSuperseded(err as Error)) {
            return;
          }
        }
        if (DataSourceProvider.getRemoteAccessState() === 'select_device') {
          await pickOnlineRelayDevice((): boolean => !this.disposed);
        }
      }
      if (DataSourceProvider.getRemoteAccessState() === 'target_selected') {
        this.closeAfterSwitch();
        return;
      }
      if (DataSourceProvider.getRemoteAccessState() === 'signed_out') {
        this.pairingHintVisible = true;
        this.showNotice('已返回真实远程，请登录或配对电脑。');
      }
    } catch (err) {
      if (isTargetSelectionSuperseded(err as Error)) {
        return;
      }
      this.showNotice('远程暂不可达，请稍后重试。', 'error');
    } finally {
      this.rowState.busy = false;
    }
    await this.reloadAll();
  }

  private closeAfterSwitch(): void {
    if (this.disposed || this.onClose === undefined) {
      return;
    }
    // 顶部提示已给出结果，收起大厅把注意力交还给会话。
    this.onClose();
  }

  private async wakeDevice(device: RcDevice): Promise<void> {
    if (this.rowState.wakeningDeviceId.length > 0) {
      return;
    }
    this.rowState.wakeningDeviceId = device.deviceId;
    const label: string = device.alias.length > 0 ? device.alias : device.deviceId;
    try {
      // checkHealth() only reports the active target. Probing a different device would report the
      // wrong host, so those rows refresh the device list and report the real persisted tone instead.
      if (device.deviceId === this.focus.activeDeviceId && this.focus.activeHostId.length === 0) {
        const health: boolean = await this.dataSource().checkHealth();
        if (this.disposed) {
          return;
        }
        this.showNotice(
          health
            ? `「${label}」探活成功，已恢复在线。`
            : `「${label}」仍无响应，请确认电脑已开机并接入网络。`,
          health ? 'success' : 'error'
        );
      } else {
        const response: DeviceListResponse = await this.dataSource().listDevices();
        if (this.disposed) {
          return;
        }
        const fresh: RcDevice | undefined = findDeviceById(response.devices, device.deviceId);
        if (fresh === undefined) {
          this.showNotice(`「${label}」已不在远程设备列表中。`, 'error');
        } else if (resolveDeviceTone(fresh) === 'online') {
          this.showNotice(`「${label}」当前在线，可点击「切换」接管。`, 'success');
        } else if (resolveDeviceTone(fresh) === 'sleeping') {
          this.showNotice(`「${label}」仍在休眠（HTTP 504），请先在电脑端唤醒。`, 'error');
        } else {
          this.showNotice(`「${label}」当前离线，请确认电脑已开机并接入网络。`, 'error');
        }
      }
    } catch (_err) {
      if (this.disposed) {
        return;
      }
      this.showNotice(`「${label}」探活失败：目标电脑休眠或网络不可达（HTTP 504）。`, 'error');
    } finally {
      this.rowState.wakeningDeviceId = '';
    }
    if (this.disposed) {
      return;
    }
    await this.reloadAll();
  }

  private async selectSshHost(host: SshHostItem): Promise<void> {
    if (this.rowState.busy) {
      return;
    }
    const deviceId: string = this.activeRouteDeviceId();
    if (deviceId.length === 0) {
      this.showNotice('请先选择一台电脑后再切换 SSH 主机。', 'error');
      return;
    }
    this.rowState.busy = true;
    this.rowState.switchingHostId = host.id;
    const label: string = host.name.length > 0 ? host.name : host.host;
    this.showNotice(`正在连接「${label}」…`);
    let switched: boolean = false;
    try {
      await this.dataSource().selectTarget(deviceId, host.id);
      if (this.disposed || this.focus.activeDeviceId !== deviceId || this.focus.activeHostId !== host.id) {
        return;
      }
      switched = true;
      this.showNotice(`已连接「${label}」。`, 'success', 2600);
    } catch (err) {
      if (isTargetSelectionSuperseded(err as Error)) {
        this.showNotice('');
        return;
      }
      const failure: RemoteApiError = err as RemoteApiError;
      if (failure instanceof RemoteApiError && failure.isAuthExpired()) {
        this.showNotice('登录已失效，请重新登录。', 'error');
      } else {
        const retry: string = failure instanceof RemoteApiError && failure.httpStatus === 504
          ? '请唤醒电脑后重试。' : '可稍后重试或使用本机连接。';
        this.showNotice(`「${label}」暂不可达，已保留当前电脑与会话。${retry}`, 'error');
      }
    } finally {
      this.rowState.switchingHostId = '';
      this.rowState.busy = false;
    }
    if (switched) {
      this.closeAfterSwitch();
    }
    await this.reloadAll();
  }

  private async connectSshHost(host: SshHostItem): Promise<void> {
    if (this.rowState.connectingHostId.length > 0) {
      return;
    }
    this.rowState.connectingHostId = host.id;
    try {
      const next: SshHostItem = await this.dataSource().connectSshHost(host.id);
      if (this.disposed) {
        return;
      }
      this.showNotice(
        isSshStatusHealthy(next.status)
          ? `「${host.name.length > 0 ? host.name : host.host}」已连接。`
          : 'SSH 主机仍在连接中，请稍后查看状态。',
        isSshStatusHealthy(next.status) ? 'success' : 'info'
      );
    } catch (_err) {
      this.showNotice('SSH 主机连接失败。', 'error');
    } finally {
      this.rowState.connectingHostId = '';
    }
    await this.reloadAll();
  }

  private async returnToLocalRoute(): Promise<void> {
    if (this.rowState.busy) {
      return;
    }
    const deviceId: string = this.activeRouteDeviceId();
    if (deviceId.length === 0) {
      this.showNotice('请先选择一台电脑。', 'error');
      return;
    }
    this.rowState.busy = true;
    let switched: boolean = false;
    try {
      await this.dataSource().selectTarget(deviceId, '');
      if (this.disposed || !this.isActiveDevice(deviceId)) {
        return;
      }
      switched = true;
      this.showNotice('已切回本机连接', 'success', 2200);
    } catch (err) {
      if (isTargetSelectionSuperseded(err as Error)) {
        return;
      }
      this.showNotice('切回本机连接失败，请稍后重试。', 'error');
    } finally {
      this.rowState.busy = false;
    }
    if (switched) {
      this.closeAfterSwitch();
    }
    await this.reloadAll();
  }

  private async disconnectLocalDirect(): Promise<void> {
    if (this.rowState.busy || this.pairingBusy || this.dataSource().getMode() !== 'live_local') {
      return;
    }
    this.rowState.busy = true;
    try {
      await DataSourceProvider.disconnectLocalDirect();
      this.showNotice('已断开并清除本机直连', 'success');
    } catch (_err) {
      this.showNotice('本机直连凭证清理失败，请在账号与额度中重试', 'error');
    } finally {
      this.rowState.busy = false;
    }
  }

  private openOverlay(kind: HallOverlayKind, device: RcDevice): void {
    this.overlayKind = kind;
    this.overlayDeviceId = device.deviceId;
    this.overlayDraft = device.alias;
    this.overlaySecondStep = false;
    this.overlayError = '';
    this.overlayBusy = false;
  }

  private closeOverlay(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.overlayKind = 'none';
      this.overlayDeviceId = '';
      this.overlayDraft = '';
      this.overlaySecondStep = false;
      this.overlayBusy = false;
      this.overlayError = '';
    });
  }

  private overlayDeviceAlias(): string {
    const device: RcDevice | undefined = findDeviceById(this.devices, this.overlayDeviceId);
    return device !== undefined && device.alias.length > 0 ? device.alias : this.overlayDeviceId;
  }

  private async confirmRename(): Promise<void> {
    const value: string = this.overlayDraft.trim();
    if (value.length === 0 || this.overlayBusy) {
      return;
    }
    this.overlayBusy = true;
    this.overlayError = '';
    try {
      await this.dataSource().renameDevice(this.overlayDeviceId, value);
      if (this.disposed) {
        return;
      }
      if (this.focus.activeDeviceId === this.overlayDeviceId) {
        this.focus.activeDeviceName = value;
        this.prefs.lastLiveDeviceId = this.overlayDeviceId;
        this.prefs.lastLiveDeviceAlias = value;
        saveAppPreferences();
      }
    } catch (_err) {
      if (this.disposed) {
        return;
      }
      this.overlayError = '保存失败，请确认电脑在线后重试。';
      this.overlayBusy = false;
      return;
    }
    this.overlayBusy = false;
    this.closeOverlay();
    await this.reloadAll();
  }

  private async confirmDestructive(): Promise<void> {
    if (this.overlayBusy) {
      return;
    }
    this.overlayBusy = true;
    this.overlayError = '';
    const ds: IRemoteDataSource = this.dataSource();
    const removingDeviceId: string = this.overlayDeviceId;
    // Compares the routed device only: an SSH-routed session still points activeDeviceId at the
    // owning computer, so removing it must also fall back or the target would dangle.
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
    try {
      if (this.overlayKind === 'deactivate') {
        await ds.deactivateDevice(removingDeviceId);
        this.showNotice('设备已下线，可在电脑端重新配对恢复。', 'success');
      } else if (this.overlayKind === 'delete') {
        await ds.deleteDevice(removingDeviceId);
        this.showNotice('设备已从远程列表移除。', 'success');
      }
      if (this.disposed) {
        return;
      }
      if (source.deviceId === removingDeviceId && DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        await this.retargetAfterRemoval(removingDeviceId);
        if (this.disposed) {
          return;
        }
      }
    } catch (_err) {
      if (this.disposed) {
        return;
      }
      if (isTargetSelectionSuperseded(_err as Error)) {
        this.closeOverlay();
        return;
      }
      this.overlayError = '操作失败，请稍后重试。';
      this.overlayBusy = false;
      return;
    }
    this.overlayBusy = false;
    this.closeOverlay();
    await this.reloadAll();
  }

  private activeRouteDeviceId(): string {
    const id: string = this.focus.activeDeviceId;
    return !this.focus.isDemoMode && isDemoRelayDeviceId(id) ? '' : id;
  }

  // 目标电脑被移除后绝不硬编码退回示例电脑：优先接管剩下的一台真实电脑，
  // 没有可用电脑时清空目标进入「选择电脑」引导态，由用户在设备大厅决定。
  private async retargetAfterRemoval(removedDeviceId: string): Promise<void> {
    const remaining: RcDevice[] = this.hostDevices();
    for (let i: number = 0; i < remaining.length; i++) {
      const candidate: RcDevice = remaining[i];
      if (candidate.deviceId === removedDeviceId || candidate.status === 'deactivated') {
        continue;
      }
      try {
        await this.dataSource().selectTarget(candidate.deviceId, '');
        if (this.disposed || !this.isActiveDevice(candidate.deviceId)) {
          return;
        }
        const label: string = candidate.alias.length > 0 ? candidate.alias : candidate.deviceId;
        this.showNotice(`已切换到「${label}」。`, 'success');
        return;
      } catch (err) {
        if (isTargetSelectionSuperseded(err as Error)) {
          return;
        }
      }
    }
    const pick: RelayDevicePick = await pickOnlineRelayDevice((): boolean => !this.disposed, removedDeviceId);
    if (this.disposed || (this.focus.activeDeviceId !== removedDeviceId && pick.deviceId.length === 0)) {
      return;
    }
    if (pick.deviceId.length > 0) {
      this.showNotice('已切换到一台在线电脑。', 'success');
      return;
    }
    clearRelayTarget('原电脑已移除，请在设备大厅重新选择一台在线电脑。');
    this.showNotice('已移除当前电脑，请重新选择目标电脑。', 'info');
  }

  private openDetailRoute(): void {
    if (this.onOpenRoute === undefined) {
      return;
    }
    const routeName: string = 'feat_devices/detail';
    this.overlayKind = 'none';
    this.focus.closeDeviceHall();
    if (this.onClose !== undefined) {
      this.onClose();
    }
    this.onOpenRoute(routeName);
  }

  private overlayTitle(): string {
    if (this.overlayKind === 'rename') {
      return '重命名设备';
    }
    if (this.overlayKind === 'deactivate') {
      return '下线该设备';
    }
    return '移除该设备';
  }

  private overlayDescription(): string {
    if (this.overlayKind === 'deactivate') {
      return `「${this.overlayDeviceAlias()}」将从远程控制列表隐藏，本地会话缓存保留。`;
    }
    if (this.overlayKind === 'delete') {
      return `「${this.overlayDeviceAlias()}」的配对信息与会话索引都会被清除。`;
    }
    return '仅修改本机显示名称，不影响电脑端设备标识。';
  }

  private overlayWarning(): string {
    if (this.overlayKind === 'deactivate') {
      return '下线后可在电脑端重新配对恢复通信，本地缓存不会被清除。';
    }
    return '移除后需重新扫码或登录配对才能再次连接该电脑。';
  }

  private deviceMenu(device: RcDevice): MenuElement[] {
    return [
      {
        value: '重命名',
        action: () => {
          this.openOverlay('rename', device);
        }
      },
      {
        value: '下线设备',
        action: () => {
          this.openOverlay('deactivate', device);
        }
      },
      {
        value: '移除设备',
        action: () => {
          this.openOverlay('delete', device);
        }
      }
    ];
  }

  @Builder
  private renderHallHeader(): void {
    Row({ space: KimiSpacing.XS }) {
      Column({ space: 2 }) {
        Text('远程控制设备')
          .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
          .fontWeight(600)
          .fontColor(this.palette().textPrimary)
          .width('100%')
        if (!this.focus.isDemoMode && this.focus.activeDataSourceMode === 'live_local') {
          Text(this.focus.connectionHealth === ConnectionHealthState.ONLINE
            ? '本机直连已连接'
            : '本机直连')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.focus.connectionHealth === ConnectionHealthState.ONLINE
              ? this.palette().successGreen
              : this.palette().textSecondary)
            .width('100%')
        } else if (!this.focus.isDemoMode) {
          Text(`${this.onlineCount()}/${this.maxDevices} 台设备`)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (!this.focus.isDemoMode) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(16)
            .fontColor([this.palette().textSecondary])
        }
        .width(36)
        .height(36)
        .padding(0)
        .backgroundColor(this.palette().surfaceSubtle)
        .opacity(this.rowState.busy || this.loading ? 0.45 : 1)
        .accessibilityText('刷新设备列表')
        .flexShrink(0)
        .onClick(() => {
          if (this.rowState.busy || this.loading) {
            return;
          }
          void this.reloadAll();
        })
      }

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(15)
          .fontColor([this.palette().textSecondary])
      }
      .width(36)
      .height(36)
      .padding(0)
      .backgroundColor(this.palette().surfaceSubtle)
      .accessibilityText('关闭设备大厅')
      .flexShrink(0)
      .onClick(() => {
        if (this.onClose !== undefined) {
          this.onClose();
        }
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderDemoBanner(): void {
    Row({ space: KimiSpacing.XS }) {
      Text('当前处于示例演示模式')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .layoutWeight(1)

      Button(this.rowState.busy ? '正在返回…' : '返回真实远程')
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().accentBlue)
        .backgroundColor(Color.Transparent)
        .constraintSize({ minHeight: 44 })
        .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS })
        .enabled(!this.rowState.busy)
        .onClick(() => {
          void this.returnToLiveRemote();
        })
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.XS })
    .backgroundColor(this.palette().surfaceSubtle)
    .borderRadius(KimiRadius.SM)
  }

  @Builder
  private renderLocalDirectCard(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        DevicesStatusDot({
          color: this.focus.connectionHealth === ConnectionHealthState.ONLINE
            ? this.palette().successGreen
            : this.palette().textTertiary,
          diameter: 7,
          halo: this.focus.connectionHealth === ConnectionHealthState.ONLINE
        })
        Text(this.focus.connectionHealth === ConnectionHealthState.ONLINE
          ? '本机直连已连接'
          : '本机直连')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
        DevicesBadge({
          label: '当前',
          textColor: this.palette().successGreen,
          fillColor: this.palette().successGreenSoft,
          micro: true,
          fontScale: this.prefs.appFontScale
        })
      }
      .width('100%')

      if (this.focus.activeLocalOrigin.length > 0) {
        Text(this.focus.activeLocalOrigin)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      Text('当前通过本机服务直连运行；登录 Kimi 账号后可同步并切换公网远程电脑。')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .width('100%')

      Row({ space: KimiSpacing.XS }) {
        Button('登录 Kimi 账号')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentBlue)
          .constraintSize({ minHeight: 34 })
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().accentBlueSoft)
          .onClick(() => {
            this.openAccountLogin();
          })

        Blank()

        Button('断开并清除本机直连')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().dangerRed)
          .backgroundColor(Color.Transparent)
          .constraintSize({ minHeight: 34 })
          .padding({ left: 6, right: 6 })
          .enabled(!this.rowState.busy && !this.pairingBusy)
          .onClick(() => {
            void this.disconnectLocalDirect();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(KimiSpacing.SM)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.palette().surfaceSubtle)
    .borderRadius(KimiRadius.XS)
  }

  @Builder
  private renderPairingEntry(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Text('连接真实电脑')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
        Text(this.pairingHintVisible ? '收起' : '展开')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().accentBlue)
      }
      .width('100%')
      .constraintSize({ minHeight: 32 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
          this.pairingHintVisible = !this.pairingHintVisible;
        });
      })

      if (this.pairingHintVisible) {
        Text('登录同一 Kimi 账号即可自动发现电脑，也可直接扫描电脑端 kimi rc 或桌面端生成的远程控制二维码连接指定电脑。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .maxLines(4)
          .width('100%')

        Row({ space: KimiSpacing.XS }) {
          Button('登录 Kimi 账号')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primaryOnBrand)
            .constraintSize({ minHeight: 36 })
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().primaryBrand)
            .onClick(() => {
              this.openAccountLogin();
            })
          Button(this.pairingBusy ? '连接中…' : '扫码连接电脑')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentBlue)
            .constraintSize({ minHeight: 36 })
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().accentBlueSoft)
            .opacity(this.pairingBusy || this.rowState.busy ? 0.5 : 1)
            .onClick(() => {
              if (!this.pairingBusy && !this.rowState.busy) {
                this.startPairingScan();
              }
            })
        }
        .width('100%')

        if (this.pairingMessage.length > 0) {
          Text(this.pairingMessage)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.pairingMessageError ? this.palette().dangerRed : this.palette().textSecondary)
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .maxLines(3)
            .width('100%')
        }
      }
    }
    .width('100%')
    .padding(KimiSpacing.SM)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderOverlayError(): void {
    if (this.overlayError.length > 0) {
      Text(this.overlayError)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette().dangerRed)
        .width('100%')
    }
  }

  @Builder
  private renderOverlayCancel(): void {
    Button('取消')
      .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
      .fontColor(this.palette().textSecondary)
      .constraintSize({ minHeight: 38 })
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().surfaceSubtle)
      .onClick(() => {
        this.closeOverlay();
      })
  }

  @Builder
  private renderOverlayConfirm(): void {
    Button(this.overlayBusy ? '处理中…' : this.overlayButtonLabel())
      .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
      .fontWeight(FontWeight.Medium)
      .fontColor(this.palette().primaryOnBrand)
      .constraintSize({ minHeight: 38 })
      .padding({ left: 18, right: 18, top: 8, bottom: 8 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.overlayKind === 'rename'
        ? this.palette().primaryBrand
        : this.palette().dangerRed)
      .onClick(() => {
        if (this.overlayBusy) {
          return;
        }
        if (this.overlayKind === 'rename') {
          void this.confirmRename();
          return;
        }
        if (!this.overlaySecondStep) {
          this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
            this.overlaySecondStep = true;
          });
          return;
        }
        void this.confirmDestructive();
      })
  }

  @Builder
  private renderOverlayCard(): void {
    // 重命名要拉键盘，而键盘弹起后半模态只剩键盘上方一条窄区：把输入框与「取消 / 保存」
    // 并排放成一行，并收紧卡内间距一档，整张卡（含按钮）才能始终完整落在可见区内。
    Column({ space: this.overlayKind === 'rename' ? KimiSpacing.XS : KimiSpacing.SM }) {
      Text(this.overlayTitle())
        .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
        .fontWeight(600)
        .fontColor(this.palette().textPrimary)
        .width('100%')

      Text(this.overlayDescription())
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')

      if (this.overlayKind === 'rename') {
        this.renderOverlayError()

        Row({ space: KimiSpacing.XS }) {
          TextInput({ text: this.overlayDraft, placeholder: '例如 工作室 Mac Studio' })
            .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
            .fontColor(this.palette().textPrimary)
            .placeholderColor(this.palette().textTertiary)
            .backgroundColor(this.palette().surfaceSubtle)
            .borderRadius(KimiRadius.XS)
            .constraintSize({ minHeight: 44 })
            .maxLength(64)
            .layoutWeight(1)
            // 重命名是唯一需要键盘输入的确认层：打开即聚焦，Tab/键盘可直接编辑。
            .defaultFocus(true)
            .onChange((value: string) => {
              this.overlayDraft = value;
            })
            .onSubmit(() => {
              void this.confirmRename();
            })

          this.renderOverlayCancel()

          this.renderOverlayConfirm()
        }
        .width('100%')
      } else {
        Text(this.overlayWarning())
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
          .padding(KimiSpacing.XS)
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().dangerRedSoft)

        this.renderOverlayError()

        Row({ space: KimiSpacing.XS }) {
          Blank()

          this.renderOverlayCancel()

          this.renderOverlayConfirm()
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(this.overlayKind === 'rename' ? KimiSpacing.MD : KimiSpacing.LG)
    .borderRadius(KimiRadius.MD)
    .backgroundColor(this.palette().surfaceElevated)
    .alignItems(HorizontalAlign.Start)
  }

  private overlayButtonLabel(): string {
    if (this.overlayKind === 'rename') {
      return '保存';
    }
    if (!this.overlaySecondStep) {
      return '下一步确认';
    }
    return this.overlayKind === 'deactivate' ? '确认下线' : '确认移除';
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.overlayKind === 'none') {
        Column({ space: KimiSpacing.XS }) {
          this.renderHallHeader()

          if (this.noticeText.length > 0) {
            Row({ space: KimiSpacing.XXS }) {
              Text(this.noticeText)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                .fontColor(this.noticeColor())
                .maxLines(3)
                .layoutWeight(1)
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(13)
                  .fontColor([this.palette().textTertiary])
              }
              .width(36)
              .height(36)
              .padding(0)
              .backgroundColor(Color.Transparent)
              .accessibilityText('关闭提示')
              .flexShrink(0)
              .onClick(() => {
                this.noticeText = '';
              })
            }
            .width('100%')
            .padding({ left: KimiSpacing.SM, right: KimiSpacing.XXS, top: 6, bottom: 6 })
            .borderRadius(KimiRadius.XS)
            .backgroundColor(this.noticeFill())
            .alignItems(VerticalAlign.Center)
            .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
          }

          if (!this.focus.isDemoMode) {
            Row({ space: KimiSpacing.XS }) {
              TextInput({ text: this.searchQuery, placeholder: '搜索电脑别名、平台或 SSH 主机' })
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .fontColor(this.palette().textPrimary)
                .placeholderColor(this.palette().textTertiary)
                .placeholderFont({ size: scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale) })
                .backgroundColor(this.palette().surfaceSubtle)
                .borderRadius(KimiRadiusScale.SMALL)
                .constraintSize({ minHeight: 40 })
                .layoutWeight(1)
                .onChange((value: string): void => {
                  this.searchQuery = value;
                  this.syncFilteredEntries();
                })

              if (this.searchQuery.length > 0) {
                Text('清除')
                  .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                  .fontColor(this.palette().accentBlue)
                  .padding({ left: 8, right: 8, top: 8, bottom: 8 })
                  .onClick((): void => {
                    this.searchQuery = '';
                    this.syncFilteredEntries();
                  })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          List({ space: KimiSpacing.XS }) {
            if (this.focus.isDemoMode) {
              ListItem() {
                this.renderDemoBanner()
              }
              .width('100%')
            } else {
              if (this.focus.activeDataSourceMode === 'live_local') {
                ListItem() {
                  this.renderLocalDirectCard()
                }
                .width('100%')
              } else {
                ListItem() {
                  DevicesSectionLabel({
                    label: '已配对电脑',
                    trailingLabel: this.loading
                      ? '同步中…'
                      : (this.searchQuery.trim().length > 0
                        ? `${this.filteredHostDevices.length}/${this.hostDevices().length} 台`
                        : `${this.hostDevices().length} 台`),
                    color: this.palette().textTertiary,
                    trailingColor: this.palette().textTertiary,
                    fontScale: this.prefs.appFontScale
                  })
                }
                .width('100%')

                if (this.hostDevices().length === 0 && !this.loading && !this.devicesLoadFailed) {
                  ListItem() {
                    Text('暂无配对电脑。可在电脑端运行 kimi rc 完成配对。')
                      .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                      .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                      .fontColor(this.palette().textTertiary)
                      .width('100%')
                      .padding({ top: 4, bottom: 4 })
                  }
                  .width('100%')
                } else if (this.filteredHostDevices.length === 0 && this.searchQuery.trim().length > 0) {
                  ListItem() {
                    Text('没有匹配的已配对电脑')
                      .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                      .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                      .fontColor(this.palette().textTertiary)
                      .width('100%')
                      .padding({ top: 4, bottom: 4 })
                  }
                  .width('100%')
                } else if (this.filteredHostDevices.length > 0) {
                  // 设备实例按 id 原地合并，行组件直接读 @Trace 字段与 rowState，
                  // 稳定键复用节点时别名、在线态与按钮忙态都会跟着刷新。
                  Repeat<RcDevice>(this.filteredHostDevices)
                    .each((entry: RepeatItem<RcDevice>) => {
                      ListItem() {
                        HallDeviceRow({
                          device: entry.item,
                          focus: this.focus,
                          state: this.rowState,
                          fontScale: this.prefs.appFontScale,
                          menuItems: this.deviceMenu(entry.item),
                          onWake: () => {
                            void this.wakeDevice(entry.item);
                          },
                          onSwitch: () => {
                            void this.switchDevice(entry.item);
                          }
                        })
                      }
                      .width('100%')
                    })
                    .key((device: RcDevice): string => `d#${device.deviceId}`)
                    .virtualScroll({ totalCount: this.filteredHostDevices.length })
                }
              }

              if (this.sshHosts.length > 0) {
                ListItem() {
                  DevicesSectionLabel({
                    label: 'SSH 主机',
                    trailingLabel: this.searchQuery.trim().length > 0
                      ? `${this.filteredSshHosts.length}/${this.sshHosts.length} 台`
                      : `${this.sshHosts.length} 台`,
                    color: this.palette().textTertiary,
                    trailingColor: this.palette().textTertiary,
                    fontScale: this.prefs.appFontScale
                  })
                }
                .width('100%')

                if (this.filteredSshHosts.length === 0 && this.searchQuery.trim().length > 0) {
                  ListItem() {
                    Text('没有匹配的 SSH 主机')
                      .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                      .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                      .fontColor(this.palette().textTertiary)
                      .width('100%')
                      .padding({ top: 4, bottom: 4 })
                  }
                  .width('100%')
                } else if (this.filteredSshHosts.length > 0) {
                  ListItemGroup({ space: 2 }) {
                    Repeat<SshHostItem>(this.filteredSshHosts)
                      .each((entry: RepeatItem<SshHostItem>) => {
                        ListItem() {
                          HallSshRow({
                            host: entry.item,
                            focus: this.focus,
                            state: this.rowState,
                            fontScale: this.prefs.appFontScale,
                            onTap: () => {
                              this.onSshRowTap(entry.item);
                            }
                          })
                        }
                        .width('100%')
                      })
                      .key((host: SshHostItem): string => `h#${host.id}`)
                      .virtualScroll({ totalCount: this.filteredSshHosts.length })
                  }
                  .padding({ top: 2, bottom: 2 })
                  .borderRadius(KimiRadius.XS)
                  .backgroundColor(this.palette().surfaceCard)
                }
              }

              ListItem() {
                this.renderPairingEntry()
              }
              .width('100%')

              if (this.onOpenRoute !== undefined) {
                ListItem() {
                  Text('查看设备详情（工作区信任、公网隧道与 SSH 状态）')
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                    .fontColor(this.palette().accentBlue)
                    .width('100%')
                    .padding({ top: 8, bottom: 8 })
                    .onClick(() => {
                      this.openDetailRoute();
                    })
                }
                .width('100%')
              }
            }
          }
          .width('100%')
          .height(this.hallListHeightVp())
          .constraintSize({ maxHeight: this.maxContentHeightVp })
          .padding({ bottom: KimiSpacing.SM })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .cachedCount(6)
      }
        .width('100%')
        .padding(KimiSpacing.MD)
      } else {
        // 确认层在弹层内原地替换列表：FIT_CONTENT 直接量到卡片高度，
        // 键盘弹起后窗口变矮也不会把「保存 / 取消」裁到可见区外，内容超高时整卡可滚动。
        Scroll() {
          Column() {
            this.renderOverlayCard()
          }
          .width('100%')
        }
        .width('100%')
        .padding(KimiSpacing.MD)
        .constraintSize({ maxHeight: this.maxPanelHeightVp })
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
      }
    }
    .width('100%')
    .constraintSize({ maxHeight: this.maxPanelHeightVp })
  }
}
