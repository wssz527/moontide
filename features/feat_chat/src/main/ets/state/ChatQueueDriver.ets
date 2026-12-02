import { util } from '@kit.ArkTS';
import {
  AgentRuntimeState,
  AgentTurnsPage,
  ConversationTurnState,
  DataSourceProvider,
  PromptQueueItem,
  RemoteSessionSubscription,
  RemoteSourceSnapshot,
  SessionPromptsSnapshot,
  WsEventListener,
  WsServerFrame
} from '@kimi/core_network';
import { matchesChatSourceHost } from '../models/ChatComposerModels';
import {
  LocalPromptDraft,
  LocalSessionPromptQueue,
  canonicalChatTurnId,
  chatTargetKey,
  promptAccepted
} from './LocalPromptQueueStore';

const QUEUE_RECHECK_MS: number = 1000;
const QUEUE_HISTORY_PAGE_SIZE: number = 10;

export async function sendBoundLocalPrompt(source: RemoteSourceSnapshot, draft: LocalPromptDraft,
  steer: boolean): Promise<boolean> {
  if ((draft.source !== undefined && (draft.source.source !== source.source ||
    chatTargetKey(draft.source) !== chatTargetKey(source) || draft.source.sessionId !== source.sessionId)) ||
    (draft.hostId !== undefined && draft.hostId !== source.hostId)) {
    return false;
  }
  const result: PromptQueueItem = steer
    ? await source.source.steerPrompt(source.sessionId, draft.request, source.hostId)
    : await source.source.submitPrompt(source.sessionId, draft.request, source.hostId);
  if (promptAccepted(result)) {
    return true;
  }
  // An explicit rejection is cached by prompt ID. A transport failure keeps the original ID.
  draft.request.promptId = util.generateRandomUUID();
  return false;
}

export class ChatQueueDriver implements WsEventListener {
  readonly source: RemoteSourceSnapshot;
  readonly queue: LocalSessionPromptQueue;
  private readonly isCurrent: () => boolean;
  private readonly onStopped: () => void;
  private readonly onDelivered: () => void;
  private subscription?: RemoteSessionSubscription;
  private subscriptionPending: boolean = false;
  private stopped: boolean = false;
  private timer: number = -1;
  private reading: boolean = false;
  private revision: number = 0;
  private observedIdle: boolean | undefined = undefined;
  private observedCompacting?: boolean;
  private historyRequired: boolean = true;
  private removedTurns: Set<string> = new Set<string>();

  constructor(source: RemoteSourceSnapshot, queue: LocalSessionPromptQueue, isCurrent: () => boolean,
    onStopped: () => void, onDelivered: () => void) {
    this.source = source;
    this.queue = queue;
    this.isCurrent = isCurrent;
    this.onStopped = onStopped;
    this.onDelivered = onDelivered;
  }

  start(subscription: RemoteSessionSubscription | undefined, subscriptionPending: boolean): void {
    this.subscription = subscription;
    this.subscriptionPending = subscriptionPending;
    this.source.source.addWsListener(this);
    this.schedule(0);
  }

  adoptSubscription(subscription?: RemoteSessionSubscription): void {
    this.subscriptionPending = false;
    if (this.stopped) {
      void subscription?.release().catch(() => {});
    } else {
      this.subscription = subscription;
    }
  }

  stop(): RemoteSessionSubscription | undefined {
    this.stopped = true;
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.source.source.removeWsListener(this);
    this.onStopped();
    const subscription: RemoteSessionSubscription | undefined = this.subscription;
    this.subscription = undefined;
    return subscription;
  }

  dispose(): void {
    void this.stop()?.release().catch(() => {});
  }

  onFrame(frame: WsServerFrame, hostId?: string): void {
    if (!this.checkActive() || !matchesChatSourceHost(hostId, this.source.hostId)) {
      return;
    }
    switch (frame.type) {
      case 'turn.started':
      case 'turn.ended':
      case 'turns':
      case 'turns.removed':
      case 'item.started':
      case 'item.ended':
      case 'agent':
        if (frame.sessionId !== this.source.sessionId || (frame.agentId !== '' && frame.agentId !== 'main')) {
          return;
        }
        break;
      default:
        return;
    }
    switch (frame.type) {
      case 'turn.started':
      case 'turn.ended': {
        if (this.removedTurns.has(canonicalChatTurnId(frame.turn.turnId))) {
          return;
        }
        const before: LocalPromptDraft | undefined = this.queue.autoSendHead();
        this.queue.acknowledge(frame.turn.promptId ?? '');
        this.queue.observeTurn(frame.turn);
        if (frame.turn.status === 'running') {
          this.observedIdle = false;
        } else if (before === undefined && this.queue.autoSendHead() !== undefined && this.observedIdle === false) {
          this.observedIdle = undefined;
        }
        this.revision += 1;
        if (frame.type === 'turn.ended') {
          this.historyRequired = this.historyRequired || this.queue.needsTurnOutcome() || this.observedIdle !== true;
          this.wake();
        }
        break;
      }
      case 'turns':
        this.queue.observeHistory(frame.turns.filter((turn: ConversationTurnState): boolean =>
          !this.removedTurns.has(canonicalChatTurnId(turn.turnId))));
        this.historyRequired = false;
        this.revision += 1;
        this.schedule(0);
        break;
      case 'turns.removed':
        for (const id of frame.turnIds) {
          this.removedTurns.add(canonicalChatTurnId(id));
        }
        this.queue.removeTurns(frame.turnIds);
        this.revision += 1;
        this.schedule(0);
        break;
      case 'item.started':
      case 'item.ended':
        if (frame.item.type === 'user_message') {
          this.queue.acknowledgeItem(frame.item);
          this.schedule(0);
        }
        break;
      case 'agent':
        if (frame.status !== undefined || frame.compacting !== undefined) {
          this.observedIdle = frame.status === undefined ? this.observedIdle : frame.status === 'idle';
          this.observedCompacting = frame.compacting ?? this.observedCompacting;
          if (this.observedIdle && this.queue.needsTurnOutcome()) {
            this.historyRequired = true;
          }
          this.revision += 1;
          if (this.observedIdle) {
            this.wake();
          }
        }
        break;
    }
  }

  onConnectionReady(_generation: number, _reconnected: boolean, hostId?: string): void {
    if (this.checkActive() && matchesChatSourceHost(hostId, this.source.hostId)) {
      this.revision += 1;
      this.historyRequired = true;
      this.observedIdle = undefined;
      this.observedCompacting = undefined;
      this.schedule(0);
    }
  }

  wake(): void {
    this.schedule(0);
  }

  private checkActive(): boolean {
    if (this.stopped) {
      return false;
    }
    if (this.isCurrent() && this.queue.needsDriver()) {
      return true;
    }
    this.dispose();
    return false;
  }

  private schedule(delay: number): void {
    if (!this.checkActive() || this.reading) {
      return;
    }
    if (this.timer >= 0) {
      if (delay > 0) {
        return;
      }
      clearTimeout(this.timer);
    }
    this.timer = setTimeout((): void => {
      this.timer = -1;
      void this.reconcile();
    }, delay);
  }

  private async ensureSubscription(): Promise<void> {
    if (this.subscription !== undefined || this.subscriptionPending) {
      return;
    }
    this.subscriptionPending = true;
    try {
      const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.source.sessionId, this.source.hostId);
      this.adoptSubscription(await DataSourceProvider.retainSessionSubscription(snapshot));
    } catch (_err) {
      this.subscriptionPending = false;
    }
  }

  private async reconcile(): Promise<void> {
    if (!this.checkActive()) {
      return;
    }
    this.reading = true;
    const at: number = this.revision;
    const source: RemoteSourceSnapshot = this.source;
    try {
      void this.ensureSubscription();
      if (!source.source.getRealtimeChannelReadiness(source.deviceId, source.hostId).canWrite) {
        return;
      }
      if (this.historyRequired) {
        const page: AgentTurnsPage = await source.source.listAgentTurns(source.sessionId, 'main', undefined,
          QUEUE_HISTORY_PAGE_SIZE, source.hostId);
        if (!this.checkActive() || at !== this.revision) {
          return;
        }
        this.queue.observeHistory(page.turns.filter((turn: ConversationTurnState): boolean =>
          !this.removedTurns.has(canonicalChatTurnId(turn.turnId))));
        this.historyRequired = false;
      }
      const head: LocalPromptDraft | undefined = this.queue.autoSendHead();
      if (head === undefined) {
        return;
      }
      const runtime: AgentRuntimeState = await source.source.getAgentRuntimeSnapshot(source.sessionId, 'main', source.hostId);
      if (!this.checkActive() || at !== this.revision) {
        return;
      }
      const prompts: SessionPromptsSnapshot = await source.source.listPrompts(source.sessionId, source.hostId);
      if (!this.checkActive() || at !== this.revision) {
        return;
      }
      if (prompts.active !== undefined) {
        this.queue.acknowledge(prompts.active.promptId);
      }
      for (const prompt of prompts.queued) {
        this.queue.acknowledge(prompt.promptId);
      }
      if (!(this.observedIdle ?? (runtime.status === 'idle')) || (this.observedCompacting ?? runtime.compacting) ||
        prompts.active !== undefined || prompts.queued.length > 0 || this.queue.autoSendHead() !== head ||
        !source.source.getRealtimeChannelReadiness(source.deviceId, source.hostId).canWrite) {
        return;
      }
      this.observedIdle = false;
      await this.queue.deliver(head.id, (draft: LocalPromptDraft): Promise<boolean> =>
        sendBoundLocalPrompt(source, draft, false), '排队消息发送失败，可手动重试', true);
      this.onDelivered();
    } catch (_err) {
      // A failed read leaves the queue waiting for the next reconciliation.
    } finally {
      this.reading = false;
      if (this.checkActive()) {
        if (this.revision !== at) {
          this.schedule(0);
        } else if (this.subscription === undefined || this.historyRequired || this.queue.autoSendHead() !== undefined) {
          this.schedule(QUEUE_RECHECK_MS);
        }
      }
    }
  }
}
