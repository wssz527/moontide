import {
  getKimiPalette,
  KimiColorPalette,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceProvider,
  getWorkspaceFocusStore,
  IRemoteDataSource,
  LiveRemoteDataSource,
  McpServerEntry,
  RemoteSourceSnapshot,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  cloneMcpConfigWithEnabled,
  mcpEnabled,
  mcpEndpointLabel
} from '../models/SettingsUiTypes';
import {
  buildSettingsScopeKey,
  CachedSettingsScopeSnapshot,
  getCachedSettingsScope,
  updateCachedSettingsScope
} from '../models/SettingsSubpageSessionCache';
import {
  SETTINGS_ROW_MIN_HEIGHT,
  SettingsRowDivider,
  settingsRowPressFeedback
} from './common/SettingsNativeRows';
import { SettingsStateNotice } from './common/SettingsLoadStates';
import { SettingsPageState } from './common/SettingsSubpageLifecycle';
import { SettingsNoticeBanner } from './common/SettingsNoticeBanner';
import { SettingsAsyncSection } from './common/SettingsAsyncSection';

@ObservedV2
class McpSwitchRow {
  readonly name: string;
  entry: McpServerEntry;
  @Trace endpoint: string = '';
  @Trace enabled: boolean = true;
  @Trace mutable: boolean = false;

  constructor(entry: McpServerEntry) {
    this.name = entry.name;
    this.entry = entry;
    this.apply(entry);
  }

  apply(entry: McpServerEntry): void {
    this.entry = entry;
    this.endpoint = mcpEndpointLabel(entry.config);
    this.enabled = mcpEnabled(entry.config);
    this.mutable = entry.mutable;
  }
}

@ComponentV2
export struct SettingsMcpFoldCard {
  @Param isModalMode: boolean = false;
  @Param expandSignal: number = 0;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private expanded: boolean = false;
  @Local private rows: McpSwitchRow[] = [];
  @Local private disconnected: boolean = false;
  @Local private page: SettingsPageState = new SettingsPageState((silent: boolean): void => {
    void this.loadServers(silent);
  });

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  @Computed
  get summaryText(): string {
    if (this.disconnected) {
      return '未连接';
    }
    if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
      return '电脑休眠';
    }
    if (this.page.loadState === 'loading') {
      return '同步中…';
    }
    if (this.page.loadState === 'failed') {
      return '加载失败';
    }
    if (this.rows.length === 0) {
      return '未配置';
    }
    let enabledCount: number = 0;
    for (let i: number = 0; i < this.rows.length; i++) {
      if (this.rows[i].enabled) {
        enabledCount += 1;
      }
    }
    return `${enabledCount}/${this.rows.length} 已开`;
  }

  aboutToAppear(): void {
    this.page.appear((source: RemoteSourceSnapshot): boolean => this.hydrateFromCache(source));
  }

  aboutToDisappear(): void {
    this.page.disappear();
  }

  @Monitor('expandSignal')
  onExpandSignalChanged(): void {
    if (this.expandSignal > 0 && !this.expanded) {
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, (): void => {
        this.expanded = true;
      });
    }
  }

  @Monitor('focus.activeDeviceId', 'focus.activeHostId', 'focus.activeRelayRegion', 'focus.activeDataSourceMode',
    'focus.remoteAccessState', 'focus.connectionHealth', 'focus.lastScenarioEventSeq', 'focus.lastConfigMutationSeq')
  onContextChanged(): void {
    this.page.handleContextChanged(
      (source: RemoteSourceSnapshot): boolean => this.hydrateFromCache(source),
      undefined,
      (): void => {
        this.rows = [];
        this.page.loadState = 'loading';
      }
    );
  }

  private hydrateFromCache(source: RemoteSourceSnapshot): boolean {
    const cached: CachedSettingsScopeSnapshot | undefined = getCachedSettingsScope(buildSettingsScopeKey(source));
    if (cached === undefined || cached.mcpServers === undefined) {
      return false;
    }
    this.applyServers(cached.mcpServers);
    this.page.loadState = this.rows.length > 0 ? 'ready' : 'empty';
    return true;
  }

  private applyServers(servers: McpServerEntry[]): void {
    const previous: McpSwitchRow[] = this.rows;
    const next: McpSwitchRow[] = [];
    for (let i: number = 0; i < servers.length; i++) {
      const entry: McpServerEntry = servers[i];
      const existing: McpSwitchRow | undefined = previous.find(
        (item: McpSwitchRow): boolean => item.name === entry.name
      );
      if (existing !== undefined) {
        existing.apply(entry);
        next.push(existing);
      } else {
        next.push(new McpSwitchRow(entry));
      }
    }
    this.rows = next;
  }

  private async loadServers(silent: boolean): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (!this.page.isCurrent(source) || this.page.isBusy) {
      return;
    }
    const ds: IRemoteDataSource = source.source;
    const mode: string = ds.getMode();
    const accessState: string = DataSourceProvider.getRemoteAccessState();
    this.disconnected = mode !== 'mock_demo' && mode !== 'live_local' && accessState !== 'target_selected';
    if (this.disconnected) {
      this.rows = [];
      this.page.loadState = 'empty';
      return;
    }
    const token: number = this.page.beginLoad(silent);
    try {
      const servers: McpServerEntry[] = await ds.listMcpServers('');
      if (!this.page.isTokenCurrent(source, token)) {
        return;
      }
      this.applyServers(servers);
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, undefined, undefined, undefined, servers);
      this.page.loadState = this.rows.length > 0 ? 'ready' : 'empty';
    } catch (_err) {
      if (this.page.isTokenCurrent(source, token) && this.rows.length === 0) {
        this.page.loadState = 'failed';
      }
    }
  }

  private async toggleServer(row: McpSwitchRow, enabled: boolean): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (!this.page.isCurrent(source) || this.page.isBusy || !row.mutable) {
      return;
    }
    const previous: boolean = row.enabled;
    this.page.beginLocalWrite();
    row.enabled = enabled;
    this.page.busyKey = row.name;
    this.page.clearNotice();
    try {
      const ds: IRemoteDataSource = source.source;
      const servers: McpServerEntry[] = ds instanceof LiveRemoteDataSource
        ? await ds.setMcpServerEnabled(row.name, enabled, '')
        : await ds.updateMcpServer(row.name, cloneMcpConfigWithEnabled(row.entry.config, enabled), '');
      if (!this.page.isCurrent(source)) {
        return;
      }
      this.applyServers(servers);
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, undefined, undefined, undefined, servers);
      this.focus.bumpConfigMutation();
      this.page.setNotice(`${row.name} 已${enabled ? '开启' : '关闭'}`);
    } catch (_err) {
      if (this.page.isCurrent(source)) {
        row.enabled = previous;
        this.page.setNotice(`${row.name} 切换失败，请重试`);
        this.page.scheduleReload();
      }
    } finally {
      if (this.page.isCurrent(source)) {
        this.page.busyKey = '';
      }
    }
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: KimiSpacing.SM }) {
        SymbolGlyph($r('sys.symbol.puzzle'))
          .fontSize(scaleChromeFontSize(18, this.prefs.appFontScale))
          .fontColor([this.palette.textSecondary])
          .flexShrink(0)

        Text('MCP 服务')
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 80 })
          .layoutWeight(1)

        Text(this.summaryText)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
          .fontColor(this.page.loadState === 'failed' ? this.palette.warningAmber : this.palette.textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '42%' })
          .flexShrink(1)

        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(16)
          .fontColor([this.palette.textTertiary])
          .rotate({ angle: this.expanded ? 180 : 0 })
          .animation({ curve: MotionCurves.springMicro() })
          .flexShrink(0)
      }
      .width('100%')
      .constraintSize({ minHeight: SETTINGS_ROW_MIN_HEIGHT })
      .padding({ left: 16, right: 14, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .attributeModifier(settingsRowPressFeedback(this.focus.isDarkTheme()))
      .hoverEffect(HoverEffect.None)
      .accessibilityText(`MCP 服务，${this.expanded ? '收起' : '展开'}`)
      .onClick(() => {
        this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, (): void => {
          this.expanded = !this.expanded;
        });
        if (this.expanded && this.page.loadState === 'failed') {
          void this.loadServers(false);
        }
      })

      if (this.expanded) {
        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

        if (this.disconnected) {
          SettingsStateNotice({
            state: 'empty',
            isDark: this.focus.isDarkTheme(),
            emptyTitle: '未连接受控电脑',
            emptyHint: '连接电脑后可在这里快速启停已配置的 MCP 服务。'
          })
        } else {
          SettingsAsyncSection({
            state: this.page.loadState,
            isDark: this.focus.isDarkTheme(),
            skeletonRows: 2,
            loadingHint: '正在读取 MCP 服务…',
            failedTitle: 'MCP 服务列表加载失败',
            failedHint: '受控电脑休眠或网络中断时无法读取；唤醒后可重试。',
            onRetry: (): void => {
              void this.loadServers(false);
            }
          }) {
            if (this.rows.length === 0) {
              Text('这台电脑还没有配置 MCP 服务，可在电脑端添加')
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                .fontColor(this.palette.textSecondary)
                .width('100%')
                .padding({ left: 16, right: 16, top: 12, bottom: 10 })
            } else {
              Column({ space: 0 }) {
                ForEach(this.rows, (row: McpSwitchRow, index: number) => {
                  Column({ space: 0 }) {
                    if (index > 0) {
                      SettingsRowDivider({ isDark: this.focus.isDarkTheme(), insetLeading: 32 })
                    }
                    Row({ space: KimiSpacing.SM }) {
                      Column({ space: 2 }) {
                        Text(row.name)
                          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
                          .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                        if (row.endpoint.length > 0) {
                          Text(row.endpoint)
                            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
                            .fontFamily('HarmonyOS Sans Mono')
                            .fontColor(this.palette.textTertiary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      Toggle({ type: ToggleType.Switch, isOn: row.enabled })
                        .selectedColor(this.palette.selectionIndicator)
                        .enabled(row.mutable && !this.page.isBusy)
                        .onChange((checked: boolean) => {
                          if (row.mutable && checked !== row.enabled && !this.page.isBusy) {
                            void this.toggleServer(row, checked);
                          }
                        })
                    }
                    .width('100%')
                    .constraintSize({ minHeight: SETTINGS_ROW_MIN_HEIGHT })
                    .padding({ left: 32, right: 14, top: 8, bottom: 8 })
                    .alignItems(VerticalAlign.Center)
                    .opacity(row.mutable ? 1 : 0.65)
                  }
                  .width('100%')
                }, (row: McpSwitchRow) => row.name)
              }
              .width('100%')
            }
          }
        }

        SettingsNoticeBanner({
          noticeText: this.page.noticeText,
          isError: this.page.noticeError,
          isDark: this.focus.isDarkTheme(),
          embeddedInCard: true
        })

        Text('插件、Hooks 等扩展请在电脑端 Kimi Code 中管理')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette.textTertiary)
          .width('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: 12 })
      }
    }
    .width('100%')
  }
}
