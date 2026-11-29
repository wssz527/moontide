import { getKimiPalette, KimiColorPalette, KimiRadius, KimiSpacing, KimiTypography } from '../tokens/DesignTokens';

export type PlaceholderCardTone = 'empty' | 'sleeping_504' | 'error' | 'unsupported';

@ComponentV2
export struct StatusPlaceholderCard {
  @Param tone: PlaceholderCardTone = 'empty';
  @Param title: string = '';
  @Param description: string = '';
  @Param diagnosticCode: string = '';
  @Param actionLabel: string = '';
  @Param secondaryActionLabel: string = '';
  @Param isDark: boolean = false;
  @Param onAction?: () => void = undefined;
  @Param onSecondaryAction?: () => void = undefined;

  private getPalette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private getBadgeColor(): string {
    const p: KimiColorPalette = this.getPalette();
    switch (this.tone) {
      case 'sleeping_504':
        return p.warningAmber;
      case 'error':
        return p.dangerRed;
      case 'unsupported':
        return p.accentBlue;
      default:
        return p.textSecondary;
    }
  }

  private getBadgeSoftBg(): string {
    const p: KimiColorPalette = this.getPalette();
    switch (this.tone) {
      case 'sleeping_504':
        return p.warningAmberSoft;
      case 'error':
        return p.dangerRedSoft;
      case 'unsupported':
        return p.accentBlueSoft;
      default:
        return p.surfaceSubtle;
    }
  }

  private getBadgeLabel(): string {
    switch (this.tone) {
      case 'sleeping_504':
        return '电脑休眠';
      case 'error':
        return '连接异常';
      case 'unsupported':
        return '能力降级';
      default:
        return '等待内容';
    }
  }

  build() {
    Column({ space: KimiSpacing.SM }) {
      Row({ space: KimiSpacing.XS }) {
        Row()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(this.getBadgeColor())
        Text(this.getBadgeLabel())
          .fontSize(KimiTypography.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.getBadgeColor())
      }
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.getBadgeSoftBg())

      Text(this.title)
        .fontSize(KimiTypography.TITLE_MD)
        .fontWeight(600)
        .fontColor(this.getPalette().textPrimary)
        .textAlign(TextAlign.Center)

      if (this.description.length > 0) {
        Text(this.description)
          .fontSize(KimiTypography.BODY)
          .fontColor(this.getPalette().textSecondary)
          .lineHeight(21)
          .textAlign(TextAlign.Center)
      }

      if (this.actionLabel.length > 0 || this.secondaryActionLabel.length > 0) {
        Row({ space: KimiSpacing.SM }) {
          if (this.actionLabel.length > 0) {
            Button(this.actionLabel)
              .fontSize(KimiTypography.BODY)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().primaryOnBrand)
              .backgroundColor(this.getPalette().primaryBrand)
              .borderRadius(KimiRadius.PILL)
              .height(38)
              .padding({ left: 18, right: 18 })
              .onClick(() => {
                if (this.onAction !== undefined) {
                  this.onAction();
                }
              })
          }

          if (this.secondaryActionLabel.length > 0) {
            Button(this.secondaryActionLabel)
              .fontSize(KimiTypography.BODY)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().textPrimary)
              .backgroundColor(this.getPalette().surfaceSubtle)
              .borderRadius(KimiRadius.PILL)
              .height(38)
              .padding({ left: 16, right: 16 })
              .onClick(() => {
                if (this.onSecondaryAction !== undefined) {
                  this.onSecondaryAction();
                }
              })
          }
        }
        .margin({ top: KimiSpacing.XXS })
      }

      if (this.diagnosticCode.length > 0) {
        Text(`诊断标识：${this.diagnosticCode}`)
          .fontSize(KimiTypography.MICRO)
          .fontColor(this.getPalette().textTertiary)
          .margin({ top: KimiSpacing.XXS })
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: 420 })
    .padding(KimiSpacing.XL)
    .borderRadius(KimiRadius.LG)
    .backgroundColor(this.getPalette().surfaceSubtle)
    .border({
      width: this.tone === 'sleeping_504' ? 1 : 0.5,
      color: this.tone === 'sleeping_504'
        ? this.getPalette().warningAmber
        : this.getPalette().borderHairline
    })
    .alignItems(HorizontalAlign.Center)
  }
}
