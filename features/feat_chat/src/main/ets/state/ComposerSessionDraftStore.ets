import { QuoteRef } from '@kimi/core_network';
import { ComposerChip } from '../models/ChatComposerModels';

const COMPOSER_DRAFT_LIMIT: number = 24;

export interface ComposerDraftSnapshot {
  draftText: string;
  selectedFiles: string[];
  chips: ComposerChip[];
  quoteRefs?: QuoteRef[];
  quoteComment?: string;
}

function cloneComposerDraft(draft: ComposerDraftSnapshot): ComposerDraftSnapshot {
  return {
    draftText: draft.draftText,
    selectedFiles: draft.selectedFiles.slice(),
    chips: draft.chips.map((chip: ComposerChip) =>
      new ComposerChip(chip.kind, chip.label, chip.value, chip.chipId, chip.badge, chip.size, chip.comment, chip.workspaceId)),
    quoteRefs: draft.quoteRefs?.map((ref: QuoteRef) => new QuoteRef(ref.fullText, ref.source, ref.comment, ref.label)),
    quoteComment: draft.quoteComment
  };
}

export class ComposerSessionDraftStore {
  private readonly entries: Map<string, ComposerDraftSnapshot> = new Map<string, ComposerDraftSnapshot>();
  private readonly activeOwners: Map<string, number> = new Map<string, number>();

  claimOwner(sessionKey: string, ownerId: number): void {
    if (sessionKey.length > 0 && ownerId > 0) {
      this.activeOwners.set(sessionKey, ownerId);
    }
  }

  isOwner(sessionKey: string, ownerId: number): boolean {
    return sessionKey.length > 0 && ownerId > 0 && this.activeOwners.get(sessionKey) === ownerId;
  }

  releaseOwner(sessionKey: string, ownerId: number): void {
    if (this.isOwner(sessionKey, ownerId)) {
      this.activeOwners.delete(sessionKey);
    }
  }

  get(sessionKey: string): ComposerDraftSnapshot | undefined {
    const draft: ComposerDraftSnapshot | undefined = this.entries.get(sessionKey);
    if (draft === undefined) {
      return undefined;
    }
    this.entries.delete(sessionKey);
    this.entries.set(sessionKey, draft);
    return cloneComposerDraft(draft);
  }

  set(sessionKey: string, draft: ComposerDraftSnapshot): void {
    this.entries.delete(sessionKey);
    this.entries.set(sessionKey, cloneComposerDraft(draft));
    if (this.entries.size > COMPOSER_DRAFT_LIMIT) {
      const oldest = this.entries.keys().next();
      if (!oldest.done) {
        this.entries.delete(oldest.value);
      }
    }
  }

  delete(sessionKey: string): void {
    this.entries.delete(sessionKey);
  }

  clearAll(): void {
    this.entries.clear();
    this.activeOwners.clear();
  }
}

const composerSessionDraftStore: ComposerSessionDraftStore = new ComposerSessionDraftStore();
let nextDraftOwnerSeq: number = 0;

export function nextComposerDraftOwnerId(): number {
  nextDraftOwnerSeq += 1;
  return nextDraftOwnerSeq;
}

export function getComposerSessionDraftStore(): ComposerSessionDraftStore {
  return composerSessionDraftStore;
}
