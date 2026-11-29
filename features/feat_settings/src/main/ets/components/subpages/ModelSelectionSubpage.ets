import {
  getKimiPalette,
  GroupedSearchListGroup,
  GroupedSearchListItem,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight,
  SearchableGroupedList,
  StatusPlaceholderCard
} from '@kimi/core_design';
import {
  DataSourceProvider,
  getWorkspaceFocusStore,
  GlobalConfigSnapshot,
  IRemoteDataSource,
  ModelAliasItem,
  RemoteSourceSnapshot,
  SetDefaultModelResult,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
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
import {
  buildDefaultModelGroups,
  buildSecondaryModelGroups,
  extractSecondaryModelPool,
  isModelInSecondaryPool,
  ModelSelectionMode,
  resolveSecondaryDefaultModelId,
  resolveSecondaryModelDisplayName
} from '../../models/ModelSelectionHelpers';
import { SettingsGroupedCard } from '../common/SettingsNativeRows';
import { SettingsSkeletonRows, SettingsStateNotice } from '../common/SettingsLoadStates';
import { resolveModelDisplayName } from './DefaultsSubpageRows';

@ComponentV2
export struct ModelSelectionSubpage {
  @Param mode: ModelSelectionMode = 'default';
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Local private models: ModelAliasItem[] = [];
  @Local private secondaryPool: Record<string, string> = {};
  @Local private selectedModelId: string = '';
  @Local private favoriteModelIds: string[] = [];
  @Local private modelGroups: GroupedSearchListGroup[] = [];
  @Local private loadState: SettingsLoadState = 'loading';
  @Local private configFailed: boolean = false;
  @Local private modelsFailed: boolean = false;

  @Local private busyKey: string = '';
  @Local private savingText: string = '';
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
    this.favoriteModelIds = this.prefs.favoriteModelIds.slice();
    const hydrated: boolean = this.hydrateFromCache(this.pageSource);
    void this.loadAll(hydrated);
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
      this.savingText = '';
      this.noticeText = '';
      this.noticeError = false;
      this.configFailed = false;
      this.modelsFailed = false;
      if (!this.hydrateFromCache(this.pageSource)) {
        this.loadState = 'loading';
        this.models = [];
        this.secondaryPool = {};
        this.selectedModelId = '';
        this.modelGroups = [];
      }
    }
    this.favoriteModelIds = this.prefs.favoriteModelIds.slice();
    this.loadToken += 1;
    this.reload.schedule();
  }

  private hydrateFromCache(source: RemoteSourceSnapshot): boolean {
    const cached: CachedSettingsScopeSnapshot | undefined = getCachedSettingsScope(buildSettingsScopeKey(source));
    if (cached === undefined) {
      return false;
    }
    if (this.mode === 'secondary') {
      if (cached.config === undefined) {
        return false;
      }
      this.models = cached.models !== undefined ? cached.models.slice() : [];
      this.secondaryPool = extractSecondaryModelPool(cached.config);
      this.selectedModelId = resolveSecondaryDefaultModelId(cached.config);
      this.rebuildModelGroups();
      this.loadState = 'ready';
      return true;
    }
    if (cached.models === undefined) {
      return false;
    }
    this.models = cached.models.slice();
    this.selectedModelId = cached.config?.defaultModel ?? (this.models.length > 0 ? this.models[0].model : '');
    this.rebuildModelGroups();
    this.loadState = 'ready';
    return true;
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

  private rebuildModelGroups(): void {
    const disabled: boolean = this.busyKey.length > 0;
    if (this.mode === 'secondary') {
      this.modelGroups = buildSecondaryModelGroups(
        this.models,
        this.secondaryPool,
        this.selectedModelId,
        this.favoriteModelIds,
        disabled
      );
      return;
    }
    this.modelGroups = buildDefaultModelGroups(
      this.models,
      this.selectedModelId,
      this.favoriteModelIds,
      disabled
    );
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
    const configSlot: AsyncSlot<GlobalConfigSnapshot> = new AsyncSlot<GlobalConfigSnapshot>();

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
          configSlot.value = value;
        })
        .catch((): void => {
          configSlot.failed = true;
        })
    ]);

    if (!this.isCurrent(source) || token !== this.loadToken) {
      return;
    }

    if (modelsSlot.value !== undefined || configSlot.value !== undefined) {
      updateCachedSettingsScope(buildSettingsScopeKey(source), modelsSlot.value, configSlot.value);
    }

    this.modelsFailed = modelsSlot.failed && this.models.length === 0;
    this.configFailed = configSlot.failed && this.selectedModelId.length === 0 && Object.keys(this.secondaryPool).length === 0;

    if (modelsSlot.value !== undefined) {
      this.models = modelsSlot.value.slice();
    }
    if (configSlot.value !== undefined) {
      this.secondaryPool = extractSecondaryModelPool(configSlot.value);
      this.selectedModelId = this.mode === 'secondary'
        ? resolveSecondaryDefaultModelId(configSlot.value)
        : (configSlot.value.defaultModel ?? (this.models.length > 0 ? this.models[0].model : ''));
    }

    this.favoriteModelIds = this.prefs.favoriteModelIds.slice();
    this.rebuildModelGroups();

    if (this.mode === 'secondary') {
      this.loadState = this.configFailed ? 'failed' : 'ready';
      return;
    }
    this.loadState = this.modelsFailed ? 'failed' : 'ready';
  }

  private headerHint(): string {
    if (this.mode === 'secondary') {
      return '从电脑端已配置的子代理模型池中选择默认模型；新派发的子代理生效。';
    }
    return '控制之后新建会话默认使用的模型，不改变已打开会话。';
  }

  private toggleFavorite(item: GroupedSearchListItem): void {
    this.prefs.toggleFavoriteModel(item.key);
    this.favoriteModelIds = this.prefs.favoriteModelIds.slice();
    this.rebuildModelGroups();
  }

  private async selectModel(item: GroupedSearchListItem): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source) || this.busyKey.length > 0) {
      return;
    }
    if (item.key === this.selectedModelId) {
      return;
    }
    if (this.mode === 'secondary') {
      await this.saveSecondaryModel(item.key, source);
      return;
    }
    await this.saveDefaultModel(item.key, source);
  }

  private async saveDefaultModel(modelId: string, source: RemoteSourceSnapshot): Promise<void> {
    this.beginLocalWrite();
    const previous: string = this.selectedModelId;
    const displayName: string = resolveModelDisplayName(this.models, modelId);
    this.selectedModelId = modelId;
    this.busyKey = `default:${modelId}`;
    this.savingText = `正在将默认模型设为 ${displayName}…`;
    this.noticeText = '';
    this.noticeError = false;
    this.rebuildModelGroups();
    try {
      const result: SetDefaultModelResult = await source.source.setDefaultModel(modelId, '');
      if (!this.isCurrent(source)) {
        return;
      }
      const confirmed: string = result.defaultModel.trim();
      if (confirmed.length === 0) {
        this.selectedModelId = previous;
        this.noticeError = true;
        this.noticeText = '电脑未确认默认模型变更';
        return;
      }
      this.selectedModelId = confirmed;
      const refreshedCfg: GlobalConfigSnapshot | undefined = await source.source.getConfig('').catch((): undefined => undefined);
      if (refreshedCfg !== undefined) {
        updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, refreshedCfg);
      }
      this.focus.bumpConfigMutation();
      this.noticeText = `默认模型已设为 ${resolveModelDisplayName(this.models, confirmed)}`;
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.selectedModelId = previous;
        this.noticeError = true;
        this.noticeText = '默认模型保存失败';
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyKey = '';
        this.savingText = '';
        this.rebuildModelGroups();
        this.reloadIfStillLoading();
      }
    }
  }

  private async saveSecondaryModel(modelId: string, source: RemoteSourceSnapshot): Promise<void> {
    if (!isModelInSecondaryPool(this.secondaryPool, modelId)) {
      this.noticeError = true;
      this.noticeText = '该模型不在子代理模型池内';
      return;
    }
    this.beginLocalWrite();
    const previous: string = this.selectedModelId;
    const displayName: string = resolveSecondaryModelDisplayName(this.models, this.secondaryPool, modelId);
    this.selectedModelId = modelId;
    this.busyKey = `secondary:${modelId}`;
    this.savingText = `正在将子代理默认模型设为 ${displayName}…`;
    this.noticeText = '';
    this.noticeError = false;
    this.rebuildModelGroups();
    try {
      let updated: GlobalConfigSnapshot = await source.source.updateConfig({
        secondaryDefaultModel: modelId
      }, '');
      if (!this.isCurrent(source)) {
        return;
      }
      if (resolveSecondaryDefaultModelId(updated) !== modelId) {
        updated = await source.source.getConfig('');
      }
      if (!this.isCurrent(source)) {
        return;
      }
      this.secondaryPool = extractSecondaryModelPool(updated);
      const confirmed: string = resolveSecondaryDefaultModelId(updated);
      this.selectedModelId = confirmed;
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, updated);
      this.focus.bumpConfigMutation();
      const matched: boolean = confirmed === modelId;
      this.noticeError = !matched;
      this.noticeText = matched
        ? `子代理默认模型已设为 ${resolveSecondaryModelDisplayName(this.models, this.secondaryPool, confirmed)}`
        : '电脑未确认子代理默认模型变更';
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.selectedModelId = previous;
        this.noticeError = true;
        this.noticeText = '子代理默认模型保存失败';
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyKey = '';
        this.savingText = '';
        this.rebuildModelGroups();
        this.reloadIfStillLoading();
      }
    }
  }

  @Builder
  private renderSavingBanner(): void {
    Row({ space: KimiSpacing.XS }) {
      LoadingProgress()
        .width(14)
        .height(14)
        .color(this.palette().textSecondary)
      Text(this.savingText)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .borderRadius(KimiRadiusScale.SMALL)
    .backgroundColor(this.palette().surfaceSubtle)
    .alignItems(VerticalAlign.Center)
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
        .onClick((): void => {
          this.noticeText = '';
          this.noticeError = false;
        })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .borderRadius(KimiRadiusScale.SMALL)
    .backgroundColor(this.noticeError ? this.palette().warningAmberSoft : this.palette().surfaceSubtle)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: KimiSpacing.SM }) {
      Text(this.headerHint())
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .width('100%')
        .padding({ left: 4, right: 4 })

      if (this.mode === 'default' && this.configFailed && !this.modelsFailed && this.loadState === 'ready') {
        SettingsGroupedCard({
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          SettingsStateNotice({
            state: 'failed',
            isDark: this.focus.isDarkTheme(),
            failedTitle: '当前默认模型读取失败',
            failedHint: '下方模型列表已加载；可直接点选任一模型重新设置。',
            onRetry: (): void => {
              void this.loadAll(false);
            }
          })
        }
      }

      if (this.savingText.length > 0) {
        this.renderSavingBanner()
      } else if (this.noticeText.length > 0) {
        this.renderNotice()
      }

      if (this.loadState === 'loading') {
        SettingsGroupedCard({
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          SettingsSkeletonRows({
            rowCount: 5,
            isDark: this.focus.isDarkTheme(),
            hint: this.mode === 'secondary' ? '正在读取子代理模型池…' : '正在读取可用模型…'
          })
        }
      } else if (this.loadState === 'failed') {
        StatusPlaceholderCard({
          tone: 'error',
          title: this.mode === 'secondary' ? '子代理模型池读取失败' : '模型列表加载失败',
          description: '电脑休眠或网络中断时会出现；唤醒后可重试。',
          actionLabel: '重试',
          isDark: this.focus.isDarkTheme(),
          onAction: (): void => {
            void this.loadAll(false);
          }
        })
      } else if (this.modelGroups.length === 0) {
        SettingsGroupedCard({
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          SettingsStateNotice({
            state: 'empty',
            isDark: this.focus.isDarkTheme(),
            emptyTitle: this.mode === 'secondary' ? '暂未配置子代理模型池' : '暂无可选模型',
            emptyHint: this.mode === 'secondary'
              ? '请先在电脑端配置子代理模型池（secondary_model.models），手机端仅支持在已有模型池内切换。'
              : '请先在「模型供应商」中配置至少一个模型。'
          })
        }
      } else {
        Column() {
          SearchableGroupedList({
            groups: this.modelGroups,
            isDark: this.focus.isDarkTheme(),
            searchPlaceholder: '搜索模型名称或供应商',
            emptyText: '没有匹配的模型',
            showFavorites: true,
            onSelect: (item: GroupedSearchListItem): void => {
              void this.selectModel(item);
            },
            onFavorite: (item: GroupedSearchListItem): void => {
              this.toggleFavorite(item);
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
    .padding({
      left: KimiSpacing.MD,
      right: KimiSpacing.MD,
      top: KimiSpacing.SM,
      bottom: this.bottomReserveVp
    })
    .alignItems(HorizontalAlign.Start)
  }
}
