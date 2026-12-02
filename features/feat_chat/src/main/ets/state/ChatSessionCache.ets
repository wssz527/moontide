import { AgentRuntimeState, ConversationTurnState, InteractionState } from '@kimi/core_network';
import { ChatRowModel } from '../models/ChatRowModels';

const CHAT_SESSION_LIMIT: number = 20;

export interface ChatScrollSnapshot {
  atBottom: boolean;
  visibleStartIndex: number;
  unseenNewContent: boolean;
  anchorRowKey: string;
  anchorOffsetRatio: number;
  savedAtMs: number;
}

export interface ChatSessionSnapshot {
  turns: ConversationTurnState[];
  rows: ChatRowModel[];
  hasMoreHistory: boolean;
  runtime: AgentRuntimeState;
  pendingApprovals: InteractionState[];
  pendingQuestions: InteractionState[];
  pendingUnsupportedInteractions?: InteractionState[];
  historyReconcileRevision: number;
  cachedAtMs: number;
}

class ChatSessionCacheEntry {
  readonly targetKey: string;
  snapshot?: ChatSessionSnapshot;
  scroll?: ChatScrollSnapshot;

  constructor(targetKey: string) {
    this.targetKey = targetKey;
  }
}

export class ChatSessionCache {
  private readonly entries: Map<string, ChatSessionCacheEntry> = new Map<string, ChatSessionCacheEntry>();

  get(targetKey: string, sessionId: string): ChatSessionSnapshot | undefined {
    return this.entry(targetKey, sessionId, false)?.snapshot;
  }

  set(targetKey: string, sessionId: string, snapshot: ChatSessionSnapshot): void {
    const entry: ChatSessionCacheEntry = this.ensureEntry(targetKey, sessionId);
    entry.snapshot = snapshot;
  }

  saveScrollState(targetKey: string, sessionId: string, state: ChatScrollSnapshot): void {
    const entry: ChatSessionCacheEntry = this.ensureEntry(targetKey, sessionId);
    entry.scroll = {
      atBottom: state.atBottom,
      visibleStartIndex: state.visibleStartIndex,
      unseenNewContent: state.unseenNewContent,
      anchorRowKey: state.anchorRowKey,
      anchorOffsetRatio: Number.isFinite(state.anchorOffsetRatio) ? Math.max(-2, Math.min(2, state.anchorOffsetRatio)) : 0,
      savedAtMs: state.savedAtMs > 0 ? state.savedAtMs : Date.now()
    };
  }

  getScrollState(targetKey: string, sessionId: string): ChatScrollSnapshot | undefined {
    const state: ChatScrollSnapshot | undefined = this.entry(targetKey, sessionId, false)?.scroll;
    if (state === undefined) {
      return undefined;
    }
    return {
      atBottom: state.atBottom,
      visibleStartIndex: state.visibleStartIndex,
      unseenNewContent: state.unseenNewContent,
      anchorRowKey: state.anchorRowKey,
      anchorOffsetRatio: state.anchorOffsetRatio,
      savedAtMs: state.savedAtMs
    };
  }

  delete(targetKey: string, sessionId: string): void {
    this.entries.delete(`${targetKey}|${sessionId}`);
  }

  clearForSource(targetKey: string): void {
    this.entries.forEach((entry: ChatSessionCacheEntry, key: string) => {
      if (entry.targetKey === targetKey) {
        this.entries.delete(key);
      }
    });
  }

  clearAll(): void {
    this.entries.clear();
  }

  private entry(targetKey: string, sessionId: string, create: boolean): ChatSessionCacheEntry | undefined {
    const key: string = `${targetKey}|${sessionId}`;
    const previous: ChatSessionCacheEntry | undefined = this.entries.get(key);
    if (previous === undefined && !create) {
      return undefined;
    }
    const entry: ChatSessionCacheEntry = previous ?? new ChatSessionCacheEntry(targetKey);
    this.entries.delete(key);
    this.entries.set(key, entry);
    if (this.entries.size > CHAT_SESSION_LIMIT) {
      const oldest = this.entries.keys().next();
      if (!oldest.done) {
        this.entries.delete(oldest.value);
      }
    }
    return entry;
  }

  private ensureEntry(targetKey: string, sessionId: string): ChatSessionCacheEntry {
    return this.entry(targetKey, sessionId, true) as ChatSessionCacheEntry;
  }
}
