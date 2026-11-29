import {
  AppFontScaleKey,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  QuotaUsageCard,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { ConnectionHealthState } from '@kimi/core_network';
import {
  CompletedGroupMode,
  completedGroupModeLabel,
  DeviceTone,
  SessionFilterTab,
  sessionFilterLabel
} from '../models/DevicesSidebarModels';
import { DevicesBadge } from './DevicesUiAtoms';

@ComponentV2
export struct ActiveComputerCard {
  @Param deviceName: string = '';
  @Param hostSubtitle: string = '';
  @Param tone: DeviceTone = 'online';
  @Param health: ConnectionHealthState = ConnectionHealthState.ONLINE;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onTap?: () => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private toneColor(): string {
    if (this.tone === 'online') {
      return this.palette().successGreen;
    }
    if (this.tone === 'sleeping') {
      return this.palette().warningAmber;
    }
    if (this.tone === 'deactivated') {
      return this.palette().textTertiary;
    }
    return this.palette().textTertiary;
  }

  // The card itself sits on surfaceSubtle, so muted tones need a lighter chip to stay legible.
  private toneBadgeFill(): string {
    if (this.tone === 'sleeping') {
      return this.palette().warningAmberSoft;
    }
    return this.palette().surfaceCard;
  }

  private toneBadgeLabel(): string {
    if (this.tone === 'sleeping' || this.health === ConnectionHealthState.HOST_SLEEPING) {
      return 'HTTP 504 休眠';
    }
    if (this.tone === 'offline') {
      return '离线';
    }
    if (this.tone === 'deactivated') {
      return '已下线';
    }
    return '';
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      Row()
        .width(8)
        .height(8)
        .borderRadius(4)
        .backgroundColor(this.toneColor())
        .flexShrink(0)

      Column({ space: 2 }) {
        Text(this.deviceName.length > 0 ? this.deviceName : '未选择电脑')
          .fontSize(scaleFontSize(KimiTypography.BODY, this.fontScale))
          .lineHeight(scaleLineHeight(20, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (this.hostSubtitle.length > 0) {
          Text(this.hostSubtitle)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleLineHeight(15, this.fontScale))
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.toneBadgeLabel().length > 0) {
        DevicesBadge({
          label: this.toneBadgeLabel(),
          textColor: this.toneColor(),
          fillColor: this.toneBadgeFill(),
          micro: true,
          fontScale: this.fontScale
        })
      }

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(14)
        .fontColor([this.palette().textTertiary])
        .margin({ left: 2 })
        .flexShrink(0)
    }
    .width('100%')
    .constraintSize({ minHeight: KimiRowHeight.LARGE })
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 10, bottom: 10 })
    .borderRadius(KimiRadiusScale.MEDIUM)
    .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
    .onClick(() => {
      if (this.onTap !== undefined) {
        this.onTap();
      }
    })
  }
}

@ComponentV2
export struct QuotaCompactCard {
  @Param planLabel: string = '';
  @Param statusHint: string = '';
  @Param ratio5h: number = 0;
  @Param ratio7d: number = 0;
  @Param loading: boolean = false;
  @Param unavailable: boolean = false;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onTap?: () => void = undefined;

  build() {
    QuotaUsageCard({
      title: this.statusHint.length > 0 ? this.statusHint : '套餐额度',
      planLabel: this.planLabel,
      ratio5h: this.ratio5h,
      ratio7d: this.ratio7d,
      loading: this.loading,
      unavailable: this.unavailable,
      compact: true,
      isDark: this.isDark,
      fontScale: this.fontScale,
      onTap: this.onTap
    })
  }
}

@ComponentV2
export struct LocalDirectAccountCard {
  @Param connected: boolean = true;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onTap?: () => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: 4 }) {
      Row({ space: KimiSpacing.XXS }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(3.5)
          .backgroundColor(this.connected ? this.palette().successGreen : this.palette().textTertiary)
          .flexShrink(0)
        Text(this.connected ? '本机直连已连接' : '本机直连')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(15, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('登录')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleChromeLineHeight(15, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentLink)
          .flexShrink(0)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(13)
          .fontColor([this.palette().textTertiary])
          .flexShrink(0)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text('本机直连 · 登录云端账号可同步公网电脑')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleLineHeight(16, this.fontScale))
        .fontColor(this.palette().textSecondary)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 10, bottom: 10 })
    .borderRadius(KimiRadiusScale.MEDIUM)
    .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
    .onClick(() => {
      if (this.onTap !== undefined) {
        this.onTap();
      }
    })
  }
}

@ComponentV2
export struct SettingsEntryRow {
  @Param indicatorLabel: string = '';
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onTap?: () => void = undefined;
  @Param onTapAppearance?: () => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private openSettings(): void {
    if (this.onTap !== undefined) {
      this.onTap();
    }
  }

  private openAppearance(): void {
    if (this.onTapAppearance !== undefined) {
      this.onTapAppearance();
      return;
    }
    this.openSettings();
  }

  build() {
    if (this.indicatorLabel.length > 0) {
      Row({ space: 6 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(16)
            .fontColor([this.palette().textSecondary])
            .flexShrink(0)

          Text('设置')
            .fontSize(scaleChromeFontSize(KimiTypography.BODY, this.fontScale))
            .lineHeight(scaleChromeLineHeight(19, this.fontScale))
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .flexShrink(0)
        }
        .constraintSize({ minHeight: KimiRowHeight.REGULAR })
        .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM })
        .borderRadius(KimiRadiusScale.SMALL)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
        .attributeModifier(new RowPressFeedback(this.isDark))
        .accessibilityText('打开设置')
        .onClick(() => {
          this.openSettings();
        })

        Row() {
          Row({ space: 4 }) {
            Text(this.indicatorLabel)
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
              .lineHeight(scaleChromeLineHeight(15, this.fontScale))
              .fontColor(this.palette().textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)

            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(12)
              .fontColor([this.palette().textTertiary])
              .flexShrink(0)
          }
          .constraintSize({ minHeight: 36, maxWidth: '100%' })
          .padding({ left: 10, right: 8, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.PILL)
          .border({ width: 0.5, color: this.palette().borderHairline })
          .alignItems(VerticalAlign.Center)
          .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
          .accessibilityText('直达外观与交互设置')
          .onClick(() => {
            this.openAppearance();
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.End)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .constraintSize({ minHeight: KimiRowHeight.REGULAR })
      .alignItems(VerticalAlign.Center)
    } else {
      Row({ space: KimiSpacing.XS }) {
        SymbolGlyph($r('sys.symbol.gearshape'))
          .fontSize(16)
          .fontColor([this.palette().textSecondary])
          .flexShrink(0)

        Text('设置')
          .fontSize(scaleChromeFontSize(KimiTypography.BODY, this.fontScale))
          .lineHeight(scaleChromeLineHeight(19, this.fontScale))
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .layoutWeight(1)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([this.palette().textTertiary])
          .flexShrink(0)
      }
      .width('100%')
      .constraintSize({ minHeight: KimiRowHeight.REGULAR })
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM })
      .borderRadius(KimiRadiusScale.SMALL)
      .alignItems(VerticalAlign.Center)
      .attributeModifier(new RowPressFeedback(this.isDark))
      .accessibilityText('打开设置')
      .onClick(() => {
        this.openSettings();
      })
    }
  }
}

@ComponentV2
export struct SessionFilterBar {
  @Param activeTab: SessionFilterTab = 'active';
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onTabChanged?: (tab: SessionFilterTab) => void = undefined;

  private tabs: SessionFilterTab[] = ['active', 'done'];

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: 2 }) {
      ForEach(this.tabs, (tab: SessionFilterTab) => {
        Text(sessionFilterLabel(tab))
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleChromeLineHeight(15, this.fontScale))
          .fontWeight(this.activeTab === tab ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.activeTab === tab ? this.palette().textPrimary : this.palette().textSecondary)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .layoutWeight(1)
          .constraintSize({ minHeight: 32 })
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.activeTab === tab ? this.palette().surfaceCard : Color.Transparent)
          .animation({ curve: MotionCurves.springMicro() })
          .onClick(() => {
            if (this.activeTab === tab) {
              return;
            }
            if (this.onTabChanged !== undefined) {
              this.onTabChanged(tab);
            }
          })
      }, (tab: SessionFilterTab) => tab)
    }
    .width('100%')
    .padding(2)
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.palette().surfaceSubtle)
  }
}

@ComponentV2
export struct CompletedGroupModeBar {
  @Param mode: CompletedGroupMode = 'project';
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onModeChanged?: (mode: CompletedGroupMode) => void = undefined;

  private modes: CompletedGroupMode[] = ['project', 'time'];

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      Text('分组方式')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleChromeLineHeight(15, this.fontScale))
        .fontColor(this.palette().textTertiary)
        .maxLines(1)
        .flexShrink(0)

      Blank()

      Row({ space: 2 }) {
        ForEach(this.modes, (item: CompletedGroupMode) => {
          Text(completedGroupModeLabel(item))
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleChromeLineHeight(15, this.fontScale))
            .fontWeight(this.mode === item ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.mode === item ? this.palette().textPrimary : this.palette().textSecondary)
            .textAlign(TextAlign.Center)
            .maxLines(1)
            .constraintSize({ minHeight: 30 })
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.mode === item ? this.palette().surfaceCard : Color.Transparent)
            .animation({ curve: MotionCurves.springMicro() })
            .onClick(() => {
              if (this.mode === item) {
                return;
              }
              if (this.onModeChanged !== undefined) {
                this.onModeChanged(item);
              }
            })
        }, (item: CompletedGroupMode) => item)
      }
      .padding(2)
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().surfaceSubtle)
    }
    .width('100%')
    .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS, bottom: KimiSpacing.XS })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct SidebarSearchField {
  @Param text: string = '';
  @Param placeholder: string = '搜索标题或分支';
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onTextChanged?: (value: string) => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(13)
        .fontColor([this.palette().textTertiary])
        .flexShrink(0)

      TextInput({ text: this.text, placeholder: this.placeholder })
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textTertiary)
        .placeholderFont({ size: scaleFontSize(KimiTypography.CAPTION, this.fontScale) })
        .backgroundColor(Color.Transparent)
        .padding({ left: 0, right: 0, top: 4, bottom: 4 })
        .constraintSize({ minHeight: 34 })
        .layoutWeight(1)
        .enterKeyType(EnterKeyType.Search)
        .onChange((value: string) => {
          if (this.onTextChanged !== undefined) {
            this.onTextChanged(value);
          }
        })

      if (this.text.length > 0) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.palette().textTertiary])
        }
        .width(32)
        .height(32)
        .padding(0)
        .backgroundColor(Color.Transparent)
        .accessibilityText('清空搜索')
        .onClick(() => {
          if (this.onTextChanged !== undefined) {
            this.onTextChanged('');
          }
        })
      }
    }
    .constraintSize({ minHeight: 36 })
    .padding({ left: KimiSpacing.XS, right: this.text.length > 0 ? 2 : KimiSpacing.XS })
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.palette().surfaceSubtle)
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct SleepingHealthBanner {
  @Param isDark: boolean = false;
  @Param busy: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onProbe?: () => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      Column({ space: 2 }) {
        Text('电脑处于休眠状态')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(15, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().warningAmber)
          .width('100%')
        Text('中转层返回 HTTP 504，列表显示最近一次缓存。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(16, this.fontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(2)
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button(this.busy ? '探活中…' : '重新探活')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().warningAmber)
        .constraintSize({ minHeight: 32 })
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .borderRadius(KimiRadius.PILL)
        .backgroundColor(this.palette().surfaceCard)
        .flexShrink(0)
        .onClick(() => {
          if (this.onProbe !== undefined) {
            this.onProbe();
          }
        })
    }
    .width('100%')
    .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS, top: KimiSpacing.XS, bottom: KimiSpacing.XS })
    .borderRadius(KimiRadius.XS)
    .backgroundColor(this.palette().warningAmberSoft)
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct SidebarEmptyHint {
  @Param title: string = '';
  @Param description: string = '';
  @Param actionLabel: string = '';
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onAction?: () => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: KimiSpacing.XXS }) {
      Text(this.title)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
        .lineHeight(scaleLineHeight(18, this.fontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')
      Text(this.description)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleLineHeight(16, this.fontScale))
        .fontColor(this.palette().textTertiary)
        .maxLines(3)
        .width('100%')
      if (this.actionLabel.length > 0) {
        Text(this.actionLabel)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleChromeLineHeight(16, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentLink)
          .padding({ top: 6, bottom: 6 })
          .margin({ top: KimiSpacing.XXS })
          .onClick(() => {
            if (this.onAction !== undefined) {
              this.onAction();
            }
          })
      }
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.MD, bottom: KimiSpacing.MD })
    .alignItems(HorizontalAlign.Start)
  }
}
