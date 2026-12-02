import { GoalControlAction, PermissionMode, TurnOutcome } from './ProtocolEnvelope';

export type TurnKind = 'agent' | 'system';

export type TurnStatus = 'running' | 'ended';

export type TurnEndReason =
  | 'user_cancelled'
  | 'aborted'
  | 'max_steps'
  | 'error'
  | 'filtered'
  | 'blocked';

export type TurnItemType =
  | 'user_message'
  | 'assistant_message'
  | 'reasoning'
  | 'tool_call'
  | 'notification'
  | 'system';

export type ToolCallStage = 'input' | 'awaiting_approval' | 'executing';

// Wire values of `user_message.placement` in protocol 2.7.2 are exactly 'opener' | 'steer'.
export type UserMessagePlacement = 'opener' | 'steer';

// Legacy demo/mock payloads used 'initial' and 'queued'; convert them only at the input boundary so
// real 'opener' values never get downgraded.
export function toUserMessagePlacement(raw: string): UserMessagePlacement {
  return raw === 'steer' ? 'steer' : 'opener';
}

export type UserMessageOriginKind =
  | 'user'
  | 'skill'
  | 'plugin_command'
  | 'cron'
  | 'hook'
  | 'goal'
  | 'retry'
  | 'injection'
  | 'system';

export type AttachmentMediaKind = 'image' | 'video' | 'audio' | 'file';

export type ToolMediaKind = 'image' | 'video' | 'audio';

export type SystemItemKind = 'compaction' | 'fork_boundary';

export type AgentLifecycleStatus = 'idle' | 'running' | 'ended';

export type GoalStatus = 'active' | 'paused' | 'blocked' | 'complete';

export type TodoItemStatus = 'pending' | 'in_progress' | 'done';

export type PromptStatus = 'running' | 'queued' | 'blocked' | 'failed';

export type PlanReviewState = 'pending' | 'approved' | 'rejected' | 'cancelled';

export interface TokenUsage {
  inputOther: number;
  output: number;
  inputCacheRead: number;
  inputCacheCreation: number;
}

export interface ItemTimingInfo {
  firstTokenMs?: number;
  streamMs?: number;
  requestBuildMs?: number;
  serverFirstTokenMs?: number;
  serverDecodeMs?: number;
  clientConsumeMs?: number;
  clientBlockedMs?: number;
}

export interface ItemDebugInfo {
  finishReason?: string;
  usage?: TokenUsage;
  timing?: ItemTimingInfo;
}

export interface TurnErrorInfo {
  code: string;
  message: string;
  name?: string;
  statusCode?: number;
  requestId?: string;
  retryable?: boolean;
}

export interface TurnRetryErrorInfo {
  name: string;
  message: string;
  statusCode?: number;
}

export interface TurnRetryInfo {
  attempt: number;
  nextAttempt: number;
  maxAttempts: number;
  delayMs: number;
  error: TurnRetryErrorInfo;
}

export interface TurnStepInfo {
  index: number;
  outcome: TurnOutcome;
  startedAt: string;
  endedAt?: string;
  finishReason?: string;
  usage?: TokenUsage;
}

export interface UserMessageOrigin {
  kind: UserMessageOriginKind;
  name?: string;
  path?: string;
  args?: string;
  pluginId?: string;
  command?: string;
  jobId?: string;
  schedule?: string;
  recurring?: boolean;
  coalescedCount?: number;
  stale?: boolean;
  hookEvent?: string;
}

export interface MessageAttachment {
  kind: AttachmentMediaKind;
  fileId?: string;
  url?: string;
  name?: string;
  mediaType?: string;
  size?: number;
  ordinal: number;
}

export interface ActivatedSkillRef {
  name: string;
  path?: string;
  args?: string;
}

export interface ToolCallMedia {
  kind: ToolMediaKind;
  fileId?: string;
  url?: string;
  mediaType?: string;
}

export interface ToolCallAgentRef {
  agentId: string;
  role: 'child' | 'member';
  swarmIndex?: number;
  taskId?: string;
}

export interface PlanReviewOption {
  label: string;
  description: string;
}

export interface PlanReviewDecisionState {
  state: PlanReviewState;
  selectedOption?: string;
  feedback?: string;
}

export interface PlanReviewDisplay {
  kind: 'plan_review';
  plan: string;
  path?: string;
  options: PlanReviewOption[];
  review: PlanReviewDecisionState;
}

export interface NotificationSource {
  kind: string;
  id: string;
}

export interface NotificationOutputSummary {
  file?: string;
  preview?: string;
  bytes?: number;
  truncated?: boolean;
}

export interface NotificationAnswerSummary {
  answersRawJson: string;
  note?: string;
}

@ObservedV2
export class TurnItemState {
  @Trace rawType: string = '';
  @Trace rawItemJson: string = '';
  @Trace displayKind: string = '';
  @Trace itemId: string = '';
  @Trace type: TurnItemType = 'assistant_message';
  @Trace stepIndex?: number;
  @Trace status: TurnStatus = 'running';
  @Trace outcome?: TurnOutcome;
  @Trace createdAt: string = '';
  @Trace debug?: ItemDebugInfo;
  @Trace text: string = '';
  textPresent: boolean = false;
  inputTextPresent: boolean = false;
  outputPresent: boolean = false;
  @Trace promptIds: string[] = [];
  @Trace placement?: UserMessagePlacement;
  @Trace origin?: UserMessageOrigin;
  @Trace attachments: MessageAttachment[] = [];
  @Trace skills: ActivatedSkillRef[] = [];
  @Trace metadataRawJson: string = '';
  @Trace displayText: string = '';
  @Trace startedAt: string = '';
  @Trace endedAt: string = '';
  @Trace durationMs?: number;
  @Trace toolName: string = '';
  @Trace stage?: ToolCallStage;
  @Trace inputText: string = '';
  @Trace inputRawJson: string = '';
  @Trace displayRawJson: string = '';
  @Trace planReview?: PlanReviewDisplay;
  @Trace output: string = '';
  @Trace media: ToolCallMedia[] = [];
  @Trace error: string = '';
  @Trace note: string = '';
  @Trace fieldsRawJson: string = '';
  @Trace taskId: string = '';
  @Trace interactionId: string = '';
  @Trace agentRefs: ToolCallAgentRef[] = [];
  @Trace notificationId: string = '';
  @Trace notificationTitle: string = '';
  @Trace notificationBody: string = '';
  @Trace notificationSeverity?: 'info' | 'warning' | 'error';
  @Trace notificationType: string = '';
  @Trace notificationSource?: NotificationSource;
  @Trace notificationAgentId: string = '';
  @Trace notificationOutput?: NotificationOutputSummary;
  @Trace notificationAnswer?: NotificationAnswerSummary;
  @Trace systemKind?: SystemItemKind;
  @Trace compactionTrigger?: 'manual' | 'auto';
  @Trace compactionInstruction: string = '';
  @Trace tokensBefore?: number;
  @Trace tokensAfter?: number;
  @Trace compactedCount?: number;
  @Trace compactionSummary: string = '';
  @Trace forkSource?: 'btw' | 'fork';
  @Trace forkedFromAgentId: string = '';
}

@ObservedV2
export class ConversationTurnState {
  @Trace turnId: string = '';
  @Trace ordinal: number = 0;
  @Trace kind: TurnKind = 'agent';
  @Trace status: TurnStatus = 'running';
  @Trace outcome?: TurnOutcome;
  @Trace endReason?: TurnEndReason;
  @Trace error?: TurnErrorInfo;
  @Trace retry?: TurnRetryInfo;
  @Trace turnNumber?: number;
  @Trace startedAt: string = '';
  @Trace endedAt: string = '';
  @Trace durationMs?: number;
  @Trace usage?: TokenUsage;
  @Trace steps: TurnStepInfo[] = [];
  @Trace items: TurnItemState[] = [];
}

export interface AgentTurnsPage {
  turns: ConversationTurnState[];
  hasMore: boolean;
}

function cloneTurnWithItems(turn: ConversationTurnState, items: TurnItemState[]): ConversationTurnState {
  const copy: ConversationTurnState = new ConversationTurnState();
  copy.turnId = turn.turnId;
  copy.ordinal = turn.ordinal;
  copy.kind = turn.kind;
  copy.status = turn.status;
  copy.outcome = turn.outcome;
  copy.endReason = turn.endReason;
  copy.error = turn.error;
  copy.retry = turn.retry;
  copy.turnNumber = turn.turnNumber;
  copy.startedAt = turn.startedAt;
  copy.endedAt = turn.endedAt;
  copy.durationMs = turn.durationMs;
  copy.usage = turn.usage;
  copy.steps = turn.steps.slice();
  copy.items = items;
  return copy;
}

interface SideChatBoundaryPosition {
  turnIndex: number;
  itemIndex: number;
}

function findLastSideChatBoundary(turns: ConversationTurnState[]): SideChatBoundaryPosition | undefined {
  for (let turnIndex: number = turns.length - 1; turnIndex >= 0; turnIndex--) {
    const items: TurnItemState[] = turns[turnIndex].items;
    for (let itemIndex: number = items.length - 1; itemIndex >= 0; itemIndex--) {
      const item: TurnItemState = items[itemIndex];
      if (item.type === 'system' && item.systemKind === 'fork_boundary') {
        return { turnIndex: turnIndex, itemIndex: itemIndex };
      }
    }
  }
  return undefined;
}

export function hasForkBoundaryItem(turns: ConversationTurnState[]): boolean {
  return findLastSideChatBoundary(turns) !== undefined;
}

export function filterSideChatVisibleTurns(turns: ConversationTurnState[]): ConversationTurnState[] {
  const boundary: SideChatBoundaryPosition | undefined = findLastSideChatBoundary(turns);
  const visibleTurns: ConversationTurnState[] = [];
  let startIndex: number = 0;
  if (boundary !== undefined) {
    const boundaryTurn: ConversationTurnState = turns[boundary.turnIndex];
    const remainingItems: TurnItemState[] = boundaryTurn.items.slice(boundary.itemIndex + 1);
    if (remainingItems.length > 0) {
      visibleTurns.push(cloneTurnWithItems(boundaryTurn, remainingItems));
    }
    startIndex = boundary.turnIndex + 1;
  }
  for (let i: number = startIndex; i < turns.length; i++) {
    const turn: ConversationTurnState = turns[i];
    visibleTurns.push(cloneTurnWithItems(turn, turn.items.slice()));
  }
  return visibleTurns;
}

@ObservedV2
export class GoalState {
  @Trace objective: string = '';
  @Trace status: GoalStatus = 'active';
  @Trace completionCriterion: string = '';
  @Trace turnsUsed: number = 0;
  @Trace tokensUsed: number = 0;
  @Trace wallClockMs: number = 0;
}

@ObservedV2
export class TodoItemState {
  @Trace title: string = '';
  @Trace status: TodoItemStatus = 'pending';
}

@ObservedV2
export class AgentRuntimeState {
  @Trace sessionId: string = '';
  @Trace agentId: string = 'main';
  @Trace status: AgentLifecycleStatus = 'idle';
  @Trace compacting: boolean = false;
  @Trace model: string = '';
  @Trace thinking: string = '';
  @Trace permissionMode: PermissionMode = 'manual';
  @Trace planMode: boolean = false;
  @Trace swarmMode: boolean = false;
  @Trace towerMode: boolean = false;
  @Trace contextTokens: number = 0;
  @Trace maxContextTokens: number = 0;
  @Trace goal?: GoalState;
  @Trace todos: TodoItemState[] = [];
}

export interface PromptMediaUrlSource {
  kind: 'url';
  url: string;
  id?: string;
}

export interface PromptMediaBase64Source {
  kind: 'base64';
  mediaType: string;
  data: string;
}

export interface PromptMediaFileSource {
  kind: 'file' | 'session_media';
  fileId: string;
}

export interface PromptMediaPathSource {
  kind: 'path';
  path: string;
}

export type PromptMediaSource =
  | PromptMediaUrlSource
  | PromptMediaBase64Source
  | PromptMediaFileSource
  | PromptMediaPathSource;

export interface PromptTextPart {
  type: 'text';
  text: string;
}

export interface PromptImagePart {
  type: 'image';
  source: PromptMediaSource;
  name?: string;
}

export interface PromptVideoPart {
  type: 'video';
  source: PromptMediaSource;
  name?: string;
}

export interface PromptFilePart {
  type: 'file';
  fileId?: string;
  name?: string;
  mediaType?: string;
  size?: number;
  path?: string;
}

export type PromptContentPart =
  | PromptTextPart
  | PromptImagePart
  | PromptVideoPart
  | PromptFilePart;

export interface SubmitPromptRequest {
  content: PromptContentPart[];
  agentId?: string;
  promptId?: string;
  skills?: ActivatedSkillRef[];
  model?: string;
  thinking?: string;
  permissionMode?: PermissionMode;
  planMode?: boolean;
  swarmMode?: boolean;
  goalObjective?: string;
  goalControl?: GoalControlAction;
  disabledTools?: string[];
  metadataRawJson?: string;
}

export interface PromptQueueItem {
  promptId: string;
  userMessageId: string;
  status: PromptStatus;
  content: PromptContentPart[];
  createdAt: string;
  metadataRawJson?: string;
}

export interface SessionPromptsSnapshot {
  active?: PromptQueueItem;
  queued: PromptQueueItem[];
}

export interface SteerPromptsResult {
  steered: boolean;
  promptIds: string[];
}

export interface PredictPromptRequest {
  predictionId: string;
  expectedTurnId: number;
}

export interface PredictPromptResponse {
  prediction: string;
}

export type PromptPredictionCancelReason = 'user_input' | 'new_turn' | 'session_changed' | 'dismissed';

export interface CancelPromptPredictionRequest {
  predictionId: string;
  reason?: PromptPredictionCancelReason;
}

export interface SideChatBtwResponse {
  agentId: string;
}
