import { SkillItem } from '@kimi/core_network';

export const SLASH_SKILL_SUGGESTION_LIMIT: number = 6;

export const KEYCODE_DPAD_UP: number = 2012;
export const KEYCODE_DPAD_DOWN: number = 2013;
export const KEYCODE_ENTER: number = 2054;
export const KEYCODE_ESCAPE: number = 2070;
export const KEYCODE_NUMPAD_ENTER: number = 2119;

export type AssistantActionId = 'copy' | 'side_chat' | 'quote' | 'fork';

export interface AssistantFooterActionPlan {
  primary: AssistantActionId[];
  overflow: AssistantActionId[];
}

export function resolveAssistantFooterActions(canFork: boolean): AssistantFooterActionPlan {
  const overflow: AssistantActionId[] = canFork ? ['quote', 'fork'] : ['quote'];
  return {
    primary: ['copy', 'side_chat'],
    overflow: overflow
  };
}

export function shouldWrapCodeFenceLanguage(language: string): boolean {
  const normalized: string = language.trim().toLowerCase();
  return normalized.length === 0 ||
    normalized === 'markdown' ||
    normalized === 'md' ||
    normalized === 'text' ||
    normalized === 'txt' ||
    normalized === 'plain' ||
    normalized === 'plaintext';
}

export interface SlashQueryMatch {
  active: boolean;
  query: string;
  startIndex: number;
  endIndex: number;
}

export function extractActiveSlashQuery(text: string): SlashQueryMatch {
  if (text.length === 0) {
    return { active: false, query: '', startIndex: -1, endIndex: -1 };
  }
  const match: RegExpExecArray | null = /(?:^|[\s])(\/([^\s/]*))$/.exec(text);
  if (match === null) {
    return { active: false, query: '', startIndex: -1, endIndex: -1 };
  }
  const token: string = match[1];
  const query: string = match[2];
  const endIndex: number = text.length;
  const startIndex: number = endIndex - token.length;
  return {
    active: true,
    query: query,
    startIndex: startIndex,
    endIndex: endIndex
  };
}

export function stripSlashQueryFromText(text: string, match: SlashQueryMatch): string {
  if (!match.active || match.startIndex < 0 || match.endIndex > text.length || match.startIndex > match.endIndex) {
    return text;
  }
  const before: string = text.substring(0, match.startIndex);
  const after: string = text.substring(match.endIndex);
  if (before.length === 0) {
    return after.replace(/^\s+/, '');
  }
  if (after.length === 0) {
    return before;
  }
  return `${before}${after}`;
}

export interface SkillHighlightSegment {
  text: string;
  matched: boolean;
}

export function splitHighlightSegments(source: string, query: string): SkillHighlightSegment[] {
  if (source.length === 0) {
    return [];
  }
  const needle: string = query.trim().toLowerCase();
  if (needle.length === 0) {
    return [{ text: source, matched: false }];
  }
  const lower: string = source.toLowerCase();
  const segments: SkillHighlightSegment[] = [];
  let cursor: number = 0;
  while (cursor < source.length) {
    const found: number = lower.indexOf(needle, cursor);
    if (found < 0) {
      segments.push({ text: source.substring(cursor), matched: false });
      break;
    }
    if (found > cursor) {
      segments.push({ text: source.substring(cursor, found), matched: false });
    }
    segments.push({ text: source.substring(found, found + needle.length), matched: true });
    cursor = found + needle.length;
  }
  return segments;
}

export interface RankedSkillSuggestion {
  skill: SkillItem;
  isRecent: boolean;
  nameSegments: SkillHighlightSegment[];
  descriptionSegments: SkillHighlightSegment[];
}

interface ScoredSkillCandidate {
  skill: SkillItem;
  isRecent: boolean;
  recentRank: number;
  matchTier: number;
  originalIndex: number;
}

export function rankAndFilterSkills(
  skills: SkillItem[],
  query: string,
  recentSkillIds: string[],
  limit?: number
): RankedSkillSuggestion[] {
  const needle: string = query.trim().toLowerCase();
  const recentOrder: Map<string, number> = new Map<string, number>();
  for (let i: number = 0; i < recentSkillIds.length; i++) {
    const id: string = recentSkillIds[i];
    if (id.length > 0 && !recentOrder.has(id)) {
      recentOrder.set(id, i);
    }
  }

  const candidates: ScoredSkillCandidate[] = [];
  for (let i: number = 0; i < skills.length; i++) {
    const skill: SkillItem = skills[i];
    const nameLower: string = skill.name.toLowerCase();
    const descLower: string = skill.description.toLowerCase();
    let matchTier: number = 0;
    if (needle.length > 0) {
      if (nameLower === needle) {
        matchTier = 0;
      } else if (nameLower.startsWith(needle)) {
        matchTier = 1;
      } else if (nameLower.indexOf(needle) >= 0) {
        matchTier = 2;
      } else if (descLower.indexOf(needle) >= 0) {
        matchTier = 3;
      } else {
        continue;
      }
    }
    const recentRank: number = recentOrder.get(skill.name) ?? Number.MAX_SAFE_INTEGER;
    candidates.push({
      skill: skill,
      isRecent: recentRank !== Number.MAX_SAFE_INTEGER,
      recentRank: recentRank,
      matchTier: matchTier,
      originalIndex: i
    });
  }

  candidates.sort((a: ScoredSkillCandidate, b: ScoredSkillCandidate): number => {
    if (a.isRecent !== b.isRecent) {
      return a.isRecent ? -1 : 1;
    }
    if (a.isRecent && b.isRecent && a.recentRank !== b.recentRank) {
      return a.recentRank - b.recentRank;
    }
    if (a.matchTier !== b.matchTier) {
      return a.matchTier - b.matchTier;
    }
    return a.originalIndex - b.originalIndex;
  });

  const capped: ScoredSkillCandidate[] = limit !== undefined && limit > 0
    ? candidates.slice(0, limit)
    : candidates;

  const result: RankedSkillSuggestion[] = [];
  for (let i: number = 0; i < capped.length; i++) {
    const item: ScoredSkillCandidate = capped[i];
    result.push({
      skill: item.skill,
      isRecent: item.isRecent,
      nameSegments: splitHighlightSegments(item.skill.name, query),
      descriptionSegments: splitHighlightSegments(item.skill.description, query)
    });
  }
  return result;
}

export function stepSlashHighlightIndex(currentIndex: number, count: number, delta: number): number {
  if (count <= 0) {
    return 0;
  }
  const normalized: number = ((currentIndex + delta) % count + count) % count;
  return normalized;
}

export function isSoftKeyboardCompressed(stageHeightVp: number, windowHeightVp: number): boolean {
  return stageHeightVp > 0 && windowHeightVp > 0 && (windowHeightVp - stageHeightVp) > 180;
}

export function shouldHideAmbientChatStrips(
  slashOverlayOpen: boolean,
  stageHeightVp: number,
  windowHeightVp: number
): boolean {
  if (slashOverlayOpen) {
    return true;
  }
  return isSoftKeyboardCompressed(stageHeightVp, windowHeightVp) && stageHeightVp < 360;
}

export function computeSlashOverlayScrollMaxHeight(
  stageHeightVp: number,
  topReserveVp: number,
  compactHeight: boolean,
  hasTopChips: boolean
): number {
  const baseMax: number = compactHeight ? 168 : 228;
  if (stageHeightVp <= 0) {
    return baseMax;
  }
  const usableVp: number = stageHeightVp - Math.max(0, topReserveVp);
  const reservedVp: number = hasTopChips ? 204 : 176;
  const availableForList: number = usableVp - reservedVp;
  if (availableForList >= baseMax) {
    return baseMax;
  }
  return Math.max(56, Math.floor(availableForList));
}

export const APPROVAL_DOCK_MAX_HEIGHT_COMPACT_VP: number = 232;
export const APPROVAL_DOCK_MAX_HEIGHT_REGULAR_VP: number = 380;

export function computeApprovalDockMaxHeight(
  stageHeightVp: number,
  windowHeightVp: number,
  topReserveVp: number,
  compactHeight: boolean,
  hasFeedbackOrCustomInput: boolean
): number {
  const baseMax: number = compactHeight
    ? APPROVAL_DOCK_MAX_HEIGHT_COMPACT_VP
    : APPROVAL_DOCK_MAX_HEIGHT_REGULAR_VP;
  if (!isSoftKeyboardCompressed(stageHeightVp, windowHeightVp)) {
    return baseMax;
  }
  const usableVp: number = stageHeightVp - Math.max(0, topReserveVp);
  const composerReserveVp: number = hasFeedbackOrCustomInput ? 136 : 164;
  const availableVp: number = Math.floor(usableVp - composerReserveVp);
  return Math.min(baseMax, Math.max(104, availableVp));
}

export function computeComposerSheetMaxHeight(
  stageHeightVp: number,
  windowHeightVp: number,
  isPopover: boolean
): number {
  const baseMax: number = Math.floor(windowHeightVp * (isPopover ? 0.66 : 0.86));
  if (!isSoftKeyboardCompressed(stageHeightVp, windowHeightVp)) {
    return baseMax;
  }
  const compressedCap: number = Math.max(180, Math.floor(stageHeightVp - (isPopover ? 24 : 12)));
  return Math.min(baseMax, compressedCap);
}
