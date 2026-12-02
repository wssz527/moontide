import {
  AppFontScaleKey,
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';

@ComponentV2
export struct RenameInputSheet {
  @Param title: string = '重命名';
  @Param initialValue: string = '';
  @Param placeholder: string = '';
  @Param confirmLabel: string = '保存';
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param busy: boolean = false;
  @Param errorText: string = '';
  @Param onCancel?: () => void = undefined;
  @Param onConfirm?: (value: string) => void = undefined;

  @Local private bp: BreakpointState = getBreakpointState();
  @Local private draft: string = '';

  aboutToAppear(): void {
    this.draft = this.initialValue;
  }

  @Monitor('initialValue')
  onInitialValueChanged(): void {
    this.draft = this.initialValue;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private canConfirm(): boolean {
    return this.draft.trim().length > 0 && !this.busy;
  }

  private submit(): void {
    if (this.canConfirm() && this.onConfirm !== undefined) {
      this.onConfirm(this.draft.trim());
    }
  }

  build() {
    Scroll() {
      Column({ space: KimiSpacing.XS }) {
        Row({ space: KimiSpacing.XXS }) {
          Text(this.title)
            .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.fontScale))
            .lineHeight(scaleLineHeight(21, this.fontScale))
            .fontWeight(600)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Button('取消')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.fontScale))
            .fontColor(this.palette().textPrimary)
            .backgroundColor(this.palette().surfaceSubtle)
            .constraintSize({ minHeight: 40 })
            .padding({ left: 12, right: 12 })
            .onClick(() => {
              if (this.onCancel !== undefined) {
                this.onCancel();
              }
            })
          Button(this.busy ? '保存中…' : this.confirmLabel)
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.fontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primaryOnBrand)
            .backgroundColor(this.palette().primaryBrand)
            .constraintSize({ minHeight: 40 })
            .padding({ left: 12, right: 12 })
            .enabled(this.canConfirm())
            .opacity(this.canConfirm() ? 1 : 0.45)
            .onClick(() => this.submit())
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        TextInput({ text: this.draft, placeholder: this.placeholder })
          .fontSize(scaleFontSize(KimiTypography.BODY, this.fontScale))
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .placeholderFont({ size: scaleFontSize(KimiTypography.BODY, this.fontScale) })
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.SM)
          .constraintSize({ minHeight: 44 })
          .maxLength(64)
          .enterKeyType(EnterKeyType.Done)
          .onChange((input: string) => {
            this.draft = input;
          })
          .onSubmit(() => this.submit())

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleLineHeight(16, this.fontScale))
            .fontColor(this.palette().dangerRed)
            .width('100%')
        }
      }
      .width('100%')
      .padding({
        left: KimiSpacing.SM,
        right: KimiSpacing.SM,
        top: KimiSpacing.SM,
        bottom: KimiSpacing.SM + (this.bp.isWideSplitLayout ? 0 : Math.round(this.bp.bottomSafeAreaVp / 2))
      })
    }
    .width('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }
}
