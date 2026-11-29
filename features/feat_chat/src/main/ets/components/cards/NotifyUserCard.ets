import {
  getKimiPalette,
  KimiColorPalette,
  KimiTypography,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { getWorkspaceFocusStore, WorkspaceFocusStore } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { ChatRowModel } from '../../models/ChatRowModels';
import { ChatContextImageItem } from '../../models/ChatContextImages';
import { RichInlineTitleText, RichMarkdownContent } from './RichMarkdownContent';

const BODY_FONT_SIZE: number = KimiTypography.TITLE_SM;
const BODY_LINE_HEIGHT: number = 24;

// `NotifyUser` is a host-side progress message, not a card: it reads as ordinary assistant prose so
// the stream keeps one visual rhythm. Only a small status dot marks it as a progress update.
@ComponentV2
export struct NotifyUserCard {
  @Param row: ChatRowModel = new ChatRowModel();
  @Param isDark: boolean = false;
  @Param sessionId: string = '';
  @Param onPreviewImage?: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => void = undefined;
  @Param onQuoteImage?: (item: ChatContextImageItem) => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  private focus: WorkspaceFocusStore = getWorkspaceFocusStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private statusColor(): string {
    if (this.row.isRunning) {
      return this.palette().textSecondary;
    }
    if (this.row.outcome === 'failed') {
      return this.palette().dangerRed;
    }
    if (this.row.outcome === 'interrupted') {
      return this.palette().warningAmber;
    }
    return this.palette().textTertiary;
  }

  private displayTitle(): string {
    return this.row.progressTitle.length > 0 ? this.row.progressTitle : '进度更新';
  }

  private displayMessage(): string {
    if (this.row.progressMessage.length > 0) {
      return this.row.progressMessage;
    }
    return this.row.isRunning ? '正在准备这一阶段的说明…' : '这条进度更新没有附带正文。';
  }

  private sourceLabel(): string {
    if (this.row.turnNumber > 0) {
      return `第 ${this.row.turnNumber} 轮 · 进度更新`;
    }
    return '进度更新';
  }

  @Builder
  private renderHeader(): void {
    Row({ space: 8 }) {
      Row()
        .width(5)
        .height(5)
        .borderRadius(3)
        .backgroundColor(this.statusColor())
      Column() {
        RichInlineTitleText({
          text: this.displayTitle(),
          isDark: this.isDark,
          fontSize: scaleFontSize(BODY_FONT_SIZE, this.prefs.appFontScale, 20),
          lineHeight: scaleLineHeight(22, this.prefs.appFontScale, 28),
          maxLines: 2
        })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.row.status === 'ended' && this.row.outcome === 'failed') {
        Text('未完成')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
          .fontColor(this.palette().dangerRed)
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: 8 }) {
      this.renderHeader()

      RichMarkdownContent({
        text: this.displayMessage(),
        contentKey: `${this.row.rowKey}-progress-r${this.row.progressRevision}`,
        isDark: this.isDark,
        focus: this.focus,
        sessionId: this.row.sessionId.length > 0 ? this.row.sessionId : this.sessionId,
        hostId: this.row.hostId,
        sourceLabel: this.sourceLabel(),
        selectable: !this.row.isRunning,
        bodyFontSize: BODY_FONT_SIZE,
        bodyLineHeight: BODY_LINE_HEIGHT,
        blockSpacing: 6,
        compactHeadings: false,
        mutedTone: false,
        showBlockActions: false,
        renderImages: true,
        galleryImages: this.row.contextImages,
        onPreviewImage: this.onPreviewImage,
        onQuoteImage: this.onQuoteImage
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ right: 20 })
  }
}
