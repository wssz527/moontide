import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing
} from '../tokens/DesignTokens';

const TRANSPARENT_FILL: string = '#00000000';

export class RowPressFeedback implements AttributeModifier<CommonAttribute> {
  private baseFill: string;
  private pressedFill: string;

  constructor(isDark: boolean, baseFill: string = TRANSPARENT_FILL, pressedFill: string = '') {
    const palette: KimiColorPalette = getKimiPalette(isDark);
    this.baseFill = baseFill;
    this.pressedFill = pressedFill.length > 0 ? pressedFill : palette.surfacePressed;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    instance.backgroundColor(this.baseFill);
  }

  applyPressedAttribute(instance: CommonAttribute): void {
    instance.backgroundColor(this.pressedFill);
  }
}

@ComponentV2
export struct PressableRow {
  @Param isDark: boolean = false;
  @Param selected: boolean = false;
  @Param disabled: boolean = false;
  @Param accessibilityLabel: string = '';
  @Param accessibilityHint: string = '';
  @Param minHeight: number = KimiRowHeight.REGULAR;
  @Param horizontalPadding: number = KimiSpacing.SM;
  @Param radius: number = KimiRadiusScale.MEDIUM;
  @Param baseFill: string = '';
  @Param showSelectionBar: boolean = false;
  @Param onTap?: () => void = undefined;
  @BuilderParam content: () => void;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private resolvedBaseFill(): string {
    if (this.baseFill.length > 0) {
      return this.baseFill;
    }
    return this.selected ? this.palette().selectionFill : TRANSPARENT_FILL;
  }

  private pressFeedback(): RowPressFeedback {
    return new RowPressFeedback(this.isDark, this.resolvedBaseFill());
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      if (this.selected && this.showSelectionBar) {
        Row()
          .width(3)
          .height(KimiSpacing.MD)
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().selectionIndicator)
      }

      Row() {
        this.content()
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .constraintSize({ minHeight: this.minHeight })
    .padding({ left: this.horizontalPadding, right: this.horizontalPadding })
    .borderRadius(this.radius)
    .clip(true)
    .attributeModifier(this.pressFeedback())
    .enabled(!this.disabled)
    .opacity(this.disabled ? 0.38 : 1)
    .hoverEffect(HoverEffect.None)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (this.onTap !== undefined) {
        this.onTap();
      }
    })
    .accessibilityGroup(this.accessibilityLabel.length > 0)
    .accessibilityText(this.accessibilityLabel)
    .accessibilityDescription(this.accessibilityHint)
  }
}
