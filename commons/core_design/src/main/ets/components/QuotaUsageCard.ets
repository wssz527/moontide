import {
  AppFontScaleKey,
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '../tokens/DesignTokens';
import { MotionCurves } from '../tokens/MotionCurves';
import { RowPressFeedback } from './PressableRow';

export type QuotaBarTone = 'normal' | 'warning' | 'danger';

export const QUOTA_WARNING_THRESHOLD: number = 0.8;
export const QUOTA_DANGER_THRESHOLD: number = 0.95;

const TRANSPARENT_STROKE: string = '#00000000';

export function clampQuotaRatio(ratio: number): number {
  if (!Number.isFinite(ratio)) {
    return ratio === Number.POSITIVE_INFINITY ? 1 : 0;
  }
  if (ratio <= 0) {
    return 0;
  }
  if (ratio >= 1) {
    return 1;
  }
  return ratio;
}

export function formatQuotaPercent(ratio: number): string {
  return `${Math.round(clampQuotaRatio(ratio) * 100)}%`;
}

export function resolveQuotaBarTone(ratio: number): QuotaBarTone {
  const clamped: number = clampQuotaRatio(ratio);
  if (clamped >= QUOTA_DANGER_THRESHOLD) {
    return 'danger';
  }
  if (clamped >= QUOTA_WARNING_THRESHOLD) {
    return 'warning';
  }
  return 'normal';
}

function padTwoDigits(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

export function formatQuotaResetHint(rawIso: string, nowMs: number = Date.now()): string {
  const trimmed: string = rawIso.trim();
  if (trimmed.length === 0) {
    return '';
  }
  const parsedMs: number = Date.parse(trimmed);
  if (!Number.isFinite(parsedMs)) {
    return trimmed.indexOf('重置') >= 0 ? trimmed : `重置 ${trimmed}`;
  }
  const target: Date = new Date(parsedMs);
  const now: Date = new Date(nowMs);
  const timeText: string = `${padTwoDigits(target.getHours())}:${padTwoDigits(target.getMinutes())}`;
  const todayStart: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const targetDayStart: number = new Date(target.getFullYear(), target.getMonth(), target.getDate()).getTime();
  const dayDiff: number = Math.round((targetDayStart - todayStart) / 86400000);
  if (dayDiff === 0) {
    return `今天 ${timeText} 重置`;
  }
  if (dayDiff === 1) {
    return `明天 ${timeText} 重置`;
  }
  const month: number = target.getMonth() + 1;
  const day: number = target.getDate();
  if (target.getFullYear() === now.getFullYear()) {
    return `${month}月${day}日 ${timeText} 重置`;
  }
  return `${target.getFullYear()}年${month}月${day}日 ${timeText} 重置`;
}

@ComponentV2
export struct QuotaUsageMeterLine {
  @Param label: string = '';
  @Param ratio: number = 0;
  @Param detail: string = '';
  @Param resetHint: string = '';
  @Param loading: boolean = false;
  @Param unavailable: boolean = false;
  @Param compact: boolean = true;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private barColor(): string {
    const tone: QuotaBarTone = resolveQuotaBarTone(this.ratio);
    if (tone === 'danger') {
      return this.palette().dangerRed;
    }
    if (tone === 'warning') {
      return this.palette().warningAmber;
    }
    return this.palette().progressFill;
  }

  private valueText(): string {
    if (this.loading) {
      return '…';
    }
    if (this.unavailable) {
      return '—';
    }
    return formatQuotaPercent(this.ratio);
  }

  private valueColor(): string {
    if (this.loading || this.unavailable) {
      return this.palette().textTertiary;
    }
    const tone: QuotaBarTone = resolveQuotaBarTone(this.ratio);
    if (tone === 'danger') {
      return this.palette().dangerRed;
    }
    if (tone === 'warning') {
      return this.palette().warningAmber;
    }
    return this.compact ? this.palette().textSecondary : this.palette().textPrimary;
  }

  private barPercent(): number {
    if (this.unavailable) {
      return 0;
    }
    return clampQuotaRatio(this.ratio) * 100;
  }

  private barHeight(): number {
    return this.compact ? 4 : 6;
  }

  build() {
    Column({ space: this.compact ? 5 : 6 }) {
      Row({ space: KimiSpacing.XXS }) {
        Text(this.label)
          .fontSize(scaleFontSize(this.compact ? KimiTypography.MICRO : KimiTypography.CAPTION, this.fontScale))
          .lineHeight(scaleLineHeight(this.compact ? 15 : 17, this.fontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(this.valueText())
          .fontSize(scaleChromeFontSize(this.compact ? KimiTypography.MICRO : KimiTypography.CAPTION, this.fontScale))
          .lineHeight(scaleChromeLineHeight(this.compact ? 15 : 17, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.valueColor())
          .maxLines(1)
          .flexShrink(0)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(this.barHeight())
          .borderRadius(this.barHeight() / 2)
          .backgroundColor(this.palette().progressTrack)
        Row()
          .width(`${this.barPercent()}%`)
          .height(this.barHeight())
          .borderRadius(this.barHeight() / 2)
          .backgroundColor(this.barColor())
          .animation({ curve: MotionCurves.springMicro() })
      }
      .width('100%')
      .height(this.barHeight())

      if (!this.loading && !this.unavailable && this.detail.length > 0) {
        Text(this.detail)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(15, this.fontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (!this.loading && !this.unavailable && this.resetHint.length > 0) {
        Text(formatQuotaResetHint(this.resetHint))
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(15, this.fontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct QuotaUsageCard {
  @Param title: string = '套餐额度';
  @Param planLabel: string = '';
  @Param ratio5h: number = 0;
  @Param ratio7d: number = 0;
  @Param label5h: string = '5h 额度';
  @Param label7d: string = '7d 额度';
  @Param detail5h: string = '';
  @Param detail7d: string = '';
  @Param resetHint5h: string = '';
  @Param resetHint7d: string = '';
  @Param walletLabel: string = '';
  @Param walletValue: string = '';
  @Param footnote: string = '';
  @Param loading: boolean = false;
  @Param unavailable: boolean = false;
  @Param unavailableText: string = '暂不可用';
  @Param compact: boolean = true;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onTap?: () => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private cardBaseFill(): string {
    return this.compact ? this.palette().surfaceSubtle : this.palette().surfaceCard;
  }

  private pressFeedback(): RowPressFeedback {
    const baseFill: string = this.cardBaseFill();
    if (this.onTap !== undefined) {
      return new RowPressFeedback(this.isDark, baseFill);
    }
    return new RowPressFeedback(this.isDark, baseFill, baseFill);
  }

  private showHeaderRow(): boolean {
    return this.title.length > 0 || this.planLabel.length > 0 || this.onTap !== undefined;
  }

  private showWalletRow(): boolean {
    return this.walletLabel.length > 0 || this.walletValue.length > 0;
  }

  build() {
    Column({ space: this.compact ? KimiSpacing.XS : KimiSpacing.SM }) {
      if (this.showHeaderRow()) {
        Row({ space: KimiSpacing.XXS }) {
          if (this.title.length > 0) {
            Text(this.title)
              .fontSize(scaleFontSize(this.compact ? KimiTypography.MICRO : KimiTypography.TITLE_SM, this.fontScale))
              .lineHeight(scaleLineHeight(this.compact ? 15 : 21, this.fontScale))
              .fontWeight(this.compact ? FontWeight.Regular : FontWeight.Medium)
              .fontColor(this.compact ? this.palette().textTertiary : this.palette().textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          } else {
            Blank()
          }

          if (this.planLabel.length > 0) {
            Row() {
              Text(this.planLabel)
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
                .lineHeight(scaleChromeLineHeight(15, this.fontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.compact ? this.palette().surfaceCard : this.palette().surfaceSubtle)
            .flexShrink(0)
          }

          if (this.onTap !== undefined) {
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(16)
              .fontColor([this.palette().textTertiary])
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      if (!this.compact && this.loading) {
        Row({ space: KimiSpacing.XS }) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color(this.palette().textTertiary)
          Text('正在同步额度…')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
            .lineHeight(scaleLineHeight(17, this.fontScale))
            .fontColor(this.palette().textTertiary)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else if (!this.compact && this.unavailable) {
        Text(this.unavailableText.length > 0 ? this.unavailableText : '暂不可用')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
          .lineHeight(scaleLineHeight(18, this.fontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      } else {
        if (this.label5h.length > 0) {
          QuotaUsageMeterLine({
            label: this.label5h,
            ratio: this.ratio5h,
            detail: this.detail5h,
            resetHint: this.resetHint5h,
            loading: this.loading,
            unavailable: this.unavailable,
            compact: this.compact,
            isDark: this.isDark,
            fontScale: this.fontScale
          })
        }

        if (this.label7d.length > 0) {
          QuotaUsageMeterLine({
            label: this.label7d,
            ratio: this.ratio7d,
            detail: this.detail7d,
            resetHint: this.resetHint7d,
            loading: this.loading,
            unavailable: this.unavailable,
            compact: this.compact,
            isDark: this.isDark,
            fontScale: this.fontScale
          })
        }
      }

      if (this.showWalletRow()) {
        Divider()
          .strokeWidth(0.5)
          .color(this.palette().borderHairline)
          .width('100%')

        Row({ space: KimiSpacing.XS }) {
          Text(this.walletLabel.length > 0 ? this.walletLabel : '额外用量钱包')
            .fontSize(scaleFontSize(this.compact ? KimiTypography.MICRO : KimiTypography.CAPTION, this.fontScale))
            .lineHeight(scaleLineHeight(this.compact ? 15 : 17, this.fontScale))
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.walletValue.length > 0) {
            Text(this.walletValue)
              .fontSize(scaleFontSize(this.compact ? KimiTypography.MICRO : KimiTypography.BODY, this.fontScale))
              .lineHeight(scaleLineHeight(this.compact ? 15 : 20, this.fontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      if (this.footnote.length > 0) {
        Text(this.footnote)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(16, this.fontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      }
    }
    .width('100%')
    .padding(this.compact
      ? { left: KimiSpacing.SM, right: KimiSpacing.SM, top: 10, bottom: KimiSpacing.SM }
      : { left: KimiSpacing.MD, right: KimiSpacing.MD, top: KimiSpacing.MD, bottom: KimiSpacing.MD })
    .borderRadius(this.compact ? KimiRadiusScale.MEDIUM : KimiRadiusScale.LARGE)
    .border(this.compact
      ? { width: 0, color: TRANSPARENT_STROKE }
      : { width: 0.5, color: this.palette().borderHairline })
    .alignItems(HorizontalAlign.Start)
    .attributeModifier(this.pressFeedback())
    .onClick(() => {
      if (this.onTap !== undefined) {
        this.onTap();
      }
    })
  }
}
