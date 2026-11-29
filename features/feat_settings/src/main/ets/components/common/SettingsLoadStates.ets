import {
  getKimiPalette,
  KimiColorPalette,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { SettingsLoadState } from '../../models/SettingsLoadSupport';

const SKELETON_BAR_HEIGHT: number = 10;
const SKELETON_BAR_RADIUS: number = 5;

@ComponentV2
export struct SettingsSkeletonRows {
  @Param rowCount: number = 3;
  @Param isDark: boolean = false;
  @Param hint: string = '正在加载…';

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private indices(): number[] {
    const rows: number[] = [];
    for (let index: number = 0; index < this.rowCount; index++) {
      rows.push(index);
    }
    return rows;
  }

  build() {
    Column({ space: 0 }) {
      if (this.hint.length > 0) {
        Row({ space: 6 }) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(this.palette().textTertiary)
          Text(this.hint)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 2 })
        .alignItems(VerticalAlign.Center)
      }

      ForEach(this.indices(), (index: number) => {
        Row({ space: KimiSpacing.SM }) {
          Row()
            .width(index % 2 === 0 ? 132 : 108)
            .height(SKELETON_BAR_HEIGHT)
            .borderRadius(SKELETON_BAR_RADIUS)
            .backgroundColor(this.palette().surfaceHover)
          Blank()
          Row()
            .width(44)
            .height(SKELETON_BAR_HEIGHT)
            .borderRadius(SKELETON_BAR_RADIUS)
            .backgroundColor(this.palette().surfaceHover)
        }
        .width('100%')
        .constraintSize({ minHeight: KimiRowHeight.REGULAR })
        .padding({ left: 16, right: 16 })
        .alignItems(VerticalAlign.Center)
      }, (index: number) => `settings-skeleton-${index}`)
    }
    .width('100%')
  }
}

@ComponentV2
export struct SettingsStateNotice {
  @Param state: SettingsLoadState = 'ready';
  @Param isDark: boolean = false;
  @Param skeletonRows: number = 3;
  @Param loadingHint: string = '正在加载…';
  @Param emptyTitle: string = '';
  @Param emptyHint: string = '';
  @Param failedTitle: string = '加载失败';
  @Param failedHint: string = '';
  @Param retryLabel: string = '重试';
  @Param onRetry?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    if (this.state === 'loading') {
      SettingsSkeletonRows({
        rowCount: this.skeletonRows,
        isDark: this.isDark,
        hint: this.loadingHint
      })
    } else if (this.state === 'failed') {
      Column({ space: 4 }) {
        Text(this.failedTitle)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().warningAmber)
          .width('100%')
        if (this.failedHint.length > 0) {
          Text(this.failedHint)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .width('100%')
        }
        if (this.onRetry !== undefined) {
          Text(this.retryLabel)
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
            .padding({ top: 4, bottom: 4 })
            .onClick(() => {
              if (this.onRetry !== undefined) {
                this.onRetry();
              }
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .alignItems(HorizontalAlign.Start)
    } else if (this.state === 'empty') {
      Column({ space: 4 }) {
        Text(this.emptyTitle)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
        if (this.emptyHint.length > 0) {
          Text(this.emptyHint)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .alignItems(HorizontalAlign.Start)
    }
  }
}
