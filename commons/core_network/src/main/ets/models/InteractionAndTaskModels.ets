export type InteractionKind = 'approval' | 'question' | 'unknown';

export function isSupportedInteractionKind(kind: InteractionKind): boolean {
  return kind === 'approval' || kind === 'question';
}

export type InteractionStatus = 'pending' | 'ended';

export type InteractionOutcome = 'approved' | 'rejected' | 'cancelled' | 'answered' | 'dismissed';

export type ApprovalDecision = 'approved' | 'rejected' | 'cancelled';

export type ApprovalScope = 'session';

export type QuestionAnswerMethod = 'enter' | 'space' | 'number_key' | 'click';

export type TaskKind = 'shell' | 'subagent' | 'other';

export type TaskStatus = 'running' | 'ended';

export type TaskOutcome = 'completed' | 'failed' | 'timed_out' | 'killed' | 'lost';

export type SubagentTaskPhase = 'working' | 'suspended';

export type NoticeLevel = 'info' | 'warning' | 'error';

export interface ApprovalRequestPayload {
  toolName: string;
  action: string;
  toolInputDisplayRawJson?: string;
  expiresAt: string;
}

export interface ApprovalResponseRecord {
  decision: ApprovalDecision;
  scope?: ApprovalScope;
  feedback?: string;
  selectedLabel?: string;
}

export interface ApprovalDecisionRequest {
  kind: 'approval';
  decision: ApprovalDecision;
  scope?: ApprovalScope;
  feedback?: string;
  selectedLabel?: string;
}

export interface QuestionOption {
  id: string;
  label: string;
  description?: string;
}

export interface QuestionItem {
  id: string;
  question: string;
  header?: string;
  body?: string;
  options: QuestionOption[];
  multiSelect?: boolean;
  allowOther?: boolean;
  otherLabel?: string;
  otherDescription?: string;
}

export interface QuestionRequestPayload {
  questions: QuestionItem[];
}

export interface QuestionSingleAnswer {
  kind: 'single';
  optionId: string;
}

export interface QuestionMultiAnswer {
  kind: 'multi';
  optionIds: string[];
}

export interface QuestionOtherAnswer {
  kind: 'other';
  text: string;
}

export interface QuestionMultiWithOtherAnswer {
  kind: 'multi_with_other';
  optionIds: string[];
  otherText: string;
}

export interface QuestionSkippedAnswer {
  kind: 'skipped';
}

export type QuestionAnswerValue =
  | QuestionSingleAnswer
  | QuestionMultiAnswer
  | QuestionOtherAnswer
  | QuestionMultiWithOtherAnswer
  | QuestionSkippedAnswer;

export type QuestionResponseAnswer = QuestionAnswerValue | string | true;

export interface QuestionResponseRecord {
  answers: Record<string, QuestionResponseAnswer>;
  method?: QuestionAnswerMethod;
}

export interface QuestionAnswerRequest {
  kind: 'question';
  answers?: Record<string, QuestionAnswerValue>;
  dismissed?: boolean;
  method?: QuestionAnswerMethod;
}

export interface InteractionRespondResult {
  outcome: InteractionOutcome;
  endedAt: string;
}

@ObservedV2
export class InteractionState {
  @Trace interactionId: string = '';
  @Trace sessionId: string = '';
  @Trace agentId: string = 'main';
  @Trace createdAt: string = '';
  @Trace status: InteractionStatus = 'pending';
  @Trace outcome?: InteractionOutcome;
  @Trace endedAt: string = '';
  @Trace toolCallId: string = '';
  @Trace kind: InteractionKind = 'approval';
  @Trace rawKind: string = '';
  @Trace rawPayloadJson: string = '';

  get isSupported(): boolean {
    if (!isSupportedInteractionKind(this.kind)) {
      return false;
    }
    if (this.kind === 'approval') {
      return this.approvalRequest !== undefined &&
        (this.approvalRequest.toolName.trim().length > 0 || this.approvalRequest.action.trim().length > 0);
    }
    if (this.kind === 'question') {
      return this.questionRequest !== undefined && this.questionRequest.questions.length > 0;
    }
    return false;
  }
  @Trace approvalRequest?: ApprovalRequestPayload;
  @Trace approvalResponse?: ApprovalResponseRecord;
  @Trace questionRequest?: QuestionRequestPayload;
  @Trace questionResponse?: QuestionResponseRecord;
}

@ObservedV2
export class TaskState {
  @Trace taskId: string = '';
  @Trace sessionId: string = '';
  @Trace agentId: string = 'main';
  @Trace kind: TaskKind = 'shell';
  @Trace status: TaskStatus = 'running';
  @Trace outcome?: TaskOutcome;
  @Trace phase?: SubagentTaskPhase;
  @Trace detached: boolean = false;
  @Trace description: string = '';
  @Trace childAgentId: string = '';
  @Trace parentToolCallId: string = '';
  @Trace swarmIndex?: number;
  @Trace command: string = '';
  @Trace startedAt: string = '';
  @Trace endedAt: string = '';
  @Trace resultSummary: string = '';
  @Trace error: string = '';
  @Trace stateReason: string = '';
  @Trace model: string = '';
  @Trace thinking: string = '';
  @Trace outputText: string = '';
  @Trace outputOffset: number = 0;
  @Trace outputHasGap: boolean = false;
}

export type SessionTaskLoadState = 'syncing' | 'ready_empty' | 'ready' | 'unsupported' | 'disconnected';

export interface SessionTasksSnapshot {
  state: SessionTaskLoadState;
  listenerConfirmed: boolean;
  tasks: TaskState[];
}

export interface AgentNotice {
  level: NoticeLevel;
  title: string;
  detail?: string;
  code?: string;
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
}
