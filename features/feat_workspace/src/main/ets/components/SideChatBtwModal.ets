import { LengthMetrics } from '@kit.ArkUI';
import {
  BreakpointState,
  FloatingSurfaceModifier,
  getBreakpointState,
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
  MaterialTier,
  MotionCurves,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  getWorkspaceFocusStore,
  parseQuoteRefs,
  PermissionMode,
  sanitizeComposerProtocolText,
  stripQuoteMarkers,
  TurnItemState,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { resolveToneColor, resolveToneSoftColor } from './WorkspaceModels';
import {
  getSharedSideChatKeepAliveController,
  presentSideChatToolCall,
  sideChatItemMarkdownText,
  SideChatKeepAliveController,
  SideChatSessionView,
  SideChatToolCallPresentation
} from './SideChatKeepAliveController';

const MIN_MODAL_WIDTH: number = 280;
const MAX_MODAL_WIDTH: number = 580;
const MIN_SIDE_MARGIN: number = 20;
const MAX_SIDE_MARGIN: number = 72;
const MAX_MODAL_HEIGHT: number = 640;
const MAX_VERTICAL_MARGIN: number = 96;
const KEYBOARD_RESIZE_THRESHOLD_VP: number = 48;
const QUOTE_PREVIEW_MAX_CHARS: number = 220;

const SUGGESTED_QUESTIONS: string[] = [
  '概括当前会话的关键结论',
  '解释刚才回答里的关键决策',
  '列出还需要我确认的事项'
];

const QUOTE_SUGGESTION: string = '解释这段引用的含义';

@ComponentV2
struct FallbackSideChatMarkdown {
  @Require @Param item: TurnItemState;
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private displayText(): string {
    const cleaned: string = sideChatItemMarkdownText(this.item);
    return cleaned.length > 0 ? cleaned : (this.item.status === 'running' ? '…' : '（空内容）');
  }

  build() {
    Text(this.displayText())
      .fontSize(scaleFontSize(
        this.item.type === 'reasoning' ? KimiTypography.CAPTION : KimiTypography.BODY,
        this.prefs.appFontScale
      ))
      .fontColor(this.item.type === 'reasoning'
        ? getKimiPalette(this.focus.isDarkTheme()).textSecondary
        : getKimiPalette(this.focus.isDarkTheme()).textPrimary)
      .lineHeight(scaleLineHeight(
        this.item.type === 'reasoning' ? 20 : 22,
        this.prefs.appFontScale
      ))
      .copyOption(CopyOptions.LocalDevice)
      .width('100%')
  }
}

@Builder
function fallbackSideChatItemMarkdown(item: TurnItemState): void {
  FallbackSideChatMarkdown({ item: item })
}

@ComponentV2
struct SideChatTurnItemRow {
  @Require @Param item: TurnItemState;
  @Param isDark: boolean = false;
  @Param modalWidthVp: number = 320;
  @BuilderParam renderItemMarkdown: (item: TurnItemState) => void = fallbackSideChatItemMarkdown;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private reasoningExpanded: boolean = false;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private userItemDisplayText(): string {
    const cleanedUser: string = this.item.displayText.length > 0
      ? sanitizeComposerProtocolText(stripQuoteMarkers(this.item.displayText))
      : sanitizeComposerProtocolText(stripQuoteMarkers(this.item.text));
    if (cleanedUser.length > 0) {
      return cleanedUser;
    }
    if (parseQuoteRefs(this.item.text).length > 0) {
      return '（基于引用提问）';
    }
    return '（空内容）';
  }

  private systemItemTitle(): string {
    if (this.item.systemKind === 'compaction') {
      const trigger: string = this.item.compactionTrigger === 'auto' ? '已自动压缩上下文' : '已压缩上下文';
      const before: number = this.item.tokensBefore ?? 0;
      const after: number = this.item.tokensAfter ?? 0;
      if (before > 0 && this.item.tokensAfter !== undefined) {
        const saved: number = Math.max(0, Math.round((1 - after / before) * 100));
        return `${trigger} · ${before} → ${after} tokens（节省 ${saved}%）`;
      }
      return trigger;
    }
    if (this.item.rawType.length > 0) {
      return this.item.rawType;
    }
    return '系统事件';
  }

  private reasoningHeaderLabel(): string {
    if (this.item.status === 'running') {
      return this.reasoningExpanded ? '正在思考 · 点击收起' : '正在思考…';
    }
    return this.reasoningExpanded ? '思考过程 · 点击收起' : '思考过程 · 点击展开';
  }

  @Builder
  private renderToolCallRow(info: SideChatToolCallPresentation): void {
    Column({ space: 4 }) {
      Row({ space: KimiSpacing.XS }) {
        SymbolGlyph($r('sys.symbol.wrench_and_screwdriver'))
          .fontSize(13)
          .fontColor([this.palette().textSecondary])
          .flexShrink(0)
        Text(info.name)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(info.statusLabel)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(resolveToneColor(info.tone, this.palette()))
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(resolveToneSoftColor(info.tone, this.palette()))
          .flexShrink(0)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (info.detail.length > 0) {
        Text(info.detail)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.item.error.trim().length > 0
            ? this.palette().dangerRed
            : this.palette().textSecondary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 7, bottom: 7 })
    .borderRadius(KimiRadius.XS)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  build() {
    if (this.item.type === 'user_message') {
      Row() {
        Blank()
        Text(this.userItemDisplayText())
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .fontColor(this.palette().userBubbleText)
          .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
          .constraintSize({ maxWidth: Math.max(180, this.modalWidthVp - 76) })
          .copyOption(CopyOptions.LocalDevice)
          .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 8, bottom: 8 })
          .borderRadius(KimiRadius.SM)
          .backgroundColor(this.palette().userBubbleBg)
      }
      .width('100%')
    } else if (this.item.type === 'reasoning') {
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          if (this.item.status === 'running') {
            LoadingProgress()
              .width(13)
              .height(13)
              .color(this.palette().accentBlue)
              .flexShrink(0)
          } else {
            SymbolGlyph($r('sys.symbol.lightbulb'))
              .fontSize(13)
              .fontColor([this.palette().textSecondary])
              .flexShrink(0)
          }
          Text(this.reasoningHeaderLabel())
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.item.status === 'running'
              ? this.palette().textPrimary
              : this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          SymbolGlyph(this.reasoningExpanded
            ? $r('sys.symbol.chevron_up')
            : $r('sys.symbol.chevron_down'))
            .fontSize(12)
            .fontColor([this.palette().textTertiary])
            .flexShrink(0)
        }
        .width('100%')
        .constraintSize({ minHeight: 32 })
        .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 6, bottom: 6 })
        .borderRadius(KimiRadius.XS)
        .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
        .accessibilityText(this.reasoningExpanded ? '收起思考过程' : '展开思考过程')
        .onClick(() => {
          this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
            this.reasoningExpanded = !this.reasoningExpanded;
          });
        })

        if (this.reasoningExpanded) {
          Column() {
            this.renderItemMarkdown(this.item)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: KimiSpacing.SM, right: 4, top: 2, bottom: 2 })
          .border({ width: { left: 2 }, color: this.palette().borderStrong })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    } else if (this.item.type === 'assistant_message' || this.item.type === 'notification') {
      Column({ space: 4 }) {
        Text(this.item.type === 'notification' ? '提示' : '答复')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textTertiary)
        this.renderItemMarkdown(this.item)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    } else if (this.item.type === 'tool_call') {
      this.renderToolCallRow(presentSideChatToolCall(this.item))
    } else if (this.item.type === 'system' && this.item.systemKind !== 'fork_boundary') {
      Column({ space: 3 }) {
        Text(this.systemItemTitle())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
        if ((this.item.compactionSummary || this.item.text).trim().length > 0) {
          Text((this.item.compactionSummary || this.item.text).trim())
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .maxLines(4)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 6, bottom: 6 })
      .borderRadius(KimiRadius.XS)
      .backgroundColor(this.palette().surfaceSubtle)
    }
  }
}

@ComponentV2
export struct SideChatBtwModal {
  @Param onClose?: () => void = undefined;
  @Param currentModel: string = '';
  @Param currentThinking: string = '';
  @Param currentPermissionMode?: PermissionMode = undefined;
  @BuilderParam renderItemMarkdown: (item: TurnItemState) => void = fallbackSideChatItemMarkdown;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private sessionView: SideChatSessionView = new SideChatSessionView();
  @Local private appliedSeedSeq: number = 0;
  @Local private availableHeightVp: number = 0;

  private readonly controller: SideChatKeepAliveController = getSharedSideChatKeepAliveController();
  private readonly scroller: Scroller = new Scroller();
  private autoFollow: boolean = true;
  private scrollingTowardHistory: boolean = false;
  private followAfterResize: boolean = false;

  aboutToAppear(): void {
    this.autoFollow = true;
    this.scrollingTowardHistory = false;
    this.followAfterResize = false;
    this.bindActiveScope();
    this.consumePendingSeed();
  }

  aboutToDisappear(): void {
    // 仅卸载浮窗 UI，不发 :close，不释放后台订阅与暂存内容。
  }

  @Monitor('focus.activeSessionId', 'focus.activeDeviceId', 'focus.activeHostId',
    'focus.activeDataSourceMode', 'focus.activeRelayRegion', 'focus.remoteFocusRevision',
    'focus.pendingSideChatSeedSeq', 'focus.realtimeChannelRevision')
  onSideChatFocusChanged(monitor: IMonitor): void {
    const scopeChanged: boolean = monitor.dirty.includes('focus.activeSessionId') ||
      monitor.dirty.includes('focus.activeDeviceId') ||
      monitor.dirty.includes('focus.activeHostId') ||
      monitor.dirty.includes('focus.activeDataSourceMode') ||
      monitor.dirty.includes('focus.activeRelayRegion') ||
      monitor.dirty.includes('focus.remoteFocusRevision');
    if (scopeChanged) {
      this.controller.syncForFocusChange();
      this.autoFollow = true;
      this.bindActiveScope();
      this.consumePendingSeed();
      return;
    }
    if (monitor.dirty.includes('focus.pendingSideChatSeedSeq')) {
      this.consumePendingSeed();
    }
    if (monitor.dirty.includes('focus.realtimeChannelRevision')) {
      this.controller.syncForRealtimeChannelChange();
    }
  }

  @Monitor('sessionView.contentRevision')
  onContentMutated(): void {
    this.followBottom();
  }

  private bindActiveScope(): void {
    this.sessionView = this.controller.activateCurrentScope(
      this.currentModel,
      this.currentThinking,
      this.currentPermissionMode
    );
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private consumePendingSeed(): void {
    const seq: number = this.focus.pendingSideChatSeedSeq;
    if (seq <= 0 || seq === this.appliedSeedSeq) {
      return;
    }
    const text: string = this.focus.pendingSideChatSeedText.trim();
    const source: string = this.focus.pendingSideChatSeedSource;
    this.appliedSeedSeq = seq;
    this.focus.clearPendingSideChatSeed();
    if (text.length === 0) {
      return;
    }
    this.controller.applySeedQuote(this.sessionView.scopeKey, text, source);
  }

  private clearQuote(): void {
    this.controller.clearQuote(this.sessionView.scopeKey);
  }

  private quotePreview(): string {
    const text: string = this.sessionView.quotedText;
    if (text.length <= QUOTE_PREVIEW_MAX_CHARS) {
      return text;
    }
    return `${text.substring(0, QUOTE_PREVIEW_MAX_CHARS)}…`;
  }

  private quoteSourceLabel(): string {
    return this.sessionView.quotedSource.length > 0
      ? `引用自 ${this.sessionView.quotedSource}`
      : '引用自当前会话选区';
  }

  private suggestions(): string[] {
    if (this.sessionView.quotedText.length === 0) {
      return SUGGESTED_QUESTIONS;
    }
    return [QUOTE_SUGGESTION].concat(SUGGESTED_QUESTIONS);
  }

  private followBottom(): void {
    if (this.autoFollow) {
      this.scroller.scrollEdge(Edge.Bottom);
    }
  }

  private suggestionsEnabled(): boolean {
    return !this.sessionView.starting && !this.sessionView.submitting &&
      this.sessionView.channelCanWrite && this.focus.activeSessionId.length > 0 &&
      this.sessionView.capability === 'available';
  }

  private canSend(): boolean {
    return this.suggestionsEnabled() && this.sessionView.draft.trim().length > 0;
  }

  private canRetry(): boolean {
    if (this.sessionView.starting || this.sessionView.submitting ||
      this.focus.activeSessionId.length === 0 || this.sessionView.capability !== 'available') {
      return false;
    }
    if (this.sessionView.errorKind === 'send') {
      return this.sessionView.channelCanWrite && this.sessionView.draft.trim().length > 0;
    }
    return true;
  }

  private canReset(): boolean {
    return !this.sessionView.starting && !this.sessionView.submitting &&
      this.focus.activeSessionId.length > 0 && this.sessionView.capability === 'available';
  }

  private async submit(text: string): Promise<void> {
    if (!this.suggestionsEnabled() || text.trim().length === 0) {
      return;
    }
    this.autoFollow = true;
    this.followBottom();
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    await this.controller.submit(
      this.sessionView.scopeKey,
      text,
      this.currentModel,
      this.currentThinking,
      this.currentPermissionMode
    );
  }

  private async handleNewQuestion(): Promise<void> {
    if (!this.canReset()) {
      return;
    }
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.autoFollow = true;
    this.sessionView = await this.controller.resetActiveSideChat(
      this.currentModel,
      this.currentThinking,
      this.currentPermissionMode
    );
  }

  private retry(): void {
    if (!this.canRetry()) {
      return;
    }
    this.controller.retry(
      this.sessionView.scopeKey,
      this.currentModel,
      this.currentThinking,
      this.currentPermissionMode
    );
  }

  private dismiss(): void {
    const onClose: (() => void) | undefined = this.onClose;
    if (onClose !== undefined) {
      onClose();
      return;
    }
    this.focus.closeSideChatModal();
  }

  private sideMargin(): number {
    const preferred: number = Math.round(this.bp.widthVp * 0.05);
    return Math.min(MAX_SIDE_MARGIN, Math.max(MIN_SIDE_MARGIN, preferred));
  }

  private modalWidth(): number {
    const available: number = this.bp.widthVp - this.sideMargin() * 2;
    return Math.min(Math.max(MIN_MODAL_WIDTH, available), MAX_MODAL_WIDTH);
  }

  private modalHeight(): number {
    const measured: number = this.availableHeightVp > 0 ? this.availableHeightVp : this.bp.heightVp;
    const margin: number = Math.min(MAX_VERTICAL_MARGIN, Math.max(16, (measured - 176) * 0.35));
    return Math.min(MAX_MODAL_HEIGHT, Math.max(1, measured - margin));
  }

  private materialTier(): MaterialTier {
    return MaterialGate.parseTier(this.focus.materialTier);
  }

  private onStageResize(height: Length): void {
    const measured: number = typeof height === 'number' ? height : 0;
    if (measured <= 0 || Math.abs(measured - this.availableHeightVp) < 1) {
      return;
    }
    const previousModalHeight: number = this.modalHeight();
    const follow: boolean = this.autoFollow && this.availableHeightVp - measured >= KEYBOARD_RESIZE_THRESHOLD_VP;
    if (measured > this.availableHeightVp) {
      this.followAfterResize = false;
    }
    this.availableHeightVp = measured;
    if (follow && this.modalHeight() < previousModalHeight) {
      this.followAfterResize = true;
    }
  }

  private hasVisibleUserMessage(): boolean {
    for (let i: number = 0; i < this.sessionView.items.length; i++) {
      if (this.sessionView.items[i].type === 'user_message') {
        return true;
      }
    }
    return false;
  }

  @Builder
  private renderHeader(): void {
    Column({ space: 6 }) {
      Row({ space: KimiSpacing.XS }) {
        Text('只读')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .flexShrink(0)

        Text('侧边提问')
          .fontSize(scaleChromeFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
          .fontWeight(600)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.palette().textSecondary])
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(KimiRadiusScale.PILL)
        .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme(), this.palette().surfaceSubtle))
        .accessibilityText('收起侧边提问')
        .flexShrink(0)
        .onClick(() => {
          this.dismiss();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.focus.activeSessionId.length > 0) {
        Row({ space: KimiSpacing.SM }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(12)
              .fontColor([this.palette().textPrimary])
            Text('新建提问')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textPrimary)
              .maxLines(1)
          }
          .constraintSize({ minHeight: 30 })
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(KimiRadiusScale.PILL)
          .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme(), this.palette().surfaceSubtle))
          .opacity(this.canReset() ? 1 : 0.4)
          .enabled(this.canReset())
          .accessibilityText('新建侧边提问')
          .flexShrink(0)
          .onClick(() => {
            void this.handleNewQuestion();
          })

          Text(this.focus.activeSessionTitle || '当前会话')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: KimiSpacing.LG,
      right: KimiSpacing.MD,
      top: KimiSpacing.MD,
      bottom: KimiSpacing.XS
    })
  }

  @Builder
  private renderQuoteCard(): void {
    Column({ space: 4 }) {
      Row({ space: KimiSpacing.XS }) {
        Text(this.quoteSourceLabel())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text('移除引用')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .onClick(() => {
            if (!this.sessionView.submitting) {
              this.clearQuote();
            }
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.quotePreview())
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
        .maxLines(4)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .copyOption(CopyOptions.LocalDevice)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 7, bottom: 7 })
    .borderRadius(KimiRadius.XS)
    .backgroundColor(this.palette().surfaceSubtle)
    .border({ width: 0.5, color: this.palette().borderHairline })
  }

  @Builder
  private renderEmptyState(): void {
    Column({ space: KimiSpacing.SM }) {
      Text(this.sessionView.starting
        ? '正在准备侧边提问上下文…'
        : '围绕当前会话追问，不影响主对话进度。收起浮窗后会保留当前内容。')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
        .width('100%')

      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
        ForEach(this.suggestions(), (question: string) => {
          Text(question)
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textPrimary)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(KimiRadiusScale.PILL)
            .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme(), this.palette().surfaceSubtle))
            .opacity(this.suggestionsEnabled() ? 1 : 0.45)
            .enabled(this.suggestionsEnabled())
            .onClick(() => {
              if (this.suggestionsEnabled()) {
                void this.submit(question);
              }
            })
        }, (question: string) => question)
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: KimiSpacing.XS, bottom: KimiSpacing.XS })
  }

  @Builder
  private renderConversation(): void {
    Scroll(this.scroller) {
      Column({ space: KimiSpacing.SM }) {
        if (this.sessionView.errorText.length > 0) {
          this.renderError()
        }
        if (this.sessionView.quotedText.length > 0) {
          this.renderQuoteCard()
        }
        if (this.sessionView.items.length > 0) {
          Repeat<TurnItemState>(this.sessionView.items)
            .each((entry: RepeatItem<TurnItemState>) => {
              SideChatTurnItemRow({
                item: entry.item,
                isDark: this.focus.isDarkTheme(),
                modalWidthVp: this.modalWidth(),
                renderItemMarkdown: (target: TurnItemState): void => {
                  this.renderItemMarkdown(target);
                }
              })
            })
            .key((item: TurnItemState) => item.itemId)
        }
        if (!this.hasVisibleUserMessage() && !this.sessionView.submitting && !this.sessionView.generating) {
          this.renderEmptyState()
        }

        if (this.sessionView.retryHint.length > 0) {
          Text(this.sessionView.retryHint)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().warningAmber)
            .width('100%')
        } else if (this.sessionView.submitting || this.sessionView.generating) {
          Row({ space: 6 }) {
            LoadingProgress()
              .width(12)
              .height(12)
              .color(this.palette().accentBlue)
            Text(this.sessionView.submitting ? '正在发送提问…' : '正在生成答复…')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: KimiSpacing.LG, right: KimiSpacing.LG, top: KimiSpacing.XS, bottom: KimiSpacing.XS })
      .onAreaChange((oldArea: Area, newArea: Area) => {
        if (oldArea.height !== newArea.height) {
          this.followBottom();
        }
      })
    }
    .align(Alignment.TopStart)
    .scrollBar(BarState.Auto)
    .scrollable(ScrollDirection.Vertical)
    .width('100%')
    .constraintSize({ minHeight: 0 })
    .layoutWeight(1)
    .onWillScroll((_xOffset: number, yOffset: number, _state: ScrollState, source: ScrollSource) => {
      this.scrollingTowardHistory = yOffset < 0 && (source === ScrollSource.DRAG || source === ScrollSource.FLING ||
        source === ScrollSource.OTHER_USER_INPUT || source === ScrollSource.SCROLL_BAR ||
        source === ScrollSource.SCROLL_BAR_FLING);
    })
    .onDidScroll((_xOffset: number, yOffset: number) => {
      if (this.scrollingTowardHistory && yOffset < 0) {
        this.autoFollow = false;
      }
      this.scrollingTowardHistory = false;
    })
    .onReachEnd(() => {
      this.autoFollow = true;
    })
    .onAreaChange((oldValue: Area, newValue: Area) => {
      if (this.followAfterResize && Number(newValue.height) < Number(oldValue.height)) {
        this.followAfterResize = false;
        this.followBottom();
      }
    })
  }

  @Builder
  private renderInputRow(): void {
    Column({ space: KimiSpacing.XXS }) {
      if (!this.sessionView.channelCanWrite && this.sessionView.channelBlockReason.length > 0) {
        Text(this.sessionView.channelBlockReason)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().warningAmber)
          .lineHeight(scaleChromeLineHeight(16, this.prefs.appFontScale))
          .width('100%')
          .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 4, bottom: 4 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().warningAmberSoft)
      }

      Row({ space: KimiSpacing.XS }) {
        TextArea({
          text: this.sessionView.draft,
          placeholder: this.sessionView.starting
            ? '正在建立侧边提问会话…'
            : (!this.sessionView.channelCanWrite
              ? '当前主机实时通道未就绪…'
              : (this.sessionView.quotedText.length > 0 ? '基于引用提问…' : '向侧边提问输入问题…'))
        })
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.LG)
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .constraintSize({ minHeight: 36, maxHeight: 108 })
          .barState(BarState.Auto)
          .enterKeyType(EnterKeyType.Send)
          .layoutWeight(1)
          .enabled(!this.sessionView.starting && this.sessionView.channelCanWrite)
          .onChange((value: string) => {
            this.controller.setDraft(this.sessionView.scopeKey, value);
          })
          .onSubmit((_enterKey: EnterKeyType) => {
            if (this.canSend()) {
              void this.submit(this.sessionView.draft);
            }
          })

        Text(this.sessionView.submitting ? '发送中' : '发送')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primaryOnBrand)
          .textAlign(TextAlign.Center)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().primaryBrand)
          .opacity(this.canSend() ? 1 : 0.35)
          .enabled(this.canSend())
          .onClick(() => {
            if (this.canSend()) {
              void this.submit(this.sessionView.draft);
            }
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: KimiSpacing.LG,
      right: KimiSpacing.MD,
      top: KimiSpacing.XS,
      bottom: Math.max(KimiSpacing.MD, this.bp.bottomSafeAreaVp * 0.5)
    })
  }

  @Builder
  private renderError(): void {
    Row({ space: KimiSpacing.XS }) {
      Text(this.sessionView.errorText)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().dangerRed)
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .layoutWeight(1)
      Text('重试')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().accentLink)
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.palette().surfaceSubtle)
        .opacity(this.canRetry() ? 1 : 0.4)
        .enabled(this.canRetry())
        .flexShrink(0)
        .onClick(() => {
          this.retry();
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderModalBody(): void {
    Column({ space: KimiSpacing.XXS }) {
      this.renderHeader()

      if (this.focus.activeSessionId.length === 0) {
        Text('请先在左侧选择一个会话')
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .textAlign(TextAlign.Center)
          .width('100%')
          .layoutWeight(1)
      } else if (this.sessionView.capability !== 'available') {
        Column({ space: KimiSpacing.XS }) {
          Text('当前电脑未启用侧边提问')
            .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
          Text('可在电脑端升级 Kimi Code 后重试。')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
          Text('关闭')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
            .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 6, bottom: 6 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().surfaceSubtle)
            .onClick(() => {
              this.dismiss();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .padding(KimiSpacing.LG)
      } else {
        this.renderConversation()
        this.renderInputRow()
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.focus.isDarkTheme() ? '#A6000000' : this.palette().scrimOverlay)
        .onClick(() => {
          this.dismiss();
        })

      Column() {
        this.renderModalBody()
      }
      .width(this.modalWidth())
      .height(this.modalHeight())
      .attributeModifier(new FloatingSurfaceModifier(
        this.materialTier(),
        this.focus.isDarkTheme(),
        KimiRadius.MODAL,
        true
      ))
      .backgroundColor(this.focus.isDarkTheme() ? '#F51B1B1B' : '#FAFFFFFF')
      .border({
        width: this.focus.isDarkTheme() ? 1 : 0.5,
        color: this.focus.isDarkTheme() ? '#24FFFFFF' : this.palette().borderHairline
      })
      .shadow({
        radius: 26,
        color: this.focus.isDarkTheme() ? '#8C000000' : '#1F000000',
        offsetX: 0,
        offsetY: 10
      })
      .clip(true)
      .onClick(() => {
        // 吞掉内部点击，避免冒泡到遮罩触发收起。
      })
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      this.onStageResize(newValue.height);
    })
  }
}
