import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { SshConfigAlias, SshHostItem } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { sshStatusLabel, sshStatusTone, SettingsTone } from '../../models/SettingsUiTypes';
import { SettingsStatusBadge } from '../common/SettingsPrimitives';
import { SettingsInlineText } from '../common/SettingsNativeRows';

@ObservedV2
export class SshHostRow {
  readonly key: string;
  host: SshHostItem;
  @Trace name: string = '';
  @Trace address: string = '';
  @Trace statusLabel: string = '';
  @Trace statusTone: SettingsTone = 'neutral';

  constructor(host: SshHostItem) {
    this.key = host.id;
    this.host = host;
    this.apply(host);
  }

  apply(host: SshHostItem): void {
    this.host = host;
    this.name = host.name.length > 0 ? host.name : host.host;
    this.address = host.host;
    this.statusLabel = sshStatusLabel(host.status);
    this.statusTone = sshStatusTone(host.status);
  }
}

@ComponentV2
export struct SshHostRowItem {
  @Require @Param row: SshHostRow;
  @Param isDark: boolean = false;
  @Param busy: boolean = false;
  @Param syncingProviders: boolean = false;
  @Param onConnect?: (row: SshHostRow) => void = undefined;
  @Param onTest?: (row: SshHostRow) => void = undefined;
  @Param onCopyProviders?: (row: SshHostRow) => void = undefined;
  @Param onEdit?: (row: SshHostRow) => void = undefined;
  @Param onDelete?: (row: SshHostRow) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: KimiSpacing.XS }) {
        Column({ space: 2 }) {
          Text(this.row.name)
            .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.row.address)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontFamily('HarmonyOS Sans Mono')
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

      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        Row() {
          SettingsInlineText({
            label: '连接',
            tone: 'primary',
            isDark: this.isDark,
            enabledState: !this.busy,
            onTap: (): void => {
              if (this.onConnect !== undefined) {
                this.onConnect(this.row);
              }
            }
          })
        }
        .margin({ right: KimiSpacing.XS, bottom: 4 })

        Row() {
          SettingsInlineText({
            label: '测试',
            isDark: this.isDark,
            enabledState: !this.busy,
            onTap: (): void => {
              if (this.onTest !== undefined) {
                this.onTest(this.row);
              }
            }
          })
        }
        .margin({ right: KimiSpacing.XS, bottom: 4 })

        Row({ space: 5 }) {
          if (this.syncingProviders) {
            LoadingProgress()
              .width(12)
              .height(12)
              .color(this.palette().textSecondary)
          }
          Text(this.syncingProviders ? '同步中…' : '同步供应商')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
            .fontColor(!this.busy ? this.palette().textSecondary : this.palette().textTertiary)
            .maxLines(1)
        }
        .constraintSize({ minHeight: 28 })
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.palette().surfaceSubtle)
        .opacity(!this.busy ? 1 : 0.55)
        .alignItems(VerticalAlign.Center)
        .margin({ right: KimiSpacing.XS, bottom: 4 })
        .onClick(() => {
          if (!this.busy && !this.syncingProviders && this.onCopyProviders !== undefined) {
            this.onCopyProviders(this.row);
          }
        })

        Row() {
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
        }
        .margin({ right: KimiSpacing.XS, bottom: 4 })

        Row() {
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
        }
        .margin({ right: KimiSpacing.XS, bottom: 4 })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 14, top: 12, bottom: 12 })
  }
}

@ObservedV2
export class SshAliasRow {
  readonly key: string;
  alias: SshConfigAlias;
  @Trace detail: string = '';
  @Trace imported: boolean = false;

  constructor(alias: SshConfigAlias, imported: boolean) {
    this.alias = alias;
    this.key = alias.alias;
    this.imported = imported;
    this.detail = sshAliasDetail(alias);
  }

  apply(alias: SshConfigAlias, imported: boolean): void {
    this.alias = alias;
    this.imported = imported;
    this.detail = sshAliasDetail(alias);
  }
}

export function sshAliasDetail(alias: SshConfigAlias): string {
  const parts: string[] = [];
  if (alias.user !== undefined && alias.user.length > 0) {
    parts.push(alias.user);
  }
  if (alias.hostName !== undefined && alias.hostName.length > 0) {
    parts.push(alias.hostName);
  }
  if (alias.port !== undefined) {
    parts.push(`:${alias.port}`);
  }
  return parts.join(' · ');
}

@ComponentV2
export struct SshAliasRowItem {
  @Require @Param row: SshAliasRow;
  @Param isDark: boolean = false;
  @Param busy: boolean = false;
  @Param onImport?: (row: SshAliasRow) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      Column({ space: 2 }) {
        Text(this.row.alias.alias)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.row.detail.length > 0) {
          Text(this.row.detail)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.row.imported) {
        Text('已导入')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      } else {
        SettingsInlineText({
          label: '导入',
          tone: 'primary',
          isDark: this.isDark,
          enabledState: !this.busy,
          onTap: (): void => {
            if (this.onImport !== undefined) {
              this.onImport(this.row);
            }
          }
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 44 })
    .padding({ top: KimiSpacing.XXS, bottom: KimiSpacing.XXS })
    .alignItems(VerticalAlign.Center)
    .borderRadius(KimiRadiusScale.SMALL)
  }
}
