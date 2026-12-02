import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleFontSize,
  scaleLineHeight,
  StatusPlaceholderCard
} from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceProvider,
  getWorkspaceFocusStore,
  IMockScenarioController,
  IRemoteDataSource,
  LocalSshConfigResponse,
  MockDebugScenario,
  RemoteApiError,
  RemoteControlTunnelStatus,
  RemoteErrorCode,
  RemoteSourceSnapshot,
  SaveSshHostRequest,
  SshConfigAlias,
  SshHostItem,
  SshHostTestResult,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { SettingsSubpageId } from '../../models/SettingsUiTypes';
import { setPendingSshHostDraft } from '../../models/SettingsSubpageSessionCache';
import {
  SettingsGroupedCard,
  SettingsKeyValueRow,
  SettingsNavItemRow,
  SettingsRowDivider,
  SettingsSwitchItemRow
} from '../common/SettingsNativeRows';
import { SettingsSkeletonRows, SettingsStateNotice } from '../common/SettingsLoadStates';
import {
  AsyncSlot,
  SettingsLoadState,
  SettingsReloadCoalescer,
  SETTINGS_RELOAD_MERGE_WINDOW_MS
} from '../../models/SettingsLoadSupport';
import {
  SshAliasRow,
  SshAliasRowItem,
  SshHostRow,
  SshHostRowItem
} from './DevicesSshRows';

@ComponentV2
export struct DevicesSshSubpage {
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;
  @Param onOpenRoute?: (routeName: string) => void = undefined;
  @Param onOpenSubpage?: (page: SettingsSubpageId) => void = undefined;
  @Param onRequestClose?: () => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Local private tunnelReady: boolean = false;
  @Local private tunnelEnabled: boolean = false;

  @Local private sshHosts: SshHostItem[] = [];
  @Local private hostRows: SshHostRow[] = [];
  @Local private hostState: SettingsLoadState = 'loading';
  @Local private sleeping: boolean = false;
  @Local private busyKey: string = '';
  @Local private noticeText: string = '';

  @Local private aliasImportOpen: boolean = false;
  @Local private localConfigPath: string = '';
  @Local private localAliases: SshConfigAlias[] = [];
  @Local private aliasRows: SshAliasRow[] = [];

  private loadToken: number = 0;
  private disposed: boolean = false;
  private reload: SettingsReloadCoalescer = new SettingsReloadCoalescer(
    SETTINGS_RELOAD_MERGE_WINDOW_MS,
    (): void => {
      void this.loadAll();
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
    void this.loadAll();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadToken += 1;
    this.reload.cancel();
  }

  @Monitor('focus.connectionHealth', 'focus.activeDeviceId', 'focus.activeHostId', 'focus.activeRelayRegion',
    'focus.lastScenarioEventSeq', 'focus.lastHostMutationSeq', 'focus.activeDataSourceMode', 'focus.activeLocalOrigin')
  onContextChanged(): void {
    this.sleeping = this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING;
    this.aliasImportOpen = false;
    this.loadToken += 1;
    this.reload.schedule();
  }

  private beginLocalWrite(): void {
    this.loadToken += 1;
    this.reload.cancel();
  }

  private async loadAll(): Promise<void> {
    this.loadToken += 1;
    const token: number = this.loadToken;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
    const ds: IRemoteDataSource = source.source;
    this.sleeping = this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING;
    const tunnelSlot: AsyncSlot<RemoteControlTunnelStatus> = new AsyncSlot<RemoteControlTunnelStatus>();
    const hostsSlot: AsyncSlot<SshHostItem[]> = new AsyncSlot<SshHostItem[]>();

    await Promise.allSettled([
      ds.getRemoteControlStatus()
        .then((value: RemoteControlTunnelStatus): void => {
          tunnelSlot.value = value;
        })
        .catch((): void => {
          tunnelSlot.failed = true;
        }),
      ds.listSshHosts()
        .then((value: SshHostItem[]): void => {
          hostsSlot.value = value;
        })
        .catch((): void => {
          hostsSlot.failed = true;
        })
    ]);
    if (this.disposed || token !== this.loadToken || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }

    if (tunnelSlot.value !== undefined) {
      this.tunnelReady = true;
      this.tunnelEnabled = tunnelSlot.value.enabled;
    } else if (tunnelSlot.failed) {
      this.tunnelReady = false;
    }

    if (hostsSlot.value !== undefined) {
      this.sshHosts = hostsSlot.value.slice();
      this.syncHostRows();
      this.hostState = this.sshHosts.length > 0 ? 'ready' : 'empty';
      if (this.aliasImportOpen) {
        this.syncAliasRows();
      }
    } else if (hostsSlot.failed && this.hostRows.length === 0) {
      this.hostState = 'failed';
    }
  }

  private syncHostRows(): void {
    const previous: SshHostRow[] = this.hostRows;
    const next: SshHostRow[] = [];
    this.sshHosts.forEach((host: SshHostItem): void => {
      const existing: SshHostRow | undefined = previous.find(
        (row: SshHostRow): boolean => row.key === host.id
      );
      if (existing !== undefined) {
        existing.apply(host);
        next.push(existing);
      } else {
        next.push(new SshHostRow(host));
      }
    });
    this.hostRows = next;
  }

  private syncAliasRows(): void {
    const previous: SshAliasRow[] = this.aliasRows;
    const next: SshAliasRow[] = [];
    this.localAliases.forEach((alias: SshConfigAlias): void => {
      const imported: boolean = this.aliasAlreadyImported(alias);
      const existing: SshAliasRow | undefined = previous.find(
        (row: SshAliasRow): boolean => row.key === alias.alias
      );
      if (existing !== undefined) {
        existing.apply(alias, imported);
        next.push(existing);
      } else {
        next.push(new SshAliasRow(alias, imported));
      }
    });
    this.aliasRows = next;
  }

  private async toggleTunnel(enabled: boolean): Promise<void> {
    if (this.busyKey.length > 0 || !this.tunnelReady || enabled === this.tunnelEnabled) {
      return;
    }
    this.beginLocalWrite();
    const previous: boolean = this.tunnelEnabled;
    this.tunnelEnabled = enabled;
    this.busyKey = 'tunnel';
    try {
      const status: RemoteControlTunnelStatus = await this.ds().setRemoteControlEnabled(enabled);
      if (!this.disposed) {
        this.tunnelEnabled = status.enabled;
        this.noticeText = status.enabled ? '远程控制通道已开启' : '远程控制通道已关闭';
      }
    } catch (_err) {
      if (!this.disposed) {
        this.tunnelEnabled = previous;
        this.noticeText = '远程控制通道状态修改失败';
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private async wakeUpHost(): Promise<void> {
    const controller: IMockScenarioController | undefined = this.ds().getMockScenarioController();
    if (controller !== undefined) {
      await controller.applyScenario(MockDebugScenario.NORMAL_STREAMING);
      this.focus.connectionHealth = ConnectionHealthState.ONLINE;
      this.focus.connectionHealthReason = '';
    } else {
      try {
        await this.ds().notifyAppForeground();
      } catch (_err) {
      }
    }
    this.sleeping = false;
    await this.loadAll();
  }

  private currentDeviceSummary(): string {
    const name: string = this.focus.activeDeviceName.length > 0
      ? this.focus.activeDeviceName
      : (this.focus.activeDataSourceMode === 'live_local' ? '本机直连服务' : '未选择电脑');
    const state: string = this.focus.connectionHealth === ConnectionHealthState.ONLINE ? '在线' : '待探活';
    return `${name} · ${state}`;
  }

  private openDeviceDetail(): void {
    if (this.onOpenRoute !== undefined) {
      this.onOpenRoute('feat_devices/detail');
    }
  }

  private openSubpage(page: SettingsSubpageId): void {
    if (this.onOpenSubpage !== undefined) {
      this.onOpenSubpage(page);
    }
  }

  private openSshHostEditor(host?: SshHostItem): void {
    const ids: string[] = this.sshHosts.map((item: SshHostItem): string => item.id);
    setPendingSshHostDraft(host, ids);
    this.openSubpage('ssh_host_editor');
  }

  private requestOf(host: SshHostItem): SaveSshHostRequest {
    const request: SaveSshHostRequest = {
      host: host.host,
      name: host.name,
      enabled: host.enabled
    };
    if (host.identityFile.length > 0) {
      request.identityFile = host.identityFile;
    }
    if (host.remoteBin.length > 0) {
      request.remoteBin = host.remoteBin;
    }
    return request;
  }

  private async testHost(row: SshHostRow): Promise<void> {
    if (this.busyKey.length > 0) {
      return;
    }
    const host: SshHostItem = row.host;
    this.busyKey = `test:${host.id}`;
    try {
      const result: SshHostTestResult = await this.ds().testSshHost(this.requestOf(host));
      if (this.disposed) {
        return;
      }
      host.status = result.connected ? 'ready' : 'disconnected';
      row.apply(host);
      this.noticeText = result.connected ? `${row.name} 连通正常` : `${row.name} 连接失败`;
    } catch (_err) {
      if (!this.disposed) {
        host.status = 'disconnected';
        row.apply(host);
        this.noticeText = `${row.name} 测试异常`;
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private async connectHost(row: SshHostRow): Promise<void> {
    if (this.busyKey.length > 0) {
      return;
    }
    const host: SshHostItem = row.host;
    this.busyKey = `connect:${host.id}`;
    try {
      const updated: SshHostItem = await this.ds().connectSshHost(host.id);
      if (this.disposed) {
        return;
      }
      host.status = updated.status;
      host.remoteVersion = updated.remoteVersion;
      row.apply(host);
      this.noticeText = `已连接 ${row.name}`;
    } catch (_err) {
      if (!this.disposed) {
        this.noticeText = `${row.name} 连接失败`;
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private async copyProvidersToHost(row: SshHostRow): Promise<void> {
    if (this.busyKey.length > 0) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
    const host: SshHostItem = row.host;
    this.busyKey = `sync_providers:${host.id}`;
    try {
      const copied: string[] = await source.source.copyProvidersToSshHost(host.id);
      if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      this.focus.bumpConfigMutation();
      if (copied.length > 0) {
        this.noticeText = `已向 ${row.name} 同步 ${copied.length} 个供应商：${copied.join('、')}`;
      } else {
        this.noticeText = `已向 ${row.name} 完成供应商同步，当前无可复制项`;
      }
    } catch (err) {
      if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      const detail: string = err instanceof RemoteApiError && err.message.length > 0
        ? err.message
        : (err instanceof Error && err.message.length > 0 ? err.message : '请确认 SSH 主机已连通');
      this.noticeText = `同步供应商到 ${row.name} 失败：${detail}`;
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private nextHostId(raw: string): string {
    let base: string = '';
    const source: string = raw.trim().toLowerCase();
    for (let i = 0; i < source.length; i++) {
      const code: number = source.charCodeAt(i);
      const valid: boolean = (code >= 97 && code <= 122) || (code >= 48 && code <= 57) || code === 45 || code === 95;
      base += valid ? source.charAt(i) : '-';
    }
    base = base.length > 0 ? base : 'host';
    let candidate: string = `ssh-${base}`;
    let suffix: number = 2;
    while (this.sshHosts.some((host: SshHostItem): boolean => host.id === candidate)) {
      candidate = `ssh-${base}-${suffix}`;
      suffix += 1;
    }
    return candidate;
  }

  private confirmDeleteHost(row: SshHostRow): void {
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
    this.getUIContext().showAlertDialog({
      title: '删除 SSH 主机',
      message: `确定要删除 ${row.name} 吗？`,
      autoCancel: true,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: this.palette().dangerRed,
        action: () => {
          void this.deleteHost(row, source);
        }
      }
    });
  }

  private async deleteHost(row: SshHostRow, source: RemoteSourceSnapshot): Promise<void> {
    if (this.disposed || this.busyKey.length > 0 || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }
    const host: SshHostItem = row.host;
    this.beginLocalWrite();
    this.busyKey = `delssh:${host.id}`;
    let deleted: boolean = false;
    try {
      deleted = await source.source.deleteSshHost(host.id);
      if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      if (!deleted) {
        this.noticeText = `删除 ${row.name} 失败`;
        return;
      }
      this.sshHosts = this.sshHosts.filter((item: SshHostItem): boolean => item.id !== host.id);
      this.syncHostRows();
      this.hostState = this.sshHosts.length > 0 ? 'ready' : 'empty';
      if (this.aliasImportOpen) {
        this.syncAliasRows();
      }
      this.focus.bumpHostMutation();
      if (this.focus.activeHostId === host.id) {
        await source.source.selectTarget(source.deviceId, '');
        if (this.disposed || this.focus.activeDeviceId !== source.deviceId || this.focus.activeHostId.length > 0) {
          return;
        }
        this.focus.bumpSessionMutation();
      }
      this.noticeText = `已删除 ${row.name}`;
    } catch (err) {
      if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source, false) ||
        (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.TARGET_SELECTION_SUPERSEDED)) {
        return;
      }
      if (deleted) {
        if (this.focus.activeHostId === host.id) {
          this.focus.selectSession('', '', '', '', host.id);
        }
        this.noticeText = `已删除 ${row.name}，切回本机连接失败，请从侧栏重新切换电脑`;
      } else {
        this.noticeText = `删除 ${row.name} 失败`;
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private async openAliasImport(): Promise<void> {
    if (this.busyKey.length > 0) {
      return;
    }
    if (this.aliasImportOpen) {
      this.aliasImportOpen = false;
      return;
    }
    this.busyKey = 'list_ssh_alias';
    try {
      const response: LocalSshConfigResponse = await this.ds().listLocalSshAliases();
      if (this.disposed) {
        return;
      }
      this.localConfigPath = response.configPath;
      this.localAliases = response.hosts.slice();
      this.syncAliasRows();
      this.aliasImportOpen = true;
    } catch (_err) {
      if (!this.disposed) {
        this.noticeText = '读取 ~/.ssh/config 失败';
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private aliasAlreadyImported(alias: SshConfigAlias): boolean {
    return this.sshHosts.some((host: SshHostItem): boolean => host.host === alias.alias);
  }

  private async importAlias(row: SshAliasRow): Promise<void> {
    if (this.busyKey.length > 0 || this.aliasAlreadyImported(row.alias)) {
      return;
    }
    this.beginLocalWrite();
    this.busyKey = `import_ssh:${row.key}`;
    try {
      const ok: boolean = await this.ds().saveSshHost(this.nextHostId(row.alias.alias), {
        host: row.alias.alias,
        name: row.alias.alias,
        enabled: true
      });
      if (this.disposed) {
        return;
      }
      if (ok) {
        this.noticeText = `已导入 ${row.alias.alias}`;
        this.focus.bumpHostMutation();
        await this.loadAll();
        this.syncAliasRows();
      }
    } catch (_err) {
      if (!this.disposed) {
        this.noticeText = `导入 ${row.alias.alias} 失败`;
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  @Builder
  private renderAliasImport(): void {
    Column({ space: KimiSpacing.XS }) {
      Text(this.localConfigPath.length > 0 ? this.localConfigPath : '~/.ssh/config')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
        .fontFamily('HarmonyOS Sans Mono')
        .fontColor(this.palette().textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      if (this.aliasRows.length === 0) {
        Text('没有可导入的 Host 条目')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      } else {
        ForEach(this.aliasRows, (row: SshAliasRow) => {
          SshAliasRowItem({
            row: row,
            isDark: this.focus.isDarkTheme(),
            busy: this.busyKey.length > 0,
            onImport: (target: SshAliasRow): void => {
              void this.importAlias(target);
            }
          })
        }, (row: SshAliasRow) => row.key)
      }
    }
    .width('100%')
    .padding(14)
  }

  build() {
    Column({ space: 0 }) {
      Scroll() {
        Column({ space: KimiSpacing.MD }) {
          if (this.sleeping) {
            StatusPlaceholderCard({
              tone: 'sleeping_504',
              title: '电脑已休眠',
              description: '唤醒后可刷新通道与 SSH 状态',
              actionLabel: '重新探活',
              isDark: this.focus.isDarkTheme(),
              fontScale: this.prefs.appFontScale,
              onAction: (): void => {
                void this.wakeUpHost();
              }
            })
          }

          if (this.noticeText.length > 0) {
            Text(this.noticeText)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(KimiRadiusScale.SMALL)
              .backgroundColor(this.palette().surfaceSubtle)
          }

          SettingsGroupedCard({
            groupTitle: '受控电脑',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            SettingsKeyValueRow({
              rowTitle: '当前电脑',
              rowValue: this.currentDeviceSummary(),
              isDark: this.focus.isDarkTheme(),
              valueMaxLines: 1
            })
            if (this.focus.activeDataSourceMode === 'live_local' && this.focus.activeLocalOrigin.length > 0) {
              SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
              SettingsKeyValueRow({
                rowTitle: '本机服务地址',
                rowValue: this.focus.activeLocalOrigin,
                isDark: this.focus.isDarkTheme(),
                monospace: true,
                valueMaxLines: 1
              })
            }
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsSwitchItemRow({
              rowTitle: '远程控制通道',
              isOn: this.tunnelEnabled,
              isDark: this.focus.isDarkTheme(),
              enabledState: this.tunnelReady && this.busyKey.length === 0,
              onToggle: (isOn: boolean): void => {
                void this.toggleTunnel(isOn);
              }
            })
            if (this.focus.activeDataSourceMode === 'live_local') {
              SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
              SettingsNavItemRow({
                rowTitle: '登录 Kimi 云端账号',
                rowValue: '应用内账号授权登录',
                titleTone: this.palette().accentLink,
                isDark: this.focus.isDarkTheme(),
                onTap: (): void => {
                  this.focus.openAuthLoginSheet();
                }
              })
            }
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsNavItemRow({
              rowTitle: '设备详情',
              isDark: this.focus.isDarkTheme(),
              onTap: (): void => {
                this.openDeviceDetail();
              }
            })
          }

          SettingsGroupedCard({
            groupTitle: 'SSH 主机',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            if (this.hostState === 'loading') {
              SettingsSkeletonRows({
                rowCount: 2,
                isDark: this.focus.isDarkTheme(),
                hint: '正在读取 SSH 主机…'
              })
            } else if (this.hostState === 'failed') {
              SettingsStateNotice({
                state: 'failed',
                isDark: this.focus.isDarkTheme(),
                failedTitle: 'SSH 主机列表加载失败',
                failedHint: '电脑休眠或网络中断时会这样；唤醒电脑后重试。',
                onRetry: (): void => {
                  void this.loadAll();
                }
              })
            } else {
              if (this.hostRows.length === 0) {
                SettingsStateNotice({
                  state: 'empty',
                  isDark: this.focus.isDarkTheme(),
                  emptyTitle: '还没有 SSH 主机',
                  emptyHint: '添加后可把会话透传到内网机器上执行。'
                })
              } else {
                ForEach(this.hostRows, (row: SshHostRow, index: number) => {
                  Column({ space: 0 }) {
                    if (index > 0) {
                      SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
                    }
                    SshHostRowItem({
                      row: row,
                      isDark: this.focus.isDarkTheme(),
                      busy: this.busyKey.length > 0,
                      syncingProviders: this.busyKey === `sync_providers:${row.key}`,
                      onConnect: (target: SshHostRow): void => {
                        void this.connectHost(target);
                      },
                      onTest: (target: SshHostRow): void => {
                        void this.testHost(target);
                      },
                      onCopyProviders: (target: SshHostRow): void => {
                        void this.copyProvidersToHost(target);
                      },
                      onEdit: (target: SshHostRow): void => {
                        this.openSshHostEditor(target.host);
                      },
                      onDelete: (target: SshHostRow): void => {
                        this.confirmDeleteHost(target);
                      }
                    })
                  }
                  .width('100%')
                }, (row: SshHostRow) => row.key)
              }

              if (this.hostRows.length > 0) {
                SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
              }

              SettingsNavItemRow({
                rowTitle: '添加 SSH 主机',
                titleTone: this.palette().accentLink,
                isDark: this.focus.isDarkTheme(),
                onTap: (): void => {
                  this.openSshHostEditor(undefined);
                }
              })

              SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

              SettingsNavItemRow({
                rowTitle: this.aliasImportOpen ? '收起 ~/.ssh/config' : '导入 ~/.ssh/config',
                isDark: this.focus.isDarkTheme(),
                showArrow: false,
                onTap: (): void => {
                  void this.openAliasImport();
                }
              })

              if (this.aliasImportOpen) {
                SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
                this.renderAliasImport()
              }
            }
          }

          SettingsGroupedCard({
            groupTitle: '会话维护',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            SettingsNavItemRow({
              rowTitle: '已归档会话',
              isDark: this.focus.isDarkTheme(),
              onTap: (): void => {
                this.openSubpage('archived_sessions');
              }
            })
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsNavItemRow({
              rowTitle: '批量归档',
              isDark: this.focus.isDarkTheme(),
              onTap: (): void => {
                this.openSubpage('cleanup_sessions');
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
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
  }
}
