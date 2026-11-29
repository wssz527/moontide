import {
  ConversationTurnState,
  PromptQueueItem,
  QuoteRef,
  RemoteApiError,
  RemoteErrorCode,
  RemoteSourceSnapshot,
  SubmitPromptRequest
} from '@kimi/core_network';
import { ComposerChip, promptContentPreview, promptPreview } from '../models/ChatComposerModels';

export function chatAccountKey(source: RemoteSourceSnapshot): string {
  return JSON.stringify([source.mode, source.region, source.accountId]);
}

export function chatTargetKey(source: RemoteSourceSnapshot, localOrigin: string = ''): string {
  return JSON.stringify([chatAccountKey(source), source.deviceId, source.hostId, localOrigin]);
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
    this.previewText = editText.trim() || promptContentPreview(request.content, this.quoteRefs);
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
    items.push({ id: prompt.promptId, preview: promptPreview(prompt), origin: 'remote' });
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
  private watchedTurnId: string = '';
  private completedTurnId: string = '';
  private awaitingActiveCompletion: boolean = false;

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
        this.pauseAutoSend();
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

  markAwaitingActiveRun(turnId: string = ''): void {
    if (!this.hasPending()) {
      return;
    }
    this.awaitingActiveCompletion = true;
    if (turnId.length > 0 && this.watchedTurnId !== turnId) {
      this.watchedTurnId = turnId;
      this.completedTurnId = '';
    }
  }

  watchTurn(turnId: string): void {
    if (this.hasPending() && turnId.length > 0 && this.watchedTurnId !== turnId) {
      this.watchedTurnId = turnId;
      this.awaitingActiveCompletion = true;
      this.completedTurnId = '';
    }
  }

  completeTurn(turn: ConversationTurnState): void {
    if (!this.hasPending() || turn.status !== 'ended' || turn.outcome === undefined) {
      return;
    }
    const matchesWatched: boolean = this.watchedTurnId === turn.turnId || this.completedTurnId === turn.turnId;
    const matchesUnboundRun: boolean = this.watchedTurnId.length === 0 && this.awaitingActiveCompletion;
    if (!matchesWatched && !matchesUnboundRun) {
      return;
    }
    this.watchedTurnId = '';
    this.awaitingActiveCompletion = false;
    this.completedTurnId = turn.outcome === 'completed' && turn.endReason === undefined &&
      turn.error === undefined ? turn.turnId : '';
  }

  noteRuntimeIdle(latestTurn?: ConversationTurnState): void {
    if (!this.hasPending()) {
      return;
    }
    if (latestTurn !== undefined && latestTurn.status === 'ended' && latestTurn.outcome !== undefined) {
      this.completeTurn(latestTurn);
      return;
    }
    if (this.watchedTurnId.length === 0 && this.awaitingActiveCompletion) {
      this.awaitingActiveCompletion = false;
      this.completedTurnId = '__runtime_idle__';
    }
  }

  pauseAutoSend(): void {
    this.watchedTurnId = '';
    this.completedTurnId = '';
    this.awaitingActiveCompletion = false;
  }

  autoSendHead(): LocalPromptDraft | undefined {
    return this.completedTurnId.length > 0 && this.sendingId.length === 0 ? this.drafts[0] : undefined;
  }

  async deliver(id: string, send: (draft: LocalPromptDraft) => Promise<boolean>, errorMessage: string): Promise<boolean> {
    if (this.sendingId.length > 0) {
      return false;
    }
    const index: number = this.drafts.findIndex((draft: LocalPromptDraft) => draft.id === id);
    if (index < 0) {
      return false;
    }
    this.sendingId = id;
    this.completedTurnId = '';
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
      this.pauseAutoSend();
      const restoreAt: number = this.drafts.findIndex((queued: LocalPromptDraft) => before.indexOf(queued) < 0);
      const insertAt: number = restoreAt >= 0 ? restoreAt : this.drafts.length;
      this.drafts = this.drafts.slice(0, insertAt).concat([draft], this.drafts.slice(insertAt));
      this.notice = notice;
    } else if (this.drafts.length === 0) {
      this.pauseAutoSend();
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
