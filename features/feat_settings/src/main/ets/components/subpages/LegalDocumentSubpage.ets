import {
  getKimiPalette,
  KimiColorPalette,
  KimiSpacing,
  KimiTypography,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { getWorkspaceFocusStore, WorkspaceFocusStore } from '@kimi/core_network';
import {
  AppPreferencesStore,
  CURRENT_PRIVACY_POLICY_VERSION,
  getAppPreferencesStore,
  LegalDocumentKind,
  LegalSection,
  PRIVACY_POLICY_SECTIONS,
  USER_AGREEMENT_SECTIONS
} from '@kimi/core_storage';
import { SettingsGroupedCard } from '../common/SettingsNativeRows';

@ComponentV2
export struct LegalDocumentSubpage {
  @Param kind: LegalDocumentKind = 'user_agreement';
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private sections(): LegalSection[] {
    return this.kind === 'privacy_policy' ? PRIVACY_POLICY_SECTIONS : USER_AGREEMENT_SECTIONS;
  }

  build() {
    Scroll() {
      Column({ space: KimiSpacing.MD }) {
        Text(`月引 · 文本版本 ${CURRENT_PRIVACY_POLICY_VERSION}`)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
          .padding({ left: 12, right: 12 })

        SettingsGroupedCard({
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          Column({ space: KimiSpacing.MD }) {
            ForEach(this.sections(), (section: LegalSection) => {
              Column({ space: 6 }) {
                Text(section.title)
                  .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
                  .width('100%')
                Text(section.body)
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
                  .fontColor(this.palette().textSecondary)
                  .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }, (section: LegalSection) => `${this.kind}-${section.title}`)
          }
          .width('100%')
          .padding(16)
          .alignItems(HorizontalAlign.Start)
        }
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
    .backgroundColor(this.palette().canvasBg)
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Top)
  }
}
