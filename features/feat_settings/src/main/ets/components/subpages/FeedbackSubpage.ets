import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MaterialCapabilityReport,
  MaterialGate,
  MotionCurves,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  DataSourceProvider,
  getWorkspaceFocusStore,
  ServerCapabilities,
  WorkspaceFocusStore
} from '@kimi/core_network';
import {
  AppPreferencesStore,
  DocumentSaveResult,
  FEEDBACK_API_URL,
  getAppPreferencesStore,
  isFeedbackApiEnabled,
  saveBytesWithSystemPicker
} from '@kimi/core_storage';
import { InstalledAppVersion, readInstalledAppVersion } from '../../models/AppUpdate';
import {
  buildDiagnosticLines,
  buildFeedbackReportText,
  buildFeedbackSubmitPayload,
  DIAGNOSTIC_EXCLUDED_ITEMS,
  DIAGNOSTIC_INCLUDED_ITEMS,
  DiagnosticSummaryInput,
  FEEDBACK_CATEGORIES,
  FEEDBACK_MAX_CHARS,
  FeedbackSubmitPayload,
  FeedbackSubmitResult,
  submitFeedbackToEndpoint
} from '../../models/FeedbackSupport';
import { appFontScaleLabel, colorModeLabel } from '../../models/SettingsUiTypes';
import { SettingsGroupedCard } from '../common/SettingsNativeRows';

@ComponentV2
export struct FeedbackSubpage {
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private caps: ServerCapabilities = DataSourceProvider.getActiveDataSource().getCapabilities();

  @Local private feedbackCategory: string = FEEDBACK_CATEGORIES[0];
  @Local private feedbackDescription: string = '';
  @Local private includeDiagnostics: boolean = true;
  @Local private diagnosticsExpanded: boolean = false;
  @Local private exportingFeedback: boolean = false;
  @Local private submittingFeedback: boolean = false;
  @Local private statusNotice: string = '';
  @Local private statusError: boolean = false;

  private readonly installedVersion: InstalledAppVersion = readInstalledAppVersion();
  private readonly capabilityReport: MaterialCapabilityReport = MaterialGate.getCapabilityReport();
  private readonly onlineFeedbackEnabled: boolean = isFeedbackApiEnabled();
  private visible: boolean = false;

  aboutToAppear(): void {
    this.visible = true;
    this.caps = DataSourceProvider.getActiveDataSource().getCapabilities();
  }

  aboutToDisappear(): void {
    this.visible = false;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private modeLabel(): string {
    if (this.focus.activeDataSourceMode === 'live_relay') {
      return '公网中转';
    }
    if (this.focus.activeDataSourceMode === 'live_local') {
      return '局域网直连';
    }
    return '示例演示';
  }

  private formFactorLabel(): string {
    if (this.bp.shellFormFactor === 'outer_mini') {
      return '折叠外屏';
    }
    if (this.bp.shellFormFactor === 'split_dual') {
      return '展开双栏';
    }
    if (this.bp.shellFormFactor === 'split_triple') {
      return '平板三栏';
    }
    return '单栏手机';
  }

  private diagnosticInput(): DiagnosticSummaryInput {
    return {
      versionName: this.installedVersion.versionName,
      versionCode: this.installedVersion.versionCode,
      sdkApiVersion: this.capabilityReport.sdkApiVersion,
      formFactorLabel: this.formFactorLabel(),
      breakpointLabel: this.bp.breakpointLabel,
      modeLabel: this.modeLabel(),
      serverVersion: this.caps.serverVersion,
      connectionHealth: `${this.focus.connectionHealth}`,
      colorModeLabel: colorModeLabel(this.focus.colorModePreference),
      fontScaleLabel: appFontScaleLabel(this.prefs.appFontScale)
    };
  }

  private buildFeedbackFileName(): string {
    const now: Date = new Date();
    const yyyy: string = `${now.getFullYear()}`;
    const mmNum: number = now.getMonth() + 1;
    const ddNum: number = now.getDate();
    const mm: string = mmNum < 10 ? `0${mmNum}` : `${mmNum}`;
    const dd: string = ddNum < 10 ? `0${ddNum}` : `${ddNum}`;
    return `moontide-diagnostics-${yyyy}${mm}${dd}.txt`;
  }

  private showToast(message: string, duration: number = 1800): void {
    try {
      this.getUIContext().getPromptAction().showToast({
        message: message,
        duration: duration
      });
    } catch (_err) {
    }
  }

  private async copyFeedbackReport(): Promise<void> {
    try {
      const report: string = buildFeedbackReportText(
        this.feedbackCategory,
        this.feedbackDescription,
        this.includeDiagnostics,
        this.diagnosticInput()
      );
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, report);
      await pasteboard.getSystemPasteboard().setData(data);
      this.statusError = false;
      this.statusNotice = '已复制脱敏诊断报告至剪贴板。';
      this.showToast('已复制诊断报告', 1600);
    } catch (_err) {
      this.statusError = true;
      this.statusNotice = '无法写入系统剪贴板，请改用「导出诊断报告」。';
    }
  }

  private async exportDiagnosticsReport(): Promise<void> {
    if (this.exportingFeedback) {
      return;
    }
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (host === undefined) {
      this.statusError = true;
      this.statusNotice = '暂时无法打开系统文件保存器，请稍后重试。';
      return;
    }
    this.exportingFeedback = true;
    this.statusError = false;
    this.statusNotice = '';
    try {
      const fileName: string = this.buildFeedbackFileName();
      const report: string = buildFeedbackReportText(
        this.feedbackCategory,
        this.feedbackDescription,
        this.includeDiagnostics,
        this.diagnosticInput()
      );
      const encoded: Uint8Array = new util.TextEncoder().encodeInto(report);
      const bytes: ArrayBuffer = encoded.buffer.slice(encoded.byteOffset, encoded.byteOffset + encoded.byteLength);
      const result: DocumentSaveResult = await saveBytesWithSystemPicker(host, fileName, bytes);
      if (!this.visible) {
        return;
      }
      if (result.status === 'saved') {
        this.statusError = false;
        this.statusNotice = `已导出脱敏诊断报告「${fileName}」。`;
        this.showToast(`已导出「${fileName}」`, 1800);
      } else if (result.status === 'cancelled') {
        this.statusError = false;
        this.statusNotice = '已取消导出。';
      } else {
        this.statusError = true;
        this.statusNotice = '导出诊断报告失败，请重试。';
      }
    } catch (_err) {
      if (this.visible) {
        this.statusError = true;
        this.statusNotice = '导出诊断报告失败，请重试。';
      }
    } finally {
      this.exportingFeedback = false;
    }
  }

  private async submitFeedbackOnline(): Promise<void> {
    if (!this.onlineFeedbackEnabled || this.submittingFeedback) {
      return;
    }
    if (this.feedbackDescription.trim().length === 0) {
      this.statusError = true;
      this.statusNotice = '请先填写问题描述或建议后再提交。';
      return;
    }
    this.submittingFeedback = true;
    this.statusError = false;
    this.statusNotice = '';
    try {
      const payload: FeedbackSubmitPayload = buildFeedbackSubmitPayload(
        this.feedbackCategory,
        this.feedbackDescription,
        this.includeDiagnostics,
        this.diagnosticInput()
      );
      const result: FeedbackSubmitResult = await submitFeedbackToEndpoint(FEEDBACK_API_URL, payload);
      if (!this.visible) {
        return;
      }
      if (result.ok) {
        this.feedbackDescription = '';
        this.statusError = false;
        this.statusNotice = result.ticketId !== undefined && result.ticketId.length > 0
          ? `反馈已提交（编号 ${result.ticketId}），感谢你的反馈。`
          : '反馈已提交，感谢你的反馈。';
        this.showToast('反馈已提交', 1800);
      } else {
        this.statusError = true;
        this.statusNotice = result.message ?? '提交反馈失败，请导出诊断报告。';
      }
    } finally {
      this.submittingFeedback = false;
    }
  }

  build() {
    Column({ space: 0 }) {
      Scroll() {
        Column({ space: KimiSpacing.MD }) {
          if (!this.onlineFeedbackEnabled) {
            SettingsGroupedCard({
              isDark: this.focus.isDarkTheme(),
              isModalMode: this.isModalMode
            }) {
              Column({ space: 6 }) {
                Text('在线反馈通道开通中')
                  .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
                  .width('100%')
                Text('当前版本不会自动上传任何反馈数据。你可以填写现象并导出脱敏诊断报告保存本地，待在线通道启用后也将支持直接提交。')
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                  .fontColor(this.palette().textSecondary)
                  .width('100%')
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 14, bottom: 14 })
              .alignItems(HorizontalAlign.Start)
            }
          }

          SettingsGroupedCard({
            groupTitle: '问题分类与说明',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            Column({ space: KimiSpacing.SM }) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(FEEDBACK_CATEGORIES, (category: string) => {
                  Text(category)
                    .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                    .lineHeight(scaleChromeLineHeight(17, this.prefs.appFontScale))
                    .fontWeight(this.feedbackCategory === category ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor(this.feedbackCategory === category
                      ? this.palette().accentBlue
                      : this.palette().textSecondary)
                    .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                    .margin({ right: 8, bottom: 8 })
                    .borderRadius(KimiRadius.PILL)
                    .backgroundColor(this.feedbackCategory === category
                      ? this.palette().accentBlueSoft
                      : this.palette().canvasBg)
                    .border({
                      width: 1,
                      color: this.feedbackCategory === category
                        ? this.palette().accentBlue
                        : this.palette().borderHairline
                    })
                    .onClick(() => {
                      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
                        this.feedbackCategory = category;
                      });
                    })
                }, (category: string) => `fb-cat-${category}-${this.feedbackCategory === category ? 'on' : 'off'}`)
              }
              .width('100%')

              Row() {
                Text('现象描述或建议')
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textSecondary)
                  .layoutWeight(1)
                Text(`${this.feedbackDescription.length} / ${FEEDBACK_MAX_CHARS}`)
                  .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                  .fontColor(this.palette().textTertiary)
              }
              .width('100%')

              TextArea({
                text: this.feedbackDescription,
                placeholder: '请描述遇到的具体现象、复现步骤或功能建议…'
              })
                .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
                .fontColor(this.palette().textPrimary)
                .placeholderColor(this.palette().textTertiary)
                .backgroundColor(this.palette().canvasBg)
                .borderRadius(KimiRadius.SM)
                .border({ width: 1, color: this.palette().borderHairline })
                .width('100%')
                .height(124)
                .maxLength(FEEDBACK_MAX_CHARS)
                .onChange((value: string) => {
                  this.feedbackDescription = value;
                  if (this.statusNotice.length > 0) {
                    this.statusNotice = '';
                    this.statusError = false;
                  }
                })
            }
            .width('100%')
            .padding(16)
            .alignItems(HorizontalAlign.Start)
          }

          SettingsGroupedCard({
            groupTitle: '诊断报告内容说明',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            Column({ space: KimiSpacing.SM }) {
              Row({ space: KimiSpacing.SM }) {
                Column({ space: 2 }) {
                  Text('附带脱敏诊断信息')
                    .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette().textPrimary)
                    .width('100%')
                  Text('导出或提交时附带设备形态、版本与脱敏状态')
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                    .fontColor(this.palette().textTertiary)
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.includeDiagnostics })
                  .selectedColor(this.palette().selectionIndicator)
                  .onChange((isOn: boolean) => {
                    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
                      this.includeDiagnostics = isOn;
                    });
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Column({ space: 4 }) {
                Text('诊断报告包含：')
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
                  .width('100%')
                ForEach(DIAGNOSTIC_INCLUDED_ITEMS, (item: string) => {
                  Text(`· ${item}`)
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
                    .fontColor(this.palette().textSecondary)
                    .width('100%')
                }, (item: string) => `inc-${item}`)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              Column({ space: 4 }) {
                Text('诊断报告不包含：')
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
                  .width('100%')
                ForEach(DIAGNOSTIC_EXCLUDED_ITEMS, (item: string) => {
                  Text(`· ${item}`)
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
                    .fontColor(this.palette().textSecondary)
                    .width('100%')
                }, (item: string) => `exc-${item}`)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              if (this.includeDiagnostics) {
                Row({ space: 4 }) {
                  Text(this.diagnosticsExpanded ? '收起当前附带字段' : '查看当前附带的脱敏字段')
                    .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                    .fontColor(this.palette().accentLink)
                  SymbolGlyph($r('sys.symbol.chevron_down'))
                    .fontSize(scaleChromeFontSize(12, this.prefs.appFontScale))
                    .fontColor([this.palette().accentLink])
                    .rotate({ angle: this.diagnosticsExpanded ? 180 : 0 })
                    .animation({ curve: MotionCurves.springMicro() })
                }
                .padding({ top: 2, bottom: 2 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
                    this.diagnosticsExpanded = !this.diagnosticsExpanded;
                  });
                })

                if (this.diagnosticsExpanded) {
                  Column({ space: 4 }) {
                    ForEach(buildDiagnosticLines(this.diagnosticInput()), (line: string, index: number) => {
                      Text(line)
                        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                        .fontFamily('HarmonyOS Sans Mono')
                        .fontColor(this.palette().textSecondary)
                        .width('100%')
                    }, (line: string, index: number) => `diag-${index}-${line}`)
                  }
                  .width('100%')
                  .padding(KimiSpacing.XS)
                  .borderRadius(KimiRadius.XS)
                  .backgroundColor(this.palette().canvasBg)
                  .border({ width: 0.5, color: this.palette().borderHairline })
                  .alignItems(HorizontalAlign.Start)
                }
              }
            }
            .width('100%')
            .padding(16)
            .alignItems(HorizontalAlign.Start)
          }

          if (this.statusNotice.length > 0) {
            Text(this.statusNotice)
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .fontColor(this.statusError ? this.palette().dangerRed : this.palette().successGreen)
              .width('100%')
              .padding({ left: 4, right: 4 })
          }
        }
        .width('100%')
        .padding({
          left: KimiSpacing.MD,
          right: KimiSpacing.MD,
          top: KimiSpacing.SM,
          bottom: KimiSpacing.MD
        })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)

      Row({ space: KimiSpacing.XS }) {
        if (this.onlineFeedbackEnabled) {
          Button(this.exportingFeedback ? '正在导出…' : '导出诊断报告')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .backgroundColor(this.palette().surfaceSubtle)
            .borderRadius(KimiRadius.PILL)
            .border({ width: 1, color: this.palette().borderHairline })
            .height(42)
            .layoutWeight(1)
            .enabled(!this.exportingFeedback && !this.submittingFeedback)
            .onClick(() => {
              void this.exportDiagnosticsReport();
            })

          Button(this.submittingFeedback ? '正在提交…' : '提交')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primaryOnBrand)
            .backgroundColor(this.palette().primaryBrand)
            .borderRadius(KimiRadius.PILL)
            .height(42)
            .layoutWeight(1)
            .enabled(!this.submittingFeedback)
            .onClick(() => {
              void this.submitFeedbackOnline();
            })
        } else {
          Button('复制报告')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .backgroundColor(this.palette().surfaceSubtle)
            .borderRadius(KimiRadius.PILL)
            .border({ width: 1, color: this.palette().borderHairline })
            .height(42)
            .layoutWeight(1)
            .enabled(!this.exportingFeedback)
            .onClick(() => {
              void this.copyFeedbackReport();
            })

          Button(this.exportingFeedback ? '正在导出…' : '导出诊断报告')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primaryOnBrand)
            .backgroundColor(this.palette().primaryBrand)
            .borderRadius(KimiRadius.PILL)
            .height(42)
            .layoutWeight(1)
            .enabled(!this.exportingFeedback)
            .onClick(() => {
              void this.exportDiagnosticsReport();
            })
        }
      }
      .width('100%')
      .padding({
        left: KimiSpacing.MD,
        right: KimiSpacing.MD,
        top: KimiSpacing.SM,
        bottom: Math.max(KimiSpacing.MD, this.bottomReserveVp)
      })
      .backgroundColor(this.palette().canvasBg)
      .border({ width: { top: 0.5 }, color: this.palette().borderHairline })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
  }
}
