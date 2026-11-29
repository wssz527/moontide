import { HdsNavDestination } from '@kit.UIDesignKit';
import {
  getBreakpointState,
  BreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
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
  RcDevice,
  RemoteControlTunnelStatus,
  SshHostItem,
  WorkspaceFocusStore,
  WorkspaceItem,
  getWorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  describeDeviceTone,
  describePlatform,
  describeSshStatus,
  DeviceTone,
  findDeviceById,
  formatRelativeTime,
  isSshStatusHealthy,
  resolveDeviceTone
} from '../models/DevicesSidebarModels';
import { isTargetSelectionSuperseded, syncActiveDeviceFriendlyName } from '../models/RelayAccountConnection';
import {
  DeviceMetaRow,
  DevicesBadge,
  DevicesSectionLabel,
  DevicesStatusDot
} from '../components/DevicesUiAtoms';

@Builder
export function deviceDetailRouteBuilder(): void {
  DeviceDetailRoutePage();
}

@ComponentV2
export struct DeviceDetailRoutePage {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();

  @Local private devices: RcDevice[] = [];
  @Local private workspaces: WorkspaceItem[] = [];
  @Local private sshHosts: SshHostItem[] = [];
  @Local private tunnelStatus: RemoteControlTunnelStatus | undefined = undefined;

  @Local private loading: boolean = true;
  @Local private loadFailed: boolean = false;
  @Local private tunnelBusy: boolean = false;
  @Local private trustBusyWorkspaceId: string = '';
  @Local private registering: boolean = false;
  @Local private registerPath: string = '';
  @Local private noticeText: string = '';
  @Local private tunnelRevision: number = 0;

  private loadToken: number = 0;

  aboutToAppear(): void {
    void this.reloadAll();
  }

  aboutToDisappear(): void {
    this.loadToken = this.loadToken + 1;
  }

  @Monitor('focus.activeDeviceId')
  onActiveDeviceChanged(): void {
    void this.reloadAll();
  }

  @Monitor('focus.activeHostId')
  onActiveHostChanged(): void {
    void this.reloadAll();
  }

  @Monitor('focus.lastScenarioEventSeq')
  onScenarioEvent(): void {
    void this.reloadAll();
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private dataSource(): IRemoteDataSource {
    return DataSourceProvider.getActiveDataSource();
  }

  private activeDevice(): RcDevice | undefined {
    // Deliberately no demo fallback: a deleted or unpaired device must surface as missing instead of
    // silently rendering the demo computer's metadata under someone else's name.
    return findDeviceById(this.devices, this.focus.activeDeviceId);
  }

  private async reloadAll(): Promise<void> {
    this.loadToken = this.loadToken + 1;
    const token: number = this.loadToken;
    const ds: IRemoteDataSource = this.dataSource();
    this.loading = true;
    let failed: boolean = false;

    if (ds.getMode() === 'live_local') {
      this.devices = [];
    } else {
      try {
        const response: DeviceListResponse = await ds.listDevices();
        if (token !== this.loadToken) {
          return;
        }
        this.devices = response.devices;
        syncActiveDeviceFriendlyName(this.devices);
      } catch (_err) {
        failed = true;
      }
    }

    try {
      const items: WorkspaceItem[] = await ds.listWorkspaces(true);
      if (token !== this.loadToken) {
        return;
      }
      this.workspaces = items;
    } catch (_err) {
      failed = true;
    }

    try {
      const hosts: SshHostItem[] = await ds.listSshHosts();
      if (token !== this.loadToken) {
        return;
      }
      this.sshHosts = hosts;
    } catch (_err) {
      failed = true;
    }

    try {
      const status: RemoteControlTunnelStatus = await ds.getRemoteControlStatus();
      if (token !== this.loadToken) {
        return;
      }
      this.tunnelStatus = status;
    } catch (_err) {
      failed = true;
    }

    if (token !== this.loadToken) {
      return;
    }
    this.loadFailed = failed;
    this.loading = false;
  }

  private managedWorkspaces(): WorkspaceItem[] {
    const hostId: string = this.focus.activeHostId;
    const result: WorkspaceItem[] = [];
    for (let i = 0; i < this.workspaces.length; i++) {
      const ws: WorkspaceItem = this.workspaces[i];
      if (hostId.length === 0) {
        if (ws.hostId.length === 0) {
          result.push(ws);
        }
      } else if (ws.hostId === hostId) {
        result.push(ws);
      }
    }
    return result;
  }

  private sshWorkspaces(): WorkspaceItem[] {
    const result: WorkspaceItem[] = [];
    for (let i = 0; i < this.workspaces.length; i++) {
      if (this.workspaces[i].hostId.length > 0) {
        result.push(this.workspaces[i]);
      }
    }
    return result;
  }

  private readySshCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.sshHosts.length; i++) {
      if (isSshStatusHealthy(this.sshHosts[i].status)) {
        count = count + 1;
      }
    }
    return count;
  }

  private tunnelEnabled(): boolean {
    return this.tunnelStatus !== undefined && this.tunnelStatus.enabled;
  }

  private tunnelStateText(): string {
    if (this.tunnelStatus === undefined) {
      return '状态未知';
    }
    if (this.tunnelStatus.state === 'on') {
      return '公网远程已开启';
    }
    if (this.tunnelStatus.state === 'starting') {
      return '正在建立隧道';
    }
    if (this.tunnelStatus.state === 'stopping') {
      return '正在关闭隧道';
    }
    return '公网远程已关闭';
  }

  private activeDeviceTone(): DeviceTone {
    if (this.focus.activeDataSourceMode === 'live_local') {
      if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
        return 'sleeping';
      }
      return this.focus.connectionHealth === ConnectionHealthState.ONLINE ? 'online' : 'offline';
    }
    // Missing device is checked before health so a removed/unpaired computer never borrows the
    // sleeping amber or an online green; this matches the ordering in activeDeviceSubtitle().
    const device: RcDevice | undefined = this.activeDevice();
    if (device === undefined) {
      return 'offline';
    }
    if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
      return 'sleeping';
    }
    return resolveDeviceTone(device);
  }

  private activeDeviceToneColor(): string {
    const tone: DeviceTone = this.activeDeviceTone();
    if (tone === 'online') {
      return this.palette().successGreen;
    }
    if (tone === 'sleeping') {
      return this.palette().warningAmber;
    }
    if (tone === 'deactivated') {
      return this.palette().textTertiary;
    }
    return this.palette().dangerRed;
  }

  private activeDeviceDisplayName(): string {
    if (this.focus.activeDataSourceMode === 'live_local') {
      const name: string = this.focus.activeDeviceName.trim();
      if (name.length > 0 && name !== 'local-direct-host') {
        return name;
      }
      return '本机直连主机';
    }
    return this.focus.activeDeviceName;
  }

  private activeDeviceSubtitle(): string {
    if (this.focus.activeDataSourceMode === 'live_local') {
      const tone: DeviceTone = this.activeDeviceTone();
      return tone === 'online' ? '本机直连已连接' : `本机直连 · ${describeDeviceTone(tone)}`;
    }
    const device: RcDevice | undefined = this.activeDevice();
    if (device === undefined) {
      return this.loading
        ? '正在拉取设备信息…'
        : '未在设备列表中找到该电脑，可能已下线或移除，可刷新或重新配对';
    }
    if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
      return 'HTTP 504 · 电脑休眠或合盖，显示最近一次缓存';
    }
    return describeDeviceTone(resolveDeviceTone(device));
  }

  private activeDevicePlatform(): string {
    const device: RcDevice | undefined = this.activeDevice();
    return device !== undefined ? describePlatform(device.platform) : '';
  }

  private activeDeviceField(field: 'clientVersion' | 'localBaseUrl'): string {
    if (field === 'localBaseUrl' && this.focus.activeDataSourceMode === 'live_local') {
      return this.focus.activeLocalOrigin;
    }
    const device: RcDevice | undefined = this.activeDevice();
    if (device === undefined) {
      return '';
    }
    if (field === 'clientVersion') {
      return device.clientVersion;
    }
    return device.localBaseUrl;
  }

  private activeDeviceLastAccess(): string {
    const device: RcDevice | undefined = this.activeDevice();
    if (device === undefined || device.lastRemoteAccessAt.length === 0) {
      return '';
    }
    return formatRelativeTime(device.lastRemoteAccessAt);
  }

  private async toggleTunnel(enabled: boolean): Promise<void> {
    if (this.tunnelBusy) {
      return;
    }
    if (enabled === this.tunnelEnabled()) {
      return;
    }
    this.tunnelBusy = true;
    const previous: RemoteControlTunnelStatus | undefined = this.tunnelStatus;
    try {
      const next: RemoteControlTunnelStatus = await this.dataSource().setRemoteControlEnabled(enabled);
      if (next.enabled === enabled) {
        this.tunnelStatus = next;
        this.noticeText = enabled ? '已开启公网远程控制' : '已关闭公网远程控制';
      } else {
        this.tunnelStatus = previous;
        this.tunnelRevision = this.tunnelRevision + 1;
        this.noticeText = '隧道状态未按预期变更，已回滚显示';
      }
    } catch (_err) {
      this.tunnelStatus = previous;
      this.tunnelRevision = this.tunnelRevision + 1;
      this.noticeText = '隧道切换失败，请确认电脑在线';
    } finally {
      this.tunnelBusy = false;
    }
  }

  private async toggleTrust(workspace: WorkspaceItem, trusted: boolean): Promise<void> {
    if (this.trustBusyWorkspaceId.length > 0) {
      return;
    }
    if (trusted === workspace.trusted) {
      return;
    }
    this.trustBusyWorkspaceId = workspace.id;
    const previous: boolean = workspace.trusted;
    workspace.trusted = trusted;
    try {
      const ok: boolean = await this.dataSource()
        .setWorkspaceTrust(workspace.id, trusted, workspace.hostId);
      if (ok) {
        workspace.trusted = trusted;
        this.noticeText = trusted ? `已信任「${workspace.name}」` : `已撤销「${workspace.name}」信任`;
      } else {
        workspace.trusted = previous;
        this.noticeText = '信任状态未更新，已回滚';
      }
    } catch (_err) {
      workspace.trusted = previous;
      this.noticeText = '信任状态更新失败，已回滚';
    } finally {
      this.trustBusyWorkspaceId = '';
    }
  }

  private async registerWorkspace(): Promise<void> {
    const root: string = this.normalizeWorkspacePath(this.registerPath);
    if (root.length === 0 || this.registering) {
      return;
    }
    this.registering = true;
    try {
      const created: WorkspaceItem = await this.dataSource().registerWorkspace({
        root: root,
        name: this.workspaceLeafName(root)
      }, this.focus.activeHostId);
      this.noticeText = `已注册工作区「${created.name}」`;
      this.registerPath = '';
      this.focus.bumpSessionMutation();
      await this.reloadAll();
    } catch (_err) {
      this.noticeText = '注册失败：请确认远端路径存在且有访问权限';
    } finally {
      this.registering = false;
    }
  }

  private normalizeWorkspacePath(raw: string): string {
    let value: string = raw.trim();
    while (value.length > 1 && value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  private workspaceLeafName(root: string): string {
    const trimmed: string = this.normalizeWorkspacePath(root);
    const segments: string[] = trimmed.split('/');
    for (let i = segments.length - 1; i >= 0; i--) {
      if (segments[i].length > 0) {
        return segments[i];
      }
    }
    return trimmed;
  }

  private async returnToLocalRoute(): Promise<void> {
    try {
      await this.dataSource().selectTarget(this.focus.activeDeviceId, '');
      this.noticeText = '已切回本机连接';
    } catch (err) {
      if (isTargetSelectionSuperseded(err as Error)) {
        return;
      }
      this.noticeText = '切回本机连接失败，请稍后重试';
    }
    await this.reloadAll();
  }

  private async reconnectHost(hostId: string): Promise<void> {
    try {
      await this.dataSource().connectSshHost(hostId);
      await this.reloadAll();
    } catch (_err) {
      this.noticeText = 'SSH 连接失败';
    }
  }

  @Builder
  private renderIdentity(): void {
    Column({ space: KimiSpacing.SM }) {
      Row({ space: KimiSpacing.XS }) {
        DevicesStatusDot({
          color: this.activeDeviceToneColor(),
          diameter: 9,
          halo: this.activeDeviceTone() === 'online'
        })
        Column({ space: 2 }) {
          Text(this.activeDeviceDisplayName())
            .fontSize(scaleFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(23, this.prefs.appFontScale))
            .fontWeight(600)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.activeDeviceSubtitle())
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      Column({ space: KimiSpacing.XS }) {
        DeviceMetaRow({
          label: '设备标识',
          value: this.focus.activeDeviceId,
          mono: true,
          labelColor: this.palette().textTertiary,
          valueColor: this.palette().textPrimary,
          fontScale: this.prefs.appFontScale
        })
        DeviceMetaRow({
          label: '客户端版本',
          value: this.activeDeviceField('clientVersion'),
          labelColor: this.palette().textTertiary,
          valueColor: this.palette().textPrimary,
          fontScale: this.prefs.appFontScale
        })
        DeviceMetaRow({
          label: '平台',
          value: this.activeDevicePlatform(),
          labelColor: this.palette().textTertiary,
          valueColor: this.palette().textPrimary,
          fontScale: this.prefs.appFontScale
        })
        DeviceMetaRow({
          label: '本地基址',
          value: this.activeDeviceField('localBaseUrl'),
          mono: true,
          labelColor: this.palette().textTertiary,
          valueColor: this.palette().textPrimary,
          fontScale: this.prefs.appFontScale
        })
        DeviceMetaRow({
          label: '最近远程访问',
          value: this.activeDeviceLastAccess(),
          labelColor: this.palette().textTertiary,
          valueColor: this.palette().textPrimary,
          fontScale: this.prefs.appFontScale
        })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderRouteRow(): void {
    Row({ space: KimiSpacing.XS }) {
      Column({ space: 2 }) {
        Text('当前路由层')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
        Text(this.focus.activeHostId.length > 0
          ? `SSH 代理 · ${this.focus.activeHostName}`
          : '本机连接')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button(this.focus.activeHostId.length > 0 ? '切回本机' : '已是本机')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.focus.activeHostId.length > 0
          ? this.palette().textPrimary
          : this.palette().textTertiary)
        .constraintSize({ minHeight: 32 })
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .borderRadius(KimiRadius.PILL)
        .backgroundColor(this.palette().surfaceSubtle)
        .onClick(() => {
          if (this.focus.activeHostId.length > 0) {
            void this.returnToLocalRoute();
          }
        })
    }
    .width('100%')
    .padding({ top: KimiSpacing.XS, bottom: KimiSpacing.XS })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderTunnelSection(): void {
    Column({ space: KimiSpacing.XS }) {
      DevicesSectionLabel({
        label: '公网远程隧道',
        trailingLabel: this.tunnelStateText(),
        color: this.palette().textTertiary,
        trailingColor: this.tunnelEnabled()
          ? this.palette().successGreen
          : this.palette().textTertiary,
        fontScale: this.prefs.appFontScale
      })

      Row({ space: KimiSpacing.XS }) {
        Column({ space: 2 }) {
          Text(this.tunnelEnabled() ? '允许通过公网中转访问该电脑' : '仅本机局域网可见')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .fontColor(this.palette().textPrimary)
            .width('100%')
          if (this.tunnelStatus !== undefined && this.tunnelStatus.url !== undefined &&
            this.tunnelStatus.url.length > 0) {
            Text(this.tunnelStatus.url)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Column() {
          if (this.tunnelRevision % 2 === 0) {
            Toggle({ type: ToggleType.Switch, isOn: this.tunnelEnabled() })
              .selectedColor(this.palette().successGreen)
              .enabled(!this.tunnelBusy)
              .onChange((isOn: boolean) => {
                void this.toggleTunnel(isOn);
              })
          } else {
            Toggle({ type: ToggleType.Switch, isOn: this.tunnelEnabled() })
              .selectedColor(this.palette().successGreen)
              .enabled(!this.tunnelBusy)
              .onChange((isOn: boolean) => {
                void this.toggleTunnel(isOn);
              })
          }
        }
      }
      .width('100%')

      if (this.tunnelStatus !== undefined && this.tunnelStatus.error !== undefined &&
        this.tunnelStatus.error.length > 0) {
        Text(this.tunnelStatus.error)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().warningAmber)
          .width('100%')
      }
    }
    .width('100%')
    .padding(KimiSpacing.SM)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderWorkspaceRow(entry: RepeatItem<WorkspaceItem>): void {
    Column({ space: 6 }) {
      Row({ space: KimiSpacing.XS }) {
        Column({ space: 2 }) {
          Text(entry.item.name.length > 0 ? entry.item.name : entry.item.root)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(entry.item.root)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: entry.item.trusted })
          .selectedColor(this.palette().successGreen)
          .enabled(this.trustBusyWorkspaceId.length === 0)
          .onChange((isOn: boolean) => {
            void this.toggleTrust(entry.item, isOn);
          })
      }
      .width('100%')

      Row({ space: KimiSpacing.XXS }) {
        DevicesBadge({
          label: entry.item.kind === 'managed' ? '受管' : '隐式',
          textColor: this.palette().textTertiary,
          fillColor: this.palette().surfaceSubtle,
          micro: true,
          fontScale: this.prefs.appFontScale
        })
        DevicesBadge({
          label: `${entry.item.sessionCount} 个会话`,
          textColor: this.palette().textTertiary,
          fillColor: this.palette().surfaceSubtle,
          micro: true,
          fontScale: this.prefs.appFontScale
        })
        if (entry.item.hostId.length > 0) {
          DevicesBadge({
            label: 'SSH',
            textColor: this.palette().accentBlue,
            fillColor: this.palette().accentBlueSoft,
            micro: true,
            fontScale: this.prefs.appFontScale
          })
        }
        Blank()
        Text(`最近打开 ${formatRelativeTime(entry.item.lastOpenedAt)}`)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ top: KimiSpacing.XS, bottom: KimiSpacing.XS })
  }

  @Builder
  private renderWorkspaceSection(): void {
    Column({ space: KimiSpacing.XS }) {
      DevicesSectionLabel({
        label: '受管工作区',
        trailingLabel: this.focus.activeHostId.length > 0 ? 'SSH 主机视图' : '本机视图',
        color: this.palette().textTertiary,
        fontScale: this.prefs.appFontScale
      })

      if (this.managedWorkspaces().length === 0) {
        Text('当前视图下暂无受管工作区。可在下方输入远端绝对路径注册。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
          .padding(KimiSpacing.SM)
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().surfaceSubtle)
      } else {
        Column() {
          Repeat(this.managedWorkspaces())
            .each((item: RepeatItem<WorkspaceItem>) => {
              if (item.index > 0) {
                Divider().color(this.palette().borderHairline)
              }
              this.renderWorkspaceRow(item)
            })
            .key((ws: WorkspaceItem) => ws.id)
        }
        .width('100%')
        .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM })
        .borderRadius(KimiRadius.SM)
        .backgroundColor(this.palette().surfaceSubtle)
      }

      Row({ space: KimiSpacing.XXS }) {
        TextInput({ text: this.registerPath, placeholder: '远端绝对路径，例如 /srv/kimi/workspace' })
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .placeholderFont({ size: scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale) })
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.SM)
          .constraintSize({ minHeight: 40 })
          .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM })
          .layoutWeight(1)
          .onChange((value: string) => {
            this.registerPath = value;
          })
        Button(this.registering ? '注册中…' : '注册')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primaryOnBrand)
          .constraintSize({ minHeight: 40 })
          .padding({ left: 14, right: 14, top: 9, bottom: 9 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().primaryBrand)
          .opacity(this.registerPath.trim().length > 0 && !this.registering ? 1 : 0.45)
          .onClick(() => {
            void this.registerWorkspace();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.sshWorkspaces().length > 0) {
        Row({ space: KimiSpacing.XXS }) {
          DevicesBadge({
            label: 'SSH 工作区',
            textColor: this.palette().accentBlue,
            fillColor: this.palette().accentBlueSoft,
            micro: true,
            fontScale: this.prefs.appFontScale
          })
          Text(`${this.sshWorkspaces().length} 个远端工作区已加入会话索引`)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderSshSection(): void {
    Column({ space: KimiSpacing.XS }) {
      DevicesSectionLabel({
        label: 'SSH 主机状态',
        trailingLabel: `${this.readySshCount()}/${this.sshHosts.length} 就绪`,
        color: this.palette().textTertiary,
        trailingColor: this.readySshCount() === this.sshHosts.length && this.sshHosts.length > 0
          ? this.palette().successGreen
          : this.palette().warningAmber,
        fontScale: this.prefs.appFontScale
      })

      if (this.sshHosts.length === 0) {
        Text('尚未配置 SSH 代理主机。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
          .padding(KimiSpacing.SM)
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().surfaceSubtle)
      } else {
        Column() {
          Repeat(this.sshHosts)
            .each((item: RepeatItem<SshHostItem>) => {
              if (item.index > 0) {
                Divider().color(this.palette().borderHairline)
              }
              Row({ space: KimiSpacing.XS }) {
                DevicesStatusDot({
                  color: isSshStatusHealthy(item.item.status)
                    ? this.palette().successGreen
                    : this.palette().warningAmber,
                  diameter: 7
                })
                Column({ space: 1 }) {
                  Text(item.item.name.length > 0 ? item.item.name : item.item.host)
                    .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                    .fontColor(this.palette().textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(`${item.item.host} · ${describeSshStatus(item.item.status)}`)
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
                    .fontColor(this.palette().textTertiary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Button('重连')
                  .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                  .fontColor(this.palette().textSecondary)
                  .constraintSize({ minHeight: 32 })
                  .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                  .borderRadius(KimiRadius.PILL)
                  .backgroundColor(this.palette().surfaceCard)
                  .onClick(() => {
                    void this.reconnectHost(item.item.id);
                  })
              }
              .width('100%')
              .padding({ top: KimiSpacing.XS, bottom: KimiSpacing.XS })
              .alignItems(VerticalAlign.Center)
            })
            .key((host: SshHostItem) => host.id)
        }
        .width('100%')
        .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM })
        .borderRadius(KimiRadius.SM)
        .backgroundColor(this.palette().surfaceSubtle)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderNotice(): void {
    if (this.noticeText.length > 0) {
      Row({ space: KimiSpacing.XXS }) {
        Text(this.noticeText)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(2)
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
      .backgroundColor(this.palette().surfaceSubtle)
      .alignItems(VerticalAlign.Center)
      .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
    }
  }

  private readonly useHdsNavDestination: boolean = MaterialGate.isHdsNavigationSupported();

  @Builder
  private renderBody(): void {
    Scroll() {
      Column() {
        this.renderIdentity()

        Row()
          .width('100%')
          .height(1)
          .backgroundColor(this.palette().borderHairline)
          .margin({ top: KimiSpacing.SM, bottom: KimiSpacing.XXS })

        this.renderRouteRow()

        Column({ space: KimiSpacing.LG }) {
          this.renderTunnelSection()

          this.renderWorkspaceSection()

          this.renderSshSection()

          Row({ space: KimiSpacing.XS }) {
            DevicesBadge({
              label: this.loading ? '同步中…' : '已同步',
              textColor: this.loading ? this.palette().accentBlue : this.palette().successGreen,
              fillColor: this.loading ? this.palette().accentBlueSoft : this.palette().successGreenSoft,
              fontScale: this.prefs.appFontScale
            })
            Text(`共 ${this.devices.length} 台设备 · ${this.readySshCount()}/${this.sshHosts.length} 个 SSH 主机就绪`)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')

          if (this.loadFailed) {
            Text('部分信息不可用：电脑可能处于休眠状态（HTTP 504），唤醒后重新进入即可刷新。')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
              .fontColor(this.palette().warningAmber)
              .width('100%')
              .padding(KimiSpacing.SM)
              .borderRadius(KimiRadius.XS)
              .backgroundColor(this.palette().warningAmberSoft)
              .onClick(() => {
                void this.reloadAll();
              })
          }

          this.renderNotice()
        }
        .width('100%')
        .padding({ top: KimiSpacing.XXS })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({
        left: KimiSpacing.MD,
        right: KimiSpacing.MD,
        top: KimiSpacing.SM,
        bottom: KimiSpacing.MD + this.bp.bottomSafeAreaVp
      })
      .alignItems(HorizontalAlign.Start)
    }
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
    .backgroundColor(this.palette().canvasBg)
    .width('100%')
    .height('100%')
  }

  build() {
    if (this.useHdsNavDestination) {
      HdsNavDestination() {
        this.renderBody()
      }
      .titleBar(MaterialGate.buildHdsSubpageTitleBarOptions('设备详情', this.palette(), this.focus.materialTier))
      .backgroundColor(this.palette().canvasBg)
      .width('100%')
      .height('100%')
    } else {
      NavDestination() {
        this.renderBody()
      }
      .title('设备详情')
      .backgroundColor(this.palette().canvasBg)
      .padding({ top: this.bp.topSafeAreaVp })
      .width('100%')
      .height('100%')
    }
  }
}
