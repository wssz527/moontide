import {
  FloatingSurfaceModifier,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiTypography,
  MaterialTier,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ApprovalDecisionRequest,
  ApprovalRequestPayload,
  ApprovalScope,
  DataSourceProvider,
  InteractionState,
  PlanReviewOption,
  QuestionItem,
  RemoteSourceSnapshot
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { AskUserQuestionCard } from '../cards/AskUserQuestionCard';
import { PlanReviewOptions } from '../cards/PlanReviewCard';
import { ChatRowModel } from '../../models/ChatRowModels';
import {
  INTERACTION_ENDED_NOTICE,
  InteractionEndedHandler,
  planReviewApprovalOptions,
  resolveInteractionSubmitFailure
} from '../../models/ChatInteractionModels';
import { computeApprovalDockMaxHeight, isSoftKeyboardCompressed } from '../../models/ChatSlashSkillModels';
import { resolveApprovalRisk } from '../../state/ChatStreamController';

@ComponentV2
export struct ApprovalDock {
  @Require @Param approvals: InteractionState[];
  @Require @Param questions: InteractionState[];
  @Require @Param sessionId: string;
  @Param hostId: string = '';
  @Param hostName: string = '';
  @Param planRow?: ChatRowModel = undefined;
  @Param isDark: boolean = false;
  @Param materialTier: MaterialTier = MaterialTier.EXQUISITE;
  @Param leftHandComfort: boolean = false;
  @Param compactHeight: boolean = false;
  @Param stageHeightVp: number = 0;
  @Param windowHeightVp: number = 0;
  @Param topReserveVp: number = 0;
  @Param focusedInteractionId: string = '';
  @Param focusSeq: number = 0;
  @Param writeEnabled: boolean = true;
  @Param writeDisabledReason: string = '';
  @Param onInteractionEnded?: InteractionEndedHandler = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private highRiskArmed: boolean = false;
  @Local private feedbackOpen: boolean = false;
  @Local private feedback: string = '';
  @Local private submitting: boolean = false;

  @Local private submitError: string = '';
  @Local private decisionSent: boolean = false;
  @Local private fallbackPlanLabel: string = '';
  private currentApprovalId: string = '';
  private submitSeq: number = 0;
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.currentApprovalId = this.primaryApprovalId();
  }

  @Monitor('focusedInteractionId', 'focusSeq', 'sessionId', 'hostId', 'approvals')
  onApprovalTargetChanged(monitor: IMonitor): void {
    if (monitor.dirty.includes('focusedInteractionId') || monitor.dirty.includes('focusSeq')) {
      this.scroller.scrollEdge(Edge.Top);
    }
    if (monitor.dirty.includes('sessionId') || monitor.dirty.includes('hostId') ||
      this.primaryApprovalId() !== this.currentApprovalId) {
      this.resetInteractionState();
    }
  }

  @Monitor('planRow')
  onPlanRowChanged(): void {
    const row: ChatRowModel | undefined = this.planRow;
    if (row !== undefined && row.planSelectedLabel.length === 0 && this.fallbackPlanLabel.length > 0) {
      row.planSelectedLabel = this.selectedPlanLabel();
    }
  }

  private resetInteractionState(): void {
    this.currentApprovalId = this.primaryApprovalId();
    this.submitSeq += 1;
    this.highRiskArmed = false;
    this.feedback = '';
    this.feedbackOpen = false;
    this.submitting = false;
    this.submitError = '';
    this.decisionSent = false;
    this.fallbackPlanLabel = '';
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  @Computed
  get computedSupportedApprovals(): InteractionState[] {
    return this.approvals.filter((item: InteractionState) => item.kind === 'approval' && item.isSupported);
  }

  @Computed
  get computedSupportedQuestions(): InteractionState[] {
    return this.questions.filter((item: InteractionState) => item.kind === 'question' && item.isSupported);
  }

  @Computed
  get computedPrimaryApproval(): InteractionState | undefined {
    const valid: InteractionState[] = this.computedSupportedApprovals;
    return valid.find((item: InteractionState) => item.interactionId === this.focusedInteractionId) ??
      valid[0];
  }

  @Computed
  get computedPrimaryQuestion(): InteractionState | undefined {
    const valid: InteractionState[] = this.computedSupportedQuestions;
    return valid.find((item: InteractionState) => item.interactionId === this.focusedInteractionId) ??
      valid[0];
  }

  private supportedApprovals(): InteractionState[] {
    return this.computedSupportedApprovals;
  }

  private supportedQuestions(): InteractionState[] {
    return this.computedSupportedQuestions;
  }

  private primaryApproval(): InteractionState | undefined {
    return this.computedPrimaryApproval;
  }

  private primaryApprovalId(): string {
    return this.computedPrimaryApproval?.interactionId ?? '';
  }

  private primaryQuestion(): InteractionState | undefined {
    return this.computedPrimaryQuestion;
  }

  private questionIsFocused(): boolean {
    return this.focusedInteractionId.length > 0 &&
      this.primaryQuestion()?.interactionId === this.focusedInteractionId;
  }

  private payload(): ApprovalRequestPayload | undefined {
    const primary: InteractionState | undefined = this.primaryApproval();
    return primary !== undefined ? primary.approvalRequest : undefined;
  }

  private riskKind(): string {
    const primary: InteractionState | undefined = this.primaryApproval();
    return primary !== undefined ? resolveApprovalRisk(primary) : 'normal';
  }

  private isHighRisk(): boolean {
    return this.riskKind() === 'high_risk';
  }

  private isPlanReview(): boolean {
    return this.riskKind() === 'plan_review';
  }

  private accentColor(): string {
    if (this.isHighRisk()) {
      return this.palette().dangerRed;
    }
    if (this.isPlanReview()) {
      return this.palette().accentBlue;
    }
    return this.palette().warningAmber;
  }

  private dockTitle(): string {
    if (this.isHighRisk()) {
      return '高危命令待确认';
    }
    if (this.isPlanReview()) {
      return '实施计划待审阅';
    }
    if (this.primaryApproval() !== undefined) {
      return '远端操作待审批';
    }
    return '需要您补充选择';
  }

  private toolName(): string {
    const payload: ApprovalRequestPayload | undefined = this.payload();
    return payload !== undefined ? payload.toolName : '';
  }

  private commandText(): string {
    const payload: ApprovalRequestPayload | undefined = this.payload();
    return payload !== undefined ? payload.action : '';
  }

  private planOptions(): PlanReviewOption[] {
    return this.planRow?.planReview?.options ??
      planReviewApprovalOptions(this.payload()?.toolInputDisplayRawJson ?? '');
  }

  private selectedPlanLabel(): string {
    const label: string = this.planRow?.planSelectedLabel || this.fallbackPlanLabel;
    return this.planOptions().some((option: PlanReviewOption) => option.label === label) ? label : '';
  }

  private canApprove(): boolean {
    if (!this.writeEnabled) {
      return false;
    }
    const primary: InteractionState | undefined = this.primaryApproval();
    if (primary === undefined || !primary.isSupported) {
      return false;
    }
    return !this.submitting && !this.decisionSent &&
      (!this.isPlanReview() || this.planOptions().length === 0 || this.selectedPlanLabel().length > 0);
  }

  private canSubmitDecision(): boolean {
    return this.writeEnabled && !this.submitting && !this.decisionSent;
  }

  private isKeyboardCompressed(): boolean {
    return isSoftKeyboardCompressed(this.stageHeightVp, this.windowHeightVp);
  }

  private hasFeedbackOrCustomInput(): boolean {
    if (this.feedbackOpen) {
      return true;
    }
    const questions: QuestionItem[] | undefined = this.primaryQuestion()?.questionRequest?.questions;
    if (questions === undefined) {
      return false;
    }
    return questions.some((item: QuestionItem) => item.allowOther === true);
  }

  private dockMaxHeight(): number {
    return computeApprovalDockMaxHeight(
      this.stageHeightVp,
      this.windowHeightVp,
      this.topReserveVp,
      this.compactHeight,
      this.hasFeedbackOrCustomInput()
    );
  }

  private pinPlanReviewActionsOutsideScroll(): boolean {
    return this.isPlanReview() && !this.isKeyboardCompressed();
  }

  private dockScrollMaxHeight(): number {
    const total: number = this.dockMaxHeight();
    if (!this.pinPlanReviewActionsOutsideScroll()) {
      return total;
    }
    return Math.max(64, total - (this.feedbackOpen ? 108 : 52));
  }

  private async respond(decision: 'approved' | 'rejected', scope?: ApprovalScope): Promise<void> {
    if (!this.writeEnabled) {
      this.submitError = this.writeDisabledReason.length > 0
        ? this.writeDisabledReason
        : '当前主机实时通道未就绪，恢复后可操作';
      return;
    }
    const interactionId: string = this.primaryApprovalId();
    if (interactionId.length === 0 || this.submitting || this.decisionSent ||
      (decision === 'approved' && !this.canApprove())) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.sessionId, this.hostId);
    const seq: number = ++this.submitSeq;
    this.submitting = true;
    this.submitError = '';
    const payload: ApprovalDecisionRequest = { kind: 'approval', decision: decision };
    if (scope !== undefined) {
      payload.scope = scope;
    }
    const trimmed: string = this.feedback.trim();
    if (trimmed.length > 0) {
      payload.feedback = trimmed;
    }
    const selectedLabel: string = this.selectedPlanLabel();
    if (this.isPlanReview() && selectedLabel.length > 0) {
      payload.selectedLabel = selectedLabel;
    }
    try {
      await source.source.respondApproval(source.sessionId, interactionId, payload, source.hostId);
      if (seq === this.submitSeq && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.decisionSent = true;
        this.feedback = '';
        this.feedbackOpen = false;
      }
    } catch (err) {
      if (seq === this.submitSeq && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.submitError = resolveInteractionSubmitFailure(err as Error, source, this.onInteractionEnded);
        if (this.submitError === INTERACTION_ENDED_NOTICE) {
          this.decisionSent = true;
          this.feedbackOpen = false;
        }
      }
    } finally {
      if (seq === this.submitSeq) {
        this.submitting = false;
        this.highRiskArmed = false;
      }
    }
  }

  private handleApproveTap(): void {
    if (this.isHighRisk() && !this.highRiskArmed) {
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
        this.highRiskArmed = true;
      });
      return;
    }
    void this.respond('approved');
  }

  @Builder
  private renderHeadRow(): void {
    Row({ space: 6 }) {
      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(this.accentColor())
      Text(this.dockTitle())
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.accentColor())
      if (this.toolName().length > 0) {
        Text(this.toolName())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
      }
      Blank()
      if (this.hostId.length > 0) {
        Text(`SSH · ${this.hostName || this.hostId}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 120 })
      } else if (this.questions.length > 0) {
        Text(`${this.questions.length} 个提问`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
    }
    .width('100%')
    .backgroundColor(this.focusedInteractionId.length > 0 && this.focusedInteractionId === this.primaryApprovalId()
      ? this.palette().accentBlueSoft : Color.Transparent)
    .borderRadius(4)
  }

  @Builder
  private renderFeedbackButton(): void {
    Text(this.feedbackOpen ? '收起意见' : '补充意见')
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
      .fontColor(this.palette().textTertiary)
      .padding({ left: 8, right: 8, top: 8, bottom: 8 })
      .constraintSize({ minHeight: 36 })
      .onClick(() => {
        this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
          this.feedbackOpen = !this.feedbackOpen;
        });
      })
  }

  @Builder
  private renderSessionScopeButton(): void {
    Text('本次会话允许')
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
      .fontColor(this.palette().textSecondary)
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .constraintSize({ minHeight: 36 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().surfaceSubtle)
      .enabled(this.canSubmitDecision())
      .opacity(this.canSubmitDecision() ? 1 : 0.45)
      .onClick(() => {
        void this.respond('approved', 'session');
      })
  }

  @Builder
  private renderRejectButton(): void {
    Text(this.highRiskArmed ? '取消确认' : (this.isPlanReview() ? '驳回' : '拒绝'))
      .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
      .fontColor(this.highRiskArmed ? this.palette().dangerRed : this.palette().textPrimary)
      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .constraintSize({ minHeight: 36 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.highRiskArmed ? this.palette().dangerRedSoft : this.palette().surfaceSubtle)
      .enabled(this.canSubmitDecision())
      .opacity(this.canSubmitDecision() ? 1 : 0.45)
      .onClick(() => {
        if (this.highRiskArmed) {
          this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
            this.highRiskArmed = false;
          });
          return;
        }
        void this.respond('rejected');
      })
  }

  @Builder
  private renderApproveButton(): void {
    Text(this.submitting ? '提交中…' : (this.highRiskArmed
      ? '确认执行'
      : (this.isPlanReview() ? '批准计划' : '批准执行')))
      .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
      .fontWeight(FontWeight.Medium)
      .fontColor(this.palette().primaryOnBrand)
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .constraintSize({ minHeight: 36 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.isHighRisk() ? this.palette().dangerRed : this.palette().primaryBrand)
      .enabled(this.canApprove())
      .opacity(this.canApprove() ? 1 : 0.45)
      .onClick(() => {
        this.handleApproveTap();
      })
  }

  @Builder
  private renderActions(): void {
    // 智感握姿: the primary 批准 button sits on the comfortable thumb edge. A left-hand grip mirrors
    // the whole sequence so the destructive 拒绝 action is never next to the thumb.
    Row({ space: 8 }) {
      if (this.leftHandComfort) {
        this.renderApproveButton()
        this.renderRejectButton()
        if (!this.isHighRisk() && !this.isPlanReview()) {
          this.renderSessionScopeButton()
        }
        this.renderFeedbackButton()
        Blank()
      } else {
        Blank()
        this.renderFeedbackButton()
        if (!this.isHighRisk() && !this.isPlanReview()) {
          this.renderSessionScopeButton()
        }
        this.renderRejectButton()
        this.renderApproveButton()
      }
    }
    .width('100%')
    .animation({ curve: MotionCurves.springHandSwitch() })
  }

  @Builder
  private renderApprovalBody(): void {
    Column({ space: 6 }) {
      this.renderHeadRow()

      Text(this.commandText())
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .maxLines(this.isHighRisk() ? 2 : 3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .wordBreak(WordBreak.BREAK_WORD)
        .width('100%')

      if (this.isHighRisk()) {
        Text(this.highRiskArmed
          ? '请再次核对命令，点击「确认执行」后将下发到远端电脑。'
          : '高危命令可能造成数据丢失，请核对后再批准。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().dangerRed)
          .width('100%')
          .padding({ left: 8, right: 8, top: 5, bottom: 5 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().dangerRedSoft)
          .animation({ curve: MotionCurves.springMicro() })
      }

      if (this.isPlanReview() && this.planOptions().length > 0) {
        Text('选择方案后可批准计划')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
        PlanReviewOptions({
          options: this.planOptions(),
          selectedLabel: this.selectedPlanLabel(),
          isDark: this.isDark,
          optionsEnabled: !this.submitting && !this.decisionSent,
          onPick: (label: string) => {
            if (this.planRow !== undefined) {
              this.planRow.planSelectedLabel = label;
            }
            this.fallbackPlanLabel = label;
          }
        })
      }

      if (!this.pinPlanReviewActionsOutsideScroll()) {
        this.renderApprovalActions()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .accessibilityDescription(this.focusedInteractionId === this.primaryApprovalId() &&
      this.focusedInteractionId.length > 0 ? '通知中的待审批操作' : '')
  }

  @Builder
  private renderApprovalActions(): void {
    if (this.feedbackOpen) {
      TextArea({ text: this.feedback, placeholder: '补充审阅意见（可选）' })
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textTertiary)
        .constraintSize({ minHeight: 52 })
        .width('100%')
        .backgroundColor(this.palette().surfaceSubtle)
        .onChange((value: string) => {
          this.feedback = value;
        })
    }
    if (!this.writeEnabled && this.writeDisabledReason.length > 0 && !this.decisionSent) {
      Text(this.writeDisabledReason)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().warningAmber)
        .width('100%')
    }
    if (this.submitError.length > 0) {
      Text(this.submitError)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.decisionSent ? this.palette().textSecondary : this.palette().dangerRed)
        .width('100%')
    }
    if (this.decisionSent && this.submitError.length === 0) {
      Text('已提交，等待电脑更新')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')
    } else if (!this.decisionSent) {
      this.renderActions()
    }
  }

  @Builder
  private renderQuestionBody(): void {
    if (this.primaryQuestion()?.questionRequest !== undefined) {
      AskUserQuestionCard({
        sessionId: this.sessionId,
        hostId: this.hostId,
        interactionId: this.primaryQuestion()?.interactionId ?? '',
        request: this.primaryQuestion()?.questionRequest,
        isDark: this.isDark,
        compactHeight: this.compactHeight,
        embedded: true,
        highlighted: this.questionIsFocused(),
        scrollMaxHeight: this.dockScrollMaxHeight(),
        writeEnabled: this.writeEnabled,
        writeDisabledReason: this.writeDisabledReason,
        onInteractionEnded: this.onInteractionEnded
      })
    }
  }

  build() {
    if (this.supportedApprovals().length > 0 || this.supportedQuestions().length > 0) {
      Column({ space: 6 }) {
        Scroll(this.scroller) {
          Column({ space: 8 }) {
            if (this.questionIsFocused()) {
              this.renderQuestionBody()
            }
            if (this.supportedApprovals().length > 0) {
              this.renderApprovalBody()
            }
            if (this.supportedQuestions().length > 0 && !this.questionIsFocused()) {
              this.renderQuestionBody()
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .constraintSize({ maxHeight: this.dockScrollMaxHeight() })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .align(Alignment.TopStart)
        .onAppear(() => {
          if (this.focusedInteractionId.length > 0) {
            this.scroller.scrollEdge(Edge.Top);
          }
        })
        if (this.pinPlanReviewActionsOutsideScroll()) {
          this.renderApprovalActions()
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .margin({ bottom: 6 })
      .clip(true)
      .attributeModifier(new FloatingSurfaceModifier(
        this.materialTier,
        this.isDark,
        KimiRadius.MD,
        true
      ))
      .transition(this.focusedInteractionId.length > 0 ? TransitionEffect.IDENTITY : TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: 16 }))
        .animation({ curve: MotionCurves.springSheet() }))
    }
  }
}
