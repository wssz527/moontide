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
  DataSourceProvider,
  RemoteSourceSnapshot,
  QuestionAnswerRequest,
  QuestionAnswerValue,
  QuestionItem,
  QuestionOption,
  QuestionRequestPayload,
  QuestionSkippedAnswer
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  INTERACTION_ENDED_NOTICE,
  InteractionEndedHandler,
  QuestionDraft,
  createDrafts,
  resolveInteractionSubmitFailure
} from '../../models/ChatInteractionModels';

@ComponentV2
export struct AskUserQuestionCard {
  @Require @Param sessionId: string;
  @Require @Param interactionId: string;
  @Param hostId: string = '';
  @Param request?: QuestionRequestPayload = undefined;
  @Param isDark: boolean = false;
  @Param compactHeight: boolean = false;
  @Param embedded: boolean = false;
  @Param highlighted: boolean = false;
  @Param scrollMaxHeight: number = 0;
  @Param writeEnabled: boolean = true;
  @Param writeDisabledReason: string = '';
  @Param onInteractionEnded?: InteractionEndedHandler = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private drafts: QuestionDraft[] = [];
  @Local private submitting: boolean = false;
  @Local private submitError: string = '';
  @Local private answerSent: boolean = false;
  private submitSeq: number = 0;

  aboutToAppear(): void {
    this.drafts = createDrafts(this.questions());
  }

  @Monitor('request')
  onRequestChanged(): void {
    if (this.drafts.length === 0) {
      this.drafts = createDrafts(this.questions());
    }
  }

  @Monitor('interactionId', 'sessionId', 'hostId')
  onInteractionChanged(): void {
    this.submitSeq += 1;
    this.drafts = createDrafts(this.questions());
    this.submitting = false;
    this.submitError = '';
    this.answerSent = false;
  }

  private questions(): QuestionItem[] {
    return this.request !== undefined ? this.request.questions : [];
  }

  private resolvedScrollHeight(): number {
    if (this.scrollMaxHeight > 0) {
      return this.scrollMaxHeight;
    }
    return this.compactHeight ? 160 : 380;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private draftFor(questionId: string): QuestionDraft | undefined {
    for (let i = 0; i < this.drafts.length; i++) {
      if (this.drafts[i].questionId === questionId) {
        return this.drafts[i];
      }
    }
    return undefined;
  }

  private isOptionSelected(questionId: string, optionId: string): boolean {
    const draft: QuestionDraft | undefined = this.draftFor(questionId);
    return draft !== undefined && draft.isSelected(optionId);
  }

  private isOtherChecked(questionId: string): boolean {
    const draft: QuestionDraft | undefined = this.draftFor(questionId);
    return draft !== undefined && draft.otherSelected;
  }

  private otherTextValue(questionId: string): string {
    const draft: QuestionDraft | undefined = this.draftFor(questionId);
    return draft !== undefined ? draft.otherText : '';
  }

  private summaryFor(questionId: string): string {
    const draft: QuestionDraft | undefined = this.draftFor(questionId);
    return draft !== undefined ? draft.summaryLabel : '';
  }

  private answeredCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.drafts.length; i++) {
      if (this.drafts[i].hasAnswer) {
        count += 1;
      }
    }
    return count;
  }

  private submit(): void {
    const answers: Record<string, QuestionAnswerValue> = {};
    const skipped: QuestionSkippedAnswer = { kind: 'skipped' };
    for (const draft of this.drafts) {
      answers[draft.questionId] = draft.hasAnswer ? draft.buildAnswer() : skipped;
    }
    void this.respond({ kind: 'question', answers: answers, method: 'click' });
  }

  private async respond(payload: QuestionAnswerRequest): Promise<void> {
    if (!this.writeEnabled) {
      this.submitError = this.writeDisabledReason.length > 0
        ? this.writeDisabledReason
        : '当前主机实时通道未就绪，恢复后可提交';
      return;
    }
    if (this.submitting || this.answerSent) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.sessionId, this.hostId);
    const interactionId: string = this.interactionId;
    const seq: number = ++this.submitSeq;
    this.submitting = true;
    this.submitError = '';
    try {
      await source.source.respondQuestion(source.sessionId, interactionId, payload, source.hostId);
      if (seq === this.submitSeq && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.answerSent = true;
      }
    } catch (err) {
      if (seq === this.submitSeq && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.submitError = resolveInteractionSubmitFailure(err as Error, source, this.onInteractionEnded);
        this.answerSent = this.submitError === INTERACTION_ENDED_NOTICE;
      }
    } finally {
      if (seq === this.submitSeq) {
        this.submitting = false;
      }
    }
  }

  @Builder
  private renderOption(question: QuestionItem, option: QuestionOption): void {
    Row({ space: KimiSpacing.XS }) {
      Row()
        .width(14)
        .height(14)
        .borderRadius(question.multiSelect === true ? 3 : 7)
        .border({
          width: 1.5,
          color: this.isOptionSelected(question.id, option.id)
            ? this.palette().accentBlue
            : this.palette().borderStrong
        })
        .backgroundColor(this.isOptionSelected(question.id, option.id)
          ? this.palette().accentBlue
          : Color.Transparent)

      Column({ space: 1 }) {
        Text(option.label)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .width('100%')
        if (option.description !== undefined && option.description.length > 0) {
          Text(option.description)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .width('100%')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding(KimiSpacing.XS)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.isOptionSelected(question.id, option.id)
      ? this.palette().accentBlueSoft
      : this.palette().surfaceSubtle)
    .border({
      width: 1,
      color: this.isOptionSelected(question.id, option.id)
        ? this.palette().accentBlue
        : this.palette().borderHairline
    })
    .onClick(() => {
      const draft: QuestionDraft | undefined = this.draftFor(question.id);
      if (draft === undefined) {
        return;
      }
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
        draft.toggle(option.id);
      });
    })
  }

  @Builder
  private renderQuestion(question: QuestionItem): void {
    Column({ space: KimiSpacing.XXS }) {
      Row({ space: KimiSpacing.XS }) {
        if (question.header !== undefined && question.header.length > 0) {
          Text(question.header)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(KimiRadius.XS)
            .backgroundColor(this.palette().surfaceSubtle)
        }
        if (question.multiSelect === true) {
          Text('多选')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().accentBlue)
        }
        Blank()
        Text(this.summaryFor(question.id))
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .constraintSize({ maxWidth: 120 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      Text(question.question)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .width('100%')

      if (question.body !== undefined && question.body.length > 0) {
        Text(question.body)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
      }

      ForEach(question.options, (option: QuestionOption) => {
        this.renderOption(question, option);
      }, (option: QuestionOption) => `q-${question.id}-${option.id}`)

      if (question.allowOther === true) {
        Column({ space: KimiSpacing.XXS }) {
          Row({ space: KimiSpacing.XS }) {
            Row()
              .width(14)
              .height(14)
              .borderRadius(question.multiSelect === true ? 3 : 7)
              .border({
                width: 1.5,
                color: this.isOtherChecked(question.id)
                  ? this.palette().accentBlue
                  : this.palette().borderStrong
              })
              .backgroundColor(this.isOtherChecked(question.id)
                ? this.palette().accentBlue
                : Color.Transparent)
            Text(question.otherLabel !== undefined && question.otherLabel.length > 0
              ? question.otherLabel
              : '其他')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textPrimary)
              .layoutWeight(1)
          }
          .width('100%')
          .constraintSize({ minHeight: 36 })
          .padding({ top: 6, bottom: 6 })
          .onClick(() => {
            const draft: QuestionDraft | undefined = this.draftFor(question.id);
            if (draft === undefined) {
              return;
            }
            this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
              draft.selectOther();
            });
          })

          if (this.isOtherChecked(question.id)) {
            TextArea({
              text: this.otherTextValue(question.id),
              placeholder: question.otherDescription !== undefined && question.otherDescription.length > 0
                ? question.otherDescription
                : '输入自定义回答'
            })
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .fontColor(this.palette().textPrimary)
              .placeholderColor(this.palette().textTertiary)
              .constraintSize({ minHeight: 48 })
              .width('100%')
              .borderRadius(KimiRadius.XS)
              .backgroundColor(this.palette().surfaceSubtle)
              .onChange((value: string) => {
                const draft: QuestionDraft | undefined = this.draftFor(question.id);
                if (draft !== undefined) {
                  draft.otherText = value;
                }
              })
              .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    if (this.request !== undefined) {
      this.renderBody()
    }
  }

  @Builder
  private renderQuestions(): void {
    Column({ space: KimiSpacing.SM }) {
      ForEach(this.questions(), (question: QuestionItem) => {
        this.renderQuestion(question)
      }, (question: QuestionItem) => `question-${question.id}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderBody(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Text(this.highlighted ? '通知中的提问' : '等待选择')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(600)
          .fontColor(this.palette().accentBlue)
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().accentBlueSoft)
        Text(`结构化提问 ${this.answeredCount()} / ${this.questions().length}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
        Blank()
      }
      .width('100%')

      if (this.embedded) {
        this.renderQuestions()
      } else {
        Scroll() {
          this.renderQuestions()
        }
        .width('100%')
        .height(this.resolvedScrollHeight())
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
      }

      if (!this.writeEnabled && this.writeDisabledReason.length > 0 && !this.answerSent) {
        Text(this.writeDisabledReason)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().warningAmber)
          .width('100%')
      }

      if (this.submitError.length > 0) {
        Text(this.submitError)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.answerSent ? this.palette().textSecondary : this.palette().dangerRed)
          .width('100%')
      }

      Row({ space: KimiSpacing.XS }) {
        Button(this.answerSent ? (this.submitError.length > 0 ? '已处理' : '已提交') :
          (this.submitting ? '提交中…' : '提交选择'))
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().primaryOnBrand)
          .backgroundColor(this.palette().accentBlue)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 34 })
          .layoutWeight(1)
          .enabled(this.writeEnabled && !this.submitting && !this.answerSent)
          .opacity(this.writeEnabled && !this.submitting && !this.answerSent ? 1 : 0.45)
          .onClick(() => {
            this.submit();
          })
        Button('跳过')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 34 })
          .layoutWeight(1)
          .enabled(this.writeEnabled && !this.submitting && !this.answerSent)
          .opacity(this.writeEnabled && !this.submitting && !this.answerSent ? 1 : 0.45)
          .onClick(() => {
            void this.respond({ kind: 'question', dismissed: true, method: 'click' });
          })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: this.embedded ? 0 : KimiSpacing.SM,
      right: this.embedded ? 0 : KimiSpacing.SM,
      top: KimiSpacing.SM,
      bottom: KimiSpacing.SM
    })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.embedded ? Color.Transparent : this.palette().surfaceSubtle)
  }
}
