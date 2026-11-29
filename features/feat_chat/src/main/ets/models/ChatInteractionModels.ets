import { JSON as ArkJson } from '@kit.ArkTS';
import {
  PlanReviewOption,
  QuestionAnswerValue,
  QuestionItem,
  QuestionMultiAnswer,
  QuestionMultiWithOtherAnswer,
  QuestionOtherAnswer,
  QuestionSingleAnswer,
  RemoteApiError,
  RemoteErrorCode,
  RemoteSourceSnapshot
} from '@kimi/core_network';

const INTERACTION_SUBMIT_ERROR: string = '提交失败，请确认电脑在线后重试';
export const INTERACTION_ENDED_NOTICE: string = '该操作已在其他设备处理，正在同步最新状态';
export type InteractionEndedHandler = (source: RemoteSourceSnapshot, message: string) => void;

export function resolveInteractionSubmitFailure(error: Error, source: RemoteSourceSnapshot,
  onEnded?: InteractionEndedHandler): string {
  if (error instanceof RemoteApiError && error.bizCode === RemoteErrorCode.INTERACTION_ENDED) {
    onEnded?.(source, INTERACTION_ENDED_NOTICE);
    return INTERACTION_ENDED_NOTICE;
  }
  return INTERACTION_SUBMIT_ERROR;
}

interface PlanReviewApprovalDisplay {
  kind?: string;
  options?: PlanReviewOption[];
}

export function planReviewApprovalOptions(raw: string): PlanReviewOption[] {
  try {
    const display: PlanReviewApprovalDisplay | undefined = ArkJson.parse(raw) as PlanReviewApprovalDisplay;
    if (display?.kind === 'plan_review' && Array.isArray(display.options)) {
      return display.options.filter((option: PlanReviewOption) => typeof option?.label === 'string' &&
        typeof option?.description === 'string');
    }
  } catch (_err) {
    return [];
  }
  return [];
}

@ObservedV2
export class QuestionDraft {
  @Trace questionId: string = '';
  @Trace multiSelect: boolean = false;
  @Trace allowOther: boolean = false;
  @Trace otherText: string = '';
  @Trace otherSelected: boolean = false;
  @Trace selectedOptionIds: string[] = [];

  private optionLabels: Map<string, string> = new Map<string, string>();

  constructor(question: QuestionItem) {
    this.questionId = question.id;
    this.multiSelect = question.multiSelect === true;
    this.allowOther = question.allowOther === true;
    for (let i = 0; i < question.options.length; i++) {
      this.optionLabels.set(question.options[i].id, question.options[i].label);
    }
  }

  labelFor(optionId: string): string {
    const label: string | undefined = this.optionLabels.get(optionId);
    return label !== undefined ? label : optionId;
  }

  isSelected(optionId: string): boolean {
    return this.selectedOptionIds.indexOf(optionId) >= 0;
  }

  toggle(optionId: string): void {
    if (this.multiSelect) {
      if (this.isSelected(optionId)) {
        this.selectedOptionIds = this.selectedOptionIds.filter((id: string) => id !== optionId);
      } else {
        const next: string[] = this.selectedOptionIds.slice();
        next.push(optionId);
        this.selectedOptionIds = next;
      }
      return;
    }
    this.selectedOptionIds = this.isSelected(optionId) ? [] : [optionId];
    this.otherSelected = false;
  }

  selectOther(): void {
    if (this.multiSelect) {
      this.otherSelected = !this.otherSelected;
      return;
    }
    this.selectedOptionIds = [];
    this.otherSelected = true;
  }

  get hasAnswer(): boolean {
    if (this.selectedOptionIds.length > 0) {
      return true;
    }
    return this.otherSelected && this.otherText.trim().length > 0;
  }

  buildAnswer(): QuestionAnswerValue {
    const text: string = this.otherText.trim();
    if (this.multiSelect) {
      if (this.otherSelected && text.length > 0) {
        const withOther: QuestionMultiWithOtherAnswer = {
          kind: 'multi_with_other',
          optionIds: this.selectedOptionIds.slice(),
          otherText: text
        };
        return withOther;
      }
      const multi: QuestionMultiAnswer = {
        kind: 'multi',
        optionIds: this.selectedOptionIds.slice()
      };
      return multi;
    }
    if (this.otherSelected && text.length > 0) {
      const other: QuestionOtherAnswer = { kind: 'other', text: text };
      return other;
    }
    const optionId: string = this.selectedOptionIds.length > 0 ? this.selectedOptionIds[0] : '';
    const single: QuestionSingleAnswer = { kind: 'single', optionId: optionId };
    return single;
  }

  get summaryLabel(): string {
    const labels: string[] = [];
    for (let i = 0; i < this.selectedOptionIds.length; i++) {
      labels.push(this.labelFor(this.selectedOptionIds[i]));
    }
    const other: string = this.otherText.trim();
    if (this.otherSelected && other.length > 0) {
      labels.push(other);
    }
    if (labels.length > 0) {
      return labels.join(' / ');
    }
    if (this.otherSelected) {
      return '其他';
    }
    return '未选择';
  }
}

export function createDrafts(questions: QuestionItem[]): QuestionDraft[] {
  const drafts: QuestionDraft[] = [];
  for (let i = 0; i < questions.length; i++) {
    drafts.push(new QuestionDraft(questions[i]));
  }
  return drafts;
}
