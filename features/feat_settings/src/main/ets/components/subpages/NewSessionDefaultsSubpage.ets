import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight,
  StatusPlaceholderCard
} from '@kimi/core_design';
import {
  DataSourceProvider,
  getWorkspaceFocusStore,
  GlobalConfigPatch,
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
import {
  AsyncSlot,
  SettingsLoadState,
  SettingsReloadCoalescer,
  SETTINGS_RELOAD_MERGE_WINDOW_MS
} from '../../models/SettingsLoadSupport';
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
  SettingsRowDivider,
  SettingsSwitchItemRow
} from '../common/SettingsNativeRows';
import { SettingsSkeletonRows, SettingsStateNotice } from '../common/SettingsLoadStates';
import {
  resolveModelDisplayName,
  SettingsChoiceRow,
  SettingsChoiceRowItem
} from './DefaultsSubpageRows';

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
  @Local private permissionRows: SettingsChoiceRow[] = [];
  @Local private defaultModelId: string = '';
  @Local private defaultPermissionMode: PermissionMode = 'manual';
  @Local private thinkingSpec: ThinkingSpec = DEFAULT_THINKING_SPEC;
  @Local private thinkingOptions: SegmentedOption[] = buildThinkingEffortOptions(DEFAULT_THINKING_SPEC);
  @Local private thinkingDisplay: ThinkingDisplayState = resolveThinkingDisplayState(undefined, DEFAULT_THINKING_SPEC);
  @Local private defaultPlanMode: boolean = false;
  @Local private autoSessionTitle: boolean = true;
  @Local private secondaryDefaultModel: string = '';
  @Local private secondaryPool: Record<string, string> = {};
  @Local private configSnapshot: GlobalConfigSnapshot | undefined = undefined;
  @Local private configReady: boolean = false;
  @Local private loadState: SettingsLoadState = 'loading';
  @Local private modelsFailed: boolean = false;
  @Local private configFailed: boolean = false;
  @Local private providersState: SettingsLoadState = 'loading';
  @Local private providersCount: number = 0;

  @Local private busyKey: string = '';
  @Local private noticeText: string = '';
  @Local private noticeError: boolean = false;

  private loadToken: number = 0;
  private disposed: boolean = false;
  private pageSource: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(undefined, '');
  private reload: SettingsReloadCoalescer = new SettingsReloadCoalescer(
    SETTINGS_RELOAD_MERGE_WINDOW_MS,
    (): void => {
      void this.loadAll(true);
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
    const hydratedFromCache: boolean = this.hydrateFromCache(this.pageSource);
    void this.loadAll(hydratedFromCache);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadToken += 1;
    this.reload.cancel();
  }

  @Monitor('focus.activeDeviceId', 'focus.activeHostId', 'focus.activeRelayRegion', 'focus.lastScenarioEventSeq',
    'focus.lastConfigMutationSeq', 'focus.lastCatalogInvalidationSeq')
  onContextChanged(): void {
    if (!this.isCurrent(this.pageSource)) {
      this.pageSource = DataSourceProvider.captureRemoteSource(undefined, '');
      this.busyKey = '';
      this.noticeText = '';
      this.noticeError = false;
      this.modelsFailed = false;
      this.configFailed = false;
      if (!this.hydrateFromCache(this.pageSource)) {
        this.loadState = 'loading';
        this.providersState = 'loading';
        this.providersCount = 0;
        this.models = [];
        this.permissionRows = [];
        this.defaultModelId = '';
        this.thinkingSpec = DEFAULT_THINKING_SPEC;
        this.thinkingOptions = buildThinkingEffortOptions(DEFAULT_THINKING_SPEC);
        this.thinkingDisplay = resolveThinkingDisplayState(undefined, DEFAULT_THINKING_SPEC);
        this.defaultPlanMode = false;
        this.autoSessionTitle = true;
        this.secondaryDefaultModel = '';
        this.secondaryPool = {};
        this.configSnapshot = undefined;
        this.configReady = false;
      }
    }
    this.loadToken += 1;
    this.reload.schedule();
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
    this.loadState = 'ready';
    return true;
  }

  private applyConfigSnapshot(snapshot: GlobalConfigSnapshot): void {
    this.configSnapshot = snapshot;
    this.configReady = true;
    this.defaultModelId = snapshot.defaultModel ?? (this.models.length > 0 ? this.models[0].model : '');
    this.defaultPermissionMode = snapshot.defaultPermissionMode ?? 'manual';
    this.defaultPlanMode = snapshot.defaultPlanMode;
    this.autoSessionTitle = snapshot.autoSessionTitle;
    this.secondaryPool = extractSecondaryModelPool(snapshot);
    this.secondaryDefaultModel = resolveSecondaryDefaultModelId(snapshot);
    const activeModel: ModelAliasItem | undefined = this.models.find(
      (item: ModelAliasItem): boolean => item.model === this.defaultModelId
    );
    const spec: ThinkingSpec = activeModel !== undefined
      ? resolveThinkingSpec(activeModel)
      : DEFAULT_THINKING_SPEC;
    this.thinkingSpec = spec;
    this.thinkingOptions = buildThinkingEffortOptions(spec);
    this.thinkingDisplay = resolveThinkingDisplayState(snapshot, spec);
    this.syncPermissionRows();
  }

  private beginLocalWrite(): void {
    this.loadToken += 1;
    this.reload.cancel();
  }

  private reloadIfStillLoading(): void {
    if (this.loadState === 'loading') {
      void this.loadAll(false);
    }
  }

  private async loadAll(silent: boolean): Promise<void> {
    this.loadToken += 1;
    const token: number = this.loadToken;
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source)) {
      return;
    }
    if (!silent && this.loadState !== 'ready') {
      this.loadState = 'loading';
    }
    const ds: IRemoteDataSource = source.source;
    const modelsSlot: AsyncSlot<ModelAliasItem[]> = new AsyncSlot<ModelAliasItem[]>();
    const snapshotSlot: AsyncSlot<GlobalConfigSnapshot> = new AsyncSlot<GlobalConfigSnapshot>();
    const providersSlot: AsyncSlot<ProviderItem[]> = new AsyncSlot<ProviderItem[]>();

    await Promise.allSettled([
      ds.listModels('')
        .then((value: ModelAliasItem[]): void => {
          modelsSlot.value = value;
        })
        .catch((): void => {
          modelsSlot.failed = true;
        }),
      ds.getConfig('')
        .then((value: GlobalConfigSnapshot): void => {
          snapshotSlot.value = value;
        })
        .catch((): void => {
          snapshotSlot.failed = true;
        }),
      ds.listProviders('')
        .then((value: ProviderItem[]): void => {
          providersSlot.value = value;
        })
        .catch((): void => {
          providersSlot.failed = true;
        })
    ]);
    if (!this.isCurrent(source) || token !== this.loadToken) {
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

    if (this.modelsFailed && this.configFailed) {
      this.loadState = 'failed';
    } else {
      this.loadState = 'ready';
    }
  }

  private openSubpage(page: SettingsSubpageId): void {
    if (this.onOpenSubpage !== undefined) {
      this.onOpenSubpage(page);
    }
  }

  private defaultModelSummary(): string {
    if (this.loadState === 'loading') {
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

  private secondaryModelSummary(): string {
    if (this.loadState === 'loading') {
      return '读取中…';
    }
    if (this.configFailed) {
      return '读取失败';
    }
    const poolKeys: string[] = Object.keys(this.secondaryPool);
    if (poolKeys.length === 0) {
      return '未配置池';
    }
    if (this.secondaryDefaultModel.length === 0) {
      return '未设置';
    }
    return resolveSecondaryModelDisplayName(this.models, this.secondaryPool, this.secondaryDefaultModel);
  }

  private syncPermissionRows(): void {
    const previous: SettingsChoiceRow[] = this.permissionRows;
    const next: SettingsChoiceRow[] = [];
    PERMISSION_MODE_OPTIONS.forEach((opt: SegmentedOption): void => {
      const key: string = `perm-${opt.value}`;
      const selected: boolean = opt.value === this.defaultPermissionMode;
      const existing: SettingsChoiceRow | undefined = previous.find(
        (item: SettingsChoiceRow): boolean => item.key === key
      );
      if (existing !== undefined) {
        existing.selected = selected;
        next.push(existing);
      } else {
        next.push(new SettingsChoiceRow(key, opt.value, opt.label, '', selected));
      }
    });
    this.permissionRows = next;
  }

  private async changePermissionMode(raw: string): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source)) {
      return;
    }
    const mode: PermissionMode = parsePermissionMode(raw);
    if (mode === this.defaultPermissionMode || this.busyKey.length > 0 || !this.configReady) {
      return;
    }
    this.beginLocalWrite();
    const previous: PermissionMode = this.defaultPermissionMode;
    this.defaultPermissionMode = mode;
    this.syncPermissionRows();
    this.busyKey = 'permission';
    const patch: GlobalConfigPatch = { defaultPermissionMode: mode };
    try {
      let updated: GlobalConfigSnapshot = await source.source.updateConfig(patch, '');
      if (!this.isCurrent(source)) {
        return;
      }
      if (updated.defaultPermissionMode !== mode) {
        updated = await source.source.getConfig('');
      }
      if (!this.isCurrent(source)) {
        return;
      }
      this.configSnapshot = updated;
      this.defaultPermissionMode = updated.defaultPermissionMode ?? previous;
      this.syncPermissionRows();
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, updated);
      this.focus.bumpConfigMutation();
      this.noticeError = updated.defaultPermissionMode !== mode;
      this.noticeText = updated.defaultPermissionMode === mode
        ? `默认权限已设为 ${permissionModeLabel(mode)}` : '电脑未确认默认权限变更';
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.defaultPermissionMode = previous;
        this.syncPermissionRows();
        this.noticeError = true;
        this.noticeText = '默认权限保存失败';
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyKey = '';
        this.reloadIfStillLoading();
      }
    }
  }

  private async changeThinkingChoice(raw: string): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source) || this.busyKey.length > 0 || !this.configReady ||
      !this.thinkingDisplay.isModelSupported) {
      return;
    }
    const picked: ThinkingEffort | undefined = parseThinkingEffortChoice(raw);
    if (picked === undefined || this.thinkingSpec.efforts.indexOf(picked) < 0) {
      return;
    }
    const target: ThinkingEffort = resolveThinkingWriteTarget(picked, this.thinkingSpec);
    if (picked === this.thinkingDisplay.selectedValue && this.thinkingDisplay.isConfigured &&
      this.configSnapshot !== undefined && doesRawThinkingConfirmTarget(this.configSnapshot, target, this.thinkingSpec)) {
      return;
    }
    this.beginLocalWrite();
    const prevDisplay: ThinkingDisplayState = this.thinkingDisplay;
    const prevSnapshot: GlobalConfigSnapshot | undefined = this.configSnapshot;
    const specSnapshot: ThinkingSpec = this.thinkingSpec;
    this.thinkingDisplay = {
      selectedValue: picked,
      badgeLabel: thinkingEffortLabel(target),
      caption: '正在写入默认思考强度…',
      isConfigured: true,
      isModelSupported: true
    };
    this.busyKey = 'thinking';
    this.noticeError = false;
    const patch: GlobalConfigPatch = buildThinkingConfigPatch(target);
    try {
      let updated: GlobalConfigSnapshot = await source.source.updateConfig(patch, '');
      if (!this.isCurrent(source)) {
        return;
      }
      if (!doesRawThinkingConfirmTarget(updated, target, specSnapshot)) {
        updated = await source.source.getConfig('');
      }
      if (!this.isCurrent(source)) {
        return;
      }
      this.configSnapshot = updated;
      this.thinkingDisplay = resolveThinkingDisplayState(updated, specSnapshot);
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, updated);
      this.focus.bumpConfigMutation();
      const confirmed: boolean = doesRawThinkingConfirmTarget(updated, target, specSnapshot);
      this.noticeError = !confirmed;
      if (confirmed) {
        this.noticeText = `默认思考强度已设为 ${thinkingEffortLabel(target)}`;
      } else if (updated.thinking === undefined) {
        this.noticeText = '电脑返回配置缺少思考强度字段，未确认保存成功';
      } else {
        this.noticeText = '电脑未确认默认思考强度变更，返回档位与所选不一致';
      }
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.configSnapshot = prevSnapshot;
        this.thinkingDisplay = prevDisplay;
        this.noticeError = true;
        this.noticeText = '默认思考强度保存失败';
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyKey = '';
        this.reloadIfStillLoading();
      }
    }
  }

  private async toggleDefaultPlanMode(enabled: boolean): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source) || this.busyKey.length > 0 || !this.configReady || enabled === this.defaultPlanMode) {
      return;
    }
    this.beginLocalWrite();
    const previous: boolean = this.defaultPlanMode;
    this.defaultPlanMode = enabled;
    this.busyKey = 'plan_mode';
    this.noticeError = false;
    try {
      let updated: GlobalConfigSnapshot = await source.source.updateConfig({ defaultPlanMode: enabled }, '');
      if (!this.isCurrent(source)) {
        return;
      }
      if (updated.defaultPlanMode !== enabled) {
        updated = await source.source.getConfig('');
      }
      if (!this.isCurrent(source)) {
        return;
      }
      this.configSnapshot = updated;
      this.defaultPlanMode = updated.defaultPlanMode;
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, updated);
      this.focus.bumpConfigMutation();
      const confirmed: boolean = updated.defaultPlanMode === enabled;
      this.noticeError = !confirmed;
      this.noticeText = confirmed
        ? (enabled ? '已开启新会话默认 Plan 模式' : '已关闭新会话默认 Plan 模式')
        : '电脑未确认 Plan 模式变更';
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.defaultPlanMode = previous;
        this.noticeError = true;
        this.noticeText = '默认 Plan 模式保存失败';
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyKey = '';
        this.reloadIfStillLoading();
      }
    }
  }

  private async toggleAutoSessionTitle(enabled: boolean): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source) || this.busyKey.length > 0 || !this.configReady || enabled === this.autoSessionTitle) {
      return;
    }
    this.beginLocalWrite();
    const previous: boolean = this.autoSessionTitle;
    this.autoSessionTitle = enabled;
    this.busyKey = 'auto_title';
    this.noticeError = false;
    try {
      let updated: GlobalConfigSnapshot = await source.source.updateConfig({ autoSessionTitle: enabled }, '');
      if (!this.isCurrent(source)) {
        return;
      }
      if (updated.autoSessionTitle !== enabled) {
        updated = await source.source.getConfig('');
      }
      if (!this.isCurrent(source)) {
        return;
      }
      this.configSnapshot = updated;
      this.autoSessionTitle = updated.autoSessionTitle;
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, updated);
      this.focus.bumpConfigMutation();
      const confirmed: boolean = updated.autoSessionTitle === enabled;
      this.noticeError = !confirmed;
      this.noticeText = confirmed
        ? (enabled ? '已开启自动生成会话标题' : '已关闭自动生成会话标题')
        : '电脑未确认会话标题设置变更';
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.autoSessionTitle = previous;
        this.noticeError = true;
        this.noticeText = '自动生成会话标题保存失败';
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyKey = '';
        this.reloadIfStillLoading();
      }
    }
  }

  @Builder
  private renderNotice(): void {
    Row({ space: KimiSpacing.XS }) {
      Text(this.noticeText)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.noticeError ? this.palette().warningAmber : this.palette().textSecondary)
        .layoutWeight(1)
      Text('关闭')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().accentLink)
        .onClick(() => {
          this.noticeText = '';
          this.noticeError = false;
        })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .borderRadius(KimiRadiusScale.SMALL)
    .backgroundColor(this.noticeError ? this.palette().warningAmberSoft : this.palette().surfaceSubtle)
  }

  build() {
    Column({ space: 0 }) {
      Scroll() {
        Column({ space: KimiSpacing.MD }) {
          Text('作用于当前受控电脑本机，配置用于之后新建的会话')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .width('100%')
            .padding({ left: 12, right: 12 })

          if (this.noticeText.length > 0) {
            this.renderNotice()
          }

          if (this.loadState === 'failed') {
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
                rowValue: this.defaultModelSummary(),
                valueTone: (this.modelsFailed || (this.configFailed && this.defaultModelId.length === 0))
                  ? this.palette().warningAmber : '',
                isDark: this.focus.isDarkTheme(),
                enabledState: this.busyKey.length === 0,
                onTap: (): void => {
                  this.openSubpage('default_model');
                }
              })

              SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

              SettingsNavItemRow({
                rowTitle: '子代理默认模型',
                rowValue: this.secondaryModelSummary(),
                valueTone: this.configFailed ? this.palette().warningAmber : '',
                isDark: this.focus.isDarkTheme(),
                enabledState: this.busyKey.length === 0,
                onTap: (): void => {
                  this.openSubpage('secondary_model');
                }
              })
              Text('主模型派发子代理且未指定模型时使用')
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
                .width('100%')
                .padding({ left: 16, right: 16, bottom: 12 })
            }

            SettingsGroupedCard({
              groupTitle: '推理与会话行为',
              isDark: this.focus.isDarkTheme(),
              isModalMode: this.isModalMode
            }) {
              if (this.configFailed) {
                SettingsStateNotice({
                  state: 'failed',
                  isDark: this.focus.isDarkTheme(),
                  failedTitle: '智能体与会话配置读取失败',
                  failedHint: '配置请求没有得到响应；可重试，已有设置不会被改动。',
                  onRetry: (): void => {
                    void this.loadAll(false);
                  }
                })
              } else if (this.loadState === 'loading') {
                SettingsSkeletonRows({
                  rowCount: 4,
                  isDark: this.focus.isDarkTheme(),
                  hint: '正在读取智能体与会话配置…'
                })
              } else {
                Column({ space: KimiSpacing.XS }) {
                  Row({ space: KimiSpacing.XS }) {
                    Text('默认思考强度')
                      .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
                      .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().textPrimary)
                      .layoutWeight(1)
                    Text(this.busyKey === 'thinking' ? '保存中…' : this.thinkingDisplay.badgeLabel)
                      .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                      .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
                      .fontColor(this.palette().textTertiary)
                  }
                  .width('100%')

                  SegmentedPills({
                    options: this.thinkingOptions,
                    selectedValue: this.thinkingDisplay.selectedValue,
                    isDark: this.focus.isDarkTheme(),
                    compact: true,
                    embeddedInCard: true,
                    enabledState: this.configReady && this.busyKey.length === 0 &&
                      this.thinkingDisplay.isModelSupported,
                    onSelect: (value: string): void => {
                      void this.changeThinkingChoice(value);
                    }
                  })

                  Text(this.thinkingDisplay.caption)
                    .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                    .fontColor(this.palette().textSecondary)
                    .width('100%')
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 12, bottom: 12 })

                SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

                SettingsSwitchItemRow({
                  rowTitle: '新会话默认 Plan 模式',
                  isOn: this.defaultPlanMode,
                  isDark: this.focus.isDarkTheme(),
                  enabledState: this.configReady && this.busyKey.length === 0,
                  onToggle: (isOn: boolean): void => {
                    void this.toggleDefaultPlanMode(isOn);
                  }
                })
                Text(this.busyKey === 'plan_mode'
                  ? '正在同步默认 Plan 模式…'
                  : '开启后，新建会话先输出执行计划，经确认后再改动代码或运行命令')
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                  .fontColor(this.palette().textSecondary)
                  .width('100%')
                  .padding({ left: 16, right: 16, bottom: 12 })

                SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

                SettingsSwitchItemRow({
                  rowTitle: '自动生成会话标题',
                  isOn: this.autoSessionTitle,
                  isDark: this.focus.isDarkTheme(),
                  enabledState: this.configReady && this.busyKey.length === 0,
                  onToggle: (isOn: boolean): void => {
                    void this.toggleAutoSessionTitle(isOn);
                  }
                })
                Text(this.busyKey === 'auto_title'
                  ? '正在同步会话标题设置…'
                  : '首轮对话结束后由电脑端自动提炼并更新会话标题')
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                  .fontColor(this.palette().textSecondary)
                  .width('100%')
                  .padding({ left: 16, right: 16, bottom: 12 })
              }
            }

            SettingsGroupedCard({
              groupTitle: '默认权限',
              isDark: this.focus.isDarkTheme(),
              isModalMode: this.isModalMode
            }) {
              if (this.configFailed) {
                SettingsStateNotice({
                  state: 'failed',
                  isDark: this.focus.isDarkTheme(),
                  failedTitle: '默认权限读取失败',
                  failedHint: '配置请求没有得到响应；可重试，已有权限设置不会被改动。',
                  onRetry: (): void => {
                    void this.loadAll(false);
                  }
                })
              } else if (this.loadState === 'loading') {
                SettingsSkeletonRows({
                  rowCount: 2,
                  isDark: this.focus.isDarkTheme(),
                  hint: '正在读取权限设置…'
                })
              } else {
                ForEach(this.permissionRows, (row: SettingsChoiceRow, index: number) => {
                  Column({ space: 0 }) {
                    if (index > 0) {
                      SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
                    }
                    SettingsChoiceRowItem({
                      row: row,
                      isDark: this.focus.isDarkTheme(),
                      enabledState: this.configReady && this.busyKey.length === 0,
                      onSelect: (target: SettingsChoiceRow): void => {
                        void this.changePermissionMode(target.value);
                      }
                    })
                  }
                  .width('100%')
                }, (row: SettingsChoiceRow) => row.key)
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
              valueTone: this.providersState === 'failed' ? this.palette().warningAmber : '',
              isDark: this.focus.isDarkTheme(),
              onTap: (): void => {
                this.openSubpage('providers');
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
