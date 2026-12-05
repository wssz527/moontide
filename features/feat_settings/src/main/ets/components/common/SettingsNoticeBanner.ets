import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';

@ComponentV2
export struct SettingsNoticeBanner {
  @Param savingText: string = '';
  @Param noticeText: string = '';
  @Param isError: boolean = false;
  @Param isDark: boolean = false;
  @Param embeddedInCard: boolean = false;
  @Param onDismiss?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    if (this.savingText.length > 0) {
      Row({ space: KimiSpacing.XS }) {
        LoadingProgress()
          .width(14)
          .height(14)
          .color(this.palette.textSecondary)
        Text(this.savingText)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette.textSecondary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .borderRadius(KimiRadiusScale.SMALL)
      .backgroundColor(this.palette.surfaceSubtle)
      .alignItems(VerticalAlign.Center)
    } else if (this.noticeText.length > 0) {
      if (this.embeddedInCard) {
        Text(this.noticeText)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.isError ? this.palette.warningAmber : this.palette.textTertiary)
          .width('100%')
          .padding({ left: 16, right: 16, top: 2, bottom: 8 })
      } else {
        Row({ space: KimiSpacing.XS }) {
          Text(this.noticeText)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.isError ? this.palette.warningAmber : this.palette.textSecondary)
            .layoutWeight(1)
          if (this.onDismiss !== undefined) {
            Text('关闭')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette.accentLink)
              .onClick((): void => {
                if (this.onDismiss !== undefined) {
                  this.onDismiss();
                }
              })
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .borderRadius(KimiRadiusScale.SMALL)
        .backgroundColor(this.isError ? this.palette.warningAmberSoft : this.palette.surfaceSubtle)
        .alignItems(VerticalAlign.Center)
      }
    }
  }
}
