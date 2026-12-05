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
  getWorkspaceFocusStore,
  GlobalConfigSnapshot,
  IRemoteDataSource,
  ModelAliasItem,
  PermissionMode,
  ProviderItem,
  RemoteSourceSnapshot,
  resolveThinkingSpec,
  ThinkingEffort,
  ThinkingSpec,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  parsePermissionMode,
  parseThinkingEffortChoice,
  PERMISSION_MODE_OPTIONS,
  permissionModeLabel,
  SegmentedOption,
  SettingsSubpageId,
  thinkingEffortLabel
} from '../../models/SettingsUiTypes';
import {
  buildThinkingConfigPatch,
  buildThinkingEffortOptions,
  doesRawThinkingConfirmTarget,
  extractSecondaryModelPool,
  resolveSecondaryDefaultModelId,
  resolveSecondaryModelDisplayName,
  resolveThinkingDisplayState,
  resolveThinkingWriteTarget,
  ThinkingDisplayState
} from '../../models/ModelSelectionHelpers';
import { AsyncSlot, SettingsLoadState } from '../../models/SettingsLoadSupport';
import {
  buildSettingsScopeKey,
  CachedSettingsScopeSnapshot,
  getCachedSettingsScope,
  updateCachedSettingsScope
} from '../../models/SettingsSubpageSessionCache';
import { SegmentedPills } from '../common/SettingsPrimitives';
import {
  SettingsGroupedCard,
  SettingsNavItemRow,
  SettingsRadioItemRow,
  SettingsRowDivider,
  SettingsScrollPage,
  SettingsSwitchItemRow
} from '../common/SettingsNativeRows';
import {
  fillAsyncSlot,
  runConfigMutation,
  SettingsPageState
} from '../common/SettingsSubpageLifecycle';
import { SettingsNoticeBanner } from '../common/SettingsNoticeBanner';
import { SettingsAsyncSection } from '../common/SettingsAsyncSection';
import { resolveModelDisplayName } from './DefaultsSubpageRows';

const DEFAULT_THINKING_SPEC: ThinkingSpec = {
  efforts: ['off'],
  defaultEffort: 'off',
  canDisable: false
};

@ComponentV2
export struct NewSessionDefaultsSubpage {
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;
  @Param onOpenSubpage?: (page: SettingsSubpageId) => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Local private models: ModelAliasItem[] = [];
  @Local private defaultModelId: string = '';
  @Local private defaultPermissionMode: PermissionMode = 'manual';
  @Local private pendingThinkingDisplay: ThinkingDisplayState | undefined = undefined;
  @Local private defaultPlanMode: boolean = false;
  @Local private autoSessionTitle: boolean = true;
  @Local private secondaryDefaultModel: string = '';
  @Local private secondaryPool: Record<string, string> = {};
  @Local private configSnapshot: GlobalConfigSnapshot | undefined = undefined;
  @Local private configReady: boolean = false;
  @Local private modelsFailed: boolean = false;
  @Local private configFailed: boolean = false;
  @Local private providersState: SettingsLoadState = 'loading';
  @Local private providersCount: number = 0;
  @Local private page: SettingsPageState = new SettingsPageState((silent: boolean): void => {
    void this.loadAll(silent);
  });

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  @Computed
  get thinkingSpec(): ThinkingSpec {
    const activeModel: ModelAliasItem | undefined = this.models.find(
      (item: ModelAliasItem): boolean => item.model === this.defaultModelId
    );
    return activeModel !== undefined ? resolveThinkingSpec(activeModel) : DEFAULT_THINKING_SPEC;
  }

  @Computed
  get thinkingOptions(): SegmentedOption[] {
    return buildThinkingEffortOptions(this.thinkingSpec);
  }

  @Computed
  get thinkingDisplay(): ThinkingDisplayState {
    if (this.pendingThinkingDisplay !== undefined) {
      return this.pendingThinkingDisplay;
    }
    return resolveThinkingDisplayState(this.configSnapshot, this.thinkingSpec);
  }

  @Computed
  get configSectionState(): SettingsLoadState {
    if (this.configFailed) {
      return 'failed';
    }
    return this.page.loadState === 'loading' ? 'loading' : 'ready';
  }

  @Computed
  get defaultModelSummary(): string {
    if (this.page.loadState === 'loading') {
      return '读取中…';
    }
    if (this.defaultModelId.length > 0) {
      return resolveModelDisplayName(this.models, this.defaultModelId);
    }
    if (this.modelsFailed || this.configFailed) {
      return '读取失败';
    }
    return '未设置';
  }

  @Computed
  get secondaryModelSummary(): string {
    if (this.page.loadState === 'loading') {
      return '读取中…';
    }
    if (this.configFailed) {
      return '读取失败';
    }
    if (Object.keys(this.secondaryPool).length === 0) {
      return '未配置池';
    }
    if (this.secondaryDefaultModel.length === 0) {
      return '未设置';
    }
    return resolveSecondaryModelDisplayName(this.models, this.secondaryPool, this.secondaryDefaultModel);
  }

  aboutToAppear(): void {
    this.page.appear((source: RemoteSourceSnapshot): boolean => this.hydrateFromCache(source));
  }

  aboutToDisappear(): void {
    this.page.disappear();
  }

  @Monitor('focus.activeDeviceId', 'focus.activeHostId', 'focus.activeRelayRegion', 'focus.lastScenarioEventSeq',
    'focus.lastConfigMutationSeq', 'focus.lastCatalogInvalidationSeq')
  onContextChanged(): void {
    this.page.handleContextChanged(
      (source: RemoteSourceSnapshot): boolean => this.hydrateFromCache(source),
      (): void => {
        this.modelsFailed = false;
        this.configFailed = false;
        this.pendingThinkingDisplay = undefined;
      },
      (): void => {
        this.page.loadState = 'loading';
        this.providersState = 'loading';
        this.providersCount = 0;
        this.models = [];
        this.defaultModelId = '';
        this.defaultPlanMode = false;
        this.autoSessionTitle = true;
        this.secondaryDefaultModel = '';
        this.secondaryPool = {};
        this.configSnapshot = undefined;
        this.configReady = false;
      }
    );
  }

  private hydrateFromCache(source: RemoteSourceSnapshot): boolean {
    const cached: CachedSettingsScopeSnapshot | undefined = getCachedSettingsScope(buildSettingsScopeKey(source));
    if (cached === undefined || (cached.models === undefined && cached.config === undefined)) {
      return false;
    }
    if (cached.models !== undefined) {
      this.models = cached.models.slice();
    }
    if (cached.config !== undefined) {
      this.applyConfigSnapshot(cached.config);
    }
    if (cached.providers !== undefined) {
      this.providersCount = cached.providers.length;
      this.providersState = cached.providers.length > 0 ? 'ready' : 'empty';
    }
    this.page.loadState = 'ready';
    return true;
  }

  private applyConfigSnapshot(snapshot: GlobalConfigSnapshot): void {
    this.configSnapshot = snapshot;
    this.configReady = true;
    this.pendingThinkingDisplay = undefined;
    this.defaultModelId = snapshot.defaultModel ?? (this.models.length > 0 ? this.models[0].model : '');
    this.defaultPermissionMode = snapshot.defaultPermissionMode ?? 'manual';
    this.defaultPlanMode = snapshot.defaultPlanMode;
    this.autoSessionTitle = snapshot.autoSessionTitle;
    this.secondaryPool = extractSecondaryModelPool(snapshot);
    this.secondaryDefaultModel = resolveSecondaryDefaultModelId(snapshot);
  }

  private async loadAll(silent: boolean): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (!this.page.isCurrent(source)) {
      return;
    }
    const token: number = this.page.beginLoad(silent);
    const ds: IRemoteDataSource = source.source;
    const modelsSlot: AsyncSlot<ModelAliasItem[]> = new AsyncSlot<ModelAliasItem[]>();
    const snapshotSlot: AsyncSlot<GlobalConfigSnapshot> = new AsyncSlot<GlobalConfigSnapshot>();
    const providersSlot: AsyncSlot<ProviderItem[]> = new AsyncSlot<ProviderItem[]>();

    await Promise.allSettled([
      fillAsyncSlot(ds.listModels(''), modelsSlot),
      fillAsyncSlot(ds.getConfig(''), snapshotSlot),
      fillAsyncSlot(ds.listProviders(''), providersSlot)
    ]);
    if (!this.page.isTokenCurrent(source, token)) {
      return;
    }

    const models: ModelAliasItem[] | undefined = modelsSlot.value;
    const snapshot: GlobalConfigSnapshot | undefined = snapshotSlot.value;
    const providers: ProviderItem[] | undefined = providersSlot.value;

    if (models !== undefined || snapshot !== undefined || providers !== undefined) {
      updateCachedSettingsScope(buildSettingsScopeKey(source), models, snapshot, providers);
    }

    this.modelsFailed = modelsSlot.failed && this.models.length === 0;
    this.configFailed = snapshotSlot.failed && !this.configReady;

    if (models !== undefined) {
      this.models = models.slice();
    }
    if (snapshot !== undefined) {
      this.applyConfigSnapshot(snapshot);
    } else if (this.configSnapshot !== undefined && models !== undefined) {
      this.applyConfigSnapshot(this.configSnapshot);
    }

    if (providers !== undefined) {
      this.providersCount = providers.length;
      this.providersState = providers.length > 0 ? 'ready' : 'empty';
    } else if (providersSlot.failed && this.providersState === 'loading') {
      this.providersState = 'failed';
    }

    this.page.loadState = (this.modelsFailed && this.configFailed) ? 'failed' : 'ready';
  }

  private openSubpage(page: SettingsSubpageId): void {
    if (this.onOpenSubpage !== undefined) {
      this.onOpenSubpage(page);
    }
  }

  private async changePermissionMode(raw: string): Promise<void> {
    const mode: PermissionMode = parsePermissionMode(raw);
    if (mode === this.defaultPermissionMode || !this.configReady) {
      return;
    }
    const previous: PermissionMode = this.defaultPermissionMode;
    await runConfigMutation(this.page, this.focus, {
      busyKey: 'permission',
      patch: { defaultPermissionMode: mode },
      applyOptimistic: (): void => {
        this.defaultPermissionMode = mode;
      },
      confirm: (updated: GlobalConfigSnapshot): boolean => updated.defaultPermissionMode === mode,
      applyConfirmed: (updated: GlobalConfigSnapshot): void => {
        this.configSnapshot = updated;
        this.defaultPermissionMode = updated.defaultPermissionMode ?? previous;
      },
      rollback: (): void => {
        this.defaultPermissionMode = previous;
      },
      successText: (): string => `默认权限已设为 ${permissionModeLabel(mode)}`,
      unconfirmedText: (): string => '电脑未确认默认权限变更',
      failureText: '默认权限保存失败'
    });
  }

  private async changeThinkingChoice(raw: string): Promise<void> {
    if (!this.configReady || !this.thinkingDisplay.isModelSupported) {
      return;
    }
    const picked: ThinkingEffort | undefined = parseThinkingEffortChoice(raw);
    const specSnapshot: ThinkingSpec = this.thinkingSpec;
    if (picked === undefined || specSnapshot.efforts.indexOf(picked) < 0) {
      return;
    }
    const target: ThinkingEffort = resolveThinkingWriteTarget(picked, specSnapshot);
    if (picked === this.thinkingDisplay.selectedValue && this.thinkingDisplay.isConfigured &&
      this.configSnapshot !== undefined && doesRawThinkingConfirmTarget(this.configSnapshot, target, specSnapshot)) {
      return;
    }
    const prevSnapshot: GlobalConfigSnapshot | undefined = this.configSnapshot;
    await runConfigMutation(this.page, this.focus, {
      busyKey: 'thinking',
      patch: buildThinkingConfigPatch(target),
      applyOptimistic: (): void => {
        this.pendingThinkingDisplay = {
          selectedValue: picked,
          badgeLabel: thinkingEffortLabel(target),
          caption: '正在写入默认思考强度…',
          isConfigured: true,
          isModelSupported: true
        };
      },
      confirm: (updated: GlobalConfigSnapshot): boolean => doesRawThinkingConfirmTarget(updated, target, specSnapshot),
      applyConfirmed: (updated: GlobalConfigSnapshot): void => {
        this.configSnapshot = updated;
        this.pendingThinkingDisplay = undefined;
      },
      rollback: (): void => {
        this.configSnapshot = prevSnapshot;
        this.pendingThinkingDisplay = undefined;
      },
      successText: (): string => `默认思考强度已设为 ${thinkingEffortLabel(target)}`,
      unconfirmedText: (updated: GlobalConfigSnapshot): string => updated.thinking === undefined
        ? '电脑返回配置缺少思考强度字段，未确认保存成功'
        : '电脑未确认默认思考强度变更，返回档位与所选不一致',
      failureText: '默认思考强度保存失败'
    });
  }

  private async toggleDefaultPlanMode(enabled: boolean): Promise<void> {
    if (!this.configReady || enabled === this.defaultPlanMode) {
      return;
    }
    const previous: boolean = this.defaultPlanMode;
    await runConfigMutation(this.page, this.focus, {
      busyKey: 'plan_mode',
      patch: { defaultPlanMode: enabled },
      applyOptimistic: (): void => {
        this.defaultPlanMode = enabled;
      },
      confirm: (updated: GlobalConfigSnapshot): boolean => updated.defaultPlanMode === enabled,
      applyConfirmed: (updated: GlobalConfigSnapshot): void => {
        this.configSnapshot = updated;
        this.defaultPlanMode = updated.defaultPlanMode;
      },
      rollback: (): void => {
        this.defaultPlanMode = previous;
      },
      successText: (): string => enabled ? '已开启新会话默认 Plan 模式' : '已关闭新会话默认 Plan 模式',
      unconfirmedText: (): string => '电脑未确认 Plan 模式变更',
      failureText: '默认 Plan 模式保存失败'
    });
  }

  private async toggleAutoSessionTitle(enabled: boolean): Promise<void> {
    if (!this.configReady || enabled === this.autoSessionTitle) {
      return;
    }
    const previous: boolean = this.autoSessionTitle;
    await runConfigMutation(this.page, this.focus, {
      busyKey: 'auto_title',
      patch: { autoSessionTitle: enabled },
      applyOptimistic: (): void => {
        this.autoSessionTitle = enabled;
      },
      confirm: (updated: GlobalConfigSnapshot): boolean => updated.autoSessionTitle === enabled,
      applyConfirmed: (updated: GlobalConfigSnapshot): void => {
        this.configSnapshot = updated;
        this.autoSessionTitle = updated.autoSessionTitle;
      },
      rollback: (): void => {
        this.autoSessionTitle = previous;
      },
      successText: (): string => enabled ? '已开启自动生成会话标题' : '已关闭自动生成会话标题',
      unconfirmedText: (): string => '电脑未确认会话标题设置变更',
      failureText: '自动生成会话标题保存失败'
    });
  }

  build() {
    SettingsScrollPage({ isDark: this.focus.isDarkTheme(), bottomReserveVp: this.bottomReserveVp }) {
      Text('作用于当前受控电脑本机，配置用于之后新建的会话')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette.textTertiary)
            .width('100%')
            .padding({ left: 12, right: 12 })

          SettingsNoticeBanner({
            noticeText: this.page.noticeText,
            isError: this.page.noticeError,
            isDark: this.focus.isDarkTheme(),
            onDismiss: (): void => {
              this.page.clearNotice();
            }
          })

          if (this.page.loadState === 'failed') {
            StatusPlaceholderCard({
              tone: 'error',
              title: '智能体与会话设置暂时无法读取',
              description: '模型或配置请求没有得到响应。请在电脑唤醒后重试，或稍后再进入本页。',
              actionLabel: '重试',
              isDark: this.focus.isDarkTheme(),
              fontScale: this.prefs.appFontScale,
              onAction: (): void => {
                void this.loadAll(false);
              }
            })
          } else {
            SettingsGroupedCard({
              groupTitle: '模型',
              isDark: this.focus.isDarkTheme(),
              isModalMode: this.isModalMode
            }) {
              SettingsNavItemRow({
                rowTitle: '默认模型',
                rowValue: this.defaultModelSummary,
                valueTone: (this.modelsFailed || (this.configFailed && this.defaultModelId.length === 0))
                  ? this.palette.warningAmber : '',
                isDark: this.focus.isDarkTheme(),
                enabledState: !this.page.isBusy,
                onTap: (): void => {
                  this.openSubpage('default_model');
                }
              })

              SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

              SettingsNavItemRow({
                rowTitle: '子代理默认模型',
                rowValue: this.secondaryModelSummary,
                valueTone: this.configFailed ? this.palette.warningAmber : '',
                isDark: this.focus.isDarkTheme(),
                enabledState: !this.page.isBusy,
                onTap: (): void => {
                  this.openSubpage('secondary_model');
                }
              })
              Text('主模型派发子代理且未指定模型时使用')
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                .fontColor(this.palette.textSecondary)
                .width('100%')
                .padding({ left: 16, right: 16, bottom: 12 })
            }

            SettingsGroupedCard({
              groupTitle: '推理与会话行为',
              isDark: this.focus.isDarkTheme(),
              isModalMode: this.isModalMode
            }) {
              SettingsAsyncSection({
                state: this.configSectionState,
                isDark: this.focus.isDarkTheme(),
                skeletonRows: 4,
                loadingHint: '正在读取智能体与会话配置…',
                failedTitle: '智能体与会话配置读取失败',
                failedHint: '配置请求没有得到响应；可重试，已有设置不会被改动。',
                onRetry: (): void => {
                  void this.loadAll(false);
                }
              }) {
                Column({ space: KimiSpacing.XS }) {
                  Row({ space: KimiSpacing.XS }) {
                    Text('默认思考强度')
                      .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
                      .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.textPrimary)
                      .layoutWeight(1)
                    Text(this.page.busyKey === 'thinking' ? '保存中…' : this.thinkingDisplay.badgeLabel)
                      .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                      .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
                      .fontColor(this.palette.textTertiary)
                  }
                  .width('100%')

                  SegmentedPills({
                    options: this.thinkingOptions,
                    selectedValue: this.thinkingDisplay.selectedValue,
                    isDark: this.focus.isDarkTheme(),
                    compact: true,
                    embeddedInCard: true,
                    enabledState: this.configReady && !this.page.isBusy &&
                      this.thinkingDisplay.isModelSupported,
                    onSelect: (value: string): void => {
                      void this.changeThinkingChoice(value);
                    }
                  })

                  Text(this.thinkingDisplay.caption)
                    .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                    .fontColor(this.palette.textSecondary)
                    .width('100%')
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 12, bottom: 12 })

                SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

                SettingsSwitchItemRow({
                  rowTitle: '新会话默认 Plan 模式',
                  isOn: this.defaultPlanMode,
                  isDark: this.focus.isDarkTheme(),
                  enabledState: this.configReady && !this.page.isBusy,
                  onToggle: (isOn: boolean): void => {
                    void this.toggleDefaultPlanMode(isOn);
                  }
                })
                Text(this.page.busyKey === 'plan_mode'
                  ? '正在同步默认 Plan 模式…'
                  : '开启后，新建会话先输出执行计划，经确认后再改动代码或运行命令')
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                  .fontColor(this.palette.textSecondary)
                  .width('100%')
                  .padding({ left: 16, right: 16, bottom: 12 })

                SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

                SettingsSwitchItemRow({
                  rowTitle: '自动生成会话标题',
                  isOn: this.autoSessionTitle,
                  isDark: this.focus.isDarkTheme(),
                  enabledState: this.configReady && !this.page.isBusy,
                  onToggle: (isOn: boolean): void => {
                    void this.toggleAutoSessionTitle(isOn);
                  }
                })
                Text(this.page.busyKey === 'auto_title'
                  ? '正在同步会话标题设置…'
                  : '首轮对话结束后由电脑端自动提炼并更新会话标题')
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                  .fontColor(this.palette.textSecondary)
                  .width('100%')
                  .padding({ left: 16, right: 16, bottom: 12 })
              }
            }

            SettingsGroupedCard({
              groupTitle: '默认权限',
              isDark: this.focus.isDarkTheme(),
              isModalMode: this.isModalMode
            }) {
              SettingsAsyncSection({
                state: this.configSectionState,
                isDark: this.focus.isDarkTheme(),
                skeletonRows: 2,
                loadingHint: '正在读取权限设置…',
                failedTitle: '默认权限读取失败',
                failedHint: '配置请求没有得到响应；可重试，已有权限设置不会被改动。',
                onRetry: (): void => {
                  void this.loadAll(false);
                }
              }) {
                ForEach(PERMISSION_MODE_OPTIONS, (opt: SegmentedOption, index: number) => {
                  Column({ space: 0 }) {
                    if (index > 0) {
                      SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
                    }
                    SettingsRadioItemRow({
                      rowTitle: opt.label,
                      selected: opt.value === this.defaultPermissionMode,
                      isDark: this.focus.isDarkTheme(),
                      enabledState: this.configReady && !this.page.isBusy,
                      onSelect: (): void => {
                        void this.changePermissionMode(opt.value);
                      }
                    })
                  }
                  .width('100%')
                }, (opt: SegmentedOption) => `perm-${opt.value}`)
              }
            }
          }

          SettingsGroupedCard({
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            SettingsNavItemRow({
              rowTitle: '模型供应商',
              rowValue: this.providersState === 'loading'
                ? '同步中…'
                : (this.providersState === 'failed' ? '加载失败' : `${this.providersCount} 个`),
              valueTone: this.providersState === 'failed' ? this.palette.warningAmber : '',
              isDark: this.focus.isDarkTheme(),
              onTap: (): void => {
                this.openSubpage('providers');
              }
            })
          }
    }
  }
}
