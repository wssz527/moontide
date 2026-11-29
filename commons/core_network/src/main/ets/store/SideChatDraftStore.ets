import { DataSourceMode } from '../datasource/IRemoteDataSource';
import { TurnItemState } from '../models/ConversationModels';
import { RelayRegion } from '../models/ProtocolEnvelope';

export interface SideChatCloseTarget {
  mode: DataSourceMode;
  region: RelayRegion;
  deviceId: string;
  hostId: string;
  sessionId: string;
  btwAgentId: string;
}

export interface SideChatDraftEntry extends SideChatCloseTarget {
  items: TurnItemState[];
  draft: string;
  quotedText: string;
  quotedSource: string;
  generating: boolean;
  hasCachedContent: boolean;
  lastBoundarySeen: boolean;
  updatedAtMs: number;
}

export function buildSideChatScopeKey(
  mode: string,
  region: string,
  deviceId: string,
  hostId: string,
  sessionId: string
): string {
  return JSON.stringify([mode.trim().toLowerCase(), region.trim().toLowerCase(),
    deviceId, hostId, sessionId]);
}

function copyDraft(entry: SideChatDraftEntry): SideChatDraftEntry {
  return {
    mode: entry.mode,
    region: entry.region,
    deviceId: entry.deviceId,
    hostId: entry.hostId,
    sessionId: entry.sessionId,
    btwAgentId: entry.btwAgentId,
    items: entry.items.slice(),
    draft: entry.draft,
    quotedText: entry.quotedText,
    quotedSource: entry.quotedSource,
    generating: entry.generating,
    hasCachedContent: entry.hasCachedContent,
    lastBoundarySeen: entry.lastBoundarySeen,
    updatedAtMs: entry.updatedAtMs
  };
}

@ObservedV2
export class SideChatDraftStore {
  @Trace private entries: Map<string, SideChatDraftEntry> = new Map<string, SideChatDraftEntry>();

  get(scopeKey: string): SideChatDraftEntry | undefined {
    const entry: SideChatDraftEntry | undefined = this.entries.get(scopeKey);
    return entry === undefined ? undefined : copyDraft(entry);
  }

  hasCachedContent(scopeKey: string): boolean {
    return this.entries.get(scopeKey)?.hasCachedContent ?? false;
  }

  isGenerating(scopeKey: string): boolean {
    return this.entries.get(scopeKey)?.generating ?? false;
  }

  upsert(entry: SideChatDraftEntry): void {
    this.save(buildSideChatScopeKey(entry.mode, entry.region, entry.deviceId, entry.hostId, entry.sessionId),
      copyDraft(entry));
  }

  setItems(scopeKey: string, items: TurnItemState[]): void {
    const entry: SideChatDraftEntry | undefined = this.get(scopeKey);
    if (entry !== undefined) {
      entry.items = items.slice();
      this.save(scopeKey, entry);
    }
  }

  setGenerating(scopeKey: string, generating: boolean): void {
    const entry: SideChatDraftEntry | undefined = this.get(scopeKey);
    if (entry !== undefined && entry.generating !== generating) {
      entry.generating = generating;
      this.save(scopeKey, entry);
    }
  }

  clear(scopeKey: string): void {
    this.entries.delete(scopeKey);
  }

  takeAllActiveForClose(): SideChatCloseTarget[] {
    const targets: SideChatCloseTarget[] = [];
    this.entries.forEach((entry: SideChatDraftEntry, scopeKey: string): void => {
      if (entry.btwAgentId.length > 0) {
        targets.push({
          mode: entry.mode,
          region: entry.region,
          deviceId: entry.deviceId,
          hostId: entry.hostId,
          sessionId: entry.sessionId,
          btwAgentId: entry.btwAgentId
        });
        this.entries.delete(scopeKey);
      }
    });
    return targets;
  }

  clearAll(): void {
    this.entries.clear();
  }

  private save(scopeKey: string, entry: SideChatDraftEntry): void {
    entry.hasCachedContent = entry.items.length > 0 || entry.draft.trim().length > 0 ||
      entry.quotedText.trim().length > 0;
    entry.updatedAtMs = Date.now();
    this.entries.set(scopeKey, entry);
  }
}
