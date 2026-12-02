import {
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  DataSourceProvider,
  getWorkspaceFocusStore,
  isProtocolMajorNewer,
  ServerCapabilities,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';

@ComponentV2
export struct ProtocolUpgradeNoticeBanner {
  @Param horizontalMargin: number = KimiSpacing.MD;
  @Param topMargin: number = 0;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private caps: ServerCapabilities = DataSourceProvider.getActiveDataSource().getCapabilities();

  aboutToAppear(): void {
    this.syncCapabilities();
  }

  @Monitor(
    'focus.activeDeviceId',
    'focus.activeHostId',
    'focus.activeDataSourceMode',
    'focus.remoteFocusRevision',
    'focus.lastScenarioEventSeq'
  )
  onSourceContextChanged(): void {
    this.syncCapabilities();
  }

  private syncCapabilities(): void {
    this.caps = DataSourceProvider.getActiveDataSource().getCapabilities();
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private detectedVersion(): string {
    const raw: string = this.caps.kimiAgentProtocolVersion.trim();
    if (raw.length > 0) {
      return raw;
    }
    return this.caps.protocolMajorVersion > 1 ? `${this.caps.protocolMajorVersion}.0.0` : '';
  }

  private shouldShow(): boolean {
    const newer: boolean = this.caps.protocolMajorVersion > 1 ||
      isProtocolMajorNewer(this.caps.kimiAgentProtocolVersion, 1);
    if (!newer) {
      return false;
    }
    const versionKey: string = this.detectedVersion();
    return versionKey.length > 0 && this.focus.protocolUpgradeNoticeDismissedVersion !== versionKey;
  }

  private dismiss(): void {
    const versionKey: string = this.detectedVersion();
    if (versionKey.length > 0) {
      this.focus.protocolUpgradeNoticeDismissedVersion = versionKey;
    }
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
  }

  build() {
    if (this.shouldShow()) {
      Row({ space: KimiSpacing.XS }) {
        Row()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.palette().warningAmber)
          .flexShrink(0)

        Text(`远端电脑已升级至协议 v${this.detectedVersion()}，部分新交互将以只读方式呈现，建议升级手机端。`)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.palette().textSecondary])
        }
        .width(36)
        .height(36)
        .backgroundColor(this.palette().surfaceCard)
        .accessibilityText('关闭协议升级提示')
        .onClick(() => {
          this.dismiss();
        })
      }
      .width('100%')
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.XS, top: 7, bottom: 7 })
      .borderRadius(KimiRadiusScale.MEDIUM)
      .backgroundColor(this.palette().warningAmberSoft)
      .border({ width: 0.5, color: this.palette().borderHairline })
      .alignItems(VerticalAlign.Center)
      .margin({
        left: this.horizontalMargin,
        right: this.horizontalMargin,
        top: this.topMargin,
        bottom: 4
      })
    }
  }
}
