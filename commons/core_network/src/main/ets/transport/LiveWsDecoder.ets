import { readSmartUiDisplayKind } from '../models/SmartUiModels';
import {
  AgentLifecycleStatus,
  ConversationTurnState,
  TurnItemState,
  TurnStepInfo
} from '../models/ConversationModels';
import {
  AgentNotice,
  NoticeLevel,
  TaskState
} from '../models/InteractionAndTaskModels';
import {
  CatalogInvalidationKind,
  SessionGlobalChange,
  WorkspaceGlobalChange,
  WsAgentFrame,
  WsCapabilityChangedGlobalEvent,
  WsClientFrame,
  WsConfigGlobalEvent,
  WsContextFrame,
  WsGoalFrame,
  WsHostChangedGlobalEvent,
  WsInteractionFrame,
  WsInvalidatedGlobalEvent,
  WsItemDeltaField,
  WsItemDeltaFrame,
  WsItemFrame,
  WsItemRemovedFrame,
  WsItemUpdatedFrame,
  WsNoticeFrame,
  WsPingFrame,
  WsResponseFrame,
  WsServerFrame,
  WsSessionGlobalEvent,
  WsTaskFrame,
  WsTaskListFrame,
  WsTaskOutputFrame,
  WsTodoFrame,
  WsToolCallItemPatch,
  WsTurnFrame,
  WsTurnMetadataSnapshot,
  WsTurnsFailedFrame,
  WsTurnsFrame,
  WsTurnsRemovedFrame,
  WsTurnUpdatedFrame,
  WsWorkspaceGlobalEvent
} from '../models/WsProtocolFrames';
import { SessionSummary, SshHostItem } from '../models/WorkspaceAndSessionModels';
import { InteractionState } from '../models/InteractionAndTaskModels';
import {
  decodeCapabilityInstallProgress,
  decodeSessionSummary,
  decodeSshHostItem,
  decodeWorkspaceItem
} from '../datasource/LiveAuthAndWorkspaceMappers';
import {
  decodeConfigWarnings,
  decodeConversationTurnState,
  decodeGlobalConfigSnapshot,
  decodeGoalState,
  decodeInteractionState,
  decodeInjectedPrompt,
  decodeItemDebugInfo,
  decodePlanReviewDisplay,
  decodeTaskState,
  decodeTodoItems,
  decodeTokenUsage,
  decodeToolCallAgentRefs,
  decodeToolCallMediaList,
  decodeTurnErrorInfo,
  decodeTurnItemState,
  decodeTurnRetryInfo,
  decodeTurnStepInfo,
  toAgentLifecycleStatus,
  toPermissionMode,
  toToolCallStage,
  toTurnEndReason,
  toTurnKind,
  toTurnOutcome,
  toTurnStatus
} from '../datasource/LiveConversationMappers';
import { encodeInjectedTurnPrompt, InjectedChatPrompt } from '../models/ChatQuoteModels';
import {
  getBoolean,
  getList,
  getMap,
  getNumber,
  getOptionalNumber,
  getOptionalString,
  getRaw,
  getRawJsonString,
  getString,
  getStringArray,
  getTimestamp,
  hasKey,
  JsonList,
  JsonMap,
  JsonRaw,
  parseJsonMap,
  stringifyJson
} from './JsonCodec';

export function readWsEnvelope(rawText: string): JsonMap | undefined {
  const envelope: JsonMap | undefined = parseJsonMap(rawText);
  if (envelope === undefined) {
    return undefined;
  }
  const payload: JsonMap | undefined = getMap(envelope, 'payload');
  const outerType: string = getString(envelope, 'type');
  const payloadType: string = getString(payload, 'type');
  const type: string = (outerType === 'event' || outerType === 'session_event' || outerType === 'session.event') &&
    payloadType.length > 0 ? payloadType : outerType;
  if (payload === undefined) {
    envelope['type'] = type.replace(/_/g, '.');
    return envelope;
  }
  const keys: string[] = Object.keys(envelope);
  for (let i: number = 0; i < keys.length; i++) {
    const key: string = keys[i];
    if (key !== 'payload' && key !== 'type') {
      if (key === 'session_id' && getString(envelope, 'session_id') === '__global__') {
        const innerSessionId: string = getString(payload, 'session_id') || getString(payload, 'sessionId');
        if (innerSessionId.length > 0 && innerSessionId !== '__global__') {
          payload['session_id'] = innerSessionId;
          continue;
        }
      }
      payload[key] = envelope[key];
    }
  }
  payload['type'] = type.replace(/_/g, '.');
  if (!hasKey(payload, 'event_created_at')) {
    payload['event_created_at'] = getString(envelope, 'timestamp');
  }
  return payload;
}

export function decodeLegacyResyncSessions(envelope: JsonMap | undefined): string[] {
  const type: string = getString(envelope, 'type');
  if (type === 'resync.required') {
    const sessionId: string = getString(envelope, 'session_id');
    return sessionId.length > 0 ? [sessionId] : [];
  }
  return type === 'ack' ? getStringArray(envelope, 'resync_required') : [];
}

export function encodeLegacyWsHello(requestId: string, clientId: string): string {
  const payload: JsonMap = { 'client_id': clientId };
  const envelope: JsonMap = { 'type': 'client_hello', 'id': requestId, 'payload': payload };
  return stringifyJson(envelope);
}

export function encodeWsClientFrame(frame: WsClientFrame, legacy: boolean = false): string {
  if (frame.type === 'pong') {
    const out: JsonMap = { 'type': 'pong' };
    if (frame.nonce !== undefined) {
      const payload: JsonMap = { 'nonce': frame.nonce };
      out['payload'] = payload;
    }
    return stringifyJson(out);
  }
  if (legacy && (frame.type === 'subscribe' || frame.type === 'unsubscribe')) {
    const payload: JsonMap = { 'session_ids': [frame.sessionId] };
    if (frame.type === 'subscribe') {
      const agents: string[] = frame.agentIds ?? ['main'];
      const agentFilter: JsonMap = {};
      agentFilter[frame.sessionId] = agents;
      payload['agent_filter'] = agentFilter;
    }
    const envelope: JsonMap = { 'type': frame.type, 'id': frame.requestId, 'payload': payload };
    return stringifyJson(envelope);
  }
  const out: JsonMap = {};
  out['type'] = frame.type;
  out['request_id'] = frame.requestId;
  out['session_id'] = frame.sessionId;
  if (frame.type === 'subscribe' || frame.type === 'unsubscribe') {
    if (frame.agentIds !== undefined && frame.agentIds.length > 0) {
      out['agent_ids'] = frame.agentIds;
    }
    return stringifyJson(out);
  }
  out['agent_id'] = frame.agentId;
  out['task_id'] = frame.taskId;
  if (frame.type === 'task.watch') {
    if (frame.sinceOffset !== undefined) {
      out['since_offset'] = frame.sinceOffset;
    }
    if (frame.tailBytes !== undefined) {
      out['tail_bytes'] = frame.tailBytes;
    }
  }
  return stringifyJson(out);
}

function applyWsTurnPrompt(snapshot: WsTurnMetadataSnapshot, raw: JsonMap | undefined,
  envelope?: JsonMap): void {
  const prompt: JsonMap | undefined = getMap(raw, 'prompt') ?? getMap(envelope, 'prompt');
  const origin: JsonMap | undefined = getMap(prompt, 'origin') ?? getMap(raw, 'origin') ?? getMap(envelope, 'origin');
  const text: string = getString(raw, 'prompt') || getString(prompt, 'text') || getString(envelope, 'prompt');
  const normalized: InjectedChatPrompt | undefined = decodeInjectedPrompt(text, origin);
  if (normalized?.kind === 'injection' ||
    (normalized !== undefined && normalized.kind !== 'task' && normalized.text.length === 0)) {
    return;
  }
  const decoded: string = normalized === undefined ? text : encodeInjectedTurnPrompt(normalized);
  if (decoded.length > 0) {
    snapshot.prompt = decoded;
  }
  snapshot.promptId = getOptionalString(raw, 'prompt_id') ?? getOptionalString(prompt, 'prompt_id') ??
    getOptionalString(envelope, 'prompt_id');
}

function decodeTurnMetadata(m: JsonMap | undefined): WsTurnMetadataSnapshot {
  const rawSteps: JsonList = getList(m, 'steps');
  const steps: TurnStepInfo[] = [];
  for (let i: number = 0; i < rawSteps.length; i++) {
    const s: TurnStepInfo | undefined = decodeTurnStepInfo(rawSteps[i]);
    if (s !== undefined) {
      steps.push(s);
    }
  }
  return {
    turnId: getString(m, 'turn_id') || getString(m, 'id'),
    ordinal: getNumber(m, 'ordinal', 0),
    kind: toTurnKind(getString(m, 'kind')),
    status: toTurnStatus(getString(m, 'status', 'running')),
    outcome: toTurnOutcome(getString(m, 'outcome')),
    endReason: toTurnEndReason(getString(m, 'end_reason')),
    error: decodeTurnErrorInfo(getMap(m, 'error')),
    retry: decodeTurnRetryInfo(getMap(m, 'retry')),
    turnNumber: getOptionalNumber(m, 'turn_number'),
    startedAt: getString(m, 'started_at'),
    endedAt: getOptionalString(m, 'ended_at'),
    durationMs: getOptionalNumber(m, 'duration_ms'),
    usage: decodeTokenUsage(getMap(m, 'usage')),
    steps: steps
  };
}

function decodeToolCallPatch(m: JsonMap | undefined): WsToolCallItemPatch {
  const patch: WsToolCallItemPatch = {};
  if (m === undefined) {
    return patch;
  }
  if (hasKey(m, 'step_index')) {
    patch.stepIndex = getOptionalNumber(m, 'step_index');
  }
  if (hasKey(m, 'debug')) {
    patch.debug = decodeItemDebugInfo(getMap(m, 'debug'));
  }
  if (hasKey(m, 'status')) {
    patch.status = toTurnStatus(getString(m, 'status'));
  }
  if (hasKey(m, 'outcome')) {
    patch.outcome = toTurnOutcome(getString(m, 'outcome'));
  }
  if (hasKey(m, 'created_at')) {
    patch.createdAt = getOptionalString(m, 'created_at');
  }
  if (hasKey(m, 'name') || hasKey(m, 'tool_name')) {
    patch.toolName = getOptionalString(m, 'name') ?? getOptionalString(m, 'tool_name');
  }
  if (hasKey(m, 'stage')) {
    patch.stage = toToolCallStage(getString(m, 'stage'));
  }
  if (hasKey(m, 'input_text')) {
    patch.inputText = getOptionalString(m, 'input_text');
  }
  if (hasKey(m, 'input')) {
    patch.inputRawJson = getRawJsonString(m, 'input');
  }
  if (hasKey(m, 'display')) {
    patch.displayRawJson = getRawJsonString(m, 'display') ?? '';
    patch.displayKind = readSmartUiDisplayKind(patch.displayRawJson);
    patch.planReview = decodePlanReviewDisplay(getRaw(m, 'display'));
  }
  if (hasKey(m, 'output')) {
    patch.output = getOptionalString(m, 'output');
  }
  if (hasKey(m, 'media')) {
    patch.media = decodeToolCallMediaList(getList(m, 'media'));
  }
  if (hasKey(m, 'error')) {
    patch.error = getOptionalString(m, 'error');
  }
  if (hasKey(m, 'note')) {
    patch.note = getOptionalString(m, 'note');
  }
  if (hasKey(m, 'fields')) {
    patch.fieldsRawJson = getRawJsonString(m, 'fields');
  }
  if (hasKey(m, 'task_id')) {
    patch.taskId = getOptionalString(m, 'task_id');
  }
  if (hasKey(m, 'interaction_id')) {
    patch.interactionId = getOptionalString(m, 'interaction_id');
  }
  if (hasKey(m, 'agent_refs') || hasKey(m, 'agentRefs')) {
    const rawRefs: JsonList = hasKey(m, 'agent_refs') ? getList(m, 'agent_refs') : getList(m, 'agentRefs');
    patch.agentRefs = decodeToolCallAgentRefs(rawRefs);
  }
  if (hasKey(m, 'started_at')) {
    patch.startedAt = getOptionalString(m, 'started_at');
  }
  if (hasKey(m, 'ended_at')) {
    patch.endedAt = getOptionalString(m, 'ended_at');
  }
  return patch;
}

export function decodeWsServerFrame(rawText: string): WsServerFrame | undefined {
  return decodeWsFrame(readWsEnvelope(rawText));
}

export function decodeWsFrame(m: JsonMap | undefined): WsServerFrame | undefined {
  if (m === undefined) {
    return undefined;
  }
  const type: string = getString(m, 'type');
  switch (type) {
    case 'ping': {
      const frame: WsPingFrame = { type: 'ping', nonce: getOptionalString(m, 'nonce') };
      return frame;
    }
    case 'response':
    case 'ack': {
      const requestId: string = getString(m, 'request_id') || getString(m, 'id');
      const code: number | undefined = getOptionalNumber(m, 'code');
      if (requestId.length === 0 || code === undefined || !Number.isInteger(code)) {
        return undefined;
      }
      const taskMap: JsonMap | undefined = getMap(m, 'task');
      const taskStatus: string | undefined = getOptionalString(taskMap, 'status') ?? getOptionalString(taskMap, 'state');
      const frame: WsResponseFrame = {
        type: 'response',
        requestId: requestId,
        code: code,
        msg: getOptionalString(m, 'msg') ?? getOptionalString(m, 'message'),
        task: taskMap !== undefined && (taskStatus === 'running' || taskStatus === 'ended')
          ? decodeTaskState(taskMap) : undefined
      };
      return frame;
    }
    case 'event.session.created':
    case 'event.session.archived':
    case 'event.session.restored':
    case 'event.session.deleted': {
      const rawId: string = getString(m, 'sessionId') || getString(m, 'session_id');
      const partial: JsonMap = {
        'id': rawId === '__global__' ? '' : rawId,
        'workspace_id': getString(m, 'workspace_id'),
        'host_id': getString(m, 'host_id'),
        'archived': type === 'event.session.archived'
      };
      const change: SessionGlobalChange = type === 'event.session.created'
        ? 'created'
        : (type === 'event.session.archived'
          ? 'archived'
          : (type === 'event.session.restored' ? 'restored' : 'deleted'));
      const frame: WsSessionGlobalEvent = {
        type: 'session',
        change: change,
        session: decodeSessionSummary(getMap(m, 'session') ?? partial),
        eventCreatedAt: getString(m, 'event_created_at')
      };
      return frame;
    }
    case 'session.meta.updated': {
      const patchMap: JsonMap | undefined = getMap(m, 'patch');
      const rawId: string = getString(m, 'sessionId') || getString(m, 'session_id');
      const partial: JsonMap = {
        'id': rawId === '__global__' ? '' : rawId,
        'host_id': getString(m, 'host_id'),
        'title': getOptionalString(m, 'title') ?? getString(patchMap, 'title'),
        'last_prompt': getOptionalString(m, 'last_prompt') ?? getOptionalString(m, 'lastPrompt') ??
          getOptionalString(patchMap, 'last_prompt') ?? getString(patchMap, 'lastPrompt'),
        'updated_at': getString(m, 'event_created_at')
      };
      const frame: WsSessionGlobalEvent = {
        type: 'session',
        change: 'updated',
        session: decodeSessionSummary(partial),
        eventCreatedAt: getString(m, 'event_created_at'),
        updateKind: 'meta',
        titleChanged: hasKey(m, 'title') || hasKey(patchMap, 'title'),
        lastPromptChanged: hasKey(m, 'last_prompt') || hasKey(m, 'lastPrompt') ||
          hasKey(patchMap, 'last_prompt') || hasKey(patchMap, 'lastPrompt')
      };
      return frame;
    }
    case 'event.session.status.changed': {
      const sessionId: string = getString(m, 'session_id') || getString(m, 'sessionId');
      if (sessionId.length === 0) {
        return undefined;
      }
      const status: string = getString(m, 'status');
      const awaiting: boolean = status === 'awaiting_approval' || status === 'awaiting_question';
      const running: boolean = status === 'running' || awaiting;
      const pending: string = status === 'awaiting_approval' ? 'approval'
        : (status === 'awaiting_question' ? 'question' : 'none');
      const partial: JsonMap = {
        'id': sessionId,
        'host_id': getString(m, 'host_id'),
        'updated_at': getString(m, 'event_created_at')
      };
      if (awaiting || status === 'aborted' || status === 'idle') {
        partial['pending_interaction'] = pending;
      }
      if (running) {
        partial['main_turn_active'] = true;
      } else if (status === 'idle') {
        partial['activity'] = 'idle';
        partial['last_turn_outcome'] = 'completed';
      } else if (status === 'aborted') {
        partial['activity'] = 'idle';
        partial['last_turn_outcome'] = 'interrupted';
      }
      const frame: WsSessionGlobalEvent = {
        type: 'session',
        change: 'updated',
        session: decodeSessionSummary(partial),
        eventCreatedAt: getString(m, 'event_created_at'),
        updateKind: 'work'
      };
      return frame;
    }
    case 'event.session.work.changed': {
      const rawId: string = getString(m, 'sessionId') || getString(m, 'session_id');
      const partial: JsonMap = {
        'id': rawId === '__global__' ? '' : rawId,
        'host_id': getString(m, 'host_id'),
        'pending_interaction': getString(m, 'pending_interaction'),
        'updated_at': getString(m, 'event_created_at')
      };
      const busy: JsonRaw = getRaw(m, 'busy');
      if (typeof busy === 'boolean') {
        partial['busy'] = busy;
      }
      const mainTurn: JsonRaw = getRaw(m, 'main_turn_active');
      if (typeof mainTurn === 'boolean') {
        partial['main_turn_active'] = mainTurn;
      }
      const lastReason: string = getString(m, 'last_turn_reason');
      if (lastReason.length > 0) {
        partial['last_turn_outcome'] = lastReason;
      }
      const frame: WsSessionGlobalEvent = {
        type: 'session',
        change: 'updated',
        session: decodeSessionSummary(partial),
        eventCreatedAt: getString(m, 'event_created_at'),
        updateKind: 'work'
      };
      return frame;
    }
    case 'event.workspace.created':
    case 'event.workspace.updated':
    case 'event.workspace.deleted': {
      const partial: JsonMap = { 'id': getString(m, 'workspace_id'), 'root': getString(m, 'root') };
      const frame: WsWorkspaceGlobalEvent = {
        type: 'workspace',
        change: type === 'event.workspace.created' ? 'created' : (type === 'event.workspace.deleted' ? 'deleted' : 'updated'),
        workspace: decodeWorkspaceItem(getMap(m, 'workspace') ?? partial),
        eventCreatedAt: getString(m, 'event_created_at')
      };
      return frame;
    }
    case 'event.model.catalog.changed':
    case 'event.plugin.changed': {
      const frame: WsInvalidatedGlobalEvent = {
        type: 'invalidated',
        kind: type === 'event.plugin.changed' ? 'plugins' : 'models',
        eventCreatedAt: getString(m, 'event_created_at')
      };
      return frame;
    }
    case 'session': {
      const chRaw: string = getString(m, 'change', 'updated');
      const change: SessionGlobalChange = (
        chRaw === 'created' ||
        chRaw === 'archived' ||
        chRaw === 'restored' ||
        chRaw === 'deleted'
      ) ? chRaw : 'updated';
      const session: SessionSummary = decodeSessionSummary(getMap(m, 'session'));
      const frame: WsSessionGlobalEvent = {
        type: 'session',
        change: change,
        session: session,
        eventCreatedAt: getTimestamp(m, 'event_created_at') || session.updatedAt
      };
      return frame;
    }
    case 'workspace': {
      const chRaw: string = getString(m, 'change', 'updated');
      const change: WorkspaceGlobalChange = (chRaw === 'created' || chRaw === 'deleted') ? chRaw : 'updated';
      const frame: WsWorkspaceGlobalEvent = {
        type: 'workspace',
        change: change,
        workspace: decodeWorkspaceItem(getMap(m, 'workspace')),
        eventCreatedAt: getString(m, 'event_created_at')
      };
      return frame;
    }
    case 'event.config.changed':
    case 'config': {
      const rawWarnings: JsonList = getList(m, 'warnings');
      const frame: WsConfigGlobalEvent = {
        type: 'config',
        config: decodeGlobalConfigSnapshot(getMap(m, 'config')),
        warnings: rawWarnings.length > 0 ? decodeConfigWarnings(rawWarnings) : undefined,
        eventCreatedAt: getString(m, 'event_created_at')
      };
      return frame;
    }
    case 'invalidated': {
      const kindRaw: string = getString(m, 'kind', 'models');
      const kind: CatalogInvalidationKind = kindRaw === 'plugins' ? 'plugins' : 'models';
      const frame: WsInvalidatedGlobalEvent = {
        type: 'invalidated',
        kind: kind,
        eventCreatedAt: getString(m, 'event_created_at')
      };
      return frame;
    }
    case 'event.capability.changed': {
      const frame: WsCapabilityChangedGlobalEvent = {
        type: 'event.capability.changed',
        capabilityId: getString(m, 'capability_id'),
        install: decodeCapabilityInstallProgress(getMap(m, 'install')),
        eventCreatedAt: getString(m, 'event_created_at')
      };
      return frame;
    }
    case 'event.host.changed': {
      const rawHosts: JsonList = getList(m, 'hosts');
      const hosts: SshHostItem[] = [];
      for (let i: number = 0; i < rawHosts.length; i++) {
        hosts.push(decodeSshHostItem(rawHosts[i]));
      }
      const frame: WsHostChangedGlobalEvent = {
        type: 'event.host.changed',
        hosts: hosts,
        eventCreatedAt: getString(m, 'event_created_at')
      };
      return frame;
    }
    case 'interaction': {
      const sessionId: string = getString(m, 'session_id');
      const agentId: string = getString(m, 'agent_id', 'main');
      const interaction: InteractionState | undefined = decodeInteractionState(m, sessionId, agentId);
      if (interaction === undefined) {
        return undefined;
      }
      const frame: WsInteractionFrame = {
        type: 'interaction',
        sessionId: sessionId,
        agentId: agentId,
        eventCreatedAt: getString(m, 'event_created_at'),
        interaction: interaction
      };
      return frame;
    }
    case 'task.list': {
      const sessionId: string = getString(m, 'session_id');
      const agentId: string = getString(m, 'agent_id') || 'main';
      const rawTasks: JsonRaw = getRaw(m, 'tasks');
      if (sessionId.length === 0 || !Array.isArray(rawTasks)) {
        return undefined;
      }
      const tasks: TaskState[] = [];
      for (const raw of rawTasks as JsonList) {
        const task: TaskState = decodeTaskState(raw, sessionId, agentId);
        if (task.taskId.length > 0) {
          tasks.push(task);
        }
      }
      if (rawTasks.length > 0 && tasks.length === 0) {
        return undefined;
      }
      const frame: WsTaskListFrame = {
        type: 'task.list',
        sessionId: sessionId,
        agentId: agentId,
        tasks: tasks
      };
      return frame;
    }
    case 'task':
    case 'task.started':
    case 'task.terminated':
    case 'background.task.started':
    case 'background.task.terminated': {
      const sessionId: string = getString(m, 'session_id') || getString(m, 'sessionId');
      const agentId: string = getString(m, 'agent_id') || getString(m, 'agentId') || 'main';
      const info: JsonMap | undefined = getMap(m, 'info');
      const task: TaskState = decodeTaskState(getMap(m, 'task') ?? info ?? m, sessionId, agentId);
      if (type.startsWith('background.task.')) {
        task.detached = true;
      }
      if (type.endsWith('.terminated')) {
        task.status = 'ended';
      }
      if (getString(info, 'kind') === 'agent') {
        task.kind = 'subagent';
        task.agentId = agentId;
        task.childAgentId = getString(info, 'agentId');
      }
      if (sessionId.length === 0 || task.taskId.length === 0) {
        return undefined;
      }
      const frame: WsTaskFrame = {
        type: 'task',
        sessionId: sessionId,
        agentId: agentId,
        eventCreatedAt: getString(m, 'event_created_at'),
        task: task
      };
      return frame;
    }
    case 'task.output': {
      const offset: number | undefined = getOptionalNumber(m, 'offset');
      const sessionId: string = getString(m, 'session_id');
      const agentId: string = getString(m, 'agent_id') || 'main';
      const taskId: string = getString(m, 'task_id');
      const text: string | undefined = getOptionalString(m, 'text');
      if (offset === undefined || !Number.isSafeInteger(offset) || offset < 0 ||
        sessionId.length === 0 || taskId.length === 0 || text === undefined) {
        return undefined;
      }
      const frame: WsTaskOutputFrame = {
        type: 'task.output',
        sessionId: sessionId,
        agentId: agentId,
        taskId: taskId,
        offset: offset,
        text: text
      };
      return frame;
    }
    case 'agent':
    case 'agent.status.updated': {
      const sessionId: string = getString(m, 'session_id') || getString(m, 'sessionId');
      const agentId: string = getString(m, 'agent_id') || getString(m, 'agentId') || 'main';
      const eventCreatedAt: string = getString(m, 'event_created_at');
      const phaseMap: JsonMap | undefined = getMap(m, 'phase');
      const phaseKind: string = getString(phaseMap, 'kind');
      const hasExplicitStatus: boolean = hasKey(m, 'status');
      const hasPhase: boolean = phaseMap !== undefined && phaseKind.length > 0;
      const hasBusy: boolean = hasKey(m, 'busy');
      const phaseBusy: boolean = phaseKind === 'running' || phaseKind === 'tool_call' ||
        phaseKind === 'retrying' || phaseKind === 'awaiting_approval' || phaseKind === 'compacting';
      let status: AgentLifecycleStatus | undefined = undefined;
      if (hasExplicitStatus) {
        status = toAgentLifecycleStatus(getString(m, 'status'));
      } else if (hasPhase) {
        status = phaseBusy ? 'running' : 'idle';
      } else if (hasBusy) {
        status = getBoolean(m, 'busy', false) ? 'running' : 'idle';
      }
      const compacting: boolean | undefined = hasKey(m, 'compacting')
        ? getBoolean(m, 'compacting', false)
        : (hasPhase ? phaseKind === 'compacting' : undefined);
      const model: string | undefined = getOptionalString(m, 'model');
      const thinking: string | undefined = getOptionalString(m, 'thinking') ??
        getOptionalString(m, 'thinkingEffort') ?? getOptionalString(m, 'thinking_effort');
      const permRaw: string | undefined = getOptionalString(m, 'permission_mode') ?? getOptionalString(m, 'permission');
      const planMode: boolean | undefined = hasKey(m, 'plan_mode')
        ? getBoolean(m, 'plan_mode', false)
        : (hasKey(m, 'planMode') ? getBoolean(m, 'planMode', false) : undefined);
      const swarmMode: boolean | undefined = hasKey(m, 'swarm_mode')
        ? getBoolean(m, 'swarm_mode', false)
        : (hasKey(m, 'swarmMode') ? getBoolean(m, 'swarmMode', false) : undefined);
      const towerMode: boolean | undefined = hasKey(m, 'tower_mode')
        ? getBoolean(m, 'tower_mode', false)
        : (hasKey(m, 'towerMode') ? getBoolean(m, 'towerMode', false) : undefined);
      const contextTokens: number | undefined = getOptionalNumber(m, 'context_tokens') ??
        getOptionalNumber(m, 'contextTokens');
      const maxContextTokens: number | undefined = getOptionalNumber(m, 'max_context_tokens') ??
        getOptionalNumber(m, 'maxContextTokens');
      if (status === undefined && compacting === undefined && model === undefined && thinking === undefined &&
        permRaw === undefined && planMode === undefined && swarmMode === undefined && towerMode === undefined) {
        if (contextTokens !== undefined) {
          const ctxFrame: WsContextFrame = {
            type: 'context',
            sessionId: sessionId,
            agentId: agentId,
            eventCreatedAt: eventCreatedAt,
            contextTokens: contextTokens,
            maxContextTokens: maxContextTokens
          };
          return ctxFrame;
        }
        return undefined;
      }
      const frame: WsAgentFrame = {
        type: 'agent',
        sessionId: sessionId,
        agentId: agentId,
        eventCreatedAt: eventCreatedAt,
        status: status,
        compacting: compacting,
        model: model,
        thinking: thinking,
        permissionMode: permRaw !== undefined ? toPermissionMode(permRaw) : undefined,
        planMode: planMode,
        swarmMode: swarmMode,
        towerMode: towerMode,
        contextTokens: contextTokens,
        maxContextTokens: maxContextTokens
      };
      return frame;
    }
    case 'usage':
    case 'context': {
      const frame: WsContextFrame = {
        type: 'context',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        contextTokens: getNumber(m, 'context_tokens', 0),
        maxContextTokens: getOptionalNumber(m, 'max_context_tokens')
      };
      return frame;
    }
    case 'goal': {
      const frame: WsGoalFrame = {
        type: 'goal',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        goal: decodeGoalState(getMap(m, 'goal'))
      };
      return frame;
    }
    case 'todo': {
      const frame: WsTodoFrame = {
        type: 'todo',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        items: decodeTodoItems(getList(m, 'items'))
      };
      return frame;
    }
    case 'turns': {
      const rawTurns: JsonList = getList(m, 'turns');
      const turns: ConversationTurnState[] = [];
      for (let i: number = 0; i < rawTurns.length; i++) {
        turns.push(decodeConversationTurnState(rawTurns[i]));
      }
      const frame: WsTurnsFrame = {
        type: 'turns',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        turns: turns,
        hasMore: getBoolean(m, 'has_more', false)
      };
      return frame;
    }
    case 'turns.removed': {
      const frame: WsTurnsRemovedFrame = {
        type: 'turns.removed',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        turnIds: getStringArray(m, 'turn_ids')
      };
      return frame;
    }
    case 'turns.failed': {
      const frame: WsTurnsFailedFrame = {
        type: 'turns.failed',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        code: getNumber(m, 'code', -1),
        msg: getString(m, 'msg')
      };
      return frame;
    }
    case 'turn.started':
    case 'turn.ended': {
      const turn: JsonMap | undefined = getMap(m, 'turn');
      if (turn !== undefined) {
        const snapshot: WsTurnMetadataSnapshot = decodeTurnMetadata(turn);
        if (type === 'turn.started') {
          applyWsTurnPrompt(snapshot, turn, m);
        } else {
          snapshot.status = 'ended';
          if (snapshot.outcome === undefined) {
            snapshot.outcome = toTurnOutcome(getString(turn, 'status'));
          }
        }
        const frame: WsTurnFrame = {
          type: type,
          sessionId: getString(m, 'session_id') || getString(m, 'sessionId'),
          agentId: getString(m, 'agent_id') || getString(m, 'agentId') || 'main',
          eventCreatedAt: getString(m, 'event_created_at'),
          turn: snapshot
        };
        return frame;
      }
      const legacyTurnNum: number | undefined = getOptionalNumber(m, 'turnId') ?? getOptionalNumber(m, 'turn_id');
      const legacyTurnStr: string = getString(m, 'turnId') || getString(m, 'turn_id') ||
        (legacyTurnNum !== undefined ? `t${legacyTurnNum}` : '');
      if (legacyTurnStr.length === 0) {
        return undefined;
      }
      const reason: string = getString(m, 'reason');
      const ended: boolean = type === 'turn.ended';
      const legacyMeta: WsTurnMetadataSnapshot = {
        turnId: legacyTurnStr,
        ordinal: legacyTurnNum ?? 0,
        kind: 'agent',
        status: ended ? 'ended' : 'running',
        outcome: ended ? toTurnOutcome(reason === 'cancelled' ? 'interrupted' : (reason === 'blocked' ? 'failed' : reason))
          : undefined,
        endReason: !ended ? undefined : (toTurnEndReason(getString(m, 'interruptReason')) ??
          (reason === 'cancelled' ? 'user_cancelled' : (reason === 'blocked' ? 'blocked' :
            (reason === 'failed' ? 'error' : undefined)))),
        error: decodeTurnErrorInfo(getMap(m, 'error')),
        turnNumber: legacyTurnNum,
        startedAt: ended ? '' : getString(m, 'event_created_at'),
        endedAt: ended ? getString(m, 'event_created_at') : undefined,
        steps: []
      };
      if (!ended) {
        applyWsTurnPrompt(legacyMeta, m);
      }
      const legacyFrame: WsTurnFrame = {
        type: type,
        sessionId: getString(m, 'session_id') || getString(m, 'sessionId'),
        agentId: getString(m, 'agent_id') || getString(m, 'agentId') || 'main',
        eventCreatedAt: getString(m, 'event_created_at'),
        turn: legacyMeta
      };
      return legacyFrame;
    }
    case 'turn.updated': {
      const hasRetry: boolean = hasKey(m, 'retry') && getMap(m, 'retry') !== undefined;
      const frame: WsTurnUpdatedFrame = {
        type: 'turn.updated',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        turnId: getString(m, 'turn_id'),
        step: decodeTurnStepInfo(getMap(m, 'step')),
        retry: hasRetry ? decodeTurnRetryInfo(getMap(m, 'retry')) : undefined,
        clearRetry: !hasRetry
      };
      return frame;
    }
    case 'item.started':
    case 'item.ended': {
      const frame: WsItemFrame = {
        type: type,
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        turnId: getString(m, 'turn_id'),
        item: decodeTurnItemState(getMap(m, 'item'))
      };
      return frame;
    }
    case 'item.updated': {
      const frame: WsItemUpdatedFrame = {
        type: 'item.updated',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        turnId: getString(m, 'turn_id'),
        itemId: getString(m, 'item_id'),
        set: decodeToolCallPatch(getMap(m, 'set'))
      };
      return frame;
    }
    case 'item.delta': {
      const fieldRaw: string = getString(m, 'field');
      if (fieldRaw !== 'text' && fieldRaw !== 'input_text' && fieldRaw !== 'output') {
        return undefined;
      }
      const field: WsItemDeltaField = fieldRaw;
      const frame: WsItemDeltaFrame = {
        type: 'item.delta',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        turnId: getString(m, 'turn_id'),
        itemId: getString(m, 'item_id'),
        field: field,
        delta: getString(m, 'delta')
      };
      return frame;
    }
    case 'assistant.delta':
    case 'thinking.delta': {
      const legacyTurnNum: number | undefined = getOptionalNumber(m, 'turnId') ?? getOptionalNumber(m, 'turn_id');
      const turnId: string = getString(m, 'turnId') || getString(m, 'turn_id') ||
        (legacyTurnNum !== undefined ? `t${legacyTurnNum}` : '');
      if (turnId.length === 0) {
        return undefined;
      }
      const suffix: string = type === 'thinking.delta' ? 'legacy_thinking' : 'legacy_assistant';
      const frame: WsItemDeltaFrame = {
        type: 'item.delta',
        sessionId: getString(m, 'session_id') || getString(m, 'sessionId'),
        agentId: getString(m, 'agent_id') || getString(m, 'agentId') || 'main',
        eventCreatedAt: getString(m, 'event_created_at'),
        turnId: turnId,
        itemId: `${turnId}:${suffix}`,
        field: 'text',
        delta: getString(m, 'delta')
      };
      return frame;
    }
    case 'tool.call.started': {
      const legacyTurnNum: number | undefined = getOptionalNumber(m, 'turnId') ?? getOptionalNumber(m, 'turn_id');
      const turnId: string = getString(m, 'turnId') || getString(m, 'turn_id') ||
        (legacyTurnNum !== undefined ? `t${legacyTurnNum}` : '');
      const toolCallId: string = getString(m, 'toolCallId') || getString(m, 'tool_call_id');
      if (turnId.length === 0 || toolCallId.length === 0) {
        return undefined;
      }
      const item: TurnItemState = new TurnItemState();
      item.itemId = toolCallId;
      item.type = 'tool_call';
      item.status = 'running';
      item.toolName = getString(m, 'name') || getString(m, 'tool_name');
      item.inputRawJson = getRawJsonString(m, 'args') ?? getRawJsonString(m, 'input') ?? '';
      item.displayRawJson = getRawJsonString(m, 'display') ?? '';
      item.displayKind = readSmartUiDisplayKind(item.displayRawJson);
      item.planReview = decodePlanReviewDisplay(getRaw(m, 'display'));
      if (hasKey(m, 'agent_refs') || hasKey(m, 'agentRefs')) {
        const rawRefs: JsonList = hasKey(m, 'agent_refs') ? getList(m, 'agent_refs') : getList(m, 'agentRefs');
        item.agentRefs = decodeToolCallAgentRefs(rawRefs);
      }
      const frame: WsItemFrame = {
        type: 'item.started',
        sessionId: getString(m, 'session_id') || getString(m, 'sessionId'),
        agentId: getString(m, 'agent_id') || getString(m, 'agentId') || 'main',
        eventCreatedAt: getString(m, 'event_created_at'),
        turnId: turnId,
        item: item
      };
      return frame;
    }
    case 'tool.call.delta': {
      const legacyTurnNum: number | undefined = getOptionalNumber(m, 'turnId') ?? getOptionalNumber(m, 'turn_id');
      const turnId: string = getString(m, 'turnId') || getString(m, 'turn_id') ||
        (legacyTurnNum !== undefined ? `t${legacyTurnNum}` : '');
      const toolCallId: string = getString(m, 'toolCallId') || getString(m, 'tool_call_id');
      if (turnId.length === 0 || toolCallId.length === 0) {
        return undefined;
      }
      const frame: WsItemDeltaFrame = {
        type: 'item.delta',
        sessionId: getString(m, 'session_id') || getString(m, 'sessionId'),
        agentId: getString(m, 'agent_id') || getString(m, 'agentId') || 'main',
        eventCreatedAt: getString(m, 'event_created_at'),
        turnId: turnId,
        itemId: toolCallId,
        field: 'input_text',
        delta: getString(m, 'argumentsPart') || getString(m, 'delta')
      };
      return frame;
    }
    case 'tool.result': {
      const legacyTurnNum: number | undefined = getOptionalNumber(m, 'turnId') ?? getOptionalNumber(m, 'turn_id');
      const turnId: string = getString(m, 'turnId') || getString(m, 'turn_id') ||
        (legacyTurnNum !== undefined ? `t${legacyTurnNum}` : '');
      const toolCallId: string = getString(m, 'toolCallId') || getString(m, 'tool_call_id');
      if (turnId.length === 0 || toolCallId.length === 0) {
        return undefined;
      }
      const isErr: boolean = getBoolean(m, 'isError', false);
      const rawOut: JsonRaw = getRaw(m, 'output');
      const outStr: string = typeof rawOut === 'string' ? rawOut : (getRawJsonString(m, 'output') ?? '');
      const patch: WsToolCallItemPatch = {
        status: 'ended',
        outcome: isErr ? 'failed' : 'completed',
        output: outStr,
        error: isErr ? outStr : undefined
      };
      if (hasKey(m, 'display')) {
        patch.displayRawJson = getRawJsonString(m, 'display') ?? '';
        patch.displayKind = readSmartUiDisplayKind(patch.displayRawJson);
        patch.planReview = decodePlanReviewDisplay(getRaw(m, 'display'));
      }
      if (hasKey(m, 'media')) {
        patch.media = decodeToolCallMediaList(getList(m, 'media'));
      }
      if (hasKey(m, 'agent_refs') || hasKey(m, 'agentRefs')) {
        const rawRefs: JsonList = hasKey(m, 'agent_refs') ? getList(m, 'agent_refs') : getList(m, 'agentRefs');
        patch.agentRefs = decodeToolCallAgentRefs(rawRefs);
      }
      const frame: WsItemUpdatedFrame = {
        type: 'item.updated',
        sessionId: getString(m, 'session_id') || getString(m, 'sessionId'),
        agentId: getString(m, 'agent_id') || getString(m, 'agentId') || 'main',
        eventCreatedAt: getString(m, 'event_created_at'),
        turnId: turnId,
        itemId: toolCallId,
        set: patch
      };
      return frame;
    }
    case 'item.removed': {
      const frame: WsItemRemovedFrame = {
        type: 'item.removed',
        sessionId: getString(m, 'session_id'),
        agentId: getString(m, 'agent_id', 'main'),
        eventCreatedAt: getString(m, 'event_created_at'),
        turnId: getString(m, 'turn_id'),
        itemId: getString(m, 'item_id')
      };
      return frame;
    }
    case 'notice': {
      const sessionId: string = getString(m, 'session_id');
      const agentId: string = getString(m, 'agent_id', 'main');
      const createdAt: string = getString(m, 'event_created_at');
      const lvlRaw: string = getString(m, 'level', 'info');
      const level: NoticeLevel = (lvlRaw === 'warning' || lvlRaw === 'error') ? lvlRaw : 'info';
      const notice: AgentNotice = {
        level: level,
        title: getString(m, 'title'),
        detail: getOptionalString(m, 'detail'),
        code: getOptionalString(m, 'code'),
        sessionId: sessionId,
        agentId: agentId,
        eventCreatedAt: createdAt
      };
      const frame: WsNoticeFrame = {
        type: 'notice',
        sessionId: sessionId,
        agentId: agentId,
        eventCreatedAt: createdAt,
        notice: notice
      };
      return frame;
    }
    default:
      return undefined;
  }
}
