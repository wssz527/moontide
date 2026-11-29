import { PermissionMode, TurnOutcome } from './ProtocolEnvelope';
import { BuiltinCapabilityInstallProgress } from './AuthAndDeviceModels';
import { SessionSummary, SshHostItem, WorkspaceItem } from './WorkspaceAndSessionModels';
import {
  AgentLifecycleStatus,
  ConversationTurnState,
  GoalState,
  ItemDebugInfo,
  PlanReviewDisplay,
  TodoItemState,
  TokenUsage,
  ToolCallAgentRef,
  ToolCallMedia,
  ToolCallStage,
  TurnEndReason,
  TurnErrorInfo,
  TurnItemState,
  TurnKind,
  TurnRetryInfo,
  TurnStatus,
  TurnStepInfo
} from './ConversationModels';
import { AgentNotice, InteractionState, TaskState } from './InteractionAndTaskModels';
import { ConfigWarningItem, GlobalConfigSnapshot } from './SettingsAndCatalogModels';

// Client -> Server commands (7 frames). Non-pong commands MUST include requestId or server closes with 1008.
export interface WsSubscribeCommand {
  type: 'subscribe';
  requestId: string;
  sessionId: string;
  agentIds?: string[];
}

export interface WsUnsubscribeCommand {
  type: 'unsubscribe';
  requestId: string;
  sessionId: string;
  agentIds?: string[];
}

export interface WsTaskWatchCommand {
  type: 'task.watch';
  requestId: string;
  sessionId: string;
  agentId: string;
  taskId: string;
  sinceOffset?: number;
  tailBytes?: number;
}

export interface WsTaskUnwatchCommand {
  type: 'task.unwatch';
  requestId: string;
  sessionId: string;
  agentId: string;
  taskId: string;
}

export interface WsTaskStopCommand {
  type: 'task.stop';
  requestId: string;
  sessionId: string;
  agentId: string;
  taskId: string;
}

export interface WsTaskBackgroundCommand {
  type: 'task.background';
  requestId: string;
  sessionId: string;
  agentId: string;
  taskId: string;
}

export interface WsPongFrame {
  type: 'pong';
  nonce?: string;
}

export type WsClientFrame =
  | WsSubscribeCommand
  | WsUnsubscribeCommand
  | WsTaskWatchCommand
  | WsTaskUnwatchCommand
  | WsTaskStopCommand
  | WsTaskBackgroundCommand
  | WsPongFrame;

// Server -> Client frames (21 AsyncAPI messages; session_event expands into 6 flat global events).
export interface WsResponseFrame {
  type: 'response';
  requestId: string;
  code: number;
  msg?: string;
  task?: TaskState;
}

export interface WsPingFrame {
  type: 'ping';
  nonce?: string;
}

export type SessionGlobalChange = 'created' | 'updated' | 'archived' | 'restored' | 'deleted';

export type WorkspaceGlobalChange = 'created' | 'updated' | 'deleted';

export type CatalogInvalidationKind = 'models' | 'plugins';

export interface WsSessionGlobalEvent {
  type: 'session';
  change: SessionGlobalChange;
  session: SessionSummary;
  eventCreatedAt: string;
  updateKind?: 'meta' | 'work';
  titleChanged?: boolean;
  lastPromptChanged?: boolean;
}

export interface WsWorkspaceGlobalEvent {
  type: 'workspace';
  change: WorkspaceGlobalChange;
  workspace: WorkspaceItem;
  eventCreatedAt: string;
}

export interface WsConfigGlobalEvent {
  type: 'config';
  config: GlobalConfigSnapshot;
  warnings?: ConfigWarningItem[];
  eventCreatedAt: string;
}

export interface WsInvalidatedGlobalEvent {
  type: 'invalidated';
  kind: CatalogInvalidationKind;
  eventCreatedAt: string;
}

export interface WsCapabilityChangedGlobalEvent {
  type: 'event.capability.changed';
  capabilityId: string;
  install: BuiltinCapabilityInstallProgress;
  eventCreatedAt: string;
}

export interface WsHostChangedGlobalEvent {
  type: 'event.host.changed';
  hosts: SshHostItem[];
  eventCreatedAt: string;
}

export type WsGlobalEventFrame =
  | WsSessionGlobalEvent
  | WsWorkspaceGlobalEvent
  | WsConfigGlobalEvent
  | WsInvalidatedGlobalEvent
  | WsCapabilityChangedGlobalEvent
  | WsHostChangedGlobalEvent;

export interface WsInteractionFrame {
  type: 'interaction';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  interaction: InteractionState;
}

export interface WsTaskListFrame {
  type: 'task.list';
  sessionId: string;
  agentId: string;
  tasks: TaskState[];
}

export interface WsTaskFrame {
  type: 'task';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  task: TaskState;
}

export interface WsTaskOutputFrame {
  type: 'task.output';
  sessionId: string;
  agentId: string;
  taskId: string;
  offset: number;
  text: string;
}

export interface WsAgentFrame {
  type: 'agent';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  status?: AgentLifecycleStatus;
  compacting?: boolean;
  model?: string;
  thinking?: string;
  permissionMode?: PermissionMode;
  planMode?: boolean;
  swarmMode?: boolean;
  towerMode?: boolean;
  contextTokens?: number;
  maxContextTokens?: number;
}

export interface WsContextFrame {
  type: 'context';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  contextTokens: number;
  maxContextTokens?: number;
}

export interface WsGoalFrame {
  type: 'goal';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  goal?: GoalState;
}

export interface WsTodoFrame {
  type: 'todo';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  items: TodoItemState[];
}

export interface WsTurnsFrame {
  type: 'turns';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  turns: ConversationTurnState[];
  hasMore: boolean;
}

export interface WsTurnsRemovedFrame {
  type: 'turns.removed';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  turnIds: string[];
}

export interface WsTurnsFailedFrame {
  type: 'turns.failed';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  code: number;
  msg: string;
}

export interface WsTurnMetadataSnapshot {
  turnId: string;
  ordinal: number;
  kind: TurnKind;
  status: TurnStatus;
  outcome?: TurnOutcome;
  endReason?: TurnEndReason;
  error?: TurnErrorInfo;
  retry?: TurnRetryInfo;
  turnNumber?: number;
  startedAt: string;
  endedAt?: string;
  durationMs?: number;
  usage?: TokenUsage;
  prompt?: string;
  promptId?: string;
  steps: TurnStepInfo[];
}

export interface WsTurnFrame {
  type: 'turn.started' | 'turn.ended';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  turn: WsTurnMetadataSnapshot;
}

export interface WsTurnUpdatedFrame {
  type: 'turn.updated';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  turnId: string;
  step?: TurnStepInfo;
  retry?: TurnRetryInfo;
  clearRetry?: boolean;
}

export interface WsItemFrame {
  type: 'item.started' | 'item.ended';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  turnId: string;
  item: TurnItemState;
}

export interface WsToolCallItemPatch {
  stepIndex?: number;
  debug?: ItemDebugInfo;
  status?: TurnStatus;
  outcome?: TurnOutcome;
  createdAt?: string;
  toolName?: string;
  stage?: ToolCallStage;
  inputText?: string;
  inputRawJson?: string;
  displayRawJson?: string;
  displayKind?: string;
  planReview?: PlanReviewDisplay;
  output?: string;
  media?: ToolCallMedia[];
  error?: string;
  note?: string;
  fieldsRawJson?: string;
  taskId?: string;
  interactionId?: string;
  agentRefs?: ToolCallAgentRef[];
  startedAt?: string;
  endedAt?: string;
}

export interface WsItemUpdatedFrame {
  type: 'item.updated';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  turnId: string;
  itemId: string;
  set: WsToolCallItemPatch;
}

export type WsItemDeltaField = 'text' | 'input_text' | 'output';

export interface WsItemDeltaFrame {
  type: 'item.delta';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  turnId: string;
  itemId: string;
  field: WsItemDeltaField;
  delta: string;
}

export interface WsItemRemovedFrame {
  type: 'item.removed';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  turnId: string;
  itemId: string;
}

export interface WsNoticeFrame {
  type: 'notice';
  sessionId: string;
  agentId: string;
  eventCreatedAt: string;
  notice: AgentNotice;
}

export type WsServerFrame =
  | WsResponseFrame
  | WsPingFrame
  | WsGlobalEventFrame
  | WsInteractionFrame
  | WsTaskListFrame
  | WsTaskFrame
  | WsTaskOutputFrame
  | WsAgentFrame
  | WsContextFrame
  | WsGoalFrame
  | WsTodoFrame
  | WsTurnsFrame
  | WsTurnsRemovedFrame
  | WsTurnsFailedFrame
  | WsTurnFrame
  | WsTurnUpdatedFrame
  | WsItemFrame
  | WsItemUpdatedFrame
  | WsItemDeltaFrame
  | WsItemRemovedFrame
  | WsNoticeFrame;

export interface WsEventListener {
  onFrame(frame: WsServerFrame, sourceHostId?: string): void;
  onConnectionReady?(generation: number, reconnected: boolean, sourceHostId?: string): void;
}
