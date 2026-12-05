import { LengthMetrics, SymbolGlyphModifier } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadius,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  SessionMentionRef,
  WorkspaceFocusStore,
  sanitizeComposerProtocolText,
  stripQuoteMarkers
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { ChatRowModel } from '../../models/ChatRowModels';
import { ChatContextImageItem } from '../../models/ChatContextImages';
import { fileBaseName } from '../../models/ChatComposerModels';
import { ContextImageGrid } from './ContextImageThumbnail';
import {
  SelectionActionKind,
  SelectionSource,
  applySelectionAction,
  buildSelectionEditMenu,
  selectionActionNotice
} from './SelectionActions';

const NOTICE_DURATION_MS: number = 1600;

@ComponentV2
export struct UserMessageCard {
  @Param row: ChatRowModel = new ChatRowModel();
  @Param isDark: boolean = false;
  @Require @Param focus: WorkspaceFocusStore;
  @Param sessionId: string = '';
  @Param onUndo?: (turnId: string, promptText: string) => Promise<void> = undefined;
  @Param onFork?: (turnNumber: number) => void = undefined;
  @Param onPreviewImage?: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => void = undefined;
  @Param onQuoteImage?: (item: ChatContextImageItem) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private notice: string = '';
  @Local private undoing: boolean = false;

  private readonly textController: TextController = new TextController();
  private noticeTimer: number = -1;
  private disposed: boolean = false;

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.noticeTimer >= 0) {
      clearTimeout(this.noticeTimer);
      this.noticeTimer = -1;
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private hasSupplementalContent(): boolean {
    return this.row.quoteCount > 0 ||
      this.row.contextImages.length > 0 ||
      this.row.attachmentNames.length > 0 ||
      this.row.fileMentions.length > 0 ||
      this.row.sessionMentions.length > 0 ||
      this.row.skillNames.length > 0;
  }

  private promptText(): string {
    if (this.row.displayText.length > 0) {
      return this.row.displayText;
    }
    if (this.hasSupplementalContent() || this.row.text.length === 0) {
      return '';
    }
    return sanitizeComposerProtocolText(stripQuoteMarkers(this.row.text));
  }

  private source(): SelectionSource {
    return new SelectionSource(this.sessionId, this.row.rowKey, this.row.turnNumber, '', true);
  }

  private flashNotice(message: string): void {
    this.notice = message;
    if (this.noticeTimer >= 0) {
      clearTimeout(this.noticeTimer);
    }
    this.noticeTimer = setTimeout(() => {
      this.noticeTimer = -1;
      if (!this.disposed) {
        this.notice = '';
      }
    }, NOTICE_DURATION_MS);
  }

  private async copyPrompt(): Promise<void> {
    const text: string = this.promptText();
    if (text.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
    } catch (_err) {
      this.flashNotice('复制失败，请长按正文手动复制');
      return;
    }
    this.flashNotice('已复制');
  }

  private placementLabel(): string {
    return this.row.placement === 'steer' ? '插队消息' : '';
  }

  private hasBubbleBody(): boolean {
    return this.promptText().length > 0 || this.hasSupplementalContent();
  }

  private isGoalMarker(): boolean {
    return this.row.originKind === 'goal' && !this.hasBubbleBody();
  }

  private canUndoTurn(): boolean {
    return !this.isGoalMarker() && this.row.turnCompleted && this.onUndo !== undefined && this.row.turnId.length > 0;
  }

  private canForkTurn(): boolean {
    return this.row.canForkFromTurn && this.onFork !== undefined && this.row.forkTurnNumber >= 0;
  }

  private hasMessageActions(): boolean {
    return this.promptText().length > 0 || this.canForkTurn() || this.canUndoTurn();
  }

  private confirmUndo(): void {
    if (!this.canUndoTurn() || this.undoing) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '撤回本轮',
      message: '将撤回本轮及之后的对话内容，并把提问放回输入框。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '撤回本轮',
        fontColor: this.palette().dangerRed,
        action: () => {
          void this.performUndo();
        }
      }
    });
  }

  private async performUndo(): Promise<void> {
    const handler: ((turnId: string, promptText: string) => Promise<void>) | undefined = this.onUndo;
    if (handler === undefined || this.row.turnId.length === 0 || this.undoing) {
      return;
    }
    this.undoing = true;
    try {
      await handler(this.row.turnId, this.row.turnPromptText);
    } finally {
      if (!this.disposed) {
        this.undoing = false;
      }
    }
  }

  private requestFork(): void {
    if (this.onFork !== undefined && this.row.canForkFromTurn && this.row.forkTurnNumber >= 0) {
      this.onFork(this.row.forkTurnNumber);
    }
  }

  private quoteWholePrompt(): void {
    const text: string = this.promptText();
    if (text.length === 0) {
      return;
    }
    applySelectionAction(this.focus, 'quote', text, this.source().label);
    this.flashNotice('已引用整条消息');
  }

  private sideChatWholePrompt(): void {
    const text: string = this.promptText();
    if (text.length === 0) {
      return;
    }
    applySelectionAction(this.focus, 'side_chat', text, this.source().label);
    this.flashNotice('已带到侧边提问');
  }

  private promptEditMenu(): EditMenuOptions {
    return buildSelectionEditMenu(
      this.promptText(),
      this.textController,
      this.focus,
      this.source().label,
      (kind: SelectionActionKind): void => {
        this.flashNotice(selectionActionNotice(kind));
      }
    );
  }

  @Builder
  private renderMessageMenu(): void {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.doc_text_on_doc_text')).fontSize(16),
        content: '复制全文'
      })
        .enabled(this.promptText().length > 0)
        .onClick(() => {
          void this.copyPrompt();
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.quote')).fontSize(16),
        content: '引用整条'
      })
        .enabled(this.promptText().length > 0)
        .onClick(() => {
          this.quoteWholePrompt();
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.message_on_message')).fontSize(16),
        content: '侧边提问'
      })
        .enabled(this.promptText().length > 0)
        .onClick(() => {
          this.sideChatWholePrompt();
        })
      if (this.canForkTurn()) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_triangle_divide')).fontSize(16),
          content: '从此处分叉'
        })
          .onClick(() => {
            this.requestFork();
          })
      }
      if (this.canUndoTurn()) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.undo'))
            .fontSize(16)
            .fontColor([this.palette().dangerRed]),
          content: this.undoing ? '撤回中…' : '撤回本轮'
        })
          .contentFontColor(this.palette().dangerRed)
          .enabled(!this.undoing)
          .onClick(() => {
            this.confirmUndo();
          })
      }
    }
    .font({ size: 14, weight: FontWeight.Regular })
    .width(164)
    .radius(14)
  }

  private openSessionMention(ref: SessionMentionRef): void {
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    if (ref.sessionId.length === 0) {
      return;
    }
    if (ref.sessionId === this.sessionId || ref.sessionId === this.focus.activeSessionId) {
      this.flashNotice('已在当前会话');
      return;
    }
    const label: string = ref.title.length > 0 ? ref.title : ref.sessionId;
    this.getUIContext().showAlertDialog({
      title: '切换至引用会话',
      message: `将切换到会话「${label}」，是否继续？`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '切换会话',
        fontColor: this.palette().accentBlue,
        action: () => {
          const targetWsId: string = ref.workspaceId.length > 0 ? ref.workspaceId : this.focus.activeWorkspaceId;
          const targetWsName: string = targetWsId === this.focus.activeWorkspaceId
            ? this.focus.activeWorkspaceName
            : targetWsId;
          this.focus.selectSession(targetWsId, targetWsName, ref.sessionId, label, this.focus.activeHostId);
        }
      }
    });
  }

  @Builder
  private renderChip(label: string, tone: 'file' | 'skill' | 'attachment'): void {
    Row({ space: 4 }) {
      SymbolGlyph(tone === 'file'
        ? $r('sys.symbol.doc_text')
        : (tone === 'skill' ? $r('sys.symbol.wand_and_stars') : $r('sys.symbol.paperclip')))
        .fontSize(10)
        .fontColor([this.palette().textTertiary])
      Text(label)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
        .fontColor(this.palette().textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .constraintSize({ maxWidth: 200 })
    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.palette().surfaceHover)
  }

  @Builder
  private renderQuoteChip(): void {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.message_on_message'))
        .fontSize(10)
        .fontColor([this.palette().accentBlue])
      Text(this.row.quoteCount > 1 ? `引用 ${this.row.quoteCount} 处` : '引用消息')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
        .fontColor(this.palette().accentBlue)
    }
    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.palette().accentBlueSoft)
  }

  @Builder
  private renderSessionMentionChip(ref: SessionMentionRef): void {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.message_on_message'))
        .fontSize(10)
        .fontColor([this.palette().donePurple])
      Text(ref.title.length > 0 ? ref.title : ref.sessionId)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
        .fontColor(this.palette().donePurple)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .constraintSize({ maxWidth: 200 })
    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(this.palette().donePurpleSoft)
    .onClick(() => {
      this.openSessionMention(ref);
    })
  }

  private nonImageAttachmentNames(): string[] {
    if (this.row.contextImages.length === 0) {
      return this.row.attachmentNames;
    }
    const imageTitles: Set<string> = new Set<string>();
    for (let i = 0; i < this.row.contextImages.length; i++) {
      const img: ChatContextImageItem = this.row.contextImages[i];
      if (img.title.length > 0) {
        imageTitles.add(img.title);
      }
      if (img.filePath.length > 0) {
        imageTitles.add(img.filePath);
        imageTitles.add(fileBaseName(img.filePath));
      }
      if (img.mimeType.length > 0) {
        imageTitles.add(img.mimeType);
      }
    }
    const remaining: string[] = [];
    for (let i = 0; i < this.row.attachmentNames.length; i++) {
      const name: string = this.row.attachmentNames[i];
      if (!imageTitles.has(name) && !imageTitles.has(fileBaseName(name))) {
        remaining.push(name);
      }
    }
    return remaining;
  }

  @Builder
  private renderBubbleContent(): void {
    if (this.promptText().length > 0) {
      Text(this.promptText(), { controller: this.textController })
        .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(23, this.prefs.appFontScale))
        .fontColor(this.palette().userBubbleText)
        .wordBreak(WordBreak.BREAK_WORD)
        .textAlign(TextAlign.Start)
        .copyOption(CopyOptions.LocalDevice)
        .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
        .editMenuOptions(this.promptEditMenu())
    }

    if (this.row.contextImages.length > 0) {
      ContextImageGrid({
        images: this.row.contextImages,
        isDark: this.isDark,
        onPreview: this.onPreviewImage,
        onQuote: this.onQuoteImage
      })
    }

    if (this.row.quoteCount > 0 ||
      this.row.fileMentions.length > 0 ||
      this.row.sessionMentions.length > 0 ||
      this.row.skillNames.length > 0 ||
      this.nonImageAttachmentNames().length > 0) {
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(4), cross: LengthMetrics.vp(4) } }) {
        if (this.row.quoteCount > 0) {
          this.renderQuoteChip()
        }
        ForEach(this.row.sessionMentions, (ref: SessionMentionRef) => {
          this.renderSessionMentionChip(ref);
        }, (ref: SessionMentionRef) => `um-session-${ref.workspaceId}-${ref.sessionId}`)
        ForEach(this.row.fileMentions, (path: string) => {
          this.renderChip(fileBaseName(path), 'file');
        }, (path: string) => `um-mention-${path}`)
        ForEach(this.row.skillNames, (name: string) => {
          this.renderChip(name, 'skill');
        }, (name: string) => `um-skill-${name}`)
        ForEach(this.nonImageAttachmentNames(), (name: string) => {
          this.renderChip(name, 'attachment');
        }, (name: string) => `um-attach-${name}`)
      }
      .constraintSize({ maxWidth: '100%' })
    }
  }

  @Builder
  private renderFooter(): void {
    if (this.notice.length > 0 || this.placementLabel().length > 0 || this.hasMessageActions()) {
      Row({ space: 6 }) {
        if (this.notice.length > 0) {
          Text(this.notice)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 180 })
            .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
        }
        if (this.placementLabel().length > 0) {
          Text(this.placementLabel())
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().textTertiary)
        }
        if (this.hasMessageActions()) {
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
          .accessibilityText('更多消息操作')
          .bindMenu(this.renderMessageMenu(), { placement: Placement.BottomRight })
        }
      }
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center)
    }
  }

  build() {
    if (this.isGoalMarker()) {
      Row() {
        Blank()
        Row({ space: 6 }) {
          Row()
            .width(5)
            .height(5)
            .borderRadius(3)
            .backgroundColor(this.palette().accentBlue)
          Text(this.row.originLabel.length > 0 ? this.row.originLabel : 'Goal 目标续跑')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
        }
        .padding({ left: 10, right: 10, top: 3, bottom: 3 })
        .borderRadius(KimiRadius.PILL)
        .backgroundColor(this.palette().surfaceSubtle)
        Blank()
      }
      .width('100%')
      .padding({ top: 4, bottom: 4 })
    } else {
      Row() {
        Column({ space: 3 }) {
          if (this.row.originLabel.length > 0) {
            if (this.hasBubbleBody()) {
              Text(this.row.originLabel)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
                .fontColor(this.palette().textTertiary)
                .width('100%')
                .textAlign(TextAlign.End)
                .margin({ bottom: 3 })
            } else {
              Text(this.row.originLabel)
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(KimiRadius.PILL)
                .backgroundColor(this.palette().surfaceSubtle)
            }
          }

          if (this.hasBubbleBody()) {
            Column({ space: 6 }) {
              this.renderBubbleContent()
            }
            .alignItems(HorizontalAlign.Start)
            .constraintSize({ maxWidth: '100%' })
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .borderRadius({
              topLeft: KimiRadius.LG,
              topRight: KimiRadius.LG,
              bottomLeft: KimiRadius.LG,
              bottomRight: 6
            })
            .backgroundColor(this.palette().userBubbleBg)
          }

          this.renderFooter()
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.End)

        Column()
          .width(4)
          .height(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .justifyContent(FlexAlign.End)
      .padding({ left: 48, right: 16 })
    }
  }
}
