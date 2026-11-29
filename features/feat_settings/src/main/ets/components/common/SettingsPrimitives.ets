import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiRowHeight,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { SegmentedOption, SettingsTone } from '../../models/SettingsUiTypes';

export function toneColor(tone: SettingsTone, palette: KimiColorPalette): string {
  if (tone === 'brand') {
    return palette.primaryBrand;
  }
  if (tone === 'success') {
    return palette.successGreen;
  }
  if (tone === 'warning') {
    return palette.warningAmber;
  }
  if (tone === 'danger') {
    return palette.dangerRed;
  }
  if (tone === 'info') {
    return palette.textSecondary;
  }
  return palette.statusNeutral;
}

export function toneSoftColor(tone: SettingsTone, palette: KimiColorPalette): string {
  if (tone === 'success') {
    return palette.successGreenSoft;
  }
  if (tone === 'warning') {
    return palette.warningAmberSoft;
  }
  if (tone === 'danger') {
    return palette.dangerRedSoft;
  }
  return palette.surfaceSubtle;
}

@ComponentV2
export struct SegmentedPills {
  @Param options: SegmentedOption[] = [];
  @Param selectedValue: string = '';
  @Param isDark: boolean = false;
  @Param compact: boolean = false;
  @Param enabledState: boolean = true;
  @Param embeddedInCard: boolean = false;
  @Param onSelect?: (value: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private trackColor(): string {
    if (this.embeddedInCard) {
      return this.isDark ? this.palette().canvasBg : this.palette().surfaceHover;
    }
    return this.palette().surfaceSubtle;
  }

  private activeFillColor(): string {
    if (this.embeddedInCard) {
      return this.isDark ? this.palette().surfaceHover : this.palette().surfaceCard;
    }
    return this.palette().selectionFill;
  }

  build() {
    Row({ space: this.options.length >= 5 ? 2 : 4 }) {
      ForEach(this.options, (opt: SegmentedOption) => {
        Button(opt.label)
          .fontSize(scaleChromeFontSize(this.compact ? KimiTypography.MICRO : KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(this.selectedValue === opt.value ? 600 : FontWeight.Regular)
          .fontColor(this.selectedValue === opt.value
            ? this.palette().textPrimary
            : this.palette().textSecondary)
          .backgroundColor(this.selectedValue === opt.value
            ? this.activeFillColor()
            : Color.Transparent)
          .borderRadius(KimiRadiusScale.PILL)
          .height(this.compact ? 30 : 34)
          .padding({
            left: this.options.length >= 5 ? 4 : 8,
            right: this.options.length >= 5 ? 4 : 8
          })
          .labelStyle({ maxLines: 1, overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .enabled(this.enabledState)
          .opacity(this.enabledState ? 1 : 0.5)
          .onClick(() => {
            if (!this.enabledState) {
              return;
            }
            if (this.selectedValue !== opt.value && this.onSelect !== undefined) {
              this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
                if (this.onSelect !== undefined) {
                  this.onSelect(opt.value);
                }
              });
            }
          })
      }, (opt: SegmentedOption) => `segment-${opt.value}`)
    }
    .width('100%')
    .padding(3)
    .borderRadius(KimiRadiusScale.PILL)
    .backgroundColor(this.trackColor())
  }
}

@ComponentV2
export struct SettingsStatusBadge {
  @Param label: string = '';
  @Param tone: SettingsTone = 'neutral';
  @Param isDark: boolean = false;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: 5 }) {
      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(toneColor(this.tone, this.palette()))
      Text(this.label)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(toneColor(this.tone, this.palette()))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .padding({ left: 8, right: 9, top: 3, bottom: 3 })
    .borderRadius(KimiRadiusScale.PILL)
    .backgroundColor(toneSoftColor(this.tone, this.palette()))
    .flexShrink(0)
  }
}

@ComponentV2
export struct SettingsActionChip {
  @Param label: string = '';
  @Param tone: SettingsTone = 'neutral';
  @Param isDark: boolean = false;
  @Param busy: boolean = false;
  @Param enabledState: boolean = true;
  @Param onAction?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private textColor(): string {
    if (!this.enabledState) {
      return this.palette().textTertiary;
    }
    if (this.tone === 'brand') {
      return this.palette().primaryOnBrand;
    }
    if (this.tone === 'neutral') {
      return this.palette().textPrimary;
    }
    return toneColor(this.tone, this.palette());
  }

  private fillColor(): string {
    if (!this.enabledState) {
      return this.palette().surfaceSubtle;
    }
    if (this.tone === 'brand') {
      return this.palette().primaryBrand;
    }
    return toneSoftColor(this.tone, this.palette());
  }

  build() {
    Button() {
      Row({ space: 5 }) {
        if (this.busy) {
          LoadingProgress()
            .width(12)
            .height(12)
            .color(this.textColor())
        }
        Text(this.busy ? '处理中' : this.label)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.textColor())
          .maxLines(1)
      }
    }
    .height(30)
    .padding({ left: 10, right: 10 })
    .borderRadius(KimiRadiusScale.PILL)
    .backgroundColor(this.fillColor())
    .enabled(this.enabledState && !this.busy)
    .onClick(() => {
      if (this.enabledState && !this.busy && this.onAction !== undefined) {
        this.onAction();
      }
    })
  }
}

@ComponentV2
export struct SettingsProgressMeter {
  @Param meterLabel: string = '';
  @Param ratio: number = 0;
  @Param resetLabel: string = '';
  @Param isDark: boolean = false;
  @Param tone: SettingsTone = 'brand';

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private clampedPercent(): number {
    const value: number = this.ratio * 100;
    if (value < 0) {
      return 0;
    }
    if (value > 100) {
      return 100;
    }
    return Math.round(value);
  }

  private resolvedTone(): SettingsTone {
    if (this.ratio >= 0.9) {
      return 'danger';
    }
    if (this.ratio >= 0.7 && this.tone === 'brand') {
      return 'warning';
    }
    return this.tone;
  }

  private fillColor(): string {
    const tone: SettingsTone = this.resolvedTone();
    if (tone === 'warning') {
      return this.palette().warningAmber;
    }
    if (tone === 'danger') {
      return this.palette().dangerRed;
    }
    if (tone === 'info') {
      return this.palette().accentPrimary;
    }
    if (tone === 'success') {
      return this.palette().successGreen;
    }
    return this.palette().progressFill;
  }

  build() {
    Column({ space: 4 }) {
      Row() {
        Text(this.meterLabel)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
        Blank()
        Text(`${this.clampedPercent()}%`)
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(17, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.fillColor())
      }
      .width('100%')

      Progress({ value: this.clampedPercent(), total: 100, type: ProgressType.Linear })
        .color(this.fillColor())
        .backgroundColor(this.palette().progressTrack)
        .width('100%')
        .height(6)

      if (this.resetLabel.length > 0) {
        Text(this.resetLabel)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      }
    }
    .width('100%')
  }
}

@ComponentV2
export struct SettingsInlineField {
  @Param fieldLabel: string = '';
  @Param placeholder: string = '';
  @Param fieldValue: string = '';
  @Param isDark: boolean = false;
  @Param sensitive: boolean = false;
  @Param enabledState: boolean = true;
  @Param onValueChange?: (value: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: 4 }) {
      Text(this.fieldLabel)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      TextInput({ text: this.fieldValue, placeholder: this.placeholder })
        .type(this.sensitive ? InputType.Password : InputType.Normal)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textTertiary)
        .backgroundColor(this.palette().surfaceSubtle)
        .borderRadius(KimiRadiusScale.SMALL)
        .constraintSize({ minHeight: KimiRowHeight.COMPACT })
        .width('100%')
        .enabled(this.enabledState)
        .onChange((value: string) => {
          if (this.onValueChange !== undefined) {
            this.onValueChange(value);
          }
        })
    }
    .width('100%')
  }
}
