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
import { AppPreferencesStore, getAppPreferencesStore, RelayAccountSlot } from '@kimi/core_storage';
import { relayRegionLabel } from '../../models/SettingsUiTypes';
import { SettingsStatusBadge } from '../common/SettingsPrimitives';
import { settingsRowPressFeedback } from '../common/SettingsNativeRows';

export function relayAccountKey(account: RelayAccountSlot): string {
  return `${account.region}-${account.id}`;
}

function accountLabel(account: RelayAccountSlot): string {
  if (account.displayName.length > 0) {
    return account.displayName;
  }
  if (account.userId.length > 0) {
    return account.userId;
  }
  return `${relayRegionLabel(account.region)}账号 ${account.id}`;
}

function accountDetail(account: RelayAccountSlot, active: boolean): string {
  const parts: string[] = [relayRegionLabel(account.region)];
  parts.push(active ? '当前使用' : '点击切换');
  if (account.lastDeviceAlias.length > 0) {
    parts.push(account.lastDeviceAlias);
  }
  return parts.join(' · ');
}

@ObservedV2
export class RelayAccountRow {
  readonly key: string;
  account: RelayAccountSlot;
  @Trace label: string = '';
  @Trace detail: string = '';
  @Trace active: boolean = false;
  @Trace busy: boolean = false;

  constructor(account: RelayAccountSlot, active: boolean, busy: boolean) {
    this.account = account;
    this.key = relayAccountKey(account);
    this.label = accountLabel(account);
    this.detail = accountDetail(account, active);
    this.active = active;
    this.busy = busy;
  }

  apply(account: RelayAccountSlot, active: boolean, busy: boolean): void {
    this.account = account;
    this.active = active;
    this.busy = busy;
    this.label = accountLabel(account);
    this.detail = accountDetail(account, active);
  }
}

@ComponentV2
export struct RelayAccountRowItem {
  @Require @Param row: RelayAccountRow;
  @Param isDark: boolean = false;
  @Param onTap?: (row: RelayAccountRow) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: KimiSpacing.SM }) {
      Column({ space: 3 }) {
        Text(this.row.label)
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
          .fontWeight(this.row.active ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.row.detail)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.row.active) {
        SettingsStatusBadge({
          label: '当前',
          tone: 'brand',
          isDark: this.isDark
        })
      } else if (this.row.busy) {
        LoadingProgress()
          .width(14)
          .height(14)
          .color(this.palette().textTertiary)
        Text('切换中…')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      } else {
        Text('切换')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().accentLink)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
    .attributeModifier(settingsRowPressFeedback(this.isDark))
    .hoverEffect(HoverEffect.None)
    .onClick(() => {
      if (this.onTap !== undefined) {
        this.onTap(this.row);
      }
    })
  }
}
