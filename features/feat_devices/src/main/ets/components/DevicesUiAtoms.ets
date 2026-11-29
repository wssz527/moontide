import {
  AppFontScaleKey,
  getKimiPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  LIGHT_PALETTE,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';

@ComponentV2
export struct DevicesStatusDot {
  @Param color: string = LIGHT_PALETTE.successGreen;
  @Param diameter: number = 8;
  @Param halo: boolean = false;

  build() {
    Stack() {
      if (this.halo) {
        Row()
          .width(this.diameter + 7)
          .height(this.diameter + 7)
          .borderRadius((this.diameter + 7) / 2)
          .backgroundColor(this.color)
          .opacity(0.16)
      }
      Row()
        .width(this.diameter)
        .height(this.diameter)
        .borderRadius(this.diameter / 2)
        .backgroundColor(this.color)
    }
    .width(this.diameter + 7)
    .height(this.diameter + 7)
  }
}

@ComponentV2
export struct WorkspaceRunningBadge {
  @Param count: number = 0;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';

  build() {
    Row({ space: 2 }) {
      DevicesStatusDot({ color: getKimiPalette(this.isDark).successGreen, diameter: 5 })
      Text(`${this.count}`)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleChromeLineHeight(14, this.fontScale))
        .fontColor(getKimiPalette(this.isDark).successGreen)
    }
    .accessibilityGroup(true)
    .accessibilityText(`${this.count} 个会话执行中`)
  }
}

@ComponentV2
export struct DevicesBadge {
  @Param label: string = '';
  @Param textColor: string = LIGHT_PALETTE.textSecondary;
  @Param fillColor: string = LIGHT_PALETTE.surfaceSubtle;
  @Param micro: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';

  build() {
    Row() {
      Text(this.label)
        .fontSize(scaleChromeFontSize(this.micro ? KimiTypography.MICRO : KimiTypography.CAPTION, this.fontScale))
        .lineHeight(scaleChromeLineHeight(this.micro ? 14 : 16, this.fontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.textColor)
        .maxLines(1)
    }
    .padding({ left: 7, right: 7, top: 2, bottom: 2 })
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.fillColor)
  }
}

@ComponentV2
export struct DevicesSectionLabel {
  @Param label: string = '';
  @Param trailingLabel: string = '';
  @Param color: string = LIGHT_PALETTE.textTertiary;
  @Param trailingColor: string = '';
  @Param fontScale: AppFontScaleKey = 'standard';

  private resolvedTrailingColor(): string {
    return this.trailingColor.length > 0 ? this.trailingColor : this.color;
  }

  build() {
    Row({ space: KimiSpacing.XXS }) {
      Text(this.label)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleChromeLineHeight(15, this.fontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.color)
        .letterSpacing(0.4)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.trailingLabel.length > 0) {
        Text(this.trailingLabel)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleChromeLineHeight(15, this.fontScale))
          .fontColor(this.resolvedTrailingColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '52%' })
      }
    }
    .width('100%')
  }
}

@ComponentV2
export struct DeviceMetaRow {
  @Param label: string = '';
  @Param value: string = '';
  @Param mono: boolean = false;
  @Param labelColor: string = LIGHT_PALETTE.textTertiary;
  @Param valueColor: string = LIGHT_PALETTE.textPrimary;
  @Param fontScale: AppFontScaleKey = 'standard';

  build() {
    Row({ space: KimiSpacing.XS }) {
      Text(this.label)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleChromeLineHeight(16, this.fontScale))
        .fontColor(this.labelColor)
        .width(96)
        .flexShrink(0)
      Text(this.value.length > 0 ? this.value : '—')
        .fontSize(scaleFontSize(this.mono ? KimiTypography.MICRO : KimiTypography.CAPTION, this.fontScale))
        .lineHeight(scaleLineHeight(this.mono ? 16 : 18, this.fontScale))
        .fontColor(this.valueColor)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }
}
