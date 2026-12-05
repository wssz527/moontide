import {
  getKimiPalette,
  KimiColorPalette,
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
import { nextSshHostId, SettingsSubpageId } from '../../models/SettingsUiTypes';
import { setPendingSshHostDraft } from '../../models/SettingsSubpageSessionCache';
import {
  SettingsGroupedCard,
  SettingsKeyValueRow,
  SettingsNavItemRow,
  SettingsRowDivider,
  SettingsScrollPage,
  SettingsSwitchItemRow
} from '../common/SettingsNativeRows';
import { SettingsStateNotice } from '../common/SettingsLoadStates';
import { AsyncSlot } from '../../models/SettingsLoadSupport';
import { fillAsyncSlot, SettingsPageState } from '../common/SettingsSubpageLifecycle';
import { SettingsNoticeBanner } from '../common/SettingsNoticeBanner';
import { SettingsAsyncSection } from '../common/SettingsAsyncSection';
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
  @Local private waking: boolean = false;

  @Local private aliasImportOpen: boolean = false;
  @Local private localConfigPath: string = '';
  @Local private localAliases: SshConfigAlias[] = [];
  @Local private aliasRows: SshAliasRow[] = [];

  @Local private page: SettingsPageState = new SettingsPageState((_silent: boolean): void => {
    void this.loadAll();
  });

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  @Computed
  get sleeping(): boolean {
    return this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING && !this.waking;
  }

  @Computed
  get currentDeviceSummary(): string {
    const name: string = this.focus.activeDeviceName.length > 0
      ? this.focus.activeDeviceName
      : (this.focus.activeDataSourceMode === 'live_local' ? '本机直连服务' : '未选择电脑');
    const state: string = this.focus.connectionHealth === ConnectionHealthState.ONLINE ? '在线' : '待探活';
    return `${name} · ${state}`;
  }

  private ds(): IRemoteDataSource {
    return DataSourceProvider.getActiveDataSource();
  }

  aboutToAppear(): void {
    this.page.appear();
  }

  aboutToDisappear(): void {
    this.page.disappear();
  }

  @Monitor('focus.connectionHealth', 'focus.activeDeviceId', 'focus.activeHostId', 'focus.activeRelayRegion',
    'focus.lastScenarioEventSeq', 'focus.lastHostMutationSeq', 'focus.activeDataSourceMode', 'focus.activeLocalOrigin')
  onContextChanged(): void {
    this.waking = false;
    this.aliasImportOpen = false;
    this.page.scheduleReload();
  }

  private async loadAll(): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.refreshSource();
    const token: number = this.page.beginLoad(true, false);
    const ds: IRemoteDataSource = source.source;
    const tunnelSlot: AsyncSlot<RemoteControlTunnelStatus> = new AsyncSlot<RemoteControlTunnelStatus>();
    const hostsSlot: AsyncSlot<SshHostItem[]> = new AsyncSlot<SshHostItem[]>();

    await Promise.allSettled([
      fillAsyncSlot(ds.getRemoteControlStatus(), tunnelSlot),
      fillAsyncSlot(ds.listSshHosts(), hostsSlot)
    ]);
    if (!this.page.isTokenCurrent(source, token)) {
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
      this.page.loadState = this.sshHosts.length > 0 ? 'ready' : 'empty';
      if (this.aliasImportOpen) {
        this.syncAliasRows();
      }
    } else if (hostsSlot.failed && this.hostRows.length === 0) {
      this.page.loadState = 'failed';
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

  private async runHostAction(
    busyKey: string,
    work: () => Promise<void>,
    onError: (err: Error | RemoteApiError) => void,
    localWrite: boolean = false
  ): Promise<void> {
    if (this.page.isBusy) {
      return;
    }
    if (localWrite) {
      this.page.beginLocalWrite();
    }
    this.page.busyKey = busyKey;
    try {
      await work();
    } catch (err) {
      if (!this.page.isDisposed) {
        onError(err instanceof Error ? err : new Error(''));
      }
    } finally {
      if (!this.page.isDisposed) {
        this.page.busyKey = '';
      }
    }
  }

  private async toggleTunnel(enabled: boolean): Promise<void> {
    if (!this.tunnelReady || enabled === this.tunnelEnabled) {
      return;
    }
    const previous: boolean = this.tunnelEnabled;
    await this.runHostAction('tunnel', async (): Promise<void> => {
      this.tunnelEnabled = enabled;
      const status: RemoteControlTunnelStatus = await this.ds().setRemoteControlEnabled(enabled);
      if (!this.page.isDisposed) {
        this.tunnelEnabled = status.enabled;
        this.page.setNotice(status.enabled ? '远程控制通道已开启' : '远程控制通道已关闭');
      }
    }, (): void => {
      this.tunnelEnabled = previous;
      this.page.setNotice('远程控制通道状态修改失败');
    }, true);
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
    this.waking = true;
    await this.loadAll();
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
    const host: SshHostItem = row.host;
    await this.runHostAction(`test:${host.id}`, async (): Promise<void> => {
      const result: SshHostTestResult = await this.ds().testSshHost(this.requestOf(host));
      if (this.page.isDisposed) {
        return;
      }
      host.status = result.connected ? 'ready' : 'disconnected';
      row.apply(host);
      this.page.setNotice(result.connected ? `${row.name} 连通正常` : `${row.name} 连接失败`);
    }, (): void => {
      host.status = 'disconnected';
      row.apply(host);
      this.page.setNotice(`${row.name} 测试异常`);
    });
  }

  private async connectHost(row: SshHostRow): Promise<void> {
    const host: SshHostItem = row.host;
    await this.runHostAction(`connect:${host.id}`, async (): Promise<void> => {
      const updated: SshHostItem = await this.ds().connectSshHost(host.id);
      if (this.page.isDisposed) {
        return;
      }
      host.status = updated.status;
      host.remoteVersion = updated.remoteVersion;
      row.apply(host);
      this.page.setNotice(`已连接 ${row.name}`);
    }, (): void => {
      this.page.setNotice(`${row.name} 连接失败`);
    });
  }

  private async copyProvidersToHost(row: SshHostRow): Promise<void> {
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
    const host: SshHostItem = row.host;
    await this.runHostAction(`sync_providers:${host.id}`, async (): Promise<void> => {
      const copied: string[] = await source.source.copyProvidersToSshHost(host.id);
      if (this.page.isDisposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      this.focus.bumpConfigMutation();
      this.page.setNotice(copied.length > 0
        ? `已向 ${row.name} 同步 ${copied.length} 个供应商：${copied.join('、')}`
        : `已向 ${row.name} 完成供应商同步，当前无可复制项`);
    }, (err: Error | RemoteApiError): void => {
      if (!DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      const detail: string = err.message.length > 0 ? err.message : '请确认 SSH 主机已连通';
      this.page.setNotice(`同步供应商到 ${row.name} 失败：${detail}`);
    });
  }

  private confirmDeleteHost(row: SshHostRow): void {
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
    this.getUIContext().showAlertDialog({
      title: '删除 SSH 主机',
      message: `确定要删除 ${row.name} 吗？`,
      autoCancel: true,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: this.palette.dangerRed,
        action: () => {
          void this.deleteHost(row, source);
        }
      }
    });
  }

  private async deleteHost(row: SshHostRow, source: RemoteSourceSnapshot): Promise<void> {
    if (this.page.isDisposed || this.page.isBusy || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }
    const host: SshHostItem = row.host;
    let deleted: boolean = false;
    await this.runHostAction(`delssh:${host.id}`, async (): Promise<void> => {
      deleted = await source.source.deleteSshHost(host.id);
      if (this.page.isDisposed || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return;
      }
      if (!deleted) {
        this.page.setNotice(`删除 ${row.name} 失败`);
        return;
      }
      this.sshHosts = this.sshHosts.filter((item: SshHostItem): boolean => item.id !== host.id);
      this.syncHostRows();
      this.page.loadState = this.sshHosts.length > 0 ? 'ready' : 'empty';
      if (this.aliasImportOpen) {
        this.syncAliasRows();
      }
      this.focus.bumpHostMutation();
      if (this.focus.activeHostId === host.id) {
        await source.source.selectTarget(source.deviceId, '');
        if (this.page.isDisposed || this.focus.activeDeviceId !== source.deviceId || this.focus.activeHostId.length > 0) {
          return;
        }
        this.focus.bumpSessionMutation();
      }
      this.page.setNotice(`已删除 ${row.name}`);
    }, (err: Error | RemoteApiError): void => {
      if (!DataSourceProvider.isRemoteSourceCurrent(source, false) ||
        (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.TARGET_SELECTION_SUPERSEDED)) {
        return;
      }
      if (deleted) {
        if (this.focus.activeHostId === host.id) {
          this.focus.selectSession('', '', '', '', host.id);
        }
        this.page.setNotice(`已删除 ${row.name}，切回本机连接失败，请从侧栏重新切换电脑`);
      } else {
        this.page.setNotice(`删除 ${row.name} 失败`);
      }
    }, true);
  }

  private async openAliasImport(): Promise<void> {
    if (this.aliasImportOpen) {
      this.aliasImportOpen = false;
      return;
    }
    await this.runHostAction('list_ssh_alias', async (): Promise<void> => {
      const response: LocalSshConfigResponse = await this.ds().listLocalSshAliases();
      if (this.page.isDisposed) {
        return;
      }
      this.localConfigPath = response.configPath;
      this.localAliases = response.hosts.slice();
      this.syncAliasRows();
      this.aliasImportOpen = true;
    }, (): void => {
      this.page.setNotice('读取 ~/.ssh/config 失败');
    });
  }

  private aliasAlreadyImported(alias: SshConfigAlias): boolean {
    return this.sshHosts.some((host: SshHostItem): boolean => host.host === alias.alias);
  }

  private async importAlias(row: SshAliasRow): Promise<void> {
    if (this.aliasAlreadyImported(row.alias)) {
      return;
    }
    const existingIds: string[] = this.sshHosts.map((host: SshHostItem): string => host.id);
    await this.runHostAction(`import_ssh:${row.key}`, async (): Promise<void> => {
      const ok: boolean = await this.ds().saveSshHost(nextSshHostId(row.alias.alias, existingIds), {
        host: row.alias.alias,
        name: row.alias.alias,
        enabled: true
      });
      if (this.page.isDisposed || !ok) {
        return;
      }
      this.page.setNotice(`已导入 ${row.alias.alias}`);
      this.focus.bumpHostMutation();
      await this.loadAll();
      this.syncAliasRows();
    }, (): void => {
      this.page.setNotice(`导入 ${row.alias.alias} 失败`);
    }, true);
  }

  @Builder
  private renderAliasImport(): void {
    Column({ space: KimiSpacing.XS }) {
      Text(this.localConfigPath.length > 0 ? this.localConfigPath : '~/.ssh/config')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
        .fontFamily('HarmonyOS Sans Mono')
        .fontColor(this.palette.textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      if (this.aliasRows.length === 0) {
        Text('没有可导入的 Host 条目')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette.textTertiary)
          .width('100%')
      } else {
        ForEach(this.aliasRows, (row: SshAliasRow) => {
          SshAliasRowItem({
            row: row,
            isDark: this.focus.isDarkTheme(),
            busy: this.page.isBusy,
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
    SettingsScrollPage({ isDark: this.focus.isDarkTheme(), bottomReserveVp: this.bottomReserveVp }) {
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

          SettingsNoticeBanner({
            noticeText: this.page.noticeText,
            isError: this.page.noticeError,
            isDark: this.focus.isDarkTheme()
          })

          SettingsGroupedCard({
            groupTitle: '受控电脑',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            SettingsKeyValueRow({
              rowTitle: '当前电脑',
              rowValue: this.currentDeviceSummary,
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
              enabledState: this.tunnelReady && !this.page.isBusy,
              onToggle: (isOn: boolean): void => {
                void this.toggleTunnel(isOn);
              }
            })
            if (this.focus.activeDataSourceMode === 'live_local') {
              SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
              SettingsNavItemRow({
                rowTitle: '登录 Kimi 云端账号',
                rowValue: '应用内账号授权登录',
                titleTone: this.palette.accentLink,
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
            SettingsAsyncSection({
              state: this.page.loadState,
              isDark: this.focus.isDarkTheme(),
              skeletonRows: 2,
              loadingHint: '正在读取 SSH 主机…',
              failedTitle: 'SSH 主机列表加载失败',
              failedHint: '电脑休眠或网络中断时会这样；唤醒电脑后重试。',
              onRetry: (): void => {
                void this.loadAll();
              }
            }) {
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
                      busy: this.page.isBusy,
                      syncingProviders: this.page.busyKey === `sync_providers:${row.key}`,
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
                titleTone: this.palette.accentLink,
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
  }
}
