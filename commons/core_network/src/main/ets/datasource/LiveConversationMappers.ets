import { readSmartUiDisplayKind } from '../models/SmartUiModels';
import { PermissionMode, TurnOutcome } from '../models/ProtocolEnvelope';
import {
  ActivatedSkillRef,
  AgentLifecycleStatus,
  AgentRuntimeState,
  AgentTurnsPage,
  AttachmentMediaKind,
  ConversationTurnState,
  GoalState,
  GoalStatus,
  ItemDebugInfo,
  ItemTimingInfo,
  MessageAttachment,
  NotificationAnswerSummary,
  NotificationOutputSummary,
  NotificationSource,
  PlanReviewDecisionState,
  PlanReviewDisplay,
  PlanReviewOption,
  PlanReviewState,
  PromptContentPart,
  PromptMediaSource,
  PromptQueueItem,
  PromptStatus,
  SessionPromptsSnapshot,
  TodoItemState,
  TodoItemStatus,
  TokenUsage,
  ToolCallAgentRef,
  ToolCallMedia,
  ToolCallStage,
  ToolMediaKind,
  toUserMessagePlacement,
  TurnEndReason,
  TurnErrorInfo,
  TurnItemState,
  TurnItemType,
  TurnKind,
  TurnRetryInfo,
  TurnStatus,
  TurnStepInfo,
  UserMessageOrigin,
  UserMessageOriginKind
} from '../models/ConversationModels';
import {
  ApprovalDecision,
  ApprovalRequestPayload,
  ApprovalResponseRecord,
  InteractionOutcome,
  InteractionRespondResult,
  InteractionState,
  QuestionAnswerMethod,
  QuestionAnswerValue,
  QuestionItem,
  QuestionOption,
  QuestionRequestPayload,
  QuestionResponseRecord,
  SubagentTaskPhase,
  TaskKind,
  TaskOutcome,
  TaskState,
  TaskStatus
} from '../models/InteractionAndTaskModels';
import {
  ActivateSkillResult,
  CatalogProviderItem,
  ConfigHookRule,
  ConfigProviderEntry,
  ConfigSecondaryModelSetting,
  ConfigThinkingSetting,
  ConfigWarningItem,
  GlobalConfigSnapshot,
  LocalizedMessageText,
  MarketplaceClassification,
  MarketplacePluginEntry,
  MarketplacePluginInstalledInfo,
  MarketplaceTier,
  McpAuthBeginResult,
  McpAuthStatus,
  McpAuthStatusItem,
  McpExecutorKind,
  McpInspectItem,
  McpInspectOrigin,
  McpRemoteServerConfig,
  McpServerConfig,
  McpServerEntry,
  McpServerLocator,
  McpServerTestResult,
  McpStdioServerConfig,
  ModelAliasItem,
  ModelSwitchConfirmConfig,
  ModelSwitchConfirmRule,
  ModelUpgradeNotice,
  PluginGithubRef,
  PluginGithubSource,
  PluginHealthState,
  PluginItem,
  PluginOriginKind,
  PluginSkillSummary,
  PluginSourceKind,
  ProviderConnectionStatus,
  ProviderItem,
  ProviderModelSpec,
  ProviderRefreshChangedItem,
  ProviderRefreshFailedItem,
  ProviderRefreshResult,
  ProviderRetiredDefault,
  ProviderWireType,
  SetDefaultModelResult,
  SkillItem,
  ToolItem,
  ToolSource
} from '../models/SettingsAndCatalogModels';
import {
  asJsonMap,
  getBoolean,
  getBooleanRecord,
  getList,
  getMap,
  getNumber,
  getOptionalBoolean,
  getOptionalNumber,
  getOptionalString,
  getRaw,
  getRawJsonString,
  getString,
  getStringArray,
  getStringRecord,
  hasKey,
  JsonList,
  parseJsonMap,
  stringifyJson,
  unwrapList,
  JsonMap,
  JsonRaw
} from '../transport/JsonCodec';
import {
  extractComposerDisplayText,
  InjectedChatPrompt,
  InjectedPromptOrigin,
  injectedTaskSeverity,
  injectedTaskTitle,
  unwrapInjectedChatPrompt
} from '../models/ChatQuoteModels';

export function toPermissionMode(raw: string): PermissionMode {
  if (raw === 'yolo' || raw === 'auto') {
    return raw;
  }
  return 'manual';
}

export function toTurnOutcome(raw: string): TurnOutcome | undefined {
  if (raw === 'completed' || raw === 'interrupted' || raw === 'failed') {
    return raw;
  }
  if (raw === 'aborted' || raw === 'cancelled') {
    return 'interrupted';
  }
  return undefined;
}

export function toTurnStatus(raw: string): TurnStatus {
  if (raw === 'ended' || raw === 'completed' || raw === 'failed' ||
    raw === 'interrupted' || raw === 'aborted' || raw === 'cancelled') {
    return 'ended';
  }
  return 'running';
}

export function toTurnKind(raw: string): TurnKind {
  return raw === 'system' ? 'system' : 'agent';
}

export function toTurnEndReason(raw: string): TurnEndReason | undefined {
  if (
    raw === 'user_cancelled' ||
    raw === 'aborted' ||
    raw === 'max_steps' ||
    raw === 'error' ||
    raw === 'filtered' ||
    raw === 'blocked'
  ) {
    return raw;
  }
  return undefined;
}

export function toAgentLifecycleStatus(raw: string): AgentLifecycleStatus {
  if (raw === 'running' || raw === 'ended') {
    return raw;
  }
  return 'idle';
}

export function toToolCallStage(raw: string): ToolCallStage | undefined {
  if (raw === 'input' || raw === 'awaiting_approval' || raw === 'executing') {
    return raw;
  }
  return undefined;
}

export function decodeTokenUsage(raw: JsonRaw): TokenUsage | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return undefined;
  }
  return {
    inputOther: getNumber(m, 'input_other', getNumber(m, 'inputOther', 0)),
    output: getNumber(m, 'output', 0),
    inputCacheRead: getNumber(m, 'input_cache_read', getNumber(m, 'inputCacheRead', 0)),
    inputCacheCreation: getNumber(m, 'input_cache_creation', getNumber(m, 'inputCacheCreation', 0))
  };
}

export function decodeItemDebugInfo(raw: JsonRaw): ItemDebugInfo | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return undefined;
  }
  const timingMap: JsonMap | undefined = getMap(m, 'timing');
  let timing: ItemTimingInfo | undefined = undefined;
  if (timingMap !== undefined) {
    timing = {
      firstTokenMs: getOptionalNumber(timingMap, 'first_token_ms'),
      streamMs: getOptionalNumber(timingMap, 'stream_ms'),
      requestBuildMs: getOptionalNumber(timingMap, 'request_build_ms'),
      serverFirstTokenMs: getOptionalNumber(timingMap, 'server_first_token_ms'),
      serverDecodeMs: getOptionalNumber(timingMap, 'server_decode_ms'),
      clientConsumeMs: getOptionalNumber(timingMap, 'client_consume_ms'),
      clientBlockedMs: getOptionalNumber(timingMap, 'client_blocked_ms')
    };
  }
  return {
    finishReason: getOptionalString(m, 'finish_reason'),
    usage: decodeTokenUsage(getMap(m, 'usage')),
    timing: timing
  };
}

export function decodeTurnErrorInfo(raw: JsonRaw): TurnErrorInfo | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return undefined;
  }
  return {
    code: getString(m, 'code'),
    message: getString(m, 'message'),
    name: getOptionalString(m, 'name'),
    statusCode: getOptionalNumber(m, 'status_code'),
    requestId: getOptionalString(m, 'request_id'),
    retryable: getOptionalBoolean(m, 'retryable')
  };
}

export function decodeTurnRetryInfo(raw: JsonRaw): TurnRetryInfo | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return undefined;
  }
  const errMap: JsonMap | undefined = getMap(m, 'error');
  return {
    attempt: getNumber(m, 'attempt', 0),
    nextAttempt: getNumber(m, 'next_attempt', 0),
    maxAttempts: getNumber(m, 'max_attempts', 0),
    delayMs: getNumber(m, 'delay_ms', 0),
    error: {
      name: getString(errMap, 'name'),
      message: getString(errMap, 'message'),
      statusCode: getOptionalNumber(errMap, 'status_code')
    }
  };
}

export function decodeTurnStepInfo(raw: JsonRaw): TurnStepInfo | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return undefined;
  }
  return {
    index: getNumber(m, 'index', 0),
    outcome: toTurnOutcome(getString(m, 'outcome', 'completed')) ?? 'completed',
    startedAt: getString(m, 'started_at'),
    endedAt: getOptionalString(m, 'ended_at'),
    finishReason: getOptionalString(m, 'finish_reason'),
    usage: decodeTokenUsage(getMap(m, 'usage'))
  };
}

export function decodePlanReviewDisplay(raw: JsonRaw): PlanReviewDisplay | undefined {
  const m: JsonMap | undefined = typeof raw === 'string' ? parseJsonMap(raw) : asJsonMap(raw);
  if (m === undefined || getString(m, 'kind') !== 'plan_review') {
    return undefined;
  }
  const rawOptions: JsonList = getList(m, 'options');
  const options: PlanReviewOption[] = [];
  for (let i: number = 0; i < rawOptions.length; i++) {
    const om: JsonMap | undefined = asJsonMap(rawOptions[i]);
    if (om !== undefined) {
      options.push({
        label: getString(om, 'label'),
        description: getString(om, 'description')
      });
    }
  }
  const reviewMap: JsonMap | undefined = getMap(m, 'review');
  const revStateRaw: string = getString(reviewMap, 'state', 'pending');
  const revState: PlanReviewState = (
    revStateRaw === 'approved' ||
    revStateRaw === 'rejected' ||
    revStateRaw === 'cancelled'
  ) ? revStateRaw : 'pending';
  const review: PlanReviewDecisionState = {
    state: revState,
    selectedOption: getOptionalString(reviewMap, 'selected_option'),
    feedback: getOptionalString(reviewMap, 'feedback')
  };
  return {
    kind: 'plan_review',
    plan: getString(m, 'plan'),
    path: getOptionalString(m, 'path'),
    options: options,
    review: review
  };
}

export function decodeToolCallAgentRefs(rawList: JsonList): ToolCallAgentRef[] {
  const refs: ToolCallAgentRef[] = [];
  for (let i: number = 0; i < rawList.length; i++) {
    const rm: JsonMap | undefined = asJsonMap(rawList[i]);
    if (rm !== undefined) {
      const agentId: string = getString(rm, 'agent_id') || getString(rm, 'agentId');
      if (agentId.length === 0) {
        continue;
      }
      const roleStr: string = getString(rm, 'role', 'child');
      refs.push({
        agentId: agentId,
        role: roleStr === 'member' ? 'member' : 'child',
        swarmIndex: getOptionalNumber(rm, 'swarm_index') ?? getOptionalNumber(rm, 'swarmIndex'),
        taskId: getOptionalString(rm, 'task_id') ?? getOptionalString(rm, 'taskId')
      });
    }
  }
  return refs;
}

export function extractSubagentRefsFromToolOutput(
  toolName: string,
  output: string,
  fallbackTaskId: string = ''
): ToolCallAgentRef[] {
  const normalized: string = toolName.trim().toLowerCase().replace(/[\s_-]/g, '');
  if (normalized !== 'agent' && normalized !== 'agentswarm') {
    return [];
  }
  if (output.length === 0) {
    return [];
  }
  const agentMatch: RegExpExecArray | null = /(?:^|\n)agent_id:\s*([^\s\r\n]+)/i.exec(output);
  if (agentMatch === null) {
    return [];
  }
  const agentId: string = agentMatch[1].trim();
  if (agentId.length === 0 || agentId === 'main') {
    return [];
  }
  const taskMatch: RegExpExecArray | null = /(?:^|\n)task_id:\s*([^\s\r\n]+)/i.exec(output);
  const taskId: string = taskMatch !== null ? taskMatch[1].trim() : fallbackTaskId;
  return [{
    agentId: agentId,
    role: normalized === 'agentswarm' ? 'member' : 'child',
    taskId: taskId.length > 0 ? taskId : undefined
  }];
}

export function decodeToolCallMediaList(rawList: JsonList): ToolCallMedia[] {
  const media: ToolCallMedia[] = [];
  for (let i: number = 0; i < rawList.length; i++) {
    const mm: JsonMap | undefined = asJsonMap(rawList[i]);
    if (mm !== undefined) {
      const kindStr: string = getString(mm, 'kind', 'image');
      const kind: ToolMediaKind = (kindStr === 'video' || kindStr === 'audio') ? kindStr : 'image';
      media.push({
        kind: kind,
        fileId: getOptionalString(mm, 'file_id'),
        url: getOptionalString(mm, 'url'),
        mediaType: getOptionalString(mm, 'media_type')
      });
    }
  }
  return media;
}

function toTurnItemType(raw: string): TurnItemType {
  if (
    raw === 'user_message' ||
    raw === 'assistant_message' ||
    raw === 'reasoning' ||
    raw === 'tool_call' ||
    raw === 'notification' ||
    raw === 'system'
  ) {
    return raw;
  }
  return raw.length === 0 ? 'assistant_message' : 'system';
}

function toUserMessageOriginKind(raw: string): UserMessageOriginKind {
  if (
    raw === 'skill' ||
    raw === 'plugin_command' ||
    raw === 'cron' ||
    raw === 'hook' ||
    raw === 'goal' ||
    raw === 'retry' ||
    raw === 'injection' ||
    raw === 'system'
  ) {
    return raw;
  }
  return 'user';
}

function decodeUserMessageOrigin(originMap: JsonMap | undefined): UserMessageOrigin | undefined {
  if (originMap !== undefined) {
    const origin: UserMessageOrigin = {
      kind: toUserMessageOriginKind(getString(originMap, 'kind')),
      name: getOptionalString(originMap, 'name'),
      path: getOptionalString(originMap, 'path'),
      args: getOptionalString(originMap, 'args'),
      pluginId: getOptionalString(originMap, 'plugin_id'),
      command: getOptionalString(originMap, 'command'),
      jobId: getOptionalString(originMap, 'job_id'),
      schedule: getOptionalString(originMap, 'schedule'),
      recurring: getOptionalBoolean(originMap, 'recurring'),
      coalescedCount: getOptionalNumber(originMap, 'coalesced_count'),
      stale: getOptionalBoolean(originMap, 'stale'),
      hookEvent: getOptionalString(originMap, 'hook_event')
    };
    return origin;
  }
  return undefined;
}

export function decodeInjectedPrompt(text: string, originMap: JsonMap | undefined): InjectedChatPrompt | undefined {
  const payload: JsonMap | undefined = getMap(originMap, 'payload');
  const rawKind: string = getString(originMap, 'kind');
  const kind: string = rawKind === 'other' && getString(payload, 'kind') === 'skill_activation' ? 'skill' : rawKind;
  const origin: InjectedPromptOrigin = {
    kind: kind,
    schedule: getOptionalString(payload, 'cron') ?? getOptionalString(originMap, 'schedule'),
    skillName: getOptionalString(payload, 'skill_name') ?? getOptionalString(originMap, 'name'),
    args: getOptionalString(payload, 'args') ?? getOptionalString(originMap, 'args'),
    notificationType: getOptionalString(payload, 'type') ?? getOptionalString(originMap, 'notification_type')
  };
  return unwrapInjectedChatPrompt(text, origin);
}

function normalizeUserPrompt(item: TurnItemState, originMap: JsonMap | undefined): void {
  const normalized: InjectedChatPrompt | undefined = decodeInjectedPrompt(item.text || item.displayText, originMap);
  if (normalized === undefined) {
    return;
  }
  item.text = normalized.text;
  item.displayText = normalized.text;
  switch (normalized.kind) {
    case 'task': {
      const type: string = normalized.notificationType ?? '';
      item.type = 'notification';
      item.origin = undefined;
      item.notificationType = type;
      item.notificationTitle = injectedTaskTitle(type);
      item.notificationBody = normalized.text;
      item.notificationSeverity = injectedTaskSeverity(type);
      break;
    }
    case 'cron':
      if (item.origin?.kind === 'cron') {
        item.origin.schedule = normalized.schedule || item.origin.schedule;
      } else {
        item.origin = { kind: 'cron', schedule: normalized.schedule || undefined };
      }
      break;
    case 'skill': {
      const name: string | undefined = normalized.skillName || undefined;
      const args: string | undefined = normalized.args || undefined;
      if (item.origin?.kind === 'skill') {
        item.origin.name = name ?? item.origin.name;
        item.origin.args = args ?? item.origin.args;
      } else {
        item.origin = { kind: 'skill', name: name, args: args };
      }
      if (item.skills.length === 0 && name !== undefined) {
        const skill: ActivatedSkillRef = { name: name, args: args };
        item.skills = [skill];
      }
      break;
    }
    case 'injection':
      item.origin = { kind: 'injection' };
      break;
    default:
      break;
  }
}

function isEmptyInjectedPrompt(item: TurnItemState): boolean {
  const kind: UserMessageOriginKind | undefined = item.origin?.kind;
  return item.type === 'user_message' && item.attachments.length === 0 &&
    (kind === 'injection' || ((kind === 'cron' || kind === 'skill') &&
      item.text.trim().length === 0 && item.displayText.trim().length === 0 && item.skills.length === 0));
}

function applyComposerMetadata(item: TurnItemState, raw: JsonMap | undefined): void {
  const metadata: string = getRawJsonString(raw, 'metadata') ?? '';
  if (item.metadataRawJson.length === 0) {
    item.metadataRawJson = metadata;
  }
  if (item.displayText.length === 0) {
    const clientMetadata: string = getRawJsonString(getMap(raw, 'origin'), 'client_metadata') ?? '';
    item.displayText = extractComposerDisplayText(metadata) || extractComposerDisplayText(clientMetadata) ||
      extractComposerDisplayText(getRawJsonString(raw, 'client_metadata') ?? '');
  }
}

export function decodeTurnItemState(raw: JsonRaw): TurnItemState {
  const m: JsonMap | undefined = asJsonMap(raw);
  const item: TurnItemState = new TurnItemState();
  item.itemId = getString(m, 'item_id') || getString(m, 'id');
  const rawType: string = getOptionalString(m, 'type') ?? '';
  item.type = toTurnItemType(rawType);
  if (rawType.length > 0 && item.type !== rawType) {
    item.rawType = rawType;
    item.rawItemJson = stringifyJson(raw);
  }
  item.stepIndex = getOptionalNumber(m, 'step_index');
  item.status = toTurnStatus(getString(m, 'status', 'ended'));
  item.outcome = toTurnOutcome(getString(m, 'outcome'));
  item.createdAt = getString(m, 'created_at');
  item.debug = decodeItemDebugInfo(getMap(m, 'debug'));
  const text: string | undefined = getOptionalString(m, 'text');
  item.text = text ?? '';
  item.textPresent = text !== undefined;
  item.promptIds = getStringArray(m, 'prompt_ids');
  const placementRaw: string | undefined = getOptionalString(m, 'placement');
  if (placementRaw !== undefined) {
    item.placement = toUserMessagePlacement(placementRaw);
  }
  const originMap: JsonMap | undefined = getMap(m, 'origin');
  item.origin = decodeUserMessageOrigin(originMap);
  const rawAtts: JsonList = getList(m, 'attachments');
  const atts: MessageAttachment[] = [];
  for (let i: number = 0; i < rawAtts.length; i++) {
    const am: JsonMap | undefined = asJsonMap(rawAtts[i]);
    if (am !== undefined) {
      const kStr: string = getString(am, 'kind', 'file');
      const k: AttachmentMediaKind = (kStr === 'image' || kStr === 'video' || kStr === 'audio') ? kStr : 'file';
      atts.push({
        kind: k,
        fileId: getOptionalString(am, 'file_id'),
        url: getOptionalString(am, 'url'),
        name: getOptionalString(am, 'name'),
        mediaType: getOptionalString(am, 'media_type'),
        size: getOptionalNumber(am, 'size'),
        ordinal: getNumber(am, 'ordinal', i)
      });
    }
  }
  item.attachments = atts;
  const rawSkills: JsonList = getList(m, 'skills');
  const skills: ActivatedSkillRef[] = [];
  for (let i: number = 0; i < rawSkills.length; i++) {
    const sm: JsonMap | undefined = asJsonMap(rawSkills[i]);
    if (sm !== undefined) {
      skills.push({
        name: getString(sm, 'name'),
        path: getOptionalString(sm, 'path'),
        args: getOptionalString(sm, 'args')
      });
    }
  }
  item.skills = skills;
  applyComposerMetadata(item, m);
  item.startedAt = getString(m, 'started_at');
  item.endedAt = getString(m, 'ended_at');
  item.durationMs = getOptionalNumber(m, 'duration_ms');
  item.toolName = getString(m, 'name') || getString(m, 'tool_name');
  item.stage = toToolCallStage(getString(m, 'stage'));
  const inputText: string | undefined = getOptionalString(m, 'input_text');
  item.inputText = inputText ?? '';
  item.inputTextPresent = inputText !== undefined;
  item.inputRawJson = getRawJsonString(m, 'input') ?? '';
  item.displayRawJson = getRawJsonString(m, 'display') ?? '';
  const displayRaw: JsonRaw = getRaw(m, 'display');
  item.displayKind = readSmartUiDisplayKind(item.displayRawJson);
  item.planReview = decodePlanReviewDisplay(displayRaw);
  const output: string | undefined = getOptionalString(m, 'output');
  item.output = output ?? '';
  item.outputPresent = output !== undefined;
  item.media = decodeToolCallMediaList(getList(m, 'media'));
  item.error = getString(m, 'error');
  item.note = getString(m, 'note');
  item.fieldsRawJson = getRawJsonString(m, 'fields') ?? '';
  item.taskId = getString(m, 'task_id');
  item.interactionId = getString(m, 'interaction_id');
  item.agentRefs = decodeToolCallAgentRefs(getList(m, 'agent_refs'));
  item.notificationId = getString(m, 'notification_id');
  item.notificationTitle = getString(m, 'title');
  item.notificationBody = getString(m, 'body');
  const sevStr: string = getString(m, 'severity');
  if (sevStr === 'info' || sevStr === 'warning' || sevStr === 'error') {
    item.notificationSeverity = sevStr;
  }
  item.notificationType = getString(m, 'notification_type');
  const srcMap: JsonMap | undefined = getMap(m, 'source');
  if (srcMap !== undefined) {
    const src: NotificationSource = {
      kind: getString(srcMap, 'kind'),
      id: getString(srcMap, 'id')
    };
    item.notificationSource = src;
  }
  item.notificationAgentId = getString(m, 'agent_id');
  const outMap: JsonMap | undefined = getMap(m, 'output_summary');
  if (outMap !== undefined) {
    const summary: NotificationOutputSummary = {
      file: getOptionalString(outMap, 'file'),
      preview: getOptionalString(outMap, 'preview'),
      bytes: getOptionalNumber(outMap, 'bytes'),
      truncated: getOptionalBoolean(outMap, 'truncated')
    };
    item.notificationOutput = summary;
  }
  const ansMap: JsonMap | undefined = getMap(m, 'answer_summary');
  if (ansMap !== undefined) {
    const ansSummary: NotificationAnswerSummary = {
      answersRawJson: getRawJsonString(ansMap, 'answers') ?? '{}',
      note: getOptionalString(ansMap, 'note')
    };
    item.notificationAnswer = ansSummary;
  }
  const sysKindRaw: string = getString(m, 'kind');
  if (item.type === 'system' && item.rawType.length === 0) {
    item.systemKind = sysKindRaw === 'fork_boundary' ? 'fork_boundary' : 'compaction';
    const trigRaw: string = getString(m, 'trigger');
    if (trigRaw === 'manual' || trigRaw === 'auto') {
      item.compactionTrigger = trigRaw;
    }
    item.compactionInstruction = getString(m, 'instruction');
    item.tokensBefore = getOptionalNumber(m, 'tokens_before');
    item.tokensAfter = getOptionalNumber(m, 'tokens_after');
    item.compactedCount = getOptionalNumber(m, 'compacted_count');
    item.compactionSummary = getString(m, 'summary');
    if (item.systemKind === 'fork_boundary') {
      const forkSource: string = getOptionalString(m, 'source') || getString(m, 'fork_source');
      if (forkSource === 'btw' || forkSource === 'fork') {
        item.forkSource = forkSource;
      }
      item.forkedFromAgentId = getOptionalString(getMap(m, 'forked_from'), 'agent_id') ||
        getOptionalString(m, 'forked_from_agent_id') || '';
    }
  }
  if (item.type === 'user_message') {
    normalizeUserPrompt(item, originMap);
  }
  return item;
}

export function decodeConversationTurnState(raw: JsonRaw): ConversationTurnState {
  const m: JsonMap | undefined = asJsonMap(raw);
  const turn: ConversationTurnState = new ConversationTurnState();
  turn.turnId = getString(m, 'turn_id') || getString(m, 'id');
  turn.ordinal = getNumber(m, 'ordinal', 0);
  turn.kind = toTurnKind(getString(m, 'kind'));
  turn.status = toTurnStatus(getString(m, 'status', 'ended'));
  turn.outcome = toTurnOutcome(getString(m, 'outcome'));
  turn.endReason = toTurnEndReason(getString(m, 'end_reason'));
  turn.error = decodeTurnErrorInfo(getMap(m, 'error'));
  turn.retry = decodeTurnRetryInfo(getMap(m, 'retry'));
  turn.turnNumber = getOptionalNumber(m, 'turn_number');
  turn.startedAt = getString(m, 'started_at');
  turn.endedAt = getString(m, 'ended_at');
  turn.durationMs = getOptionalNumber(m, 'duration_ms');
  turn.usage = decodeTokenUsage(getMap(m, 'usage'));
  const rawSteps: JsonList = getList(m, 'steps');
  const steps: TurnStepInfo[] = [];
  for (let i: number = 0; i < rawSteps.length; i++) {
    const step: TurnStepInfo | undefined = decodeTurnStepInfo(rawSteps[i]);
    if (step !== undefined) {
      steps.push(step);
    }
  }
  turn.steps = steps;
  const rawItems: JsonList = getList(m, 'items');
  const items: TurnItemState[] = [];
  for (let i: number = 0; i < rawItems.length; i++) {
    const item: TurnItemState = decodeTurnItemState(rawItems[i]);
    if (!isEmptyInjectedPrompt(item)) {
      items.push(item);
    }
  }
  turn.items = items;
  return turn;
}

export function decodeAgentTurnsPage(raw: JsonRaw): AgentTurnsPage {
  const m: JsonMap | undefined = asJsonMap(raw);
  const rawTurns: JsonList = getList(m, 'turns');
  const turns: ConversationTurnState[] = [];
  for (let i: number = 0; i < rawTurns.length; i++) {
    turns.push(decodeConversationTurnState(rawTurns[i]));
  }
  return {
    turns: turns,
    hasMore: getBoolean(m, 'has_more', false)
  };
}

function decodeLegacyTranscriptFrame(raw: JsonRaw, stepIndex: number): TurnItemState | undefined {
  const frame: JsonMap | undefined = asJsonMap(raw);
  const kind: string = getString(frame, 'kind');
  if (kind !== 'text' && kind !== 'thinking' && kind !== 'tool') {
    return undefined;
  }
  const itemId: string = getString(frame, 'frame_id') || getString(frame, 'frameId') ||
    getString(frame, 'tool_call_id') || getString(frame, 'toolCallId');
  if (itemId.length === 0) {
    return undefined;
  }
  const item: TurnItemState = new TurnItemState();
  item.itemId = itemId;
  item.stepIndex = stepIndex;
  item.status = 'ended';
  item.text = getString(frame, 'text');
  item.textPresent = hasKey(frame, 'text');
  item.inputTextPresent = hasKey(frame, 'input_text') || hasKey(frame, 'inputText');
  item.outputPresent = hasKey(frame, 'output');
  if (kind === 'text') {
    item.type = getString(frame, 'role') === 'user' ? 'user_message' : 'assistant_message';
    applyComposerMetadata(item, frame);
    const snakePrompts: string[] = getStringArray(frame, 'prompt_ids');
    item.promptIds = snakePrompts.length > 0 ? snakePrompts : getStringArray(frame, 'promptIds');
  } else if (kind === 'thinking') {
    item.type = 'reasoning';
  } else {
    const state: string = getString(frame, 'state');
    item.type = 'tool_call';
    item.status = state === 'running' ? 'running' : 'ended';
    item.outcome = state === 'error' ? 'failed' : toTurnOutcome(state === 'done' ? 'completed' : '');
    item.toolName = getString(frame, 'name') || getString(frame, 'tool_name') || getString(frame, 'toolName');
    item.inputText = getString(frame, 'input_text') || getString(frame, 'inputText');
    item.inputRawJson = getRawJsonString(frame, 'input') ?? '';
    item.displayRawJson = getRawJsonString(frame, 'display') ?? '';
    item.displayKind = readSmartUiDisplayKind(item.displayRawJson);
    item.planReview = decodePlanReviewDisplay(getRaw(frame, 'display'));
    const rawOutput: JsonRaw = getRaw(frame, 'output');
    item.output = typeof rawOutput === 'string' ? rawOutput : (getRawJsonString(frame, 'output') ?? '');
    item.media = decodeToolCallMediaList(getList(frame, 'media'));
    item.error = getString(frame, 'error');
    item.taskId = getString(frame, 'task_id') || getString(frame, 'taskId');
    item.interactionId = getString(frame, 'approval_id') || getString(frame, 'approvalId') ||
      getString(frame, 'interaction_id') || getString(frame, 'interactionId');
    const rawAgentRefs: JsonList = getList(frame, 'agent_refs');
    const decodedRefs: ToolCallAgentRef[] = decodeToolCallAgentRefs(
      rawAgentRefs.length > 0 ? rawAgentRefs : getList(frame, 'agentRefs')
    );
    item.agentRefs = decodedRefs.length > 0
      ? decodedRefs
      : extractSubagentRefsFromToolOutput(item.toolName, item.output, item.taskId);
  }
  return item;
}

export function applyLegacySessionStatus(raw: JsonRaw, state: AgentRuntimeState): void {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return;
  }
  const busy: boolean | undefined = getOptionalBoolean(m, 'busy');
  const phaseMap: JsonMap | undefined = getMap(m, 'phase');
  const phaseKind: string = getString(phaseMap, 'kind');
  if (busy !== undefined) {
    state.status = busy ? 'running' : 'idle';
  } else if (phaseKind.length > 0) {
    const phaseBusy: boolean = phaseKind === 'running' || phaseKind === 'tool_call' ||
      phaseKind === 'retrying' || phaseKind === 'awaiting_approval' || phaseKind === 'compacting';
    state.status = phaseBusy ? 'running' : 'idle';
    state.compacting = phaseKind === 'compacting';
  }
  const compacting: boolean | undefined = getOptionalBoolean(m, 'compacting');
  if (compacting !== undefined) {
    state.compacting = compacting;
  }
  const model: string | undefined = getOptionalString(m, 'model');
  if (model !== undefined && model.length > 0) {
    state.model = model;
  }
  const thinking: string | undefined = getOptionalString(m, 'thinking_level') ??
    getOptionalString(m, 'thinkingEffort') ??
    getOptionalString(m, 'thinking_effort') ??
    getOptionalString(m, 'thinking');
  if (thinking !== undefined && thinking.length > 0) {
    state.thinking = thinking;
  }
  const perm: string | undefined = getOptionalString(m, 'permission') ?? getOptionalString(m, 'permission_mode');
  if (perm !== undefined && perm.length > 0) {
    state.permissionMode = toPermissionMode(perm);
  }
  const planMode: boolean | undefined = getOptionalBoolean(m, 'plan_mode') ?? getOptionalBoolean(m, 'planMode');
  if (planMode !== undefined) {
    state.planMode = planMode;
  }
  const swarmMode: boolean | undefined = getOptionalBoolean(m, 'swarm_mode') ?? getOptionalBoolean(m, 'swarmMode');
  if (swarmMode !== undefined) {
    state.swarmMode = swarmMode;
  }
  const towerMode: boolean | undefined = getOptionalBoolean(m, 'tower_mode') ?? getOptionalBoolean(m, 'towerMode');
  if (towerMode !== undefined) {
    state.towerMode = towerMode;
  }
  const contextTokens: number | undefined = getOptionalNumber(m, 'context_tokens') ??
    getOptionalNumber(m, 'contextTokens');
  if (contextTokens !== undefined) {
    state.contextTokens = contextTokens;
  }
  const maxContextTokens: number | undefined = getOptionalNumber(m, 'max_context_tokens') ??
    getOptionalNumber(m, 'maxContextTokens');
  if (maxContextTokens !== undefined) {
    state.maxContextTokens = maxContextTokens;
  }
}

export function applyLegacyTranscriptRuntime(raw: JsonRaw, state: AgentRuntimeState): void {
  const data: JsonMap | undefined = asJsonMap(raw);
  if (data === undefined) {
    return;
  }
  const metaMap: JsonMap | undefined = getMap(data, 'meta');
  const agentMap: JsonMap | undefined = getMap(metaMap, 'agent');
  if (agentMap !== undefined) {
    applyLegacySessionStatus(agentMap, state);
  }
  const activity: string = getString(metaMap, 'activity');
  if (activity === 'turn' || activity === 'running') {
    state.status = 'running';
  }
  const rawTodos: JsonList = getList(data, 'todos');
  if (rawTodos.length > 0) {
    state.todos = decodeTodoItems(rawTodos);
  }
}

function decodeLegacyAttachmentRecord(raw: JsonRaw, ordinalFallback: number): MessageAttachment | undefined {
  const am: JsonMap | undefined = asJsonMap(raw);
  if (am === undefined) {
    return undefined;
  }
  const srcMap: JsonMap | undefined = getMap(am, 'source');
  const mediaType: string | undefined = getOptionalString(am, 'media_type') ?? getOptionalString(am, 'mediaType') ??
    getOptionalString(srcMap, 'media_type') ?? getOptionalString(srcMap, 'mediaType');
  const rawKind: string = getString(am, 'kind');
  const mimeLower: string = (mediaType ?? '').toLowerCase();
  let kind: AttachmentMediaKind = 'file';
  if (rawKind === 'image' || rawKind === 'video' || rawKind === 'audio') {
    kind = rawKind;
  } else if (mimeLower.startsWith('image/')) {
    kind = 'image';
  } else if (mimeLower.startsWith('video/')) {
    kind = 'video';
  } else if (mimeLower.startsWith('audio/')) {
    kind = 'audio';
  }
  const fileId: string | undefined = getOptionalString(am, 'file_id') ?? getOptionalString(am, 'fileId') ??
    getOptionalString(srcMap, 'file_id') ?? getOptionalString(srcMap, 'fileId');
  const url: string | undefined = getOptionalString(am, 'url') ?? getOptionalString(srcMap, 'url') ??
    getOptionalString(srcMap, 'path');
  return {
    kind: kind,
    fileId: fileId,
    url: url,
    name: getOptionalString(am, 'name'),
    mediaType: mediaType,
    size: getOptionalNumber(am, 'size'),
    ordinal: getNumber(am, 'ordinal', ordinalFallback)
  };
}

export function decodeLegacyTranscriptPage(raw: JsonRaw): AgentTurnsPage {
  const data: JsonMap | undefined = asJsonMap(raw);
  const rawAttachments: JsonList = getList(data, 'attachments');
  const attachmentsById: Map<string, MessageAttachment> = new Map<string, MessageAttachment>();
  for (let a: number = 0; a < rawAttachments.length; a++) {
    const am: JsonMap | undefined = asJsonMap(rawAttachments[a]);
    const attId: string = getString(am, 'attachment_id') || getString(am, 'attachmentId') || getString(am, 'id');
    const decoded: MessageAttachment | undefined = decodeLegacyAttachmentRecord(rawAttachments[a], a);
    if (attId.length > 0 && decoded !== undefined) {
      attachmentsById.set(attId, decoded);
    }
  }
  const entries: JsonList = getList(data, 'items');
  const turns: ConversationTurnState[] = [];
  for (let i: number = 0; i < entries.length; i++) {
    const entry: JsonMap | undefined = asJsonMap(entries[i]);
  const rawTurnNum: number | undefined = getOptionalNumber(entry, 'turnId') ?? getOptionalNumber(entry, 'turn_id') ??
    (/^t\d+$/.test(getString(entry, 'turn_id') || getString(entry, 'turnId'))
      ? Number((getString(entry, 'turn_id') || getString(entry, 'turnId')).slice(1)) : undefined);
    const turnId: string = getString(entry, 'turn_id') || getString(entry, 'turnId') ||
      (rawTurnNum !== undefined ? `t${rawTurnNum}` : '');
    if (getString(entry, 'kind') !== 'turn' || turnId.length === 0) {
      continue;
    }
    const state: string = getString(entry, 'state');
    const turn: ConversationTurnState = new ConversationTurnState();
    turn.turnId = turnId;
    turn.kind = 'agent';
    turn.ordinal = getNumber(entry, 'ordinal');
    turn.turnNumber = rawTurnNum;
    turn.status = state === 'running' || state === 'queued' ? 'running' : 'ended';
    turn.outcome = state === 'cancelled' ? 'interrupted' : toTurnOutcome(state);
    turn.startedAt = getString(entry, 'started_at') || getString(entry, 'startedAt');
    turn.endedAt = getString(entry, 'ended_at') || getString(entry, 'endedAt');
    turn.durationMs = getOptionalNumber(entry, 'duration_ms') ?? getOptionalNumber(entry, 'durationMs');
    const steps: JsonList = getList(entry, 'steps');
    let firstUserMessage: TurnItemState | undefined = undefined;
    let firstUserOrigin: JsonMap | undefined = undefined;
    for (let j: number = 0; j < steps.length; j++) {
      const frames: JsonList = getList(asJsonMap(steps[j]), 'frames');
      for (let k: number = 0; k < frames.length; k++) {
        const item: TurnItemState | undefined = decodeLegacyTranscriptFrame(frames[k], j);
        if (item !== undefined) {
          turn.items.push(item);
          if (item.type === 'user_message') {
            const origin: JsonMap | undefined = getMap(asJsonMap(frames[k]), 'origin');
            if (firstUserMessage === undefined) {
              firstUserMessage = item;
              firstUserOrigin = origin;
            } else {
              item.origin = decodeUserMessageOrigin(origin);
              normalizeUserPrompt(item, origin);
            }
          }
        }
      }
    }
    const attIdsSnake: string[] = getStringArray(entry, 'attachment_ids');
    const attIds: string[] = attIdsSnake.length > 0 ? attIdsSnake : getStringArray(entry, 'attachmentIds');
    const turnAttachments: MessageAttachment[] = [];
    for (let aIdx: number = 0; aIdx < attIds.length; aIdx++) {
      const matched: MessageAttachment | undefined = attachmentsById.get(attIds[aIdx]);
      if (matched !== undefined) {
        turnAttachments.push({
          kind: matched.kind,
          fileId: matched.fileId,
          url: matched.url,
          name: matched.name,
          mediaType: matched.mediaType,
          size: matched.size,
          ordinal: aIdx
        });
      }
    }
    const inlineAtts: JsonList = getList(entry, 'attachments');
    for (let inIdx: number = 0; inIdx < inlineAtts.length; inIdx++) {
      const decodedInline: MessageAttachment | undefined = decodeLegacyAttachmentRecord(
        inlineAtts[inIdx],
        turnAttachments.length
      );
      if (decodedInline !== undefined) {
        turnAttachments.push(decodedInline);
      }
    }
    const prompt: JsonMap | undefined = getMap(entry, 'prompt');
    const origin: JsonMap | undefined = getMap(prompt, 'origin') ?? getMap(entry, 'origin');
    if (firstUserMessage === undefined) {
      const item: TurnItemState = new TurnItemState();
      item.itemId = `${turnId}:prompt`;
      item.type = 'user_message';
      item.text = getString(entry, 'prompt') || getString(prompt, 'text');
      item.status = 'ended';
      item.attachments = turnAttachments;
      applyComposerMetadata(item, prompt);
      applyComposerMetadata(item, entry);
      item.origin = decodeUserMessageOrigin(origin);
      normalizeUserPrompt(item, origin);
      if (item.notificationTitle.length > 0 || item.text.length > 0 || item.displayText.length > 0 ||
        turnAttachments.length > 0) {
        const triggerPromptId: string = getString(entry, 'triggerPromptId') || getString(entry, 'trigger_prompt_id');
        if (triggerPromptId.length > 0) {
          item.promptIds = [triggerPromptId];
        }
        turn.items.unshift(item);
      }
    } else {
      applyComposerMetadata(firstUserMessage, prompt);
      applyComposerMetadata(firstUserMessage, entry);
      if (firstUserMessage.attachments.length === 0 && turnAttachments.length > 0) {
        firstUserMessage.attachments = turnAttachments;
      }
      const itemOrigin: JsonMap | undefined = firstUserOrigin ?? origin;
      firstUserMessage.origin = decodeUserMessageOrigin(itemOrigin);
      normalizeUserPrompt(firstUserMessage, itemOrigin);
    }
    turn.items = turn.items.filter((item: TurnItemState): boolean => !isEmptyInjectedPrompt(item));
    turns.push(turn);
  }
  return { turns: turns, hasMore: getBoolean(data, 'has_more') || getBoolean(data, 'hasMore') };
}

export function decodeGoalState(raw: JsonRaw): GoalState | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  if (m === undefined) {
    return undefined;
  }
  const objective: string = getString(m, 'objective');
  if (objective.length === 0 && getString(m, 'status').length === 0) {
    return undefined;
  }
  const goal: GoalState = new GoalState();
  goal.objective = objective;
  const stRaw: string = getString(m, 'status', 'active');
  const st: GoalStatus = (stRaw === 'paused' || stRaw === 'blocked' || stRaw === 'complete') ? stRaw : 'active';
  goal.status = st;
  goal.completionCriterion = getString(m, 'completion_criterion');
  goal.turnsUsed = getNumber(m, 'turns_used', 0);
  goal.tokensUsed = getNumber(m, 'tokens_used', 0);
  goal.wallClockMs = getNumber(m, 'wall_clock_ms', 0);
  return goal;
}

export function decodeTodoItems(rawList: JsonList): TodoItemState[] {
  const items: TodoItemState[] = [];
  for (let i: number = 0; i < rawList.length; i++) {
    const tm: JsonMap | undefined = asJsonMap(rawList[i]);
    if (tm !== undefined) {
      const item: TodoItemState = new TodoItemState();
      item.title = getString(tm, 'title') || getString(tm, 'content') || getString(tm, 'text');
      const stRaw: string = getString(tm, 'status', 'pending');
      const st: TodoItemStatus = (stRaw === 'in_progress' || stRaw === 'done') ? stRaw : 'pending';
      item.status = st;
      items.push(item);
    }
  }
  return items;
}

export function mergeAgentProfile(raw: JsonRaw, current: AgentRuntimeState, configOverride?: JsonMap): AgentRuntimeState {
  const m: JsonMap | undefined = asJsonMap(raw);
  const state: AgentRuntimeState = new AgentRuntimeState();
  const config: JsonMap | undefined = configOverride ?? getMap(m, 'agent_config') ?? m;
  const context: JsonMap | undefined = getMap(m, 'context') ?? m;
  state.sessionId = current.sessionId;
  state.agentId = current.agentId;
  state.status = toAgentLifecycleStatus(getOptionalString(m, 'status') ?? current.status);
  state.compacting = getBoolean(m, 'compacting', current.compacting);
  state.model = getOptionalString(config, 'model') ?? current.model;
  state.thinking = getOptionalString(config, 'thinking') ?? current.thinking;
  state.permissionMode = toPermissionMode(getOptionalString(config, 'permission_mode') ?? current.permissionMode);
  state.planMode = getBoolean(config, 'plan_mode', current.planMode);
  state.swarmMode = getBoolean(config, 'swarm_mode', current.swarmMode);
  state.towerMode = getBoolean(config, 'tower_mode', current.towerMode);
  state.contextTokens = getNumber(context, 'context_tokens', current.contextTokens);
  state.maxContextTokens = getNumber(context, 'max_context_tokens', current.maxContextTokens);
  state.goal = getRaw(m, 'goal') === null ? undefined : decodeGoalState(getMap(m, 'goal')) ?? current.goal;
  state.todos = Array.isArray(getRaw(m, 'todos')) ? decodeTodoItems(getList(m, 'todos')) : current.todos;
  return state;
}

function decodePromptMediaSource(raw: JsonRaw): PromptMediaSource {
  const m: JsonMap | undefined = asJsonMap(raw);
  const kind: string = getString(m, 'kind', 'url');
  if (kind === 'base64') {
    return {
      kind: 'base64',
      mediaType: getString(m, 'media_type', 'application/octet-stream'),
      data: getString(m, 'data')
    };
  }
  if (kind === 'file' || kind === 'session_media') {
    return {
      kind: kind,
      fileId: getString(m, 'file_id')
    };
  }
  if (kind === 'path') {
    return {
      kind: 'path',
      path: getString(m, 'path')
    };
  }
  return {
    kind: 'url',
    url: getString(m, 'url'),
    id: getOptionalString(m, 'id')
  };
}

function decodePromptContentParts(rawList: JsonList): PromptContentPart[] {
  const parts: PromptContentPart[] = [];
  for (let i: number = 0; i < rawList.length; i++) {
    const pm: JsonMap | undefined = asJsonMap(rawList[i]);
    if (pm === undefined) {
      continue;
    }
    const t: string = getString(pm, 'type', 'text');
    if (t === 'image') {
      parts.push({
        type: 'image',
        source: decodePromptMediaSource(getMap(pm, 'source')),
        name: getOptionalString(pm, 'name')
      });
    } else if (t === 'video') {
      parts.push({
        type: 'video',
        source: decodePromptMediaSource(getMap(pm, 'source')),
        name: getOptionalString(pm, 'name')
      });
    } else if (t === 'file') {
      parts.push({
        type: 'file',
        fileId: getString(pm, 'file_id'),
        name: getString(pm, 'name'),
        mediaType: getString(pm, 'media_type', 'application/octet-stream'),
        size: getNumber(pm, 'size', 0),
        path: getOptionalString(pm, 'path')
      });
    } else if (t === 'text') {
      parts.push({
        type: 'text',
        text: getString(pm, 'text')
      });
    }
  }
  return parts;
}

export function decodePromptQueueItem(raw: JsonRaw): PromptQueueItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  const stRaw: string = getString(m, 'status');
  const st: PromptStatus = (stRaw === 'queued' || stRaw === 'running' || stRaw === 'blocked') ? stRaw : 'failed';
  return {
    promptId: getString(m, 'prompt_id') || getString(m, 'id'),
    userMessageId: getString(m, 'user_message_id'),
    status: st,
    content: decodePromptContentParts(getList(m, 'content')),
    createdAt: getString(m, 'created_at'),
    metadataRawJson: getRawJsonString(m, 'metadata')
  };
}

export function decodeSessionPromptsSnapshot(raw: JsonRaw): SessionPromptsSnapshot {
  const m: JsonMap | undefined = asJsonMap(raw);
  const activeMap: JsonMap | undefined = getMap(m, 'active');
  const rawQueued: JsonList = getList(m, 'queued');
  const queued: PromptQueueItem[] = [];
  for (let i: number = 0; i < rawQueued.length; i++) {
    queued.push(decodePromptQueueItem(rawQueued[i]));
  }
  return {
    active: activeMap !== undefined ? decodePromptQueueItem(activeMap) : undefined,
    queued: queued
  };
}

function toInteractionOutcome(raw: string): InteractionOutcome | undefined {
  if (
    raw === 'approved' ||
    raw === 'rejected' ||
    raw === 'cancelled' ||
    raw === 'answered' ||
    raw === 'dismissed'
  ) {
    return raw;
  }
  return undefined;
}

function decodeQuestionAnswersRecord(rawMap: JsonMap | undefined): Record<string, QuestionAnswerValue> {
  const result: Record<string, QuestionAnswerValue> = {};
  if (rawMap === undefined) {
    return result;
  }
  const keys: string[] = Object.keys(rawMap);
  for (let i: number = 0; i < keys.length; i++) {
    const k: string = keys[i];
    const am: JsonMap | undefined = asJsonMap(rawMap[k]);
    if (am === undefined) {
      continue;
    }
    const kind: string = getString(am, 'kind', 'skipped');
    if (kind === 'single') {
      result[k] = { kind: 'single', optionId: getString(am, 'option_id') || getString(am, 'optionId') };
    } else if (kind === 'multi') {
      result[k] = { kind: 'multi', optionIds: getStringArray(am, 'option_ids') };
    } else if (kind === 'other') {
      result[k] = { kind: 'other', text: getString(am, 'text') };
    } else if (kind === 'multi_with_other') {
      result[k] = {
        kind: 'multi_with_other',
        optionIds: getStringArray(am, 'option_ids'),
        otherText: getString(am, 'other_text')
      };
    } else {
      result[k] = { kind: 'skipped' };
    }
  }
  return result;
}

export function decodeInteractionState(raw: JsonRaw, fallbackSessionId: string = '',
  fallbackAgentId: string = 'main'): InteractionState | undefined {
  const m: JsonMap | undefined = asJsonMap(raw);
  const kind: string = getOptionalString(m, 'kind') ?? '';
  const status: string = getOptionalString(m, 'status') ?? '';
  const interactionId: string = getString(m, 'interaction_id') || getString(m, 'id');
  if (kind.length === 0 || (status !== 'pending' && status !== 'ended') || interactionId.length === 0) {
    return undefined;
  }
  const state: InteractionState = new InteractionState();
  state.interactionId = interactionId;
  state.sessionId = getString(m, 'session_id', fallbackSessionId);
  state.agentId = getString(m, 'agent_id', fallbackAgentId);
  state.createdAt = getString(m, 'created_at') || getString(m, 'event_created_at');
  state.status = status;
  state.outcome = toInteractionOutcome(getString(m, 'outcome'));
  state.endedAt = getString(m, 'ended_at');
  state.toolCallId = getString(m, 'tool_call_id');
  if (kind !== 'approval' && kind !== 'question') {
    state.kind = 'unknown';
    state.rawKind = kind;
    state.rawPayloadJson = stringifyJson(raw);
    return state;
  }
  state.kind = kind;

  const reqMap: JsonMap | undefined = getMap(m, 'request');
  const respMap: JsonMap | undefined = getMap(m, 'response');
  if (state.kind === 'approval') {
    if (reqMap !== undefined) {
      const req: ApprovalRequestPayload = {
        toolName: getString(reqMap, 'tool_name') || getString(reqMap, 'toolName'),
        action: getString(reqMap, 'action'),
        toolInputDisplayRawJson: getRawJsonString(reqMap, 'tool_input_display') ?? getRawJsonString(reqMap, 'display'),
        expiresAt: getString(reqMap, 'expires_at')
      };
      state.approvalRequest = req;
    }
    if (!state.isSupported) {
      state.rawKind = kind;
      state.rawPayloadJson = stringifyJson(raw);
    }
    if (respMap !== undefined) {
      const decRaw: string = getString(respMap, 'decision', 'cancelled');
      const dec: ApprovalDecision = (decRaw === 'approved' || decRaw === 'rejected') ? decRaw : 'cancelled';
      const scopeRaw: string | undefined = getOptionalString(respMap, 'scope');
      const resp: ApprovalResponseRecord = {
        decision: dec,
        scope: scopeRaw === 'session' ? 'session' : undefined,
        feedback: getOptionalString(respMap, 'feedback'),
        selectedLabel: getOptionalString(respMap, 'selected_label')
      };
      state.approvalResponse = resp;
    }
  } else {
    if (reqMap !== undefined) {
      const rawQuestions: JsonList = getList(reqMap, 'questions');
      const questions: QuestionItem[] = [];
      for (let i: number = 0; i < rawQuestions.length; i++) {
        const qm: JsonMap | undefined = asJsonMap(rawQuestions[i]);
        if (qm !== undefined) {
          const rawOpts: JsonList = getList(qm, 'options');
          const options: QuestionOption[] = [];
          for (let j: number = 0; j < rawOpts.length; j++) {
            const om: JsonMap | undefined = asJsonMap(rawOpts[j]);
            if (om !== undefined) {
              options.push({
                id: getString(om, 'id') || getString(om, 'label'),
                label: getString(om, 'label'),
                description: getOptionalString(om, 'description')
              });
            }
          }
          questions.push({
            id: getString(qm, 'id') || `q_${i}`,
            question: getString(qm, 'question'),
            header: getOptionalString(qm, 'header'),
            body: getOptionalString(qm, 'body'),
            options: options,
            multiSelect: getOptionalBoolean(qm, 'multi_select') ?? getOptionalBoolean(qm, 'multiSelect'),
            allowOther: getOptionalBoolean(qm, 'allow_other') ?? getOptionalBoolean(qm, 'allowOther'),
            otherLabel: getOptionalString(qm, 'other_label'),
            otherDescription: getOptionalString(qm, 'other_description')
          });
        }
      }
      const qReq: QuestionRequestPayload = { questions: questions };
      state.questionRequest = qReq;
    }
    if (!state.isSupported) {
      state.rawKind = kind;
      state.rawPayloadJson = stringifyJson(raw);
    }
    if (respMap !== undefined) {
      const methodRaw: string = getString(respMap, 'method');
      let method: QuestionAnswerMethod | undefined = undefined;
      if (methodRaw === 'enter' || methodRaw === 'space' || methodRaw === 'number_key' || methodRaw === 'click') {
        method = methodRaw;
      }
      const qResp: QuestionResponseRecord = {
        answers: decodeQuestionAnswersRecord(getMap(respMap, 'answers')),
        method: method
      };
      state.questionResponse = qResp;
    }
  }
  return state;
}

export function decodeInteractionRespondResult(raw: JsonRaw): InteractionRespondResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    outcome: toInteractionOutcome(getString(m, 'outcome', 'approved')) ?? 'approved',
    endedAt: getString(m, 'ended_at')
  };
}

function toTaskOutcome(raw: string): TaskOutcome | undefined {
  if (
    raw === 'completed' ||
    raw === 'failed' ||
    raw === 'timed_out' ||
    raw === 'killed' ||
    raw === 'lost'
  ) {
    return raw as TaskOutcome;
  }
  if (raw === 'cancelled') {
    return 'killed';
  }
  return undefined;
}

export function decodeTaskState(raw: JsonRaw, fallbackSessionId: string = '', fallbackAgentId: string = 'main'): TaskState {
  const m: JsonMap | undefined = asJsonMap(raw);
  const task: TaskState = new TaskState();
  task.taskId = getString(m, 'task_id') || getString(m, 'taskId') || getString(m, 'id');
  task.sessionId = getString(m, 'session_id') || getString(m, 'sessionId') || fallbackSessionId;
  const kindRaw: string = getString(m, 'kind', 'shell');
  if (kindRaw === 'subagent') {
    task.kind = 'subagent';
  } else if (kindRaw === 'other' || kindRaw === 'tool') {
    task.kind = 'other';
  } else {
    task.kind = 'shell';
  }
  const statusRaw: string = getString(m, 'status');
  const stateRaw: string = getString(m, 'state');
  const effectiveStatus: string = statusRaw.length > 0 ? statusRaw : stateRaw;
  task.status = (effectiveStatus === 'running' || effectiveStatus.length === 0 ? 'running' : 'ended') as TaskStatus;
  task.outcome = toTaskOutcome(getString(m, 'outcome')) ??
    (task.status === 'ended' ? toTaskOutcome(effectiveStatus) : undefined);
  const phaseRaw: string = getString(m, 'phase') || getString(m, 'subagent_phase') || getString(m, 'subagentPhase');
  if (phaseRaw === 'working' || phaseRaw === 'suspended') {
    task.phase = phaseRaw as SubagentTaskPhase;
  }
  task.detached = getBoolean(m, 'detached', false) || getBoolean(m, 'run_in_background', false);
  task.description = getString(m, 'description');
  const explicitChild: string = getString(m, 'child_agent_id') || getString(m, 'childAgentId');
  const rawAgentId: string = getString(m, 'agent_id') || getString(m, 'agentId');
  if (explicitChild.length > 0) {
    task.childAgentId = explicitChild;
    task.agentId = rawAgentId.length > 0 ? rawAgentId : fallbackAgentId;
  } else if (task.kind === 'subagent' && rawAgentId.length > 0 && rawAgentId !== 'main') {
    task.childAgentId = rawAgentId;
    task.agentId = fallbackAgentId;
  } else {
    task.childAgentId = '';
    task.agentId = rawAgentId.length > 0 ? rawAgentId : fallbackAgentId;
  }
  task.parentToolCallId = getString(m, 'parent_tool_call_id') || getString(m, 'parentToolCallId');
  task.swarmIndex = getOptionalNumber(m, 'swarm_index') ?? getOptionalNumber(m, 'swarmIndex');
  task.command = getString(m, 'command');
  task.startedAt = getString(m, 'started_at') || getString(m, 'startedAt') || getString(m, 'created_at');
  task.endedAt = getString(m, 'ended_at') || getString(m, 'endedAt') || getString(m, 'completed_at');
  task.resultSummary = getString(m, 'result_summary') || getString(m, 'resultSummary');
  task.error = getString(m, 'error');
  task.stateReason = getString(m, 'state_reason') || getString(m, 'stateReason');
  task.model = getString(m, 'model');
  task.thinking = getString(m, 'thinking') || getString(m, 'thinkingEffort') || getString(m, 'thinking_effort');
  task.outputText = getString(m, 'output_text') || getString(m, 'outputTail') || getString(m, 'output_preview');
  task.outputOffset = getNumber(m, 'output_offset', 0);
  return task;
}

function readJsonStringField(rawJson: string, key: string): string {
  if (rawJson.length === 0) {
    return '';
  }
  const map: JsonMap | undefined = parseJsonMap(rawJson);
  return getString(map, key);
}

export function extractSubagentTasksFromItem(sessionId: string, item: TurnItemState): TaskState[] {
  if (item.type !== 'tool_call') {
    return [];
  }
  const refs: ToolCallAgentRef[] = item.agentRefs.length > 0
    ? item.agentRefs
    : extractSubagentRefsFromToolOutput(item.toolName, item.output, item.taskId);
  if (refs.length === 0) {
    return [];
  }
  const baseDesc: string = readJsonStringField(item.inputRawJson, 'description');
  const model: string = readJsonStringField(item.inputRawJson, 'model');
  const outputTaskMatch: RegExpExecArray | null = /(?:^|\n)task_id:\s*([^\s\r\n]+)/i.exec(item.output);
  const outputTaskId: string = outputTaskMatch !== null ? outputTaskMatch[1].trim() : '';
  const outputDescMatch: RegExpExecArray | null = /(?:^|\n)description:\s*([^\r\n]+)/i.exec(item.output);
  const outputDesc: string = outputDescMatch !== null ? outputDescMatch[1].trim() : '';
  const rawDesc: string = baseDesc.length > 0 ? baseDesc : outputDesc;
  const tasks: TaskState[] = [];
  for (let i: number = 0; i < refs.length; i++) {
    const ref: ToolCallAgentRef = refs[i];
    if (ref.agentId.length === 0) {
      continue;
    }
    const task: TaskState = new TaskState();
    task.sessionId = sessionId;
    task.agentId = 'main';
    task.kind = 'subagent';
    task.childAgentId = ref.agentId;
    task.taskId = (ref.taskId !== undefined && ref.taskId.length > 0)
      ? ref.taskId
      : (item.taskId.length > 0 ? item.taskId : (refs.length === 1 && outputTaskId.length > 0 ? outputTaskId : `subagent:${ref.agentId}`));
    task.parentToolCallId = item.itemId;
    task.swarmIndex = ref.swarmIndex;
    if (rawDesc.length > 0) {
      task.description = refs.length > 1 && ref.swarmIndex !== undefined
        ? `${rawDesc} #${ref.swarmIndex + 1}`
        : rawDesc;
    } else {
      task.description = ref.agentId;
    }
    task.model = model;
    task.startedAt = item.startedAt;
    task.endedAt = item.endedAt;
    task.status = item.status === 'running' ? 'running' : 'ended';
    if (task.status === 'ended') {
      task.outcome = item.outcome === 'failed'
        ? 'failed'
        : (item.outcome === 'interrupted' ? 'killed' : 'completed');
    }
    tasks.push(task);
  }
  return tasks;
}

export function extractSubagentTasksFromTurns(sessionId: string, turns: ConversationTurnState[]): TaskState[] {
  const byAgent: Map<string, TaskState> = new Map<string, TaskState>();
  const order: string[] = [];
  for (let t: number = 0; t < turns.length; t++) {
    const items: TurnItemState[] = turns[t].items;
    for (let i: number = 0; i < items.length; i++) {
      const extracted: TaskState[] = extractSubagentTasksFromItem(sessionId, items[i]);
      for (let e: number = 0; e < extracted.length; e++) {
        const next: TaskState = extracted[e];
        const key: string = next.childAgentId.length > 0 ? next.childAgentId : next.taskId;
        if (!byAgent.has(key)) {
          order.push(key);
        }
        byAgent.set(key, next);
      }
    }
  }
  const result: TaskState[] = [];
  for (let i: number = 0; i < order.length; i++) {
    const found: TaskState | undefined = byAgent.get(order[i]);
    if (found !== undefined) {
      result.push(found);
    }
  }
  return result;
}

export function decodeLegacyTranscriptTasks(raw: JsonRaw, sessionId: string): TaskState[] {
  const data: JsonMap | undefined = asJsonMap(raw);
  if (data === undefined) {
    return [];
  }
  const result: TaskState[] = [];
  const subagentIndexByAgent: Map<string, number> = new Map<string, number>();
  const rawTasks: JsonList = getList(data, 'tasks');
  for (let i: number = 0; i < rawTasks.length; i++) {
    const task: TaskState = decodeTaskState(rawTasks[i], sessionId, 'main');
    if (task.taskId.length === 0 && task.childAgentId.length === 0) {
      continue;
    }
    if (task.kind === 'subagent' && task.childAgentId.length > 0) {
      const prevIdx: number | undefined = subagentIndexByAgent.get(task.childAgentId);
      if (prevIdx !== undefined) {
        const prev: TaskState = result[prevIdx];
        if (prev.status === 'running' && task.status !== 'running') {
          continue;
        }
        result[prevIdx] = task;
      } else {
        subagentIndexByAgent.set(task.childAgentId, result.length);
        result.push(task);
      }
    } else {
      result.push(task);
    }
  }
  const rawAgents: JsonList = getList(data, 'agents');
  for (let i: number = 0; i < rawAgents.length; i++) {
    const am: JsonMap | undefined = asJsonMap(rawAgents[i]);
    const agentId: string = getString(am, 'agentId') || getString(am, 'agent_id');
    const agentType: string = getString(am, 'type');
    if (agentId.length === 0 || agentId === 'main' || agentType === 'main' || subagentIndexByAgent.has(agentId)) {
      continue;
    }
    const task: TaskState = new TaskState();
    task.taskId = `subagent:${agentId}`;
    task.sessionId = sessionId;
    task.agentId = 'main';
    task.kind = 'subagent';
    task.childAgentId = agentId;
    task.description = agentId;
    task.status = 'ended';
    task.outcome = 'completed';
    subagentIndexByAgent.set(agentId, result.length);
    result.push(task);
  }
  return result;
}

function taskMergeKey(task: TaskState): string {
  if (task.kind === 'subagent' && task.childAgentId.length > 0) {
    return `subagent::${task.childAgentId}`;
  }
  return `task::${task.taskId}`;
}

function enrichTaskFromSecondary(primary: TaskState, secondary: TaskState): TaskState {
  if ((primary.description.length === 0 || primary.description === primary.childAgentId) &&
    secondary.description.length > 0 && secondary.description !== secondary.childAgentId) {
    primary.description = secondary.description;
  }
  if ((primary.model === undefined || primary.model.length === 0) &&
    secondary.model !== undefined && secondary.model.length > 0) {
    primary.model = secondary.model;
  }
  if ((primary.thinking === undefined || primary.thinking.length === 0) &&
    secondary.thinking !== undefined && secondary.thinking.length > 0) {
    primary.thinking = secondary.thinking;
  }
  if ((primary.resultSummary === undefined || primary.resultSummary.length === 0) &&
    secondary.resultSummary !== undefined && secondary.resultSummary.length > 0) {
    primary.resultSummary = secondary.resultSummary;
  }
  if (primary.parentToolCallId.length === 0 && secondary.parentToolCallId.length > 0) {
    primary.parentToolCallId = secondary.parentToolCallId;
  }
  if (primary.startedAt.length === 0 && secondary.startedAt.length > 0) {
    primary.startedAt = secondary.startedAt;
  }
  if (primary.endedAt.length === 0 && secondary.endedAt.length > 0) {
    primary.endedAt = secondary.endedAt;
  }
  return primary;
}

export function mergeSessionTaskLists(primary: TaskState[], secondary: TaskState[]): TaskState[] {
  const merged: TaskState[] = [];
  const indexByKey: Map<string, number> = new Map<string, number>();
  for (let i: number = 0; i < primary.length; i++) {
    const task: TaskState = primary[i];
    const key: string = taskMergeKey(task);
    const existingIdx: number | undefined = indexByKey.get(key);
    if (existingIdx !== undefined) {
      merged[existingIdx] = task;
    } else {
      indexByKey.set(key, merged.length);
      merged.push(task);
    }
  }
  for (let i: number = 0; i < secondary.length; i++) {
    const task: TaskState = secondary[i];
    const key: string = taskMergeKey(task);
    const existingIdx: number | undefined = indexByKey.get(key);
    if (existingIdx !== undefined) {
      merged[existingIdx] = enrichTaskFromSecondary(merged[existingIdx], task);
    } else {
      indexByKey.set(key, merged.length);
      merged.push(task);
    }
  }
  return merged;
}

export function decodeGlobalConfigSnapshot(raw: JsonRaw): GlobalConfigSnapshot {
  const m: JsonMap | undefined = asJsonMap(raw);
  const providersMap: JsonMap | undefined = getMap(m, 'providers');
  const providers: Record<string, ConfigProviderEntry> = {};
  if (providersMap !== undefined) {
    const keys: string[] = Object.keys(providersMap);
    for (let i: number = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const pm: JsonMap | undefined = asJsonMap(providersMap[k]);
      if (pm !== undefined) {
        providers[k] = {
          type: getString(pm, 'type'),
          baseUrl: getOptionalString(pm, 'base_url'),
          defaultModel: getOptionalString(pm, 'default_model'),
          apiKeyEnv: getOptionalString(pm, 'api_key_env'),
          hasApiKey: getBoolean(pm, 'has_api_key', false)
        };
      }
    }
  }
  const thinkingMap: JsonMap | undefined = getMap(m, 'thinking');
  let thinking: ConfigThinkingSetting | undefined = undefined;
  if (thinkingMap !== undefined) {
    thinking = {
      enabled: getOptionalBoolean(thinkingMap, 'enabled'),
      effort: getOptionalString(thinkingMap, 'effort')
    };
  }
  const rawHooks: JsonList = getList(m, 'hooks');
  const hooks: ConfigHookRule[] = [];
  for (let i: number = 0; i < rawHooks.length; i++) {
    const hm: JsonMap | undefined = asJsonMap(rawHooks[i]);
    if (hm !== undefined) {
      hooks.push({
        event: getOptionalString(hm, 'event'),
        matcher: getOptionalString(hm, 'matcher'),
        command: getOptionalString(hm, 'command'),
        timeoutMs: getOptionalNumber(hm, 'timeout_ms'),
        enabled: getOptionalBoolean(hm, 'enabled'),
        rawJson: getRawJsonString(m, 'hooks')
      });
    }
  }
  const secMap: JsonMap | undefined = getMap(m, 'secondary_model');
  let secondaryModel: ConfigSecondaryModelSetting | undefined = undefined;
  if (secMap !== undefined) {
    secondaryModel = {
      defaultModel: getOptionalString(secMap, 'defaultModel') ?? getOptionalString(secMap, 'default_model'),
      models: getStringRecord(secMap, 'models')
    };
  }
  const defaultPermRaw: string | undefined = getOptionalString(m, 'default_permission_mode');
  const experimental: Record<string, boolean> = getBooleanRecord(m, 'experimental');
  return {
    providers: providers,
    defaultProvider: getOptionalString(m, 'default_provider'),
    defaultModel: getOptionalString(m, 'default_model'),
    modelsRawJson: getRawJsonString(m, 'models'),
    thinking: thinking,
    planMode: getOptionalBoolean(m, 'plan_mode'),
    yolo: getOptionalBoolean(m, 'yolo'),
    defaultPermissionMode: defaultPermRaw !== undefined ? toPermissionMode(defaultPermRaw) : undefined,
    defaultPlanMode: getBoolean(m, 'default_plan_mode', getBoolean(m, 'plan_mode')),
    autoSessionTitle: getBoolean(m, 'auto_session_title', true),
    permissionRawJson: getRawJsonString(m, 'permission'),
    hooks: hooks,
    servicesRawJson: getRawJsonString(m, 'services'),
    mergeAllAvailableSkills: getOptionalBoolean(m, 'merge_all_available_skills'),
    extraSkillDirs: getStringArray(m, 'extra_skill_dirs'),
    loopControlRawJson: getRawJsonString(m, 'loop_control'),
    backgroundRawJson: getRawJsonString(m, 'background'),
    subagentRawJson: getRawJsonString(m, 'subagent'),
    secondaryModel: secondaryModel,
    experimental: experimental,
    experimentalNotifyUser: experimental['notify_user'] === true,
    experimentalPromptPrediction: experimental['prompt_prediction'] === true,
    experimentalTower: experimental['tower'] === true,
    experimentalToolSelect: experimental['tool_select'] === true,
    thinkingEnabled: thinking?.enabled ?? (thinking?.effort !== undefined && thinking.effort !== 'off'),
    thinkingEffort: thinking?.enabled === false ? 'off' : (thinking?.effort ?? (thinking?.enabled === true ? 'on' : 'off')),
    secondaryDefaultModel: secondaryModel?.defaultModel ?? '',
    secondaryModelsRawJson: stringifyJson(getMap(secMap, 'models')) || '{}',
    telemetry: getBoolean(m, 'telemetry', true),
    disableFeedbackSurvey: getBoolean(m, 'disable_feedback_survey'),
    rawConfigJson: getRawJsonString(m, 'raw')
  };
}

export function decodeConfigWarnings(rawList: JsonList): ConfigWarningItem[] {
  const warnings: ConfigWarningItem[] = [];
  for (let i: number = 0; i < rawList.length; i++) {
    const wm: JsonMap | undefined = asJsonMap(rawList[i]);
    if (wm !== undefined) {
      warnings.push({
        domain: getOptionalString(wm, 'domain'),
        message: getString(wm, 'message')
      });
    }
  }
  return warnings;
}

export function decodeModelAliasItem(raw: JsonRaw): ModelAliasItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  const upMap: JsonMap | undefined = getMap(m, 'upgrade');
  let upgrade: ModelUpgradeNotice | undefined = undefined;
  if (upMap !== undefined) {
    upgrade = {
      model: getString(upMap, 'model'),
      migrationMarkdown: getString(upMap, 'migration_markdown') || getString(upMap, 'migrationMarkdown'),
      retirementAt: getOptionalString(upMap, 'retirement_at')
    };
  }
  return {
    provider: getString(m, 'provider'),
    model: getString(m, 'model') || getString(m, 'id'),
    displayName: getOptionalString(m, 'display_name') ?? getOptionalString(m, 'displayName'),
    maxContextSize: getNumber(m, 'max_context_size', getNumber(m, 'maxContextSize', 262144)),
    capabilities: getStringArray(m, 'capabilities'),
    supportEfforts: getStringArray(m, 'support_efforts'),
    defaultEffort: getOptionalString(m, 'default_effort'),
    adaptiveThinking: getOptionalBoolean(m, 'adaptive_thinking'),
    upgrade: upgrade
  };
}

export function decodeSetDefaultModelResult(raw: JsonRaw): SetDefaultModelResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    defaultModel: getString(m, 'default_model'),
    model: decodeModelAliasItem(getMap(m, 'model') ?? m)
  };
}

function decodeLocalizedText(raw: JsonRaw): LocalizedMessageText {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    en: getString(m, 'en'),
    zh: getString(m, 'zh')
  };
}

export function decodeModelSwitchConfirmConfig(raw: JsonRaw): ModelSwitchConfirmConfig {
  const outer: JsonMap | undefined = asJsonMap(raw);
  const cfg: JsonMap | undefined = getMap(outer, 'config') ?? outer;
  const rawRules: JsonList = getList(cfg, 'rules');
  const rules: ModelSwitchConfirmRule[] = [];
  for (let i: number = 0; i < rawRules.length; i++) {
    const rm: JsonMap | undefined = asJsonMap(rawRules[i]);
    if (rm !== undefined) {
      const warnMap: JsonMap | undefined = getMap(rm, 'warning');
      rules.push({
        from: getString(rm, 'from'),
        to: getStringArray(rm, 'to'),
        sessionType: getString(rm, 'session_type'),
        hint: decodeLocalizedText(getMap(rm, 'hint')),
        warning: warnMap !== undefined ? decodeLocalizedText(warnMap) : undefined
      });
    }
  }
  return {
    enable: getBoolean(cfg, 'enable', false),
    rules: rules
  };
}

function toProviderWireType(raw: string): ProviderWireType {
  if (
    raw === 'kimi' ||
    raw === 'openai' ||
    raw === 'openai_responses' ||
    raw === 'anthropic' ||
    raw === 'bedrock' ||
    raw === 'google-genai' ||
    raw === 'vertexai'
  ) {
    return raw;
  }
  return 'openai';
}

function toProviderConnectionStatus(raw: string): ProviderConnectionStatus {
  if (raw === 'connected' || raw === 'error') {
    return raw;
  }
  return 'unconfigured';
}

export function decodeProviderItem(raw: JsonRaw): ProviderItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    id: getString(m, 'id'),
    type: getString(m, 'type'),
    baseUrl: getOptionalString(m, 'base_url'),
    defaultModel: getOptionalString(m, 'default_model'),
    apiKeyEnv: getOptionalString(m, 'api_key_env'),
    hasApiKey: getBoolean(m, 'has_api_key', false),
    status: toProviderConnectionStatus(getString(m, 'status')),
    models: getStringArray(m, 'models'),
    apiKey: getOptionalString(m, 'api_key')
  };
}

export function decodeProviderRefreshResult(raw: JsonRaw): ProviderRefreshResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  const rawChanged: JsonList = getList(m, 'changed');
  const changed: ProviderRefreshChangedItem[] = [];
  for (let i: number = 0; i < rawChanged.length; i++) {
    const cm: JsonMap | undefined = asJsonMap(rawChanged[i]);
    if (cm !== undefined) {
      changed.push({
        providerId: getString(cm, 'provider_id'),
        providerName: getString(cm, 'provider_name'),
        added: getStringArray(cm, 'added'),
        removed: getStringArray(cm, 'removed')
      });
    }
  }
  const rawFailed: JsonList = getList(m, 'failed');
  const failed: ProviderRefreshFailedItem[] = [];
  for (let i: number = 0; i < rawFailed.length; i++) {
    const fm: JsonMap | undefined = asJsonMap(rawFailed[i]);
    if (fm !== undefined) {
      failed.push({
        provider: getString(fm, 'provider'),
        reason: getString(fm, 'reason')
      });
    }
  }
  const retMap: JsonMap | undefined = getMap(m, 'retired_default');
  let retiredDefault: ProviderRetiredDefault | undefined = undefined;
  if (retMap !== undefined) {
    retiredDefault = {
      from: getString(retMap, 'from'),
      to: getString(retMap, 'to'),
      fromDisplayName: getString(retMap, 'from_display_name')
    };
  }
  return {
    changed: changed,
    unchanged: getStringArray(m, 'unchanged'),
    failed: failed,
    retiredDefault: retiredDefault
  };
}

export function decodeCatalogProviderItem(raw: JsonRaw): CatalogProviderItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  const rawModels: JsonList = getList(m, 'models');
  const models: ProviderModelSpec[] = [];
  for (let i: number = 0; i < rawModels.length; i++) {
    const mm: JsonMap | undefined = asJsonMap(rawModels[i]);
    if (mm !== undefined) {
      models.push({
        model: getString(mm, 'model') || getString(mm, 'id'),
        maxContextSize: getNumber(mm, 'max_context_size', 131072),
        displayName: getOptionalString(mm, 'display_name') ?? getOptionalString(mm, 'name'),
        capabilities: getStringArray(mm, 'capabilities'),
        supportEfforts: getStringArray(mm, 'support_efforts'),
        defaultEffort: getOptionalString(mm, 'default_effort')
      });
    }
  }
  return {
    id: getString(m, 'id'),
    name: getString(m, 'name'),
    wireType: toProviderWireType(getString(m, 'wire_type') || getString(m, 'type')),
    baseUrl: getString(m, 'base_url'),
    guessed: getBoolean(m, 'guessed', false),
    needsBaseUrl: getBoolean(m, 'needs_base_url', false),
    rejected: getBoolean(m, 'rejected', false),
    rejectReason: getString(m, 'reject_reason'),
    envKey: getString(m, 'env_key'),
    models: models
  };
}

export function decodeSkillItem(raw: JsonRaw): SkillItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    name: getString(m, 'name'),
    description: getString(m, 'description'),
    path: getString(m, 'path'),
    source: getString(m, 'source', 'workspace'),
    workspaceDir: getOptionalString(m, 'workspace_dir'),
    type: getOptionalString(m, 'type'),
    disableModelInvocation: getOptionalBoolean(m, 'disable_model_invocation'),
    scopes: getStringArray(m, 'scopes')
  };
}

export function decodeActivateSkillResult(raw: JsonRaw, fallbackName: string): ActivateSkillResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    activated: getBoolean(m, 'activated', true),
    skillName: getString(m, 'skill_name', fallbackName)
  };
}

export function decodeToolItem(raw: JsonRaw): ToolItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  const srcRaw: string = getString(m, 'source', 'builtin');
  const source: ToolSource = (srcRaw === 'skill' || srcRaw === 'mcp') ? srcRaw : 'builtin';
  return {
    name: getString(m, 'name'),
    description: getString(m, 'description'),
    inputSchemaRawJson: getRawJsonString(m, 'input_schema'),
    source: source,
    mcpServerId: getOptionalString(m, 'mcp_server_id'),
    active: getOptionalBoolean(m, 'active')
  };
}

function toMcpAuthStatus(raw: string): McpAuthStatus {
  if (
    raw === 'bearer-token' ||
    raw === 'oauth-required' ||
    raw === 'oauth-authorized' ||
    raw === 'oauth-expired' ||
    raw === 'unavailable'
  ) {
    return raw;
  }
  return 'not-applicable';
}

export function decodeMcpServerConfig(raw: JsonRaw): McpServerConfig {
  const m: JsonMap | undefined = asJsonMap(raw);
  const transport: string = getString(m, 'transport', 'stdio');
  if (transport === 'http' || transport === 'sse') {
    const authRaw: string | undefined = getOptionalString(m, 'auth');
    const remote: McpRemoteServerConfig = {
      transport: transport,
      url: getString(m, 'url'),
      headers: getStringRecord(m, 'headers'),
      auth: authRaw === 'oauth' ? 'oauth' : undefined,
      bearerTokenEnvVar: getOptionalString(m, 'bearer_token_env_var'),
      enabled: getOptionalBoolean(m, 'enabled'),
      deferred: getOptionalBoolean(m, 'deferred'),
      startupTimeoutMs: getOptionalNumber(m, 'startup_timeout_ms'),
      toolTimeoutMs: getOptionalNumber(m, 'tool_timeout_ms'),
      enabledTools: getStringArray(m, 'enabled_tools'),
      disabledTools: getStringArray(m, 'disabled_tools'),
      headerKeys: getStringArray(m, 'header_keys')
    };
    return remote;
  }
  const execRaw: string | undefined = getOptionalString(m, 'executor');
  const executor: McpExecutorKind | undefined = execRaw === 'kaos' ? 'kaos' : (execRaw === 'local' ? 'local' : undefined);
  const stdio: McpStdioServerConfig = {
    transport: 'stdio',
    command: getString(m, 'command'),
    args: getStringArray(m, 'args'),
    env: getStringRecord(m, 'env'),
    cwd: getOptionalString(m, 'cwd'),
    executor: executor,
    environmentId: getOptionalString(m, 'environment_id'),
    runtimeId: getOptionalString(m, 'runtime_id'),
    enabled: getOptionalBoolean(m, 'enabled'),
    deferred: getOptionalBoolean(m, 'deferred'),
    startupTimeoutMs: getOptionalNumber(m, 'startup_timeout_ms'),
    toolTimeoutMs: getOptionalNumber(m, 'tool_timeout_ms'),
    enabledTools: getStringArray(m, 'enabled_tools'),
    disabledTools: getStringArray(m, 'disabled_tools'),
    envKeys: getStringArray(m, 'env_keys')
  };
  return stdio;
}

export function decodeMcpServerEntry(raw: JsonRaw): McpServerEntry {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    name: getString(m, 'name'),
    config: decodeMcpServerConfig(getMap(m, 'config') ?? m),
    source: getString(m, 'source', 'global'),
    origin: getString(m, 'origin', 'global'),
    mutable: getBoolean(m, 'mutable', true)
  };
}

export function decodeMcpInspectItem(raw: JsonRaw): McpInspectItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  const locMap: JsonMap | undefined = getMap(m, 'locator');
  let locator: McpServerLocator;
  if (getString(locMap, 'source') === 'plugin') {
    locator = {
      source: 'plugin',
      pluginId: getString(locMap, 'plugin_id'),
      serverName: getString(locMap, 'server_name')
    };
  } else {
    locator = {
      source: 'global',
      name: getString(locMap, 'name') || getString(m, 'runtime_name')
    };
  }
  const origRaw: string = getString(m, 'origin', 'global');
  const origin: McpInspectOrigin = (origRaw === 'plugin' || origRaw === 'caller') ? origRaw : 'global';
  return {
    serverId: getString(m, 'server_id'),
    locator: locator,
    runtimeName: getString(m, 'runtime_name'),
    canonicalUrl: getOptionalString(m, 'canonical_url'),
    origin: origin,
    config: decodeMcpServerConfig(getMap(m, 'config')),
    enabled: getBoolean(m, 'enabled', true),
    editable: getBoolean(m, 'editable', true),
    authStatus: toMcpAuthStatus(getString(m, 'auth_status')),
    checkedAt: getNumber(m, 'checked_at', 0),
    error: getOptionalString(m, 'error')
  };
}

export function decodeMcpServerTestResult(raw: JsonRaw): McpServerTestResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    success: getBoolean(m, 'success', false),
    output: getString(m, 'output')
  };
}

export function decodeMcpAuthStatusItem(raw: JsonRaw): McpAuthStatusItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  return {
    name: getString(m, 'name'),
    authStatus: toMcpAuthStatus(getString(m, 'auth_status'))
  };
}

export function decodeMcpAuthBeginResult(raw: JsonRaw): McpAuthBeginResult {
  const m: JsonMap | undefined = asJsonMap(raw);
  const st: string = getString(m, 'status');
  return {
    status: st === 'already-authorized' ? 'already-authorized' : 'authorization-required',
    flowId: getOptionalString(m, 'flow_id'),
    authorizationUrl: getOptionalString(m, 'authorization_url')
  };
}

export function decodePluginItem(raw: JsonRaw): PluginItem {
  const m: JsonMap | undefined = asJsonMap(raw);
  const stateRaw: string = getString(m, 'state', 'ok');
  const state: PluginHealthState = stateRaw === 'error' ? 'error' : 'ok';
  const sourceRaw: string = getString(m, 'source', 'local-path');
  const source: PluginSourceKind = (sourceRaw === 'zip-url' || sourceRaw === 'github') ? sourceRaw : 'local-path';
  const originRaw: string = getString(m, 'origin', 'unknown');
  const origin: PluginOriginKind = (originRaw === 'marketplace' || originRaw === 'custom') ? originRaw : 'unknown';
  const ghMap: JsonMap | undefined = getMap(m, 'github');
  let github: PluginGithubSource | undefined = undefined;
  if (ghMap !== undefined) {
    const refMap: JsonMap | undefined = getMap(ghMap, 'ref');
    const kindRaw: string = getString(refMap, 'kind', 'branch');
    const ref: PluginGithubRef = {
      kind: (kindRaw === 'tag' || kindRaw === 'sha') ? kindRaw : 'branch',
      value: getString(refMap, 'value')
    };
    github = {
      owner: getString(ghMap, 'owner'),
      repo: getString(ghMap, 'repo'),
      ref: ref,
      installedSha: getOptionalString(ghMap, 'installed_sha')
    };
  }
  const rawSkills: JsonList = getList(m, 'skills');
  const skills: PluginSkillSummary[] = [];
  for (let i: number = 0; i < rawSkills.length; i++) {
    const sm: JsonMap | undefined = asJsonMap(rawSkills[i]);
    if (sm !== undefined) {
      skills.push({
        name: getString(sm, 'name'),
        displayName: getOptionalString(sm, 'display_name'),
        description: getOptionalString(sm, 'description')
      });
    }
  }
  return {
    id: getString(m, 'id'),
    displayName: getString(m, 'display_name') || getString(m, 'id'),
    description: getOptionalString(m, 'description'),
    shortDescription: getOptionalString(m, 'short_description'),
    longDescription: getOptionalString(m, 'long_description'),
    version: getOptionalString(m, 'version'),
    enabled: getBoolean(m, 'enabled', true),
    state: state,
    skillCount: getNumber(m, 'skill_count', 0),
    mcpServerCount: getNumber(m, 'mcp_server_count', 0),
    enabledMcpServerCount: getNumber(m, 'enabled_mcp_server_count', 0),
    hookCount: getNumber(m, 'hook_count', 0),
    commandCount: getNumber(m, 'command_count', 0),
    hasErrors: getBoolean(m, 'has_errors', false),
    source: source,
    origin: origin,
    catalogId: getOptionalString(m, 'catalog_id'),
    installedAt: getString(m, 'installed_at'),
    originalSource: getOptionalString(m, 'original_source'),
    github: github,
    skills: skills.length > 0 ? skills : undefined
  };
}

export function decodeMarketplacePluginEntry(raw: JsonRaw): MarketplacePluginEntry {
  const m: JsonMap | undefined = asJsonMap(raw);
  const clsRaw: string = getString(m, 'classification', getString(m, 'tier'));
  const classification: MarketplaceClassification = (clsRaw === 'third_party' || clsRaw === 'third-party') ? 'third_party' : 'official';
  const tierRaw: string = getString(m, 'tier', 'official');
  const tier: MarketplaceTier = (tierRaw === 'curated' || tierRaw === 'third-party') ? tierRaw : 'official';
  const instMap: JsonMap | undefined = getMap(m, 'installed');
  let installed: MarketplacePluginInstalledInfo | undefined = undefined;
  if (instMap !== undefined) {
    installed = {
      version: getOptionalString(instMap, 'version'),
      enabled: getBoolean(instMap, 'enabled', false)
    };
  }
  return {
    id: getString(m, 'id'),
    classification: classification,
    tier: tier,
    displayName: getString(m, 'display_name') || getString(m, 'id'),
    description: getOptionalString(m, 'description'),
    shortDescription: getOptionalString(m, 'short_description'),
    longDescription: getOptionalString(m, 'long_description'),
    homepage: getOptionalString(m, 'homepage'),
    keywords: getStringArray(m, 'keywords'),
    version: getOptionalString(m, 'version'),
    source: getOptionalString(m, 'source'),
    iconUrl: getOptionalString(m, 'icon_url'),
    sha256sum: getOptionalString(m, 'sha256sum'),
    platforms: getStringArray(m, 'platforms'),
    installed: installed,
    updateAvailable: getBoolean(m, 'update_available', false),
    capabilityId: getOptionalString(m, 'capability_id')
  };
}

export function decodeListField<T>(raw: JsonRaw, key: string, mapper: (item: JsonRaw) => T,
  preferredKey: string = key): T[] {
  const list: JsonList = unwrapList(raw, [preferredKey, key, 'items', 'entries']);
  const result: T[] = [];
  for (let i: number = 0; i < list.length; i++) {
    result.push(mapper(list[i]));
  }
  return result;
}
