import {
  ConversationTurnState,
  PromptQueueItem,
  QuoteRef,
  RemoteApiError,
  RemoteErrorCode,
  RemoteSourceSnapshot,
  SubmitPromptRequest,
  TurnItemState,
  WsTurnMetadataSnapshot
} from '@kimi/core_network';
import { ComposerChip, promptContentPreview, promptPreview } from '../models/ChatComposerModels';

export function chatAccountKey(source: RemoteSourceSnapshot): string {
  return JSON.stringify([source.mode, source.region, source.accountId]);
}

export function chatTargetKey(source: RemoteSourceSnapshot, localOrigin: string = ''): string {
  return JSON.stringify([chatAccountKey(source), source.deviceId, source.hostId, localOrigin]);
}

export function canonicalChatTurnId(turnId: string): string {
  return /^t[0-9]+$/.test(turnId) ? turnId.substring(1) : turnId;
}

export const EXPIRED_ATTACHMENT_NOTICE: string = '附件暂存已过期，请重新添加';

export class LocalPromptDraft {
  readonly id: string;
  readonly request: SubmitPromptRequest;
  readonly editText: string;
  readonly chips: ComposerChip[];
  readonly quoteRefs: QuoteRef[];
  readonly quoteComment: string;
  readonly previewText: string;
  readonly hostId?: string;
  readonly createdAt: number;
  readonly source?: RemoteSourceSnapshot;

  constructor(id: string, request: SubmitPromptRequest, editText: string, chips: ComposerChip[],
    quoteRefs: QuoteRef[], quoteComment: string, hostId?: string, source?: RemoteSourceSnapshot) {
    this.id = id;
    this.request = request;
    this.editText = editText;
    this.chips = chips.map((chip: ComposerChip) =>
      new ComposerChip(chip.kind, chip.label, chip.value, chip.chipId, chip.badge, chip.size, chip.comment, chip.workspaceId));
    this.quoteRefs = quoteRefs.map((ref: QuoteRef) => new QuoteRef(ref.fullText, ref.source, ref.comment, ref.label));
    this.quoteComment = quoteComment;
    const skillPreview: string = this.chips
      .filter((chip: ComposerChip): boolean => chip.kind === 'skill' && chip.label.trim().length > 0)
      .map((chip: ComposerChip): string => chip.label.startsWith('/') ? chip.label : `/${chip.label}`)
      .join(' ');
    this.previewText = editText.trim() || promptContentPreview(request.content, this.quoteRefs) || skillPreview;
    this.hostId = hostId;
    this.source = source;
    this.createdAt = Date.now();
  }
}

export type QueueItemOrigin = 'local' | 'remote';

export interface QueueStripItem {
  id: string;
  preview: string;
  origin: QueueItemOrigin;
}

export function buildQueueStripItems(local: LocalPromptDraft[], remote: PromptQueueItem[]): QueueStripItem[] {
  const items: QueueStripItem[] = [];
  for (const draft of local) {
    const preview: string = draft.previewText.replace(/\s+/g, ' ');
    items.push({ id: draft.id, preview: preview.length > 48 ? `${preview.substring(0, 48)}…` : preview,
      origin: 'local' });
  }
  for (const prompt of remote) {
    const preview: string = promptPreview(prompt);
    if (preview.length > 0) {
      items.push({ id: prompt.promptId, preview: preview, origin: 'remote' });
    }
  }
  return items;
}

export function joinDraftText(first: string, second: string): string {
  return first.length > 0 && second.length > 0 ? `${first}\n\n${second}` : first + second;
}

export function promptAccepted(prompt: PromptQueueItem): boolean {
  return prompt.status === 'queued' || prompt.status === 'running';
}

@ObservedV2
export class LocalSessionPromptQueue {
  @Trace drafts: LocalPromptDraft[] = [];
  @Trace sendingId: string = '';
  @Trace notice: string = '';
  @Trace confirmedDirectId: string = '';
  private directPromptId: string = '';
  private inFlight?: LocalPromptDraft;
  private confirmInFlight?: () => void;
  private observedTurnId: string = '';
  private observedOrdinal: number = -1;
  private observedTerminal: boolean = false;
  private completedTurnId: string = '';
  private awaitingActiveCompletion: boolean = false;
  private autoPaused: boolean = false;

  hasPending(): boolean {
    return this.drafts.length > 0 || this.sendingId.length > 0;
  }

  enqueue(draft: LocalPromptDraft): void {
    this.drafts = this.drafts.concat([draft]);
  }

  remove(id: string): LocalPromptDraft | undefined {
    const found: LocalPromptDraft | undefined = this.drafts.find((draft: LocalPromptDraft) => draft.id === id);
    if (found !== undefined) {
      this.drafts = this.drafts.filter((draft: LocalPromptDraft) => draft.id !== id);
      this.notice = '';
      if (!this.hasPending()) {
        this.clearAutoSend();
        this.autoPaused = false;
      }
    }
    return found;
  }

  trackDirect(promptId: string): void {
    this.directPromptId = promptId;
    this.confirmedDirectId = '';
  }

  acknowledge(remotePromptId: string): void {
    if (remotePromptId.length === 0) {
      return;
    }
    if (this.directPromptId === remotePromptId) {
      this.confirmedDirectId = remotePromptId;
    }
    if (this.inFlight?.request.promptId === remotePromptId) {
      this.confirmInFlight?.();
    }
    const draft: LocalPromptDraft | undefined = this.drafts.find((entry: LocalPromptDraft) =>
      entry.request.promptId === remotePromptId);
    if (draft !== undefined) {
      this.remove(draft.id);
    }
  }

  markAwaitingActiveRun(previous?: ConversationTurnState): void {
    if (!this.hasPending() || this.autoPaused || this.awaitingActiveCompletion || this.completedTurnId.length > 0) {
      return;
    }
    if (previous !== undefined && previous.status === 'ended' && previous.ordinal >= this.observedOrdinal) {
      this.observedTurnId = canonicalChatTurnId(previous.turnId);
      this.observedOrdinal = previous.ordinal;
      this.observedTerminal = true;
    }
    this.awaitingActiveCompletion = true;
  }

  observeTurn(turn: ConversationTurnState | WsTurnMetadataSnapshot): void {
    if (!this.hasPending() || this.autoPaused || turn.kind !== 'agent' || turn.turnId.length === 0) {
      return;
    }
    const id: string = canonicalChatTurnId(turn.turnId);
    const same: boolean = id === this.observedTurnId;
    if (!same && turn.ordinal < this.observedOrdinal) {
      return;
    }
    const normal: boolean = turn.outcome === 'completed' && turn.endReason === undefined && turn.error === undefined;
    if (same && this.observedTerminal) {
      if (this.completedTurnId === id && turn.status === 'ended' && turn.outcome !== undefined && !normal) {
        this.pauseAutoSend();
      }
      return;
    }
    if (turn.status === 'running' || (turn.outcome === undefined &&
      (this.awaitingActiveCompletion || this.completedTurnId.length > 0))) {
      this.observedTurnId = id;
      this.observedOrdinal = turn.ordinal;
      this.observedTerminal = false;
      this.awaitingActiveCompletion = true;
      this.completedTurnId = '';
    } else if (this.awaitingActiveCompletion || this.completedTurnId.length > 0) {
      this.observedTurnId = id;
      this.observedOrdinal = turn.ordinal;
      this.observedTerminal = true;
      this.awaitingActiveCompletion = false;
      if (normal) {
        this.completedTurnId = id;
      } else {
        this.pauseAutoSend();
      }
    }
  }

  observeHistory(turns: ConversationTurnState[]): void {
    const ordered: ConversationTurnState[] = turns.slice().sort((a: ConversationTurnState, b: ConversationTurnState) =>
      a.ordinal - b.ordinal);
    const hasAnchor: boolean = this.observedTurnId.length > 0;
    let latest: ConversationTurnState | undefined = undefined;
    for (const turn of ordered) {
      this.acknowledgeTurn(turn);
      if (turn.kind === 'agent') {
        latest = turn;
        if (hasAnchor && turn.status === 'ended') {
          this.observeTurn(turn);
        }
      }
    }
    if (latest !== undefined && (!hasAnchor || latest.status === 'running')) {
      this.observeTurn(latest);
    }
  }

  acknowledgeTurn(turn: ConversationTurnState): void {
    for (const item of turn.items) {
      if (item.type === 'user_message') {
        this.acknowledgeItem(item);
      }
    }
  }

  acknowledgeItem(item: TurnItemState): void {
    for (const promptId of item.promptIds) {
      this.acknowledge(promptId);
    }
  }

  needsTurnOutcome(): boolean {
    return this.hasPending() && this.awaitingActiveCompletion && !this.autoPaused;
  }

  needsDriver(): boolean {
    return this.needsTurnOutcome() || this.autoSendHead() !== undefined || this.sendingId.length > 0;
  }

  removeTurns(ids: string[]): void {
    if (ids.some((id: string): boolean => canonicalChatTurnId(id) === this.observedTurnId)) {
      this.pauseAutoSend();
    }
  }

  private clearAutoSend(): void {
    this.completedTurnId = '';
    this.awaitingActiveCompletion = false;
  }

  pauseAutoSend(): void {
    this.clearAutoSend();
    this.autoPaused = this.hasPending();
  }

  autoSendHead(): LocalPromptDraft | undefined {
    return this.completedTurnId.length > 0 && this.sendingId.length === 0 ? this.drafts[0] : undefined;
  }

  async deliver(id: string, send: (draft: LocalPromptDraft) => Promise<boolean>, errorMessage: string,
    waitForNextRun: boolean = false): Promise<boolean> {
    if (this.sendingId.length > 0) {
      return false;
    }
    const index: number = this.drafts.findIndex((draft: LocalPromptDraft) => draft.id === id);
    if (index < 0) {
      return false;
    }
    this.sendingId = id;
    this.completedTurnId = '';
    if (waitForNextRun) {
      this.autoPaused = false;
      this.awaitingActiveCompletion = true;
    }
    const draft: LocalPromptDraft = this.drafts[index];
    this.inFlight = draft;
    const before: LocalPromptDraft[] = this.drafts.slice(0, index);
    this.remove(id);
    let notice: string = errorMessage;
    const confirmed: Promise<boolean> = new Promise<boolean>((resolve) => {
      this.confirmInFlight = () => resolve(true);
    });
    const submit = async (): Promise<boolean> => {
      try {
        return await send(draft);
      } catch (err) {
        if (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.FILE_ID_NOT_FOUND) {
          notice = EXPIRED_ATTACHMENT_NOTICE;
        }
        return false;
      }
    };
    const sent: boolean = await Promise.race([submit(), confirmed]);
    this.inFlight = undefined;
    this.confirmInFlight = undefined;
    this.sendingId = '';
    if (!sent) {
      const restoreAt: number = this.drafts.findIndex((queued: LocalPromptDraft) => before.indexOf(queued) < 0);
      const insertAt: number = restoreAt >= 0 ? restoreAt : this.drafts.length;
      this.drafts = this.drafts.slice(0, insertAt).concat([draft], this.drafts.slice(insertAt));
      this.notice = notice;
      this.pauseAutoSend();
    } else if (this.drafts.length === 0) {
      this.clearAutoSend();
      this.autoPaused = false;
    }
    return sent;
  }
}

export class LocalPromptQueueStore {
  private sessions: Map<string, LocalSessionPromptQueue> = new Map<string, LocalSessionPromptQueue>();
  private accountKey: string = '';

  setScope(source: RemoteSourceSnapshot, hasSession: boolean): void {
    const accountKey: string = chatAccountKey(source);
    if (this.accountKey !== accountKey) {
      this.sessions.clear();
    } else if (!hasSession) {
      this.pruneEmptyQueues();
    }
    this.accountKey = accountKey;
  }

  private pruneEmptyQueues(retainedKey?: string): void {
    this.sessions.forEach((entry: LocalSessionPromptQueue, key: string) => {
      if (key !== retainedKey && !entry.hasPending()) {
        this.sessions.delete(key);
      }
    });
  }

  forSession(targetKey: string, sessionId: string): LocalSessionPromptQueue {
    const key: string = JSON.stringify([targetKey, sessionId]);
    this.pruneEmptyQueues(key);
    let queue: LocalSessionPromptQueue | undefined = this.sessions.get(key);
    if (queue === undefined) {
      queue = new LocalSessionPromptQueue();
      this.sessions.set(key, queue);
    }
    return queue;
  }
}

export const localPromptQueues: LocalPromptQueueStore = new LocalPromptQueueStore();
