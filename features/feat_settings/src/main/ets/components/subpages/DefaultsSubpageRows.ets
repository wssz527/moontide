import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { ModelAliasItem, ProviderItem } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  providerStatusLabel,
  providerStatusTone,
  SettingsTone
} from '../../models/SettingsUiTypes';
import { SettingsStatusBadge } from '../common/SettingsPrimitives';
import { SettingsInlineText, SettingsRadioItemRow } from '../common/SettingsNativeRows';

@ObservedV2
export class SettingsChoiceRow {
  readonly key: string;
  readonly value: string;
  model?: ModelAliasItem;
  @Trace label: string = '';
  @Trace meta: string = '';
  @Trace selected: boolean = false;

  constructor(key: string, value: string, label: string, meta: string, selected: boolean,
    model?: ModelAliasItem) {
    this.key = key;
    this.value = value;
    this.label = label;
    this.meta = meta;
    this.selected = selected;
    this.model = model;
  }
}

export function resolveModelDisplayName(models: ModelAliasItem[], modelId: string): string {
  const trimmed: string = modelId.trim();
  if (trimmed.length === 0) {
    return '';
  }
  const matched: ModelAliasItem | undefined = models.find(
    (item: ModelAliasItem): boolean => item.model === trimmed
  );
  if (matched !== undefined) {
    const display: string = matched.displayName ?? '';
    return display.length > 0 ? display : matched.model;
  }
  return trimmed;
}

@ComponentV2
export struct SettingsChoiceRowItem {
  @Require @Param row: SettingsChoiceRow;
  @Param isDark: boolean = false;
  @Param enabledState: boolean = true;
  @Param onSelect?: (row: SettingsChoiceRow) => void = undefined;

  build() {
    SettingsRadioItemRow({
      rowTitle: this.row.label,
      rowMeta: this.row.meta,
      selected: this.row.selected,
      isDark: this.isDark,
      enabledState: this.enabledState,
      onSelect: (): void => {
        if (this.onSelect !== undefined) {
          this.onSelect(this.row);
        }
      }
    })
  }
}

@ObservedV2
export class ProviderRow {
  readonly key: string;
  @Trace label: string = '';
  @Trace meta: string = '';
  @Trace statusLabel: string = '';
  @Trace statusTone: SettingsTone = 'neutral';
  provider: ProviderItem;

  constructor(provider: ProviderItem) {
    this.key = provider.id;
    this.provider = provider;
    this.apply(provider);
  }

  apply(provider: ProviderItem): void {
    this.provider = provider;
    this.label = provider.id;
    this.meta = `${provider.type} · ${provider.models.length} 个模型`;
    this.statusLabel = providerStatusLabel(provider.status);
    this.statusTone = providerStatusTone(provider.status);
  }
}

@ComponentV2
export struct ProviderRowItem {
  @Require @Param row: ProviderRow;
  @Param isDark: boolean = false;
  @Param busy: boolean = false;
  @Param onEdit?: (row: ProviderRow) => void = undefined;
  @Param onDelete?: (row: ProviderRow) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: KimiSpacing.XS }) {
        Column({ space: 2 }) {
          Text(this.row.label)
            .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.row.meta)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SettingsStatusBadge({
          label: this.row.statusLabel,
          tone: this.row.statusTone,
          isDark: this.isDark
        })
      }
      .width('100%')

      Row({ space: KimiSpacing.XS }) {
        SettingsInlineText({
          label: '编辑',
          isDark: this.isDark,
          enabledState: !this.busy,
          onTap: (): void => {
            if (this.onEdit !== undefined) {
              this.onEdit(this.row);
            }
          }
        })
        SettingsInlineText({
          label: '删除',
          tone: 'danger',
          isDark: this.isDark,
          enabledState: !this.busy,
          onTap: (): void => {
            if (this.onDelete !== undefined) {
              this.onDelete(this.row);
            }
          }
        })
        Blank()
      }
      .width('100%')
    }
    .width('100%')
    .padding(12)
    .borderRadius(KimiRadiusScale.MEDIUM)
    .backgroundColor(this.palette().surfaceSubtle)
  }
}
