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
import { AsyncSlot } from '../../models/SettingsLoadSupport';
import {
  buildSettingsScopeKey,
  CachedSettingsScopeSnapshot,
  getCachedSettingsScope,
  updateCachedSettingsScope
} from '../../models/SettingsSubpageSessionCache';
import { SegmentedPills, SettingsInlineField } from '../common/SettingsPrimitives';
import { SettingsGroupedCard, SettingsInlineText, SettingsScrollPage } from '../common/SettingsNativeRows';
import { SettingsStateNotice } from '../common/SettingsLoadStates';
import { fillAsyncSlot, SettingsPageState } from '../common/SettingsSubpageLifecycle';
import { SettingsNoticeBanner } from '../common/SettingsNoticeBanner';
import { SettingsAsyncSection } from '../common/SettingsAsyncSection';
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

  @Local private page: SettingsPageState = new SettingsPageState((silent: boolean): void => {
    void this.loadAll(silent);
  });

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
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
        this.providerFormOpen = false;
        this.resetProviderForm();
      },
      (): void => {
        this.providers = [];
        this.providerRows = [];
        this.catalog = [];
        this.page.loadState = 'loading';
      }
    );
  }

  private hydrateFromCache(source: RemoteSourceSnapshot): boolean {
    const cached: CachedSettingsScopeSnapshot | undefined = getCachedSettingsScope(buildSettingsScopeKey(source));
    if (cached === undefined || cached.providers === undefined) {
      return false;
    }
    this.applyProvidersList(cached.providers);
    if (cached.catalog !== undefined) {
      this.catalog = cached.catalog.slice();
    }
    return true;
  }

  private applyProvidersList(providers: ProviderItem[]): void {
    this.providers = providers.slice();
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
    this.page.loadState = this.providerRows.length > 0 ? 'ready' : 'empty';
  }

  private async loadAll(silent: boolean): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (!this.page.isCurrent(source)) {
      return;
    }
    const token: number = this.page.beginLoad(silent);
    const ds: IRemoteDataSource = source.source;
    const providersSlot: AsyncSlot<ProviderItem[]> = new AsyncSlot<ProviderItem[]>();
    const catalogSlot: AsyncSlot<CatalogProviderItem[]> = new AsyncSlot<CatalogProviderItem[]>();

    await Promise.allSettled([
      fillAsyncSlot(ds.listProviders(''), providersSlot),
      fillAsyncSlot(ds.listCatalogProviders(''), catalogSlot)
    ]);
    if (!this.page.isTokenCurrent(source, token)) {
      return;
    }
    if (providersSlot.value !== undefined) {
      this.applyProvidersList(providersSlot.value);
    } else if (providersSlot.failed && this.providerRows.length === 0) {
      this.page.loadState = 'failed';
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
    this.editingModels = provider.models.map((modelId: string): ProviderModelSpec => ({
      model: modelId,
      maxContextSize: 128000
    }));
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

  private async runProviderMutation(
    source: RemoteSourceSnapshot,
    busyKey: string,
    work: () => Promise<void>,
    failureText: string
  ): Promise<void> {
    if (!this.page.isCurrent(source) || this.page.isBusy) {
      return;
    }
    this.page.beginLocalWrite();
    this.page.busyKey = busyKey;
    this.page.noticeError = false;
    try {
      await work();
    } catch (_err) {
      if (this.page.isCurrent(source)) {
        this.page.setNotice(failureText, true);
      }
    } finally {
      if (this.page.isCurrent(source)) {
        this.page.busyKey = '';
      }
    }
  }

  private commitProviders(source: RemoteSourceSnapshot, providers: ProviderItem[]): void {
    this.applyProvidersList(providers);
    updateCachedSettingsScope(buildSettingsScopeKey(source), undefined, undefined, this.providers);
    this.focus.bumpConfigMutation();
  }

  private async refreshProviders(): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    await this.runProviderMutation(source, 'refresh_providers', async (): Promise<void> => {
      const result: ProviderRefreshResult = await source.source.refreshProviders(undefined, undefined, '');
      if (!this.page.isCurrent(source)) {
        return;
      }
      const providers: ProviderItem[] = await source.source.listProviders('');
      if (!this.page.isCurrent(source)) {
        return;
      }
      this.commitProviders(source, providers);
      if (result.changed.length > 0) {
        this.page.setNotice(`已更新 ${result.changed.length} 个供应商的模型列表`);
      } else if (result.failed.length > 0) {
        this.page.setNotice(`${result.failed.length} 个供应商刷新失败`, true);
      } else {
        this.page.setNotice('供应商列表已是最新');
      }
    }, '刷新供应商失败');
  }

  private async saveProvider(): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (!this.page.isCurrent(source) || this.page.isBusy) {
      return;
    }
    const providerId: string = this.providerFormId.trim();
    if (providerId.length === 0) {
      this.page.setNotice('请填写供应商 ID', true);
      return;
    }
    const models: ProviderModelSpec[] = this.buildProviderModels();
    if (models.length === 0) {
      this.page.setNotice('请填写默认模型', true);
      return;
    }
    const request: ProviderSaveRequest = { type: this.providerFormType, models: models };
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
    const editId: string = this.editingProviderId;
    await this.runProviderMutation(source, 'save_provider', async (): Promise<void> => {
      if (editing) {
        await source.source.updateProvider(editId, request, '');
      } else {
        request.id = providerId;
        await source.source.createProvider(request, '');
      }
      if (!this.page.isCurrent(source)) {
        return;
      }
      const providers: ProviderItem[] = await source.source.listProviders('');
      if (!this.page.isCurrent(source)) {
        return;
      }
      this.commitProviders(source, providers);
      this.page.setNotice(editing ? `已更新供应商 ${providerId}` : `已添加供应商 ${providerId}`);
      this.providerFormOpen = false;
      this.resetProviderForm();
    }, '供应商保存失败');
  }

  private async deleteProvider(providerId: string, source: RemoteSourceSnapshot): Promise<void> {
    await this.runProviderMutation(source, `delete_provider:${providerId}`, async (): Promise<void> => {
      await source.source.deleteProvider(providerId, '');
      if (!this.page.isCurrent(source)) {
        return;
      }
      this.commitProviders(source, this.providers.filter((item: ProviderItem): boolean => item.id !== providerId));
      this.page.setNotice(`已删除供应商 ${providerId}`);
    }, `删除供应商 ${providerId} 失败`);
  }

  private confirmDeleteProvider(provider: ProviderItem): void {
    const source: RemoteSourceSnapshot = this.page.source;
    this.getUIContext().showAlertDialog({
      title: '删除供应商',
      message: `确定要删除 ${provider.id} 吗？`,
      autoCancel: true,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: this.palette.dangerRed,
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
            enabledState: !this.page.isBusy,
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
    SettingsScrollPage({ isDark: this.focus.isDarkTheme(), bottomReserveVp: this.bottomReserveVp }) {
      SettingsNoticeBanner({
          noticeText: this.page.noticeText,
          isError: this.page.noticeError,
          isDark: this.focus.isDarkTheme(),
          onDismiss: (): void => {
            this.page.clearNotice();
          }
        })

        Row({ space: KimiSpacing.XS }) {
          SettingsInlineText({
            label: this.page.busyKey === 'refresh_providers' ? '刷新中…' : '刷新',
            isDark: this.focus.isDarkTheme(),
            enabledState: !this.page.isBusy,
            onTap: (): void => {
              void this.refreshProviders();
            }
          })
          SettingsInlineText({
            label: this.providerFormOpen ? '收起表单' : '添加供应商',
            tone: 'primary',
            isDark: this.focus.isDarkTheme(),
            enabledState: !this.page.isBusy,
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

        SettingsAsyncSection({
          state: this.page.loadState,
          isEmpty: this.providerRows.length === 0,
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode,
          wrapInCard: true,
          skeletonRows: 2,
          loadingHint: '正在读取供应商…',
          failedTitle: '供应商列表加载失败',
          failedHint: '电脑休眠或网络中断时会出现；可重试。',
          emptyTitle: '还没有配置供应商',
          emptyHint: '可从下方目录快速添加，或手动填写供应商信息。',
          onRetry: (): void => {
            void this.loadAll(false);
          }
        }) {
          Column({ space: KimiSpacing.XS }) {
            ForEach(this.providerRows, (row: ProviderRow) => {
              ProviderRowItem({
                row: row,
                isDark: this.focus.isDarkTheme(),
                busy: this.page.isBusy,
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
                .fontColor([this.palette.textTertiary])
                .rotate({ angle: this.catalogExpanded ? 0 : -90 })
                .animation({ curve: MotionCurves.springMicro() })
              Text('供应商目录')
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.textSecondary)
                .layoutWeight(1)
              Text(`${this.catalog.length} 个预设`)
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontColor(this.palette.textTertiary)
            }
            .width('100%')
            .constraintSize({ minHeight: KimiRowHeight.REGULAR })
            .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM })
            .borderRadius(KimiRadiusScale.SMALL)
            .alignItems(VerticalAlign.Center)
            .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme(), this.palette.surfaceSubtle))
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
                    .fontColor(this.palette.textPrimary)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(KimiRadiusScale.PILL)
                    .backgroundColor(this.palette.surfaceSubtle)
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
  }
}
