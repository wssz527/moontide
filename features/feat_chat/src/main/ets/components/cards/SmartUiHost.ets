import { pasteboard } from '@kit.BasicServicesKit';
import {
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  SmartUiPayload,
  SmartUiRendererKind,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { InteractionEndedHandler } from '../../models/ChatInteractionModels';
import { ChatRowModel } from '../../models/ChatRowModels';
import { PlanReviewCard } from './PlanReviewCard';

const MONO_FONT: string = 'HarmonyOS Sans Mono';
const COPY_FEEDBACK_MS: number = 1600;
const RAW_PREVIEW_LIMIT: number = 2400;

function smartUiKindBadge(kind: SmartUiRendererKind): string {
  switch (kind) {
    case 'plan_review':
      return '计划审阅';
    case 'mermaid':
      return 'Mermaid 图表';
    case 'svg':
      return 'SVG 矢量图';
    case 'html':
      return 'HTML 片段';
    case 'unknown_interaction':
      return '新版本交互';
    case 'unknown_display':
      return '只读展示块';
    case 'unknown_turn_item':
      return '只读消息项';
    default:
      return '只读兼容';
  }
}

function formatJsonPreview(raw: string): string {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return '';
  }
  let formatted: string = trimmed;
  try {
    formatted = JSON.stringify(JSON.parse(trimmed), null, 2);
  } catch (_err) {
    formatted = trimmed;
  }
  if (formatted.length > RAW_PREVIEW_LIMIT) {
    return `${formatted.substring(0, RAW_PREVIEW_LIMIT)}\n…（载荷已截断，点复制获取完整源码）`;
  }
  return formatted;
}

@ComponentV2
export struct SmartUiHost {
  @Require @Param payload: SmartUiPayload;
  @Require @Param focus: WorkspaceFocusStore;
  @Param isDark: boolean = false;
  @Param row?: ChatRowModel = undefined;
  @Param hostId: string = '';
  @Param actionsInDock: boolean = true;
  @Param compact: boolean = false;
  @Param onInteractionEnded?: InteractionEndedHandler = undefined;
  @Param onNotice?: (message: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private detailExpanded: boolean = false;
  @Local private copied: boolean = false;

  private copyTimer: number = -1;
  private disposed: boolean = false;

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.copyTimer >= 0) {
      clearTimeout(this.copyTimer);
      this.copyTimer = -1;
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private isInteractivePreviewKind(): boolean {
    return this.payload.kind === 'mermaid' || this.payload.kind === 'svg' || this.payload.kind === 'html';
  }

  private isUnknownInteraction(): boolean {
    return this.payload.kind === 'unknown_interaction';
  }

  private rawPayloadText(): string {
    if (this.payload.rawJson.trim().length > 0) {
      return this.payload.rawJson;
    }
    return this.payload.source;
  }

  private displayTitle(): string {
    if (this.payload.title.trim().length > 0) {
      return this.payload.title.trim();
    }
    return smartUiKindBadge(this.payload.kind);
  }

  private guidanceText(): string {
    if (this.isUnknownInteraction()) {
      return '当前客户端暂不支持此新交互，请在电脑端处理。';
    }
    if (this.payload.kind === 'unknown_display') {
      return '电脑端返回了新版本工具展示卡片，当前以只读兼容模式呈现，可在电脑端查看完整交互。';
    }
    return '电脑端返回了新版本消息类型，当前以只读兼容模式呈现，可在电脑端查看完整内容。';
  }

  private emitNotice(message: string): void {
    if (this.onNotice !== undefined) {
      this.onNotice(message);
      return;
    }
    try {
      this.getUIContext().getPromptAction().showToast({
        message: message,
        duration: 1800
      });
    } catch (_err) {
    }
  }

  private async copyPayload(): Promise<void> {
    const text: string = this.rawPayloadText();
    if (text.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
    } catch (_err) {
      this.emitNotice('复制失败，请稍后重试');
      return;
    }
    void HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.copied = true;
    this.emitNotice('已复制原始载荷');
    if (this.copyTimer >= 0) {
      clearTimeout(this.copyTimer);
    }
    this.copyTimer = setTimeout(() => {
      this.copyTimer = -1;
      if (!this.disposed) {
        this.copied = false;
      }
    }, COPY_FEEDBACK_MS);
  }

  private openPreview(): void {
    void HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.focus.openSmartUiPreview(
      this.displayTitle(),
      this.payload.kind,
      this.payload.source,
      this.payload.rawJson
    );
  }

  @Builder
  private renderInteractivePreviewStrip(): void {
    Row({ space: KimiSpacing.XS }) {
      SymbolGlyph($r('sys.symbol.eye'))
        .fontSize(15)
        .fontColor([this.palette().accentBlue])

      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text(this.displayTitle())
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 15))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(smartUiKindBadge(this.payload.kind))
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 12))
            .fontColor(this.palette().accentBlue)
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().accentBlueSoft)
        }
        Text('独立沙箱中安全查看图形与源码')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text('交互预览')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().accentOnPrimary)
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.palette().accentPrimary)
        .onClick(() => {
          this.openPreview();
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
    .border({ width: 0.5, color: this.palette().borderHairline })
  }

  @Builder
  private renderReadonlyFallback(): void {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.info_circle'))
          .fontSize(14)
          .fontColor([this.isUnknownInteraction() ? this.palette().warningAmber : this.palette().textSecondary])

        Text(smartUiKindBadge(this.payload.kind))
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 12))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isUnknownInteraction() ? this.palette().warningAmber : this.palette().textSecondary)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.isUnknownInteraction()
            ? this.palette().warningAmberSoft
            : this.palette().surfaceCard)

        Text(this.displayTitle())
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 15))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text('只读')
          .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.guidanceText())
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
        .lineHeight(scaleLineHeight(17, this.prefs.appFontScale, 21))
        .fontColor(this.palette().textSecondary)
        .width('100%')

      if (this.payload.source.trim().length > 0 && !this.isUnknownInteraction()) {
        Text(this.payload.source.trim())
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 16))
          .lineHeight(scaleLineHeight(19, this.prefs.appFontScale, 24))
          .fontColor(this.palette().textPrimary)
          .maxLines(this.detailExpanded ? 40 : 4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (this.rawPayloadText().length > 0) {
        Row({ space: 8 }) {
          Text(this.detailExpanded ? '收起载荷详情' : '查看载荷详情')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentLink)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().surfaceCard)
            .onClick(() => {
              this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
                this.detailExpanded = !this.detailExpanded;
              });
            })

          Text(this.copied ? '已复制' : '复制载荷')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
            .fontColor(this.copied ? this.palette().successGreen : this.palette().textSecondary)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().surfaceCard)
            .onClick(() => {
              void this.copyPayload();
            })

          Blank()
        }
        .width('100%')
      }

      if (this.detailExpanded && this.rawPayloadText().length > 0) {
        Column() {
          Text(formatJsonPreview(this.rawPayloadText()))
            .fontSize(scaleFontSize(11, this.prefs.appFontScale, 14))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale, 20))
            .fontFamily(MONO_FONT)
            .fontColor(this.palette().textSecondary)
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .borderRadius(KimiRadius.XS)
        .backgroundColor(this.palette().surfaceCard)
        .border({ width: 0.5, color: this.palette().borderHairline })
        .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.isUnknownInteraction()
      ? this.palette().warningAmberSoft
      : this.palette().surfaceSubtle)
    .border({
      width: 0.5,
      color: this.isUnknownInteraction() ? this.palette().warningAmber : this.palette().borderHairline
    })
  }

  build() {
    if (this.payload.kind === 'plan_review' && this.row !== undefined && this.row.planReview !== undefined) {
      PlanReviewCard({
        sessionId: this.payload.sessionId,
        interactionId: this.payload.interactionId,
        hostId: this.hostId.length > 0 ? this.hostId : this.focus.activeHostId,
        row: this.row,
        actionsInDock: this.actionsInDock,
        display: this.row.planReview,
        isDark: this.isDark,
        compactHeight: this.compact,
        embedded: true,
        onInteractionEnded: this.onInteractionEnded
      })
    } else if (this.isInteractivePreviewKind()) {
      this.renderInteractivePreviewStrip()
    } else {
      this.renderReadonlyFallback()
    }
  }
}
