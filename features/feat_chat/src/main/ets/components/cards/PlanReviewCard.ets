import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ApprovalDecisionRequest,
  DataSourceProvider,
  getWorkspaceFocusStore,
  RemoteSourceSnapshot,
  PlanReviewDisplay,
  PlanReviewOption,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { ChatRowModel } from '../../models/ChatRowModels';
import {
  INTERACTION_ENDED_NOTICE,
  InteractionEndedHandler,
  resolveInteractionSubmitFailure
} from '../../models/ChatInteractionModels';
import { RichMarkdownContent } from './RichMarkdownContent';

@ComponentV2
export struct PlanReviewCard {
  @Require @Param sessionId: string;
  @Require @Param interactionId: string;
  @Param hostId: string = '';
  @Param row?: ChatRowModel = undefined;
  @Param actionsInDock: boolean = false;
  @Param display?: PlanReviewDisplay = undefined;
  @Param isDark: boolean = false;
  @Param compactHeight: boolean = false;
  @Param embedded: boolean = false;
  @Param onInteractionEnded?: InteractionEndedHandler = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private selectedLabel: string = '';
  @Local private feedback: string = '';
  @Local private submitting: boolean = false;
  @Local private showFeedback: boolean = false;
  @Local private submitError: string = '';
  @Local private decisionSent: boolean = false;
  private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  private submitSeq: number = 0;

  @Monitor('interactionId', 'sessionId', 'hostId')
  onInteractionChanged(): void {
    this.selectedLabel = '';
    this.feedback = '';
    this.submitting = false;
    this.showFeedback = false;
    this.submitError = '';
    this.decisionSent = false;
    this.submitSeq += 1;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private reviewState(): string {
    if (this.display === undefined || this.display.review === undefined) {
      return 'pending';
    }
    return this.display.review.state;
  }

  private isResolved(): boolean {
    const state: string = this.reviewState();
    return state === 'approved' || state === 'rejected' || state === 'cancelled';
  }

  private resolveSavedLabel(): string {
    if (this.display === undefined || this.display.review === undefined) {
      return '';
    }
    const label: string | undefined = this.display.review.selectedOption;
    return label !== undefined ? label : '';
  }

  private resolveSavedFeedback(): string {
    if (this.display === undefined || this.display.review === undefined) {
      return '';
    }
    const feedback: string | undefined = this.display.review.feedback;
    return feedback !== undefined ? feedback : '';
  }

  private resolvedLabel(): string {
    switch (this.reviewState()) {
      case 'approved':
        return '已批准';
      case 'rejected':
        return '已驳回';
      case 'cancelled':
        return '已取消';
      default:
        if (this.decisionSent) {
          return this.submitError.length > 0 ? '审阅已处理' : '已提交审阅决定';
        }
        return this.row?.status === 'ended' ? '审阅已结束' : '方案待审阅';
    }
  }

  private resolvedTone(): string {
    if (this.reviewState() === 'approved') {
      return this.palette().successGreen;
    }
    if (this.reviewState() === 'rejected') {
      return this.palette().dangerRed;
    }
    if (this.reviewState() === 'cancelled') {
      return this.palette().textTertiary;
    }
    return this.palette().accentBlue;
  }

  private resolvedSoft(): string {
    if (this.reviewState() === 'approved') {
      return this.palette().successGreenSoft;
    }
    if (this.reviewState() === 'rejected') {
      return this.palette().dangerRedSoft;
    }
    if (this.reviewState() === 'cancelled') {
      return this.palette().surfaceSubtle;
    }
    return this.palette().accentBlueSoft;
  }

  private planBody(): string {
    return this.display !== undefined ? this.display.plan : '';
  }

  private planPath(): string {
    if (this.display === undefined || this.display.path === undefined) {
      return '';
    }
    return this.display.path;
  }

  private planOptions(): PlanReviewOption[] {
    return this.display !== undefined ? this.display.options : [];
  }

  private async respond(decision: 'approved' | 'rejected'): Promise<void> {
    if (this.submitting || this.decisionSent) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.sessionId, this.hostId);
    const interactionId: string = this.interactionId;
    const seq: number = ++this.submitSeq;
    this.submitting = true;
    this.submitError = '';
    const trimmed: string = this.feedback.trim();
    const payload: ApprovalDecisionRequest = {
      kind: 'approval',
      decision: decision
    };
    const selectedLabel: string = this.row?.planSelectedLabel ?? this.selectedLabel;
    if (selectedLabel.length > 0) {
      payload.selectedLabel = selectedLabel;
    }
    if (trimmed.length > 0) {
      payload.feedback = trimmed;
    }
    try {
      await source.source.respondApproval(source.sessionId, interactionId, payload, source.hostId);
      if (seq === this.submitSeq && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.decisionSent = true;
      }
    } catch (err) {
      if (seq === this.submitSeq && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.submitError = resolveInteractionSubmitFailure(err as Error, source, this.onInteractionEnded);
        this.decisionSent = this.submitError === INTERACTION_ENDED_NOTICE;
      }
    } finally {
      if (seq === this.submitSeq) {
        this.submitting = false;
      }
    }
  }

  build() {
    if (this.display !== undefined) {
      this.renderBody()
    }
  }

  @Builder
  private renderBody(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Text('执行计划')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(600)
          .fontColor(this.palette().accentBlue)
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().accentBlueSoft)
        Text(this.resolvedLabel())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.resolvedTone())
          .padding({ left: 6, right: 6, top: 1, bottom: 1 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.resolvedSoft())
        Blank()
        if (this.planPath().length > 0) {
          Text(this.planPath())
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .ellipsisMode(EllipsisMode.CENTER)
            .constraintSize({ maxWidth: 132 })
        }
      }
      .width('100%')

      Scroll() {
        RichMarkdownContent({
          text: this.planBody(),
          contentKey: `plan-${this.interactionId}-${this.planBody().length}-${this.prefs.appFontScale}`,
          isDark: this.isDark,
          focus: this.focus,
          sessionId: this.sessionId,
          hostId: this.hostId,
          sourceLabel: this.planPath().length > 0 ? this.planPath() : '执行计划',
          selectable: true,
          bodyFontSize: KimiTypography.CAPTION,
          bodyLineHeight: 19,
          blockSpacing: 6,
          compactHeadings: true,
          mutedTone: false,
          showBlockActions: false,
          renderImages: false
        })
      }
      .width('100%')
      .constraintSize({ maxHeight: this.compactHeight ? 120 : 220 })
      .align(Alignment.TopStart)
      .scrollBar(BarState.Auto)

      if (this.planOptions().length > 0 && !this.isResolved()) {
        PlanReviewOptions({
          options: this.planOptions(),
          selectedLabel: this.row?.planSelectedLabel ?? this.selectedLabel,
          isDark: this.isDark,
          optionsEnabled: !this.submitting && !this.decisionSent && this.row?.status !== 'ended',
          onPick: (label: string) => {
            if (this.row !== undefined) {
              this.row.planSelectedLabel = label;
            } else {
              this.selectedLabel = label;
            }
          }
        })
      }

      if (this.isResolved()) {
        Column({ space: 2 }) {
          Text(this.resolveSavedLabel().length > 0
            ? `已选方案：${this.resolveSavedLabel()}`
            : '未选择具体方案')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .width('100%')
          if (this.resolveSavedFeedback().length > 0) {
            Text(`审阅意见：${this.resolveSavedFeedback()}`)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .width('100%')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .borderRadius(KimiRadius.XS)
        .backgroundColor(this.palette().surfaceSubtle)
      }

      if (this.showFeedback && !this.isResolved() && !this.actionsInDock && !this.decisionSent &&
        this.row?.status !== 'ended') {
        TextArea({ text: this.feedback, placeholder: '补充审阅意见（可选）' })
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .constraintSize({ minHeight: 52 })
          .width('100%')
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().surfaceSubtle)
          .onChange((value: string) => {
            this.feedback = value;
          })
          .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
      }

      if (this.submitError.length > 0) {
        Text(this.submitError)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.decisionSent ? this.palette().textSecondary : this.palette().dangerRed)
          .width('100%')
      }
      Row({ space: KimiSpacing.XS }) {
        if (this.isResolved()) {
          Row({ space: 4 }) {
            if (this.reviewState() === 'approved') {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(12)
                .fontColor([this.resolvedTone()])
            }
            Text(this.reviewState() === 'approved' ? '计划已批准并开始执行' : '计划已结束审阅')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.resolvedTone())
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
        } else if (!this.actionsInDock && !this.decisionSent && this.row?.status !== 'ended') {
          Button(this.submitting ? '提交中…' : '批准计划')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().primaryOnBrand)
            .backgroundColor(this.palette().accentBlue)
            .borderRadius(KimiRadius.PILL)
            .constraintSize({ minHeight: 36 })
            .layoutWeight(1)
            .enabled(!this.submitting && (this.planOptions().length === 0 ||
              (this.row?.planSelectedLabel ?? this.selectedLabel).length > 0))
            .onClick(() => {
              void this.respond('approved');
            })

          Button('驳回')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textPrimary)
            .backgroundColor(this.palette().surfaceSubtle)
            .borderRadius(KimiRadius.PILL)
            .constraintSize({ minHeight: 36 })
            .layoutWeight(1)
            .enabled(!this.submitting)
            .onClick(() => {
              void this.respond('rejected');
            })

          Text(this.showFeedback ? '收起意见' : '补充意见')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .padding({ left: 8, right: 8, top: 8, bottom: 8 })
            .constraintSize({ minHeight: 36 })
            .onClick(() => {
              this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
                this.showFeedback = !this.showFeedback;
              });
            })
        }
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.SM)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.embedded ? Color.Transparent : this.palette().surfaceSubtle)
  }
}


@ComponentV2
export struct PlanReviewOptions {
  @Require @Param options: PlanReviewOption[];
  @Require @Param selectedLabel: string;
  @Require @Param onPick: (label: string) => void;
  @Param isDark: boolean = false;
  @Param optionsEnabled: boolean = true;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  @Builder
  private renderOptionCard(option: PlanReviewOption): void {
    Row({ space: KimiSpacing.XS }) {
      Row()
        .width(14)
        .height(14)
        .borderRadius(7)
        .border({
          width: 1.5,
          color: this.selectedLabel === option.label
            ? this.palette().accentBlue
            : this.palette().borderStrong
        })
        .backgroundColor(this.selectedLabel === option.label
          ? this.palette().accentBlue
          : Color.Transparent)

      Column({ space: 1 }) {
        Text(option.label)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .width('100%')
          .maxLines(2)
        Text(option.description)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding(KimiSpacing.XS)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.selectedLabel === option.label
      ? this.palette().accentBlueSoft
      : this.palette().surfaceSubtle)
    .border({
      width: 1,
      color: this.selectedLabel === option.label
        ? this.palette().accentBlue
        : this.palette().borderHairline
    })
    .enabled(this.optionsEnabled)
    .accessibilitySelected(this.selectedLabel === option.label)
    .onClick(() => {
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
        this.onPick(option.label === this.selectedLabel ? '' : option.label);
      });
    })
  }

  build() {
    Column({ space: KimiSpacing.XXS }) {
      ForEach(this.options, (option: PlanReviewOption) => {
        this.renderOptionCard(option)
      }, (option: PlanReviewOption) => `plan-opt-${option.label}`)
    }
    .width('100%')
  }
}
