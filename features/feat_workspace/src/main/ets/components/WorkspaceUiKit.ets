import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { resolveToneColor, resolveToneSoftColor, WorkspaceTone } from './WorkspaceModels';

@ComponentV2
export struct WsChip {
  @Param label: string = '';
  @Param selected: boolean = false;
  @Param tone: WorkspaceTone = 'neutral';
  @Param isDark: boolean = false;
  @Param dense: boolean = false;
  @Param isEnabled: boolean = true;
  @Param onTap?: () => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  build() {
    Text(this.label)
      .fontSize(scaleChromeFontSize(this.dense ? KimiTypography.MICRO : KimiTypography.CAPTION, this.prefs.appFontScale))
      .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.selected ? this.resolveSelectedText() : this.palette().textSecondary)
      .padding({
        left: this.dense ? 9 : 12,
        right: this.dense ? 9 : 12,
        top: this.dense ? 4 : 5,
        bottom: this.dense ? 4 : 5
      })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.selected
        ? this.resolveSelectedBg()
        : this.palette().surfaceSubtle)
      .opacity(this.isEnabled ? 1 : 0.45)
      .animation({ curve: MotionCurves.springMicro() })
      .onClick(() => {
        if (this.isEnabled && this.onTap !== undefined) {
          this.onTap();
        }
      })
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private resolveSelectedBg(): string {
    if (this.tone === 'neutral') {
      return this.palette().primaryBrand;
    }
    return resolveToneSoftColor(this.tone, this.palette());
  }

  private resolveSelectedText(): string {
    if (this.tone === 'neutral') {
      return this.palette().primaryOnBrand;
    }
    return resolveToneColor(this.tone, this.palette());
  }
}

@ComponentV2
export struct WsBadge {
  @Param label: string = '';
  @Param tone: WorkspaceTone = 'neutral';
  @Param isDark: boolean = false;
  @Param solid: boolean = false;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  build() {
    Text(this.label)
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
      .fontWeight(FontWeight.Medium)
      .fontColor(this.solid
        ? this.palette().primaryOnBrand
        : resolveToneColor(this.tone, this.palette()))
      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.solid
        ? resolveToneColor(this.tone, this.palette())
        : resolveToneSoftColor(this.tone, this.palette()))
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }
}

@ComponentV2
export struct WsActionButton {
  @Param label: string = '';
  @Param tone: WorkspaceTone = 'neutral';
  @Param isDark: boolean = false;
  @Param filled: boolean = false;
  @Param isEnabled: boolean = true;
  @Param compact: boolean = false;
  @Param onTap?: () => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  build() {
    Text(this.label)
      .fontSize(scaleChromeFontSize(this.compact ? KimiTypography.MICRO : KimiTypography.CAPTION, this.prefs.appFontScale))
      .fontWeight(FontWeight.Medium)
      .fontColor(this.resolveTextColor())
      .textAlign(TextAlign.Center)
      .padding({
        left: this.compact ? 10 : 14,
        right: this.compact ? 10 : 14,
        top: this.compact ? 5 : 6,
        bottom: this.compact ? 5 : 6
      })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.resolveBgColor())
      .opacity(this.isEnabled ? 1 : 0.4)
      .animation({ curve: MotionCurves.springMicro() })
      .onClick(() => {
        if (this.isEnabled && this.onTap !== undefined) {
          this.onTap();
        }
      })
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private resolveTextColor(): string {
    if (this.filled) {
      return this.tone === 'blue'
        ? this.palette().accentOnPrimary
        : this.palette().primaryOnBrand;
    }
    if (this.tone === 'neutral') {
      return this.palette().textPrimary;
    }
    return this.tone === 'blue'
      ? this.palette().accentLink
      : resolveToneColor(this.tone, this.palette());
  }

  private resolveBgColor(): string {
    if (this.filled) {
      if (this.tone === 'neutral') {
        return this.palette().primaryBrand;
      }
      return this.tone === 'blue'
        ? this.palette().accentPrimary
        : resolveToneColor(this.tone, this.palette());
    }
    if (this.tone === 'neutral') {
      return this.palette().surfaceSubtle;
    }
    return resolveToneSoftColor(this.tone, this.palette());
  }
}

@ComponentV2
export struct WsSectionHeader {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param isDark: boolean = false;
  @Param trailingLabel: string = '';
  @Param onTrailingTap?: () => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  build() {
    Row({ space: KimiSpacing.XS }) {
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.trailingLabel.length > 0) {
        Text(this.trailingLabel)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentLink)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .onClick(() => {
            if (this.onTrailingTap !== undefined) {
              this.onTrailingTap();
            }
          })
      }
    }
    .width('100%')
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }
}

// 中性提示卡：用于「未登录 / 未选择电脑 / 非 Git 仓库 / 空目录」等非故障状态，
// 与 StatusPlaceholderCard 的 error 语义（红色「连接异常」）严格区分。
@ComponentV2
export struct WsNoticeCard {
  @Param badgeLabel: string = '';
  @Param badgeTone: WorkspaceTone = 'neutral';
  @Param title: string = '';
  @Param description: string = '';
  @Param hint: string = '';
  @Param actionLabel: string = '';
  @Param isDark: boolean = false;
  @Param onAction?: () => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      if (this.badgeLabel.length > 0) {
        Text(this.badgeLabel)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(resolveToneColor(this.badgeTone, this.palette()))
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(resolveToneSoftColor(this.badgeTone, this.palette()))
      }

      Text(this.title)
        .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
        .width('100%')

      if (this.description.length > 0) {
        Text(this.description)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .width('100%')
      }

      if (this.hint.length > 0) {
        Text(this.hint)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .width('100%')
      }

      if (this.actionLabel.length > 0) {
        Text(this.actionLabel)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentLink)
          .padding({ left: 12, right: 12, top: 5, bottom: 5 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .onClick(() => {
            if (this.onAction !== undefined) {
              this.onAction();
            }
          })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.SM)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }
}

@ComponentV2
export struct WsSegmentedSwitch {
  @Param options: string[] = [];
  @Param selectedIndex: number = 0;
  @Param isDark: boolean = false;
  @Param onSelect?: (index: number) => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  build() {
    Row() {
      ForEach(this.options, (option: string, index: number) => {
        Text(option)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(index === this.selectedIndex ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(index === this.selectedIndex
            ? this.palette().textStrong
            : this.palette().textSecondary)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .padding({ left: 4, right: 4, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(index === this.selectedIndex
            ? this.palette().canvasBg
            : Color.Transparent)
          .animation({ curve: MotionCurves.springMicro() })
          .onClick(() => {
            if (this.onSelect !== undefined) {
              this.onSelect(index);
            }
          })
      }, (option: string, index: number) => `${option}-${index}`)
    }
    .width('100%')
    .padding(2)
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }
}

// 极简纯文字图标按钮：用于刷新、关闭等高频轻操作，不加边框。
@ComponentV2
export struct WsIconText {
  @Param glyph: string = '';
  @Param label: string = '';
  @Param tone: WorkspaceTone = 'neutral';
  @Param isDark: boolean = false;
  @Param isEnabled: boolean = true;
  @Param onTap?: () => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  build() {
    Row({ space: 4 }) {
      Text(this.glyph)
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.resolveColor())
      if (this.label.length > 0) {
        Text(this.label)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.resolveColor())
      }
    }
    .padding({ left: 8, right: 8, top: 5, bottom: 5 })
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.palette().surfaceSubtle)
    .opacity(this.isEnabled ? 1 : 0.35)
    .onClick(() => {
      if (this.isEnabled && this.onTap !== undefined) {
        this.onTap();
      }
    })
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private resolveColor(): string {
    return this.tone === 'neutral'
      ? this.palette().textSecondary
      : resolveToneColor(this.tone, this.palette());
  }
}

// 数据未返回时的轻量骨架：三条占位条 + 一句状态说明，避免页签出现纯空白。
@ComponentV2
export struct WsSkeleton {
  @Param isDark: boolean = false;
  @Param label: string = '';
  @Param dense: boolean = false;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  @Builder
  private bar(width: string): void {
    Row()
      .width(width)
      .height(this.dense ? 9 : 12)
      .borderRadius(KimiRadiusScale.SMALL)
      .backgroundColor(this.palette().surfaceSubtle)
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      if (this.label.length > 0) {
        Text(this.label)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(2)
      }
      this.bar('100%')
      this.bar('86%')
      this.bar('62%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(this.dense ? KimiSpacing.XS : KimiSpacing.SM)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().canvasBg)
  }
}
