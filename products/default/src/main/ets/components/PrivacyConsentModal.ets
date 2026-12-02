import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  AppPreferencesStore,
  getAppPreferencesStore,
  LegalDocumentKind,
  LegalSection,
  PRIVACY_POLICY_SECTIONS,
  PRIVACY_SUMMARY_POINTS,
  USER_AGREEMENT_SECTIONS
} from '@kimi/core_storage';
import { privacyConsentBridge } from '../services/PrivacyConsentBridge';

@ComponentV2
export struct PrivacyConsentModal {
  @Param isDark: boolean = false;
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private document?: LegalDocumentKind = undefined;
  @Local private agreeing: boolean = false;
  @Local private errorText: string = '';

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private compact(): boolean {
    return this.bp.heightVp < 420 || this.bp.widthVp < 360;
  }

  private cardWidth(): number {
    const inset: number = Math.max(this.compact() ? 10 : 16, this.bp.cornerInsetVp / 2);
    const maxWidth: number = this.bp.isWideSplitLayout ? 440 : 360;
    return Math.min(maxWidth, this.bp.widthVp - inset * 2);
  }

  private cardHeight(): number {
    const available: number = this.bp.heightVp - this.bp.topSafeAreaVp - this.bp.bottomSafeAreaVp - 16;
    return Math.min(this.document === undefined ? 408 : 570, available);
  }

  private async agree(): Promise<void> {
    if (this.agreeing) {
      return;
    }
    this.agreeing = true;
    this.errorText = '';
    try {
      if (!await privacyConsentBridge.agree()) {
        this.errorText = '暂时无法清理旧凭证，请重试。';
      }
    } catch (_error) {
      this.errorText = '暂时无法保存授权，请重试。';
    } finally {
      this.agreeing = false;
    }
  }

  @Builder
  private consentSummary(): void {
    Text('用户协议与隐私政策')
      .width('100%')
      .fontSize(scaleFontSize(this.compact() ? 19 : 22, this.prefs.appFontScale))
      .lineHeight(scaleLineHeight(this.compact() ? 25 : 29, this.prefs.appFontScale))
      .fontWeight(FontWeight.Bold)
      .fontColor(this.palette().textPrimary)
      .accessibilityGroup(true)

    Scroll() {
      Column({ space: 8 }) {
        Text('欢迎使用月引。请在继续前阅读用户协议和隐私政策。')
          .width('100%')
          .fontSize(scaleFontSize(14, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
        ForEach(PRIVACY_SUMMARY_POINTS, (point: string) => {
          Row({ space: 7 }) {
            Row()
              .width(4)
              .height(4)
              .borderRadius(2)
              .backgroundColor(this.palette().accentLink)
              .margin({ top: 8 })
              .accessibilityLevel('no')
            Text(point)
              .layoutWeight(1)
              .fontSize(scaleFontSize(13, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
          }
          .alignItems(VerticalAlign.Top)
          .width('100%')
        }, (point: string) => point)
        if (this.errorText.length > 0) {
          Text(this.errorText)
            .width('100%')
            .fontSize(scaleFontSize(13, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
            .fontColor(this.palette().textPrimary)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .align(Alignment.TopStart)
    .scrollBar(BarState.Auto)

    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      Text('阅读完整')
        .fontSize(scaleFontSize(13, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .margin({ right: 2 })
      this.documentButton('《用户协议》', 'user_agreement')
      Text('与')
        .fontSize(scaleFontSize(13, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .margin({ left: 2, right: 2 })
      this.documentButton('《隐私政策》', 'privacy_policy')
    }
    .width('100%')

    Row({ space: 8 }) {
      this.consentButton('不同意并退出', false)
      this.consentButton(this.agreeing ? '正在处理…' : '同意并继续', true)
    }
    .width('100%')
  }

  @Builder
  private documentButton(label: string, kind: LegalDocumentKind): void {
    Button(label, { type: ButtonType.Normal })
      .fontSize(scaleChromeFontSize(13, this.prefs.appFontScale))
      .fontWeight(FontWeight.Medium)
      .fontColor(this.palette().accentLink)
      .backgroundColor(Color.Transparent)
      .padding({ left: 0, right: 0 })
      .constraintSize({ minHeight: 36 })
      .enabled(!this.agreeing)
      .onClick((): void => {
        this.document = kind;
      })
  }

  @Builder
  private consentButton(label: string, primary: boolean): void {
    Button(label, { type: ButtonType.Capsule })
      .layoutWeight(1)
      .constraintSize({ minHeight: 44 })
      .fontSize(scaleChromeFontSize(14, this.prefs.appFontScale))
      .fontWeight(FontWeight.Medium)
      .fontColor(primary ? this.palette().primaryOnBrand : this.palette().textPrimary)
      .backgroundColor(primary ? this.palette().primaryBrand : this.palette().surfaceSubtle)
      .border({ width: primary ? 0 : 1, color: this.palette().borderHairline })
      .enabled(!this.agreeing)
      .onClick((): void => {
        if (primary) {
          void this.agree();
        } else {
          void privacyConsentBridge.decline();
        }
      })
  }

  @Builder
  private documentContent(title: string, sections: LegalSection[]): void {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(14)
          .fontColor([this.palette().accentLink])
        Text('返回')
          .fontSize(scaleChromeFontSize(14, this.prefs.appFontScale))
          .fontColor(this.palette().accentLink)
      }
      .alignItems(VerticalAlign.Center)
    }
    .constraintSize({ minHeight: 44 })
    .padding({ left: 0, right: 12 })
    .backgroundColor(Color.Transparent)
    .accessibilityText('返回协议摘要')
    .onClick((): void => {
      this.document = undefined;
    })
    Scroll() {
      Column({ space: 14 }) {
        Text(title)
          .width('100%')
          .fontSize(scaleFontSize(this.compact() ? 19 : 22, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(this.compact() ? 25 : 29, this.prefs.appFontScale))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
        ForEach(sections, (section: LegalSection) => {
          Column({ space: 5 }) {
            Text(section.title)
              .width('100%')
              .fontSize(scaleFontSize(15, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textPrimary)
            Text(section.body)
              .width('100%')
              .fontSize(scaleFontSize(14, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(22, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
        }, (section: LegalSection) => section.title)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .align(Alignment.TopStart)
    .scrollBar(BarState.Auto)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: this.compact() ? 4 : 10 }) {
        if (this.document === 'user_agreement') {
          this.documentContent('用户协议', USER_AGREEMENT_SECTIONS);
        } else if (this.document === 'privacy_policy') {
          this.documentContent('隐私政策', PRIVACY_POLICY_SECTIONS);
        } else {
          this.consentSummary();
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width(this.cardWidth())
      .height(this.cardHeight())
      .padding(this.compact() ? 12 : 20)
      .borderRadius(KimiRadiusScale.LARGE)
      .backgroundColor(this.palette().surfaceElevated)
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.bp.topSafeAreaVp, bottom: this.bp.bottomSafeAreaVp })
    .backgroundColor(this.palette().scrimOverlay)
  }
}
