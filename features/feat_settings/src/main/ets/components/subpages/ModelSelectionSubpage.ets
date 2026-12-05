import {
  getKimiPalette,
  GroupedSearchListGroup,
  GroupedSearchListItem,
  KimiColorPalette,
  KimiSpacing,
  KimiTypography,
  scaleFontSize,
  scaleLineHeight,
  SearchableGroupedList
} from '@kimi/core_design';
import {
  getWorkspaceFocusStore,
  GlobalConfigSnapshot,
  IRemoteDataSource,
  ModelAliasItem,
  RemoteSourceSnapshot,
  SetDefaultModelResult,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { AsyncSlot } from '../../models/SettingsLoadSupport';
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
import { SettingsStateNotice } from '../common/SettingsLoadStates';
import {
  fillAsyncSlot,
  runConfigMutation,
  SettingsPageState
} from '../common/SettingsSubpageLifecycle';
import { SettingsNoticeBanner } from '../common/SettingsNoticeBanner';
import { SettingsAsyncSection } from '../common/SettingsAsyncSection';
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
  @Local private configFailed: boolean = false;
  @Local private modelsFailed: boolean = false;
  @Local private page: SettingsPageState = new SettingsPageState((silent: boolean): void => {
    void this.loadAll(silent);
  });

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  @Computed
  get headerHint(): string {
    if (this.mode === 'secondary') {
      return '从电脑端已配置的子代理模型池中选择默认模型；新派发的子代理生效。';
    }
    return '控制之后新建会话默认使用的模型，不改变已打开会话。';
  }

  @Computed
  get modelGroups(): GroupedSearchListGroup[] {
    const disabled: boolean = this.page.isBusy;
    if (this.mode === 'secondary') {
      return buildSecondaryModelGroups(
        this.models,
        this.secondaryPool,
        this.selectedModelId,
        this.prefs.favoriteModelIds,
        disabled
      );
    }
    return buildDefaultModelGroups(
      this.models,
      this.selectedModelId,
      this.prefs.favoriteModelIds,
      disabled
    );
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
        this.configFailed = false;
        this.modelsFailed = false;
      },
      (): void => {
        this.page.loadState = 'loading';
        this.models = [];
        this.secondaryPool = {};
        this.selectedModelId = '';
      }
    );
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
      this.page.loadState = 'ready';
      return true;
    }
    if (cached.models === undefined) {
      return false;
    }
    this.models = cached.models.slice();
    this.selectedModelId = cached.config?.defaultModel ?? (this.models.length > 0 ? this.models[0].model : '');
    this.page.loadState = 'ready';
    return true;
  }

  private async loadAll(silent: boolean): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (!this.page.isCurrent(source)) {
      return;
    }
    const token: number = this.page.beginLoad(silent);
    const ds: IRemoteDataSource = source.source;
    const modelsSlot: AsyncSlot<ModelAliasItem[]> = new AsyncSlot<ModelAliasItem[]>();
    const configSlot: AsyncSlot<GlobalConfigSnapshot> = new AsyncSlot<GlobalConfigSnapshot>();

    await Promise.allSettled([
      fillAsyncSlot(ds.listModels(''), modelsSlot),
      fillAsyncSlot(ds.getConfig(''), configSlot)
    ]);

    if (!this.page.isTokenCurrent(source, token)) {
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

    this.page.loadState = (this.mode === 'secondary' ? this.configFailed : this.modelsFailed) ? 'failed' : 'ready';
  }

  private toggleFavorite(item: GroupedSearchListItem): void {
    this.prefs.toggleFavoriteModel(item.key);
  }

  private async selectModel(item: GroupedSearchListItem): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (!this.page.isCurrent(source) || this.page.isBusy || item.key === this.selectedModelId) {
      return;
    }
    if (this.mode === 'secondary') {
      await this.saveSecondaryModel(item.key);
      return;
    }
    await this.saveDefaultModel(item.key, source);
  }

  private async saveDefaultModel(modelId: string, source: RemoteSourceSnapshot): Promise<void> {
    this.page.beginLocalWrite();
    const previous: string = this.selectedModelId;
    const displayName: string = resolveModelDisplayName(this.models, modelId);
    this.selectedModelId = modelId;
    this.page.busyKey = `default:${modelId}`;
    this.page.savingText = `正在将默认模型设为 ${displayName}…`;
    this.page.clearNotice();
    try {
      const result: SetDefaultModelResult = await source.source.setDefaultModel(modelId, '');
      if (!this.page.isCurrent(source)) {
        return;
      }
      const confirmed: string = result.defaultModel.trim();
      if (confirmed.length === 0) {
        this.selectedModelId = previous;
        this.page.setNotice('电脑未确认默认模型变更', true);
        return;
      }
      this.selectedModelId = confirmed;
      const refreshedCfg: GlobalConfigSnapshot | undefined = await source.source.getConfig('').catch((): undefined => undefined);
      if (refreshedCfg !== undefined) {
        updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, refreshedCfg);
      }
      this.focus.bumpConfigMutation();
      this.page.setNotice(`默认模型已设为 ${resolveModelDisplayName(this.models, confirmed)}`);
    } catch (_err) {
      if (this.page.isCurrent(source)) {
        this.selectedModelId = previous;
        this.page.setNotice('默认模型保存失败', true);
      }
    } finally {
      if (this.page.isCurrent(source)) {
        this.page.busyKey = '';
        this.page.savingText = '';
        this.page.reloadIfStillLoading();
      }
    }
  }

  private async saveSecondaryModel(modelId: string): Promise<void> {
    if (!isModelInSecondaryPool(this.secondaryPool, modelId)) {
      this.page.setNotice('该模型不在子代理模型池内', true);
      return;
    }
    const previous: string = this.selectedModelId;
    const displayName: string = resolveSecondaryModelDisplayName(this.models, this.secondaryPool, modelId);
    await runConfigMutation(this.page, this.focus, {
      busyKey: `secondary:${modelId}`,
      savingText: `正在将子代理默认模型设为 ${displayName}…`,
      patch: { secondaryDefaultModel: modelId },
      refetchOnUnconfirmed: false,
      applyOptimistic: (): void => {
        this.selectedModelId = modelId;
      },
      confirm: (updated: GlobalConfigSnapshot): boolean => resolveSecondaryDefaultModelId(updated) === modelId,
      applyConfirmed: (updated: GlobalConfigSnapshot): void => {
        this.secondaryPool = extractSecondaryModelPool(updated);
        this.selectedModelId = resolveSecondaryDefaultModelId(updated);
      },
      rollback: (): void => {
        this.selectedModelId = previous;
      },
      successText: (updated: GlobalConfigSnapshot): string =>
        `子代理默认模型已设为 ${resolveSecondaryModelDisplayName(this.models, this.secondaryPool, resolveSecondaryDefaultModelId(updated))}`,
      unconfirmedText: (): string => '电脑未确认子代理默认模型变更',
      failureText: '子代理默认模型保存失败'
    });
  }

  build() {
    Column({ space: KimiSpacing.SM }) {
      Text(this.headerHint)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette.textTertiary)
        .width('100%')
        .padding({ left: 4, right: 4 })

      if (this.mode === 'default' && this.configFailed && !this.modelsFailed && this.page.loadState === 'ready') {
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

      SettingsNoticeBanner({
        savingText: this.page.savingText,
        noticeText: this.page.noticeText,
        isError: this.page.noticeError,
        isDark: this.focus.isDarkTheme(),
        onDismiss: (): void => {
          this.page.clearNotice();
        }
      })

      Column() {
        SettingsAsyncSection({
          state: this.page.loadState,
          isEmpty: this.modelGroups.length === 0,
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode,
          wrapInCard: true,
          useStatusCardOnFail: true,
          fillHeight: true,
          skeletonRows: 5,
          loadingHint: this.mode === 'secondary' ? '正在读取子代理模型池…' : '正在读取可用模型…',
          failedTitle: this.mode === 'secondary' ? '子代理模型池读取失败' : '模型列表加载失败',
          failedHint: '电脑休眠或网络中断时会出现；唤醒后可重试。',
          emptyTitle: this.mode === 'secondary' ? '暂未配置子代理模型池' : '暂无可选模型',
          emptyHint: this.mode === 'secondary'
            ? '请先在电脑端配置子代理模型池（secondary_model.models），手机端仅支持在已有模型池内切换。'
            : '请先在「模型供应商」中配置至少一个模型。',
          onRetry: (): void => {
            void this.loadAll(false);
          }
        }) {
          SearchableGroupedList({
            groups: this.modelGroups,
            isDark: this.focus.isDarkTheme(),
            fontScale: this.prefs.appFontScale,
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
      }
      .layoutWeight(1)
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvasBg)
    .padding({
      left: KimiSpacing.MD,
      right: KimiSpacing.MD,
      top: KimiSpacing.SM,
      bottom: this.bottomReserveVp
    })
    .alignItems(HorizontalAlign.Start)
  }
}
