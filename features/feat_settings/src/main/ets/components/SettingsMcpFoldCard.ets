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
  SettingsLoadState,
  SettingsReloadCoalescer,
  SETTINGS_RELOAD_MERGE_WINDOW_MS
} from '../models/SettingsLoadSupport';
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
import { SettingsSkeletonRows, SettingsStateNotice } from './common/SettingsLoadStates';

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
  @Local private loadState: SettingsLoadState = 'loading';
  @Local private rows: McpSwitchRow[] = [];
  @Local private busyName: string = '';
  @Local private noticeText: string = '';
  @Local private disconnected: boolean = false;

  private loadToken: number = 0;
  private disposed: boolean = false;
  private pageSource: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
  private reload: SettingsReloadCoalescer = new SettingsReloadCoalescer(
    SETTINGS_RELOAD_MERGE_WINDOW_MS,
    (): void => {
      void this.loadServers(true);
    }
  );

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private isCurrent(source: RemoteSourceSnapshot): boolean {
    return !this.disposed && this.pageSource === source && DataSourceProvider.isRemoteSourceCurrent(source, false);
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.pageSource = DataSourceProvider.captureRemoteSource(undefined, '');
    const hydrated: boolean = this.hydrateFromCache(this.pageSource);
    void this.loadServers(hydrated);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadToken += 1;
    this.reload.cancel();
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
    if (!this.isCurrent(this.pageSource)) {
      this.pageSource = DataSourceProvider.captureRemoteSource(undefined, '');
      this.busyName = '';
      this.noticeText = '';
      if (!this.hydrateFromCache(this.pageSource)) {
        this.rows = [];
        this.loadState = 'loading';
      }
    }
    this.loadToken += 1;
    this.reload.schedule();
  }

  private hydrateFromCache(source: RemoteSourceSnapshot): boolean {
    const cached: CachedSettingsScopeSnapshot | undefined = getCachedSettingsScope(buildSettingsScopeKey(source));
    if (cached === undefined || cached.mcpServers === undefined) {
      return false;
    }
    this.applyServers(cached.mcpServers);
    this.loadState = this.rows.length > 0 ? 'ready' : 'empty';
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
    this.loadToken += 1;
    const token: number = this.loadToken;
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source) || this.busyName.length > 0) {
      return;
    }
    const ds: IRemoteDataSource = source.source;
    const mode: string = ds.getMode();
    const accessState: string = DataSourceProvider.getRemoteAccessState();
    this.disconnected = mode !== 'mock_demo' && mode !== 'live_local' && accessState !== 'target_selected';
    if (this.disconnected) {
      this.rows = [];
      this.loadState = 'empty';
      return;
    }
    if (!silent && this.loadState !== 'ready') {
      this.loadState = 'loading';
    }
    try {
      const servers: McpServerEntry[] = await ds.listMcpServers('');
      if (!this.isCurrent(source) || token !== this.loadToken) {
        return;
      }
      this.applyServers(servers);
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, undefined, undefined, undefined, servers);
      this.loadState = this.rows.length > 0 ? 'ready' : 'empty';
    } catch (_err) {
      if (this.isCurrent(source) && token === this.loadToken && this.rows.length === 0) {
        this.loadState = 'failed';
      }
    }
  }

  private async toggleServer(row: McpSwitchRow, enabled: boolean): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source) || this.busyName.length > 0 || !row.mutable) {
      return;
    }
    const previous: boolean = row.enabled;
    this.loadToken += 1;
    row.enabled = enabled;
    this.busyName = row.name;
    this.noticeText = '';
    try {
      const ds: IRemoteDataSource = source.source;
      const servers: McpServerEntry[] = ds instanceof LiveRemoteDataSource
        ? await ds.setMcpServerEnabled(row.name, enabled, '')
        : await ds.updateMcpServer(row.name, cloneMcpConfigWithEnabled(row.entry.config, enabled), '');
      if (!this.isCurrent(source)) {
        return;
      }
      this.applyServers(servers);
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, undefined, undefined, undefined, servers);
      this.focus.bumpConfigMutation();
      this.noticeText = `${row.name} 已${enabled ? '开启' : '关闭'}`;
    } catch (_err) {
      if (this.isCurrent(source)) {
        row.enabled = previous;
        this.noticeText = `${row.name} 切换失败，请重试`;
        this.reload.schedule();
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyName = '';
      }
    }
  }

  private summaryText(): string {
    if (this.disconnected) {
      return '未连接';
    }
    if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
      return '电脑休眠';
    }
    if (this.loadState === 'loading') {
      return '同步中…';
    }
    if (this.loadState === 'failed') {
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

  build() {
    Column({ space: 0 }) {
      Row({ space: KimiSpacing.SM }) {
        SymbolGlyph($r('sys.symbol.puzzle'))
          .fontSize(scaleChromeFontSize(18, this.prefs.appFontScale))
          .fontColor([this.palette().textSecondary])
          .flexShrink(0)

        Text('MCP 服务')
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 80 })
          .layoutWeight(1)

        Text(this.summaryText())
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
          .fontColor(this.loadState === 'failed' ? this.palette().warningAmber : this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '42%' })
          .flexShrink(1)

        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(16)
          .fontColor([this.palette().textTertiary])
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
        if (this.expanded && this.loadState === 'failed') {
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
        } else if (this.loadState === 'loading') {
          SettingsSkeletonRows({
            rowCount: 2,
            isDark: this.focus.isDarkTheme(),
            hint: '正在读取 MCP 服务…'
          })
        } else if (this.loadState === 'failed') {
          SettingsStateNotice({
            state: 'failed',
            isDark: this.focus.isDarkTheme(),
            failedTitle: 'MCP 服务列表加载失败',
            failedHint: '受控电脑休眠或网络中断时无法读取；唤醒后可重试。',
            onRetry: (): void => {
              void this.loadServers(false);
            }
          })
        } else if (this.rows.length === 0) {
          Text('这台电脑还没有配置 MCP 服务，可在电脑端添加')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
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
                      .fontColor(this.palette().textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    if (row.endpoint.length > 0) {
                      Text(row.endpoint)
                        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                        .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
                        .fontFamily('HarmonyOS Sans Mono')
                        .fontColor(this.palette().textTertiary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Toggle({ type: ToggleType.Switch, isOn: row.enabled })
                    .selectedColor(this.palette().selectionIndicator)
                    .enabled(row.mutable && this.busyName.length === 0)
                    .onChange((checked: boolean) => {
                      if (row.mutable && checked !== row.enabled && this.busyName.length === 0) {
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

        if (this.noticeText.length > 0) {
          Text(this.noticeText)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .width('100%')
            .padding({ left: 16, right: 16, top: 2, bottom: 8 })
        }

        Text('插件、Hooks 等扩展请在电脑端 Kimi Code 中管理')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: 12 })
      }
    }
    .width('100%')
  }
}
