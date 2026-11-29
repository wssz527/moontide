import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  CatalogProviderItem,
  DataSourceProvider,
  getWorkspaceFocusStore,
  IRemoteDataSource,
  ProviderItem,
  ProviderModelSpec,
  ProviderRefreshResult,
  ProviderSaveRequest,
  ProviderWireType,
  RemoteSourceSnapshot,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { SegmentedOption } from '../../models/SettingsUiTypes';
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
import { SegmentedPills, SettingsInlineField } from '../common/SettingsPrimitives';
import { SettingsGroupedCard, SettingsInlineText } from '../common/SettingsNativeRows';
import { SettingsSkeletonRows, SettingsStateNotice } from '../common/SettingsLoadStates';
import { ProviderRow, ProviderRowItem } from './DefaultsSubpageRows';

const PROVIDER_WIRE_OPTIONS: SegmentedOption[] = [
  { value: 'kimi', label: 'kimi' },
  { value: 'openai', label: 'openai' },
  { value: 'anthropic', label: 'claude' },
  { value: 'google-genai', label: 'gemini' }
];

@ComponentV2
export struct ProvidersSubpage {
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Local private providers: ProviderItem[] = [];
  @Local private providerRows: ProviderRow[] = [];
  @Local private catalog: CatalogProviderItem[] = [];
  @Local private providersState: SettingsLoadState = 'loading';
  @Local private catalogFailed: boolean = false;
  @Local private catalogExpanded: boolean = false;

  @Local private providerFormOpen: boolean = false;
  @Local private providerFormId: string = '';
  @Local private providerFormType: ProviderWireType = 'kimi';
  @Local private providerFormBaseUrl: string = '';
  @Local private providerFormDefaultModel: string = '';
  @Local private providerFormApiKey: string = '';
  @Local private editingProviderId: string = '';
  @Local private editingModels: ProviderModelSpec[] = [];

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
      this.noticeText = '';
      this.noticeError = false;
      this.providerFormOpen = false;
      this.resetProviderForm();
      if (!this.hydrateFromCache(this.pageSource)) {
        this.providers = [];
        this.providerRows = [];
        this.catalog = [];
        this.providersState = 'loading';
      }
    }
    this.loadToken += 1;
    this.reload.schedule();
  }

  private hydrateFromCache(source: RemoteSourceSnapshot): boolean {
    const cached: CachedSettingsScopeSnapshot | undefined = getCachedSettingsScope(buildSettingsScopeKey(source));
    if (cached === undefined || cached.providers === undefined) {
      return false;
    }
    this.providers = cached.providers.slice();
    this.syncProviderRows();
    this.providersState = this.providerRows.length > 0 ? 'ready' : 'empty';
    if (cached.catalog !== undefined) {
      this.catalog = cached.catalog.slice();
    }
    return true;
  }

  private beginLocalWrite(): void {
    this.loadToken += 1;
    this.reload.cancel();
  }

  private async loadAll(silent: boolean): Promise<void> {
    this.loadToken += 1;
    const token: number = this.loadToken;
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source)) {
      return;
    }
    if (!silent && this.providersState !== 'ready') {
      this.providersState = 'loading';
    }
    const ds: IRemoteDataSource = source.source;
    const providersSlot: AsyncSlot<ProviderItem[]> = new AsyncSlot<ProviderItem[]>();
    const catalogSlot: AsyncSlot<CatalogProviderItem[]> = new AsyncSlot<CatalogProviderItem[]>();

    await Promise.allSettled([
      ds.listProviders('')
        .then((value: ProviderItem[]): void => {
          providersSlot.value = value;
        })
        .catch((): void => {
          providersSlot.failed = true;
        }),
      ds.listCatalogProviders('')
        .then((value: CatalogProviderItem[]): void => {
          catalogSlot.value = value;
        })
        .catch((): void => {
          catalogSlot.failed = true;
        })
    ]);
    if (!this.isCurrent(source) || token !== this.loadToken) {
      return;
    }
    if (providersSlot.value !== undefined) {
      this.providers = providersSlot.value.slice();
      this.syncProviderRows();
      this.providersState = this.providerRows.length > 0 ? 'ready' : 'empty';
    } else if (providersSlot.failed && this.providerRows.length === 0) {
      this.providersState = 'failed';
    }
    if (catalogSlot.value !== undefined) {
      this.catalog = catalogSlot.value.slice();
      this.catalogFailed = false;
    } else if (catalogSlot.failed && this.catalog.length === 0) {
      this.catalogFailed = true;
    }
    if (providersSlot.value !== undefined || catalogSlot.value !== undefined) {
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, undefined, providersSlot.value, catalogSlot.value);
    }
  }

  private syncProviderRows(): void {
    const previous: ProviderRow[] = this.providerRows;
    const next: ProviderRow[] = [];
    this.providers.forEach((provider: ProviderItem): void => {
      const existing: ProviderRow | undefined = previous.find(
        (row: ProviderRow): boolean => row.key === provider.id
      );
      if (existing !== undefined) {
        existing.apply(provider);
        next.push(existing);
      } else {
        next.push(new ProviderRow(provider));
      }
    });
    this.providerRows = next;
  }

  private resolveWireType(raw: string): ProviderWireType {
    if (raw === 'openai' || raw === 'openai_responses' || raw === 'anthropic' ||
      raw === 'bedrock' || raw === 'google-genai' || raw === 'vertexai') {
      return raw;
    }
    return 'kimi';
  }

  private resetProviderForm(): void {
    this.editingProviderId = '';
    this.editingModels = [];
    this.providerFormId = '';
    this.providerFormType = 'kimi';
    this.providerFormBaseUrl = '';
    this.providerFormDefaultModel = '';
    this.providerFormApiKey = '';
  }

  private beginCreateProvider(preset?: CatalogProviderItem): void {
    this.resetProviderForm();
    if (preset !== undefined) {
      this.providerFormId = preset.id;
      this.providerFormType = preset.wireType;
      this.providerFormBaseUrl = preset.baseUrl ?? '';
      this.providerFormDefaultModel = preset.models.length > 0 ? preset.models[0].model : '';
    }
    this.providerFormOpen = true;
  }

  private beginEditProvider(provider: ProviderItem): void {
    this.editingProviderId = provider.id;
    this.editingModels = provider.models.map((modelId: string): ProviderModelSpec => {
      const spec: ProviderModelSpec = { model: modelId, maxContextSize: 128000 };
      return spec;
    });
    this.providerFormId = provider.id;
    this.providerFormType = this.resolveWireType(provider.type);
    this.providerFormBaseUrl = provider.baseUrl ?? '';
    this.providerFormDefaultModel = provider.defaultModel ?? (provider.models.length > 0 ? provider.models[0] : '');
    this.providerFormApiKey = '';
    this.providerFormOpen = true;
  }

  private buildProviderModels(): ProviderModelSpec[] {
    const model: string = this.providerFormDefaultModel.trim();
    if (this.editingProviderId.length > 0 && this.editingModels.length > 0) {
      if (model.length === 0) {
        return this.editingModels.slice();
      }
      const kept: ProviderModelSpec[] = this.editingModels.slice();
      if (!kept.some((item: ProviderModelSpec): boolean => item.model === model)) {
        kept.push({ model: model, maxContextSize: 128000 });
      }
      return kept;
    }
    return model.length > 0 ? [{ model: model, maxContextSize: 128000 }] : [];
  }

  private async refreshProviders(): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source) || this.busyKey.length > 0) {
      return;
    }
    this.beginLocalWrite();
    this.busyKey = 'refresh_providers';
    this.noticeError = false;
    try {
      const result: ProviderRefreshResult = await source.source.refreshProviders(undefined, undefined, '');
      if (!this.isCurrent(source)) {
        return;
      }
      const providers: ProviderItem[] = await source.source.listProviders('');
      if (!this.isCurrent(source)) {
        return;
      }
      this.providers = providers.slice();
      this.syncProviderRows();
      this.providersState = this.providerRows.length > 0 ? 'ready' : 'empty';
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, undefined, providers);
      this.focus.bumpConfigMutation();
      if (result.changed.length > 0) {
        this.noticeText = `已更新 ${result.changed.length} 个供应商的模型列表`;
      } else if (result.failed.length > 0) {
        this.noticeError = true;
        this.noticeText = `${result.failed.length} 个供应商刷新失败`;
      } else {
        this.noticeText = '供应商列表已是最新';
      }
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.noticeError = true;
        this.noticeText = '刷新供应商失败';
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyKey = '';
      }
    }
  }

  private async saveProvider(): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source) || this.busyKey.length > 0) {
      return;
    }
    const providerId: string = this.providerFormId.trim();
    if (providerId.length === 0) {
      this.noticeError = true;
      this.noticeText = '请填写供应商 ID';
      return;
    }
    const models: ProviderModelSpec[] = this.buildProviderModels();
    if (models.length === 0) {
      this.noticeError = true;
      this.noticeText = '请填写默认模型';
      return;
    }
    const request: ProviderSaveRequest = {
      type: this.providerFormType,
      models: models
    };
    if (this.providerFormBaseUrl.trim().length > 0) {
      request.baseUrl = this.providerFormBaseUrl.trim();
    }
    if (this.providerFormDefaultModel.trim().length > 0) {
      request.defaultModel = this.providerFormDefaultModel.trim();
    }
    if (this.providerFormApiKey.trim().length > 0) {
      request.apiKey = this.providerFormApiKey.trim();
    }
    const editing: boolean = this.editingProviderId.length > 0;
    this.beginLocalWrite();
    this.busyKey = 'save_provider';
    this.noticeError = false;
    try {
      if (editing) {
        await source.source.updateProvider(this.editingProviderId, request, '');
      } else {
        request.id = providerId;
        await source.source.createProvider(request, '');
      }
      if (!this.isCurrent(source)) {
        return;
      }
      const providers: ProviderItem[] = await source.source.listProviders('');
      if (!this.isCurrent(source)) {
        return;
      }
      this.providers = providers.slice();
      this.syncProviderRows();
      this.providersState = this.providerRows.length > 0 ? 'ready' : 'empty';
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, undefined, providers);
      this.focus.bumpConfigMutation();
      this.noticeText = editing ? `已更新供应商 ${providerId}` : `已添加供应商 ${providerId}`;
      this.providerFormOpen = false;
      this.resetProviderForm();
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.noticeError = true;
        this.noticeText = '供应商保存失败';
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyKey = '';
      }
    }
  }

  private async deleteProvider(providerId: string, source: RemoteSourceSnapshot): Promise<void> {
    if (!this.isCurrent(source) || this.busyKey.length > 0) {
      return;
    }
    this.beginLocalWrite();
    this.busyKey = `delete_provider:${providerId}`;
    this.noticeError = false;
    try {
      await source.source.deleteProvider(providerId, '');
      if (!this.isCurrent(source)) {
        return;
      }
      this.providers = this.providers.filter((item: ProviderItem): boolean => item.id !== providerId);
      this.syncProviderRows();
      this.providersState = this.providerRows.length > 0 ? 'ready' : 'empty';
      updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, undefined, this.providers);
      this.focus.bumpConfigMutation();
      this.noticeText = `已删除供应商 ${providerId}`;
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.noticeError = true;
        this.noticeText = `删除供应商 ${providerId} 失败`;
      }
    } finally {
      if (this.isCurrent(source)) {
        this.busyKey = '';
      }
    }
  }

  private confirmDeleteProvider(provider: ProviderItem): void {
    const source: RemoteSourceSnapshot = this.pageSource;
    this.getUIContext().showAlertDialog({
      title: '删除供应商',
      message: `确定要删除 ${provider.id} 吗？`,
      autoCancel: true,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: this.palette().dangerRed,
        action: () => {
          void this.deleteProvider(provider.id, source);
        }
      }
    });
  }

  @Builder
  private renderProviderForm(): void {
    SettingsGroupedCard({
      groupTitle: this.editingProviderId.length > 0 ? `编辑 ${this.editingProviderId}` : '添加供应商',
      isDark: this.focus.isDarkTheme(),
      isModalMode: this.isModalMode
    }) {
      Column({ space: KimiSpacing.XS }) {
        SegmentedPills({
          options: PROVIDER_WIRE_OPTIONS,
          selectedValue: this.providerFormType,
          isDark: this.focus.isDarkTheme(),
          compact: true,
          embeddedInCard: true,
          onSelect: (value: string): void => {
            this.providerFormType = this.resolveWireType(value);
          }
        })
        SettingsInlineField({
          fieldLabel: '供应商 ID',
          placeholder: 'kimi',
          fieldValue: this.providerFormId,
          isDark: this.focus.isDarkTheme(),
          enabledState: this.editingProviderId.length === 0,
          onValueChange: (value: string): void => {
            this.providerFormId = value;
          }
        })
        SettingsInlineField({
          fieldLabel: 'API Base URL',
          placeholder: 'https://api.kimi.com/coding',
          fieldValue: this.providerFormBaseUrl,
          isDark: this.focus.isDarkTheme(),
          onValueChange: (value: string): void => {
            this.providerFormBaseUrl = value;
          }
        })
        SettingsInlineField({
          fieldLabel: '默认模型',
          placeholder: 'kimi-k3.1-pro',
          fieldValue: this.providerFormDefaultModel,
          isDark: this.focus.isDarkTheme(),
          onValueChange: (value: string): void => {
            this.providerFormDefaultModel = value;
          }
        })
        SettingsInlineField({
          fieldLabel: 'API Key（可选）',
          placeholder: 'sk-...',
          fieldValue: this.providerFormApiKey,
          isDark: this.focus.isDarkTheme(),
          sensitive: true,
          onValueChange: (value: string): void => {
            this.providerFormApiKey = value;
          }
        })
        Row({ space: KimiSpacing.XS }) {
          SettingsInlineText({
            label: this.editingProviderId.length > 0 ? '保存修改' : '保存',
            tone: 'primary',
            isDark: this.focus.isDarkTheme(),
            enabledState: this.busyKey.length === 0,
            onTap: (): void => {
              void this.saveProvider();
            }
          })
          SettingsInlineText({
            label: '取消',
            isDark: this.focus.isDarkTheme(),
            onTap: (): void => {
              this.providerFormOpen = false;
              this.resetProviderForm();
            }
          })
          Blank()
        }
        .width('100%')
        .padding({ top: 4 })
      }
      .width('100%')
      .padding(14)
    }
  }

  build() {
    Scroll() {
      Column({ space: KimiSpacing.MD }) {
        if (this.noticeText.length > 0) {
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

        Row({ space: KimiSpacing.XS }) {
          SettingsInlineText({
            label: this.busyKey === 'refresh_providers' ? '刷新中…' : '刷新',
            isDark: this.focus.isDarkTheme(),
            enabledState: this.busyKey.length === 0,
            onTap: (): void => {
              void this.refreshProviders();
            }
          })
          SettingsInlineText({
            label: this.providerFormOpen ? '收起表单' : '添加供应商',
            tone: 'primary',
            isDark: this.focus.isDarkTheme(),
            enabledState: this.busyKey.length === 0,
            onTap: (): void => {
              if (this.providerFormOpen) {
                this.providerFormOpen = false;
                this.resetProviderForm();
              } else {
                this.beginCreateProvider();
              }
            }
          })
          Blank()
        }
        .width('100%')

        if (this.providerFormOpen) {
          this.renderProviderForm()
        }

        if (this.providersState === 'loading') {
          SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
            SettingsSkeletonRows({
              rowCount: 2,
              isDark: this.focus.isDarkTheme(),
              hint: '正在读取供应商…'
            })
          }
        } else if (this.providersState === 'failed') {
          SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
            SettingsStateNotice({
              state: 'failed',
              isDark: this.focus.isDarkTheme(),
              failedTitle: '供应商列表加载失败',
              failedHint: '电脑休眠或网络中断时会出现；可重试。',
              onRetry: (): void => {
                void this.loadAll(false);
              }
            })
          }
        } else if (this.providerRows.length === 0) {
          SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
            SettingsStateNotice({
              state: 'empty',
              isDark: this.focus.isDarkTheme(),
              emptyTitle: '还没有配置供应商',
              emptyHint: '可从下方目录快速添加，或手动填写供应商信息。'
            })
          }
        } else {
          Column({ space: KimiSpacing.XS }) {
            ForEach(this.providerRows, (row: ProviderRow) => {
              ProviderRowItem({
                row: row,
                isDark: this.focus.isDarkTheme(),
                busy: this.busyKey.length > 0,
                onEdit: (target: ProviderRow): void => {
                  this.beginEditProvider(target.provider);
                },
                onDelete: (target: ProviderRow): void => {
                  this.confirmDeleteProvider(target.provider);
                }
              })
            }, (row: ProviderRow) => row.key)
          }
          .width('100%')
        }

        if (this.catalogFailed) {
          SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
            SettingsStateNotice({
              state: 'failed',
              isDark: this.focus.isDarkTheme(),
              failedTitle: '供应商目录加载失败',
              failedHint: '不影响已配置的供应商；可重试。',
              onRetry: (): void => {
                void this.loadAll(false);
              }
            })
          }
        }

        if (this.catalog.length > 0) {
          Column({ space: KimiSpacing.XS }) {
            Row({ space: KimiSpacing.XS }) {
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(scaleChromeFontSize(12, this.prefs.appFontScale))
                .fontColor([this.palette().textTertiary])
                .rotate({ angle: this.catalogExpanded ? 0 : -90 })
                .animation({ curve: MotionCurves.springMicro() })
              Text('供应商目录')
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textSecondary)
                .layoutWeight(1)
              Text(`${this.catalog.length} 个预设`)
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontColor(this.palette().textTertiary)
            }
            .width('100%')
            .constraintSize({ minHeight: KimiRowHeight.REGULAR })
            .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM })
            .borderRadius(KimiRadiusScale.SMALL)
            .alignItems(VerticalAlign.Center)
            .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme(), this.palette().surfaceSubtle))
            .accessibilityText(`供应商目录，${this.catalogExpanded ? '收起' : '展开'}`)
            .onClick((): void => {
              this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, (): void => {
                this.catalogExpanded = !this.catalogExpanded;
              });
            })

            if (this.catalogExpanded) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.catalog, (item: CatalogProviderItem) => {
                  Text(`+ ${item.name}`)
                    .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                    .fontColor(this.palette().textPrimary)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(KimiRadiusScale.PILL)
                    .backgroundColor(this.palette().surfaceSubtle)
                    .margin({ right: 6, bottom: 6 })
                    .onClick(() => {
                      this.beginCreateProvider(item);
                    })
                }, (item: CatalogProviderItem) => item.id)
              }
              .width('100%')
            }
          }
          .width('100%')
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
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Top)
  }
}
