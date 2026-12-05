import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';

export type SettingsInlineTone = 'neutral' | 'link' | 'primary' | 'danger';

export const SETTINGS_ROW_MIN_HEIGHT: number = KimiRowHeight.LARGE;
export const SETTINGS_CARD_RADIUS: number = KimiRadius.LG;

const SETTINGS_TRANSPARENT_FILL: string = '#00000000';

export function settingsCardBackground(isDark: boolean, isModalMode: boolean): string {
  const palette: KimiColorPalette = getKimiPalette(isDark);
  if (isModalMode) {
    return isDark ? palette.surfaceElevated : palette.surfaceSubtle;
  }
  return palette.surfaceSubtle;
}

export function settingsRowPressFeedback(isDark: boolean, baseFill: string = SETTINGS_TRANSPARENT_FILL): RowPressFeedback {
  const palette: KimiColorPalette = getKimiPalette(isDark);
  const resolvedBase: string = baseFill.length > 0 ? baseFill : SETTINGS_TRANSPARENT_FILL;
  return new RowPressFeedback(isDark, resolvedBase, palette.surfacePressed);
}

@ComponentV2
export struct SettingsGroupedCard {
  @Param groupTitle: string = '';
  @Param isDark: boolean = false;
  @Param isModalMode: boolean = false;
  @BuilderParam content: () => void;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: 6 }) {
      if (this.groupTitle.length > 0) {
        Text(this.groupTitle)
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(17, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 12, right: 12 })
      }

      Column({ space: 0 }) {
        this.content()
      }
      .width('100%')
      .borderRadius(SETTINGS_CARD_RADIUS)
      .backgroundColor(settingsCardBackground(this.isDark, this.isModalMode))
      .clip(true)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct SettingsRowDivider {
  @Param isDark: boolean = false;
  @Param insetLeading: number = 16;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Divider()
      .strokeWidth(0.5)
      .color(this.palette().borderHairline)
      .margin({ left: this.insetLeading, right: 16 })
  }
}

@ComponentV2
export struct SettingsNavItemRow {
  @Param rowTitle: string = '';
  @Param rowValue: string = '';
  @Param valueTone: string = '';
  @Param symbol?: Resource = undefined;
  @Param titleTone: string = '';
  @Param isDark: boolean = false;
  @Param enabledState: boolean = true;
  @Param showArrow: boolean = true;
  @Param onTap?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private resolvedTitleColor(): string {
    if (!this.enabledState) {
      return this.palette().textTertiary;
    }
    if (this.titleTone.length > 0) {
      return this.titleTone;
    }
    return this.palette().textPrimary;
  }

  private resolvedValueColor(): string {
    if (this.valueTone.length > 0) {
      return this.valueTone;
    }
    return this.palette().textTertiary;
  }

  @Builder
  private renderRowContent(): void {
    if (this.symbol !== undefined) {
      SymbolGlyph(this.symbol)
        .fontSize(scaleChromeFontSize(18, this.prefs.appFontScale))
        .fontColor([this.enabledState ? this.palette().textSecondary : this.palette().textTertiary])
        .flexShrink(0)
    }

    Text(this.rowTitle)
      .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
      .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
      .fontWeight(FontWeight.Medium)
      .fontColor(this.resolvedTitleColor())
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .constraintSize({ minWidth: 88 })
      .layoutWeight(1)

    if (this.rowValue.length > 0) {
      Text(this.rowValue)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
        .fontColor(this.resolvedValueColor())
        .textAlign(TextAlign.End)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: '48%' })
        .flexShrink(1)
    }

    if (this.showArrow) {
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([this.palette().textTertiary])
        .flexShrink(0)
    }
  }

  build() {
    if (this.onTap !== undefined) {
      Row({ space: KimiSpacing.SM }) {
        this.renderRowContent()
      }
      .width('100%')
      .constraintSize({ minHeight: SETTINGS_ROW_MIN_HEIGHT })
      .padding({ left: 16, right: 14, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .opacity(this.enabledState ? 1 : 0.55)
      .attributeModifier(settingsRowPressFeedback(this.isDark))
      .hoverEffect(HoverEffect.None)
      .onClick(() => {
        if (this.enabledState && this.onTap !== undefined) {
          this.onTap();
        }
      })
    } else {
      Row({ space: KimiSpacing.SM }) {
        this.renderRowContent()
      }
      .width('100%')
      .constraintSize({ minHeight: SETTINGS_ROW_MIN_HEIGHT })
      .padding({ left: 16, right: 14, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .opacity(this.enabledState ? 1 : 0.55)
    }
  }
}

@ComponentV2
export struct SettingsMenuItemRow {
  @Param rowTitle: string = '';
  @Param rowValue: string = '';
  @Param symbol?: Resource = undefined;
  @Param titleTone: string = '';
  @Param isDark: boolean = false;
  @Param enabledState: boolean = true;
  @BuilderParam menuContent: () => void;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private menuOpen: boolean = false;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private resolvedTitleColor(): string {
    if (!this.enabledState) {
      return this.palette().textTertiary;
    }
    if (this.titleTone.length > 0) {
      return this.titleTone;
    }
    return this.palette().textPrimary;
  }

  @Builder
  private renderBoundMenu(): void {
    this.menuContent()
  }

  build() {
    Row({ space: KimiSpacing.SM }) {
      if (this.symbol !== undefined) {
        SymbolGlyph(this.symbol)
          .fontSize(scaleChromeFontSize(18, this.prefs.appFontScale))
          .fontColor([this.enabledState ? this.palette().textSecondary : this.palette().textTertiary])
          .flexShrink(0)
      }

      Text(this.rowTitle)
        .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.resolvedTitleColor())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ minWidth: 88 })
        .layoutWeight(1)

      Row({ space: 4 }) {
        if (this.rowValue.length > 0) {
          Text(this.rowValue)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .textAlign(TextAlign.End)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
        }

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(16)
          .fontColor([this.palette().textTertiary])
          .flexShrink(0)
      }
      .constraintSize({ maxWidth: '48%' })
      .alignItems(VerticalAlign.Center)
      .bindMenu(this.menuOpen, this.renderBoundMenu(), {
        placement: Placement.BottomRight,
        onDisappear: () => {
          this.menuOpen = false;
        }
      })
    }
    .width('100%')
    .constraintSize({ minHeight: SETTINGS_ROW_MIN_HEIGHT })
    .padding({ left: 16, right: 14, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .opacity(this.enabledState ? 1 : 0.55)
    .attributeModifier(settingsRowPressFeedback(this.isDark))
    .hoverEffect(HoverEffect.None)
    .onClick(() => {
      if (this.enabledState) {
        this.menuOpen = true;
      }
    })
  }
}

@ComponentV2
export struct SettingsSwitchItemRow {
  @Param rowTitle: string = '';
  @Param symbol?: Resource = undefined;
  @Param isOn: boolean = false;
  @Param isDark: boolean = false;
  @Param enabledState: boolean = true;
  @Param onToggle?: (isOn: boolean) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: KimiSpacing.SM }) {
      if (this.symbol !== undefined) {
        SymbolGlyph(this.symbol)
          .fontSize(scaleChromeFontSize(18, this.prefs.appFontScale))
          .fontColor([this.enabledState ? this.palette().textSecondary : this.palette().textTertiary])
          .flexShrink(0)
      }

      Text(this.rowTitle)
        .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.enabledState ? this.palette().textPrimary : this.palette().textTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .selectedColor(this.palette().selectionIndicator)
        .enabled(this.enabledState)
        .onChange((checked: boolean) => {
          if (this.enabledState && checked !== this.isOn && this.onToggle !== undefined) {
            this.onToggle(checked);
          }
        })
    }
    .width('100%')
    .constraintSize({ minHeight: SETTINGS_ROW_MIN_HEIGHT })
    .padding({ left: 16, right: 14, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .opacity(this.enabledState ? 1 : 0.55)
  }
}

@ComponentV2
export struct SettingsRadioItemRow {
  @Param rowTitle: string = '';
  @Param rowMeta: string = '';
  @Param selected: boolean = false;
  @Param isDark: boolean = false;
  @Param enabledState: boolean = true;
  @Param onSelect?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private baseFill(): string {
    return this.selected ? this.palette().selectionFill : SETTINGS_TRANSPARENT_FILL;
  }

  build() {
    Row({ space: KimiSpacing.SM }) {
      Text(this.rowTitle)
        .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
        .fontWeight(this.selected ? 600 : FontWeight.Medium)
        .fontColor(this.enabledState ? this.palette().textPrimary : this.palette().textTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ minWidth: 88 })
        .layoutWeight(1)

      if (this.rowMeta.length > 0) {
        Text(this.rowMeta)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .textAlign(TextAlign.End)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '42%' })
          .flexShrink(1)
      }

      if (this.selected) {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(scaleChromeFontSize(16, this.prefs.appFontScale))
          .fontColor([this.palette().selectionIndicator])
          .flexShrink(0)
      }
    }
    .width('100%')
    .constraintSize({ minHeight: SETTINGS_ROW_MIN_HEIGHT })
    .padding({ left: 16, right: 14, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .opacity(this.enabledState ? 1 : 0.55)
    .attributeModifier(settingsRowPressFeedback(this.isDark, this.baseFill()))
    .hoverEffect(HoverEffect.None)
    .onClick(() => {
      if (this.enabledState && this.onSelect !== undefined) {
        this.onSelect();
      }
    })
  }
}

@ComponentV2
export struct SettingsKeyValueRow {
  @Param rowTitle: string = '';
  @Param rowValue: string = '';
  @Param isDark: boolean = false;
  @Param valueTone: string = '';
  @Param monospace: boolean = false;
  @Param valueMaxLines: number = 2;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: KimiSpacing.SM }) {
      Text(this.rowTitle)
        .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ minWidth: 84 })
        .layoutWeight(1)

      Text(this.rowValue)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
        .fontColor(this.valueTone.length > 0 ? this.valueTone : this.palette().textPrimary)
        .fontFamily(this.monospace ? 'HarmonyOS Sans Mono' : 'HarmonyOS Sans')
        .textAlign(TextAlign.End)
        .maxLines(this.valueMaxLines)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: '58%' })
        .flexShrink(1)
    }
    .width('100%')
    .constraintSize({ minHeight: KimiRowHeight.REGULAR })
    .padding({ left: 16, right: 14, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct SettingsInlineText {
  @Param label: string = '';
  @Param isDark: boolean = false;
  @Param tone: SettingsInlineTone = 'neutral';
  @Param enabledState: boolean = true;
  @Param onTap?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private textColor(): string {
    if (!this.enabledState) {
      return this.palette().textTertiary;
    }
    if (this.tone === 'primary') {
      return this.palette().accentOnPrimary;
    }
    if (this.tone === 'danger') {
      return this.palette().dangerRed;
    }
    if (this.tone === 'link') {
      return this.palette().accentLink;
    }
    return this.palette().textSecondary;
  }

  private fillColor(): string {
    if (!this.enabledState) {
      return this.palette().surfaceSubtle;
    }
    if (this.tone === 'primary') {
      return this.palette().accentPrimary;
    }
    if (this.tone === 'danger') {
      return this.palette().dangerRedSoft;
    }
    if (this.tone === 'link') {
      return SETTINGS_TRANSPARENT_FILL;
    }
    return this.palette().surfaceSubtle;
  }

  build() {
    Text(this.label)
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
      .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
      .fontColor(this.textColor())
      .textAlign(TextAlign.Center)
      .maxLines(1)
      .constraintSize({ minHeight: 28 })
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(KimiRadiusScale.PILL)
      .backgroundColor(this.fillColor())
      .opacity(this.enabledState ? 1 : 0.55)
      .onClick(() => {
        if (this.enabledState && this.onTap !== undefined) {
          this.onTap();
        }
      })
  }
}

@ComponentV2
export struct SettingsModalBackHeader {
  @Param title: string = '';
  @Param isDark: boolean = false;
  @Param onBack?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: 4 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(scaleChromeFontSize(18, this.prefs.appFontScale))
          .fontColor([this.palette().textPrimary])
      }
      .width(40)
      .height(40)
      .backgroundColor(Color.Transparent)
      .accessibilityText('返回上一级设置')
      .onClick(() => {
        if (this.onBack !== undefined) {
          this.onBack();
        }
      })

      Text(this.title)
        .fontSize(scaleChromeFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
        .lineHeight(scaleChromeLineHeight(21, this.prefs.appFontScale))
        .fontWeight(600)
        .fontColor(this.palette().textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 8, right: 16, top: 4, bottom: 4 })
    .backgroundColor(this.palette().canvasBg)
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 0.5 }, color: this.palette().borderHairline })
  }
}

@ComponentV2
export struct SettingsSheetScaffold {
  @Param sheetTitle: string = '';
  @Param isDark: boolean = false;
  @Param onClose?: () => void = undefined;
  @BuilderParam content: () => void;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: KimiSpacing.XS }) {
        Text(this.sheetTitle)
          .fontSize(scaleChromeFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(23, this.prefs.appFontScale))
          .fontWeight(600)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(scaleChromeFontSize(16, this.prefs.appFontScale))
            .fontColor([this.palette().textSecondary])
        }
        .width(36)
        .height(36)
        .backgroundColor(Color.Transparent)
        .accessibilityText('关闭')
        .onClick(() => {
          if (this.onClose !== undefined) {
            this.onClose();
          }
        })
      }
      .width('100%')
      .padding({ left: KimiSpacing.MD, right: KimiSpacing.SM, top: KimiSpacing.SM, bottom: KimiSpacing.XS })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: KimiSpacing.MD }) {
          this.content()
        }
        .width('100%')
        .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: KimiSpacing.XS, bottom: 32 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
  }
}

@ComponentV2
export struct SettingsScrollPage {
  @Param isDark: boolean = false;
  @Param bottomReserveVp: number = 24;
  @Param scrollBarState: BarState = BarState.Off;
  @Param scroller?: Scroller = undefined;
  @BuilderParam content: () => void;

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Scroll(this.scroller) {
      Column({ space: KimiSpacing.MD }) {
        this.content()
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
    .backgroundColor(this.palette.canvasBg)
    .scrollBar(this.scrollBarState)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Top)
  }
}

@ComponentV2
export struct SettingsBottomActionBar {
  @Param secondaryLabel: string = '';
  @Param primaryLabel: string = '';
  @Param secondaryEnabled: boolean = true;
  @Param primaryEnabled: boolean = true;
  @Param isDark: boolean = false;
  @Param bottomReserveVp: number = 24;
  @Param onSecondary?: () => void = undefined;
  @Param onPrimary?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      Button(this.secondaryLabel)
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.textPrimary)
        .backgroundColor(this.palette.surfaceSubtle)
        .borderRadius(KimiRadius.PILL)
        .border({ width: 1, color: this.palette.borderHairline })
        .height(42)
        .layoutWeight(1)
        .enabled(this.secondaryEnabled)
        .onClick(() => {
          if (this.onSecondary !== undefined) {
            this.onSecondary();
          }
        })

      Button(this.primaryLabel)
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.primaryOnBrand)
        .backgroundColor(this.palette.primaryBrand)
        .borderRadius(KimiRadius.PILL)
        .height(42)
        .layoutWeight(1)
        .enabled(this.primaryEnabled)
        .onClick(() => {
          if (this.onPrimary !== undefined) {
            this.onPrimary();
          }
        })
    }
    .width('100%')
    .padding({
      left: KimiSpacing.MD,
      right: KimiSpacing.MD,
      top: KimiSpacing.SM,
      bottom: Math.max(KimiSpacing.MD, this.bottomReserveVp)
    })
    .backgroundColor(this.palette.canvasBg)
    .border({ width: { top: 0.5 }, color: this.palette.borderHairline })
  }
}
