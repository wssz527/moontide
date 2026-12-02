import { pasteboard } from '@kit.BasicServicesKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiTypography,
  MotionCurves,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleFontSize
} from '@kimi/core_design';
import { WorkspaceFocusStore } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { ChatRowModel } from '../../models/ChatRowModels';
import { ChatContextImageItem } from '../../models/ChatContextImages';
import { AssistantFooterActionPlan, resolveAssistantFooterActions } from '../../models/ChatSlashSkillModels';
import { RichMarkdownContent } from './RichMarkdownContent';
import {
  SelectionSource,
  applySelectionAction
} from './SelectionActions';

const COPY_FEEDBACK_MS: number = 1600;

@ComponentV2
export struct AssistantMessageCard {
  @Param row: ChatRowModel = new ChatRowModel();
  @Param isDark: boolean = false;
  @Param showFooter: boolean = false;
  @Require @Param focus: WorkspaceFocusStore;
  @Param sessionId: string = '';
  @Param onFork?: (turnNumber: number) => void = undefined;
  @Param onPreviewImage?: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => void = undefined;
  @Param onQuoteImage?: (item: ChatContextImageItem) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private copiedAll: boolean = false;
  @Local private actionNotice: string = '';

  private feedbackTimer: number = -1;
  private noticeTimer: number = -1;
  private disposed: boolean = false;

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearTimers();
  }

  private clearTimers(): void {
    if (this.feedbackTimer >= 0) {
      clearTimeout(this.feedbackTimer);
      this.feedbackTimer = -1;
    }
    if (this.noticeTimer >= 0) {
      clearTimeout(this.noticeTimer);
      this.noticeTimer = -1;
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private source(): SelectionSource {
    return new SelectionSource(this.sessionId, this.row.rowKey, this.row.turnNumber, '', false);
  }

  private selectableText(): string {
    return this.row.displayText.length > 0 ? this.row.displayText : this.row.text;
  }

  private roundActionText(): string {
    return this.row.roundCopyText.length > 0 ? this.row.roundCopyText : this.selectableText();
  }

  private flashNotice(message: string): void {
    this.actionNotice = message;
    if (this.noticeTimer >= 0) {
      clearTimeout(this.noticeTimer);
    }
    this.noticeTimer = setTimeout(() => {
      this.noticeTimer = -1;
      if (!this.disposed) {
        this.actionNotice = '';
      }
    }, COPY_FEEDBACK_MS);
  }

  private scheduleFeedbackReset(): void {
    if (this.feedbackTimer >= 0) {
      clearTimeout(this.feedbackTimer);
    }
    this.feedbackTimer = setTimeout(() => {
      this.feedbackTimer = -1;
      if (this.disposed) {
        return;
      }
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
        this.copiedAll = false;
      });
    }, COPY_FEEDBACK_MS);
  }

  private async copyRoundText(): Promise<void> {
    const value: string = this.roundActionText();
    if (value.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, value);
      await pasteboard.getSystemPasteboard().setData(data);
    } catch (_err) {
      this.flashNotice('复制失败，请长按正文手动复制');
      return;
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.copiedAll = true;
    });
    this.scheduleFeedbackReset();
  }

  private quoteWholeMessage(): void {
    const text: string = this.roundActionText();
    if (text.length === 0) {
      return;
    }
    applySelectionAction(this.focus, 'quote', text, this.source().label);
    this.flashNotice('已引用整条回复');
  }

  private sideChatWholeMessage(): void {
    const text: string = this.roundActionText();
    if (text.length === 0) {
      return;
    }
    applySelectionAction(this.focus, 'side_chat', text, this.source().label);
    this.flashNotice('已带到侧边提问');
  }

  private requestFork(): void {
    const handler: ((turnNumber: number) => void) | undefined = this.onFork;
    if (handler === undefined || !this.row.canForkFromTurn || this.row.forkTurnNumber < 0) {
      return;
    }
    handler(this.row.forkTurnNumber);
  }

  private footerActionPlan(): AssistantFooterActionPlan {
    return resolveAssistantFooterActions(this.row.canForkFromTurn && this.onFork !== undefined);
  }

  @Builder
  private renderMessageMenu(): void {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.quote')).fontSize(16),
        content: '引用整条'
      })
        .enabled(this.roundActionText().length > 0)
        .onClick(() => {
          this.quoteWholeMessage();
        })
      if (this.footerActionPlan().overflow.indexOf('fork') >= 0) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_triangle_divide')).fontSize(16),
          content: '从此处分叉'
        })
          .onClick(() => {
            this.requestFork();
          })
      }
    }
    .font({ size: scaleChromeFontSize(KimiTypography.BODY, this.prefs.appFontScale), weight: FontWeight.Regular })
    .width(164)
    .radius(14)
  }

  @Builder
  private renderStreamingHint(): void {
    Row({ space: 6 }) {
      Row()
        .width(5)
        .height(5)
        .borderRadius(3)
        .backgroundColor(this.palette().textSecondary)
      Text('正在接收远端输出')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
    }
    .width('100%')
  }

  @Builder
  private renderFooter(): void {
    Row({ space: 4 }) {
      Row({ space: 5 }) {
        SymbolGlyph(this.copiedAll ? $r('sys.symbol.checkmark') : $r('sys.symbol.doc_text_on_doc_text'))
          .fontSize(15)
          .fontColor([this.copiedAll ? this.palette().successGreen : this.palette().textTertiary])
        Text(this.copiedAll ? '已复制' : '复制')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.copiedAll ? this.palette().successGreen : this.palette().textTertiary)
          .maxLines(1)
      }
      .constraintSize({ minHeight: 36 })
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(KimiRadiusScale.PILL)
      .attributeModifier(new RowPressFeedback(this.isDark))
      .enabled(this.roundActionText().length > 0)
      .opacity(this.roundActionText().length > 0 ? 1 : 0.4)
      .accessibilityText(this.copiedAll ? '已复制' : '复制回复')
      .onClick(() => {
        void this.copyRoundText();
      })

      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.message_on_message'))
          .fontSize(15)
          .fontColor([this.palette().textTertiary])
        Text('侧边提问')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
      }
      .constraintSize({ minHeight: 36 })
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(KimiRadiusScale.PILL)
      .attributeModifier(new RowPressFeedback(this.isDark))
      .enabled(this.roundActionText().length > 0)
      .opacity(this.roundActionText().length > 0 ? 1 : 0.4)
      .accessibilityText('侧边提问')
      .onClick(() => {
        this.sideChatWholeMessage();
      })

      Button({ type: ButtonType.Circle }) {
        Row({ space: 3 }) {
          Row().width(3).height(3).borderRadius(1.5).backgroundColor(this.palette().textTertiary)
          Row().width(3).height(3).borderRadius(1.5).backgroundColor(this.palette().textTertiary)
          Row().width(3).height(3).borderRadius(1.5).backgroundColor(this.palette().textTertiary)
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .width(36)
      .height(36)
      .backgroundColor(Color.Transparent)
      .accessibilityText('更多回复操作')
      .bindMenu(this.renderMessageMenu(), { placement: Placement.BottomLeft })
    }
    .alignItems(VerticalAlign.Center)
    .margin({ left: -8 })
  }

  private shouldShowFooter(): boolean {
    return this.showFooter && this.row.isTailAssistant && this.row.turnCompleted && !this.row.isRunning;
  }

  build() {
    Column({ space: 6 }) {
      if (this.row.text.length > 0) {
        RichMarkdownContent({
          text: this.row.text,
          contentKey: `${this.row.rowKey}-r${this.row.textRevision}`,
          isDark: this.isDark,
          focus: this.focus,
          sessionId: this.row.sessionId.length > 0 ? this.row.sessionId : this.sessionId,
          hostId: this.row.hostId,
          sourceLabel: this.source().label,
          selectable: !this.row.isRunning,
          bodyFontSize: KimiTypography.TITLE_SM,
          bodyLineHeight: 24,
          blockSpacing: 10,
          compactHeadings: false,
          mutedTone: false,
          showBlockActions: !this.row.isRunning,
          renderImages: true,
          galleryImages: this.row.contextImages,
          onPreviewImage: this.onPreviewImage,
          onQuoteImage: this.onQuoteImage,
          onNotice: (message: string) => {
            this.flashNotice(message);
          }
        })
      } else if (this.row.isRunning) {
        this.renderStreamingHint()
      } else {
        Text('（本轮没有文本输出）')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      }

      if (this.row.isRunning && this.row.text.length > 0) {
        this.renderStreamingHint()
      }

      if (!this.row.isRunning && this.actionNotice.length > 0) {
        Text(this.actionNotice)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
          .fontColor(this.palette().textSecondary)
          .width('100%')
          .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
      }

      if (this.shouldShowFooter()) {
        this.renderFooter()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ right: 20 })
  }
}
