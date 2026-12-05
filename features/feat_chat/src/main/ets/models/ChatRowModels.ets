import {
  ActivatedSkillRef,
  ConversationTurnState,
  extractSubagentRefsFromToolOutput,
  InjectedChatPrompt,
  injectedTaskSeverity,
  MessageAttachment,
  PlanReviewDisplay,
  SmartUiPayload,
  extractSmartUiFromToolDisplay,
  readSmartUiDisplayKind,
  QuoteRef,
  SessionMentionRef,
  chatMarkdownFilePath,
  normalizeChatMarkdownTarget,
  parseQuoteRefs,
  parseSessionMentionRefs,
  sanitizeComposerProtocolText,
  scanChatMarkdownLinks,
  stripQuoteMarkers,
  stripSessionMentionMarkers,
  SystemItemKind,
  TaskOutcome,
  TaskState,
  TaskStatus,
  ToolCallAgentRef,
  ToolCallMedia,
  ToolCallStage,
  TurnItemState,
  TurnEndReason,
  TurnOutcome,
  TurnStatus,
  UserMessageOrigin,
  UserMessageOriginKind,
  UserMessagePlacement,
  unwrapInjectedChatPrompt
} from '@kimi/core_network';
import {
  ChatContextImageItem,
  ContextImageGallerySelection,
  collectGalleryImages,
  contextImageCanonicalKey,
  dedupeContextImages,
  extractAttachmentImages,
  extractMarkdownImages,
  extractToolMediaImages,
  resolveGallerySelection
} from './ChatContextImages';
import { chatNotificationTitle } from './ChatQuoteModels';
import {
  ChatToolPresentation,
  ToolAgentCallDetail,
  ToolSkillCallDetail,
  ToolTodoEntry,
  isNotifyUserTool,
  presentChatTool
} from './ChatToolPresentation';

export type ChatRowKind =
  | 'user_message'
  | 'assistant_message'
  | 'reasoning'
  | 'tool_call'
  | 'tool_group'
  | 'progress'
  | 'notification'
  | 'system'
  | 'error';

export type NoticeSeverity = 'info' | 'warning' | 'error';

// Mentions are separated by any whitespace (newlines and tabs included), so a prompt line that
// pastes several `@path` references still resolves each one. A bare root file such as `@AGENTS.md`
// qualifies by shape, and the result is serialised back as `@path` by the composer.
export function extractMentionPaths(text: string): string[] {
  const paths: string[] = [];
  if (text.length === 0) {
    return paths;
  }
  const tokens: string[] = splitOnWhitespace(text);
  for (let i = 0; i < tokens.length; i++) {
    const token: string = tokens[i];
    if (token.length < 2 || token.charAt(0) !== '@') {
      continue;
    }
    const cleaned: string = stripTrailingPunctuation(token.substring(1));
    if (cleaned.length === 0 || paths.indexOf(cleaned) >= 0) {
      continue;
    }
    if (looksLikePath(cleaned)) {
      paths.push(cleaned);
    }
  }
  if (text.indexOf('](') >= 0) {
    for (const link of scanChatMarkdownLinks(text)) {
      const path: string = chatMarkdownFilePath(normalizeChatMarkdownTarget(link.target));
      if (!link.isImage && path.length > 0 && paths.indexOf(path) < 0) {
        paths.push(path);
      }
    }
  }
  return paths;
}

// CJK prose glued to a mention has no space delimiter, so the path shape decides where it ends: the
// candidate must end at a path-like character. A trailing `，还有` is cut, while `文件.md` survives.
function looksLikePath(candidate: string): boolean {
  if (candidate.length === 0 || candidate.charAt(candidate.length - 1) === '/') {
    return false;
  }
  if (candidate.indexOf('/') < 0 && !hasFileExtension(candidate)) {
    return false;
  }
  return pathEndIndex(candidate) === candidate.length;
}

// A bare root file such as `@AGENTS.md` has no slash, so its last dot segment must look like a real
// extension: it starts with a letter and stays within 8 chars. That accepts `json5` while still
// rejecting a version mention such as `@v1.2.3` (whose last segment starts with a digit).
function hasFileExtension(candidate: string): boolean {
  const dot: number = candidate.lastIndexOf('.');
  if (dot <= 0) {
    return false;
  }
  const extLength: number = candidate.length - dot - 1;
  if (extLength <= 0 || extLength > 8) {
    return false;
  }
  const ext: string = candidate.substring(dot + 1);
  const first: number = ext.charCodeAt(0);
  const startsWithLetter: boolean = (first >= 65 && first <= 90) || (first >= 97 && first <= 122);
  if (!startsWithLetter) {
    return false;
  }
  for (let i = 1; i < ext.length; i++) {
    const code: number = ext.charCodeAt(i);
    const isAlnum: boolean = (code >= 48 && code <= 57) || (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122);
    if (!isAlnum) {
      return false;
    }
  }
  return true;
}

function isPathChar(ch: string): boolean {
  const code: number = ch.charCodeAt(0);
  const isAsciiAlnum: boolean = (code >= 48 && code <= 57) || (code >= 65 && code <= 90) ||
    (code >= 97 && code <= 122);
  return isAsciiAlnum || ch === '/' || ch === '.' || ch === '_' || ch === '-' || ch === '~' ||
    ch === '+' || ch === '@' || ch === '#' || ch === '$';
}

// Returns the exclusive end of the leading path-shaped run.
function pathEndIndex(candidate: string): number {
  let end: number = 0;
  while (end < candidate.length && isPathChar(candidate.charAt(end))) {
    end += 1;
  }
  return end;
}

function stripTrailingPunctuation(value: string): string {
  const end: number = pathEndIndex(value);
  let trimmedEnd: number = end;
  while (trimmedEnd > 0) {
    const ch: string = value.charAt(trimmedEnd - 1);
    if (ch === '.' || ch === ')' || ch === '\'' || ch === '"') {
      trimmedEnd -= 1;
      continue;
    }
    break;
  }
  return value.substring(0, trimmedEnd);
}

// The composer appends `@path` lines after the typed body. Their chips already summarise the same
// files, so the bubble drops whole trailing lines that consist only of mentions.
function dropTrailingMentionLines(text: string, mentions: string[]): string {
  if (text.length === 0 || mentions.length === 0) {
    return text;
  }
  const lines: string[] = text.split('\n');
  let end: number = lines.length;
  while (end > 0) {
    const tokens: string[] = splitOnWhitespace(lines[end - 1]);
    if (tokens.length === 0) {
      end -= 1;
      continue;
    }
    let allMentions: boolean = true;
    for (let i = 0; i < tokens.length; i++) {
      const token: string = tokens[i];
      if (token.length < 2 || token.charAt(0) !== '@' ||
        mentions.indexOf(stripTrailingPunctuation(token.substring(1))) < 0) {
        allMentions = false;
        break;
      }
    }
    if (!allMentions) {
      break;
    }
    end -= 1;
  }
  if (end === lines.length) {
    return text;
  }
  return lines.slice(0, end).join('\n').trim();
}

function splitOnWhitespace(text: string): string[] {
  const tokens: string[] = [];
  let current: string = '';
  for (let i = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    const isSpace: boolean = ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' ||
      ch === '\f' || ch === '\v' || ch === '\u00A0' || ch === '\u3000';
    if (isSpace) {
      if (current.length > 0) {
        tokens.push(current);
        current = '';
      }
      continue;
    }
    current += ch;
  }
  if (current.length > 0) {
    tokens.push(current);
  }
  return tokens;
}

@ObservedV2
export class ChatRowModel {
  @Trace rowKey: string = '';
  @Trace sessionId: string = '';
  @Trace hostId: string = '';
  @Trace kind: ChatRowKind = 'assistant_message';
  @Trace turnId: string = '';
  @Trace itemId: string = '';
  @Trace ordinal: number = 0;
  // Engine-owned turn number. It is the only correct value for history forks because `ordinal`
  // also counts local system turns such as compaction markers.
  @Trace turnNumber: number = -1;
  @Trace createdAt: string = '';

  @Trace text: string = '';
  @Trace displayText: string = '';
  @Trace quoteCount: number = 0;
  private composerDisplayText: string = '';
  // Bumped on every streamed text delta. Text-bearing cards key their rebuilt line model on this
  // counter so ArkUI can never reuse nodes computed from an older buffer.
  @Trace textRevision: number = 0;
  @Trace status: TurnStatus = 'ended';
  @Trace outcome?: TurnOutcome;
  @Trace durationMs?: number;
  @Trace reasoningStartedMs: number = 0;
  @Trace reasoningStoppedMs: number = 0;
  @Trace isStreamingTail: boolean = false;

  // Protocol value is 'opener' | 'steer'; a queued prompt that is later delivered becomes 'opener'.
  @Trace placement: UserMessagePlacement = 'opener';
  @Trace originKind: UserMessageOriginKind = 'user';
  @Trace originLabel: string = '';
  @Trace skillNames: string[] = [];
  @Trace fileMentions: string[] = [];
  @Trace sessionMentions: SessionMentionRef[] = [];
  @Trace attachmentNames: string[] = [];
  @Trace contextImages: ChatContextImageItem[] = [];
  private rawAttachments: MessageAttachment[] = [];
  private rawMedia: ToolCallMedia[] = [];

  @Trace reasoningExpanded: boolean = false;
  @Trace reasoningUserToggled: boolean = false;

  @Trace toolName: string = '';
  @Trace toolStage: ToolCallStage = 'input';
  @Trace toolInput: string = '';
  @Trace toolSummary: string = '';
  @Trace progressTitle: string = '';
  @Trace progressMessage: string = '';
  @Trace progressRevision: number = 0;
  @Trace toolOutput: string = '';
  @Trace liveOutput: string = '';
  @Trace toolError: string = '';
  @Trace toolNote: string = '';
  @Trace filePath: string = '';
  @Trace additions?: number;
  @Trace deletions?: number;
  @Trace hasFileCard: boolean = false;
  @Trace hasDiff: boolean = false;
  @Trace ownsFileTransition: boolean = false;
  @Trace ownsDiffTransition: boolean = false;
  @Trace subagentLabel: string = '';
  @Trace subagentRefCount: number = 0;
  @Trace subagentRefs: ToolCallAgentRef[] = [];
  @Trace primarySubagentId: string = '';
  @Trace primarySubagentTaskId: string = '';
  @Trace taskId: string = '';
  @Trace interactionId: string = '';
  @Trace planReview?: PlanReviewDisplay;
  @Trace planSelectedLabel: string = '';
  @Trace displayRawJson: string = '';
  @Trace itemDisplayKind: string = '';
  @Trace todoItems: ToolTodoEntry[] = [];
  @Trace agentCall?: ToolAgentCallDetail;
  @Trace skillCall?: ToolSkillCallDetail;
  @Trace rawType: string = '';
  @Trace rawItemJson: string = '';

  @Trace inputRawJson: string = '';

  // A `tool_group` row owns the tool rows of one uninterrupted run. The children are the very same
  // row instances the controller indexes, so a streamed delta still lands on the child, and the
  // expansion state lives here so a list rebuild never loses what the reader opened.
  @Trace groupChildren: ChatRowModel[] = [];
  @Trace groupExpanded: boolean = false;
  @Trace groupUserToggled: boolean = false;

  @Trace severity: NoticeSeverity = 'info';
  @Trace systemKind?: SystemItemKind;
  @Trace noticeTitle: string = '';
  @Trace diagnostic: string = '';

  @Trace turnCompleted: boolean = false;
  @Trace turnPromptText: string = '';
  @Trace isTailAssistant: boolean = false;
  @Trace roundCopyText: string = '';
  @Trace forkTurnNumber: number = -1;
  @Trace canForkFromTurn: boolean = false;

  get displayKind(): string {
    if (this.displayRawJson.length > 0) {
      const fromRaw: string = readSmartUiDisplayKind(this.displayRawJson);
      if (fromRaw.length > 0) {
        return fromRaw;
      }
    }
    if (this.itemDisplayKind.length > 0) {
      return this.itemDisplayKind;
    }
    return this.planReview?.kind ?? '';
  }

  get smartUiPayload(): SmartUiPayload | undefined {
    if (this.rawType.length > 0) {
      return { kind: 'unknown_turn_item', title: this.rawType, source: this.text, rawJson: this.rawItemJson,
        sessionId: this.sessionId, interactionId: this.interactionId };
    }
    const payload: SmartUiPayload | null = extractSmartUiFromToolDisplay(this.displayKind, this.displayRawJson,
      this.sessionId, this.interactionId);
    if (payload?.kind === 'plan_review' && this.planReview !== undefined) {
      payload.source = this.planReview.plan;
    }
    return payload ?? undefined;
  }

  get isRunning(): boolean {
    return this.status === 'running';
  }

  get hasSubagent(): boolean {
    return this.subagentLabel.length > 0;
  }

  get hasProgressContent(): boolean {
    return this.progressTitle.length > 0 || this.progressMessage.length > 0;
  }

  get hasToolSummary(): boolean {
    return this.toolSummary.length > 0;
  }

  get hasUserMessageBody(): boolean {
    return this.displayText.length > 0 ||
      this.quoteCount > 0 ||
      this.contextImages.length > 0 ||
      this.attachmentNames.length > 0 ||
      this.fileMentions.length > 0 ||
      this.sessionMentions.length > 0 ||
      this.skillNames.length > 0;
  }

  get isGoalContinuationMarker(): boolean {
    return this.kind === 'user_message' && this.originKind === 'goal' && !this.hasUserMessageBody;
  }

  get fileTransitionId(): string {
    return this.filePath.length > 0 ? `kimi_file_${this.filePath}` : '';
  }

  get diffTransitionId(): string {
    return this.filePath.length > 0 ? `kimi_diff_${this.filePath}` : '';
  }

  get fileTransitionKey(): string {
    return this.ownsFileTransition ? this.fileTransitionId : `${this.rowKey}::file-noop`;
  }

  get diffTransitionKey(): string {
    return this.ownsDiffTransition ? this.diffTransitionId : `${this.rowKey}::diff-noop`;
  }

  get shortFileName(): string {
    if (this.filePath.length === 0) {
      return '';
    }
    const segments: string[] = this.filePath.split('/');
    return segments.length > 0 ? segments[segments.length - 1] : this.filePath;
  }

  finalText?: string;
  finalInputText?: string;
  finalOutput?: string;

  applyItem(item: TurnItemState, keepStream: boolean = false, finalFrame: boolean = false): void {
    if (finalFrame) {
      if (item.textPresent || item.text.length > 0) {
        this.finalText = item.text;
      }
      if (item.inputTextPresent || item.inputText.length > 0) {
        this.finalInputText = item.inputText;
      }
      if (item.outputPresent || item.output.length > 0) {
        this.finalOutput = item.output;
      }
    }
    const previousText: string = this.text;
    const previousOutput: string = this.toolOutput;
    const wasEnded: boolean = this.status === 'ended';
    const keepShorterText: boolean = wasEnded && !finalFrame &&
      (item.status !== 'ended' || item.text.length > 0);
    const keepShorterInput: boolean = wasEnded && !finalFrame &&
      (item.status !== 'ended' || item.inputText.length > 0);
    const keepShorterOutput: boolean = wasEnded && !finalFrame &&
      (item.status !== 'ended' || item.output.length > 0);
    this.itemId = item.itemId;
    const injected: InjectedChatPrompt | undefined = readUnmappedPrompt(item);
    this.kind = injected?.kind === 'task' ? 'notification' : mapItemKind(item);
    this.text = injected?.text ?? this.finalText ??
      (keepStream && (keepShorterText || !item.textPresent) && item.text.length < previousText.length
        ? previousText : item.text);
    // A stale snapshot must never resurrect a row the stream already closed: an ended item stays
    // ended, while a running row still accepts the terminal state from any frame.
    if (!(keepStream && this.status === 'ended' && item.status === 'running')) {
      this.status = item.status;
    }
    if (item.outcome !== undefined || !keepStream) {
      this.outcome = item.outcome;
    }
    this.createdAt = item.createdAt;
    this.durationMs = item.durationMs ?? (keepStream ? this.durationMs : undefined);
    if (this.kind === 'reasoning') {
      const startedMs: number = Date.parse(item.startedAt || item.createdAt);
      if (Number.isFinite(startedMs)) {
        this.reasoningStartedMs = startedMs;
      }
      const endedMs: number = Date.parse(item.endedAt);
      if (Number.isFinite(endedMs)) {
        this.reasoningStoppedMs = endedMs;
      }
    }
    this.placement = item.placement ?? (keepStream ? this.placement : 'opener');
    this.toolName = item.toolName.length > 0 ? item.toolName : (keepStream ? this.toolName : '');
    this.toolStage = item.stage ?? this.toolStage;
    this.toolInput = this.finalInputText ??
      (keepStream && (keepShorterInput || !item.inputTextPresent) && item.inputText.length < this.toolInput.length
        ? this.toolInput : item.inputText);
    this.toolOutput = this.finalOutput ??
      (keepStream && (keepShorterOutput || !item.outputPresent) && item.output.length < previousOutput.length
        ? previousOutput : item.output);
    if (this.finalOutput !== undefined || item.output.length > previousOutput.length) {
      this.liveOutput = '';
    }
    this.toolError = item.error;
    this.toolNote = item.note;
    this.taskId = item.taskId.length > 0 ? item.taskId : (keepStream ? this.taskId : '');
    this.interactionId = item.interactionId.length > 0 ? item.interactionId : (keepStream ? this.interactionId : '');
    this.displayRawJson = item.displayRawJson.length > 0 ? item.displayRawJson : (keepStream ? this.displayRawJson : '');
    this.itemDisplayKind = item.displayKind.length > 0 ? item.displayKind : (keepStream ? this.itemDisplayKind : '');
    this.rawType = item.rawType || (keepStream ? this.rawType : '');
    this.rawItemJson = item.rawItemJson || (keepStream ? this.rawItemJson : '');
    this.inputRawJson = item.inputRawJson.length > 0 ? item.inputRawJson : (keepStream ? this.inputRawJson : '');
    if (item.planReview !== undefined || !keepStream) {
      this.planReview = item.planReview;
    }
    if (injected?.kind === 'task') {
      const type: string = injected.notificationType ?? '';
      this.noticeTitle = chatNotificationTitle(type);
      this.severity = injectedTaskSeverity(type);
    } else if (item.type === 'notification') {
      this.noticeTitle = item.notificationType.length > 0
        ? chatNotificationTitle(item.notificationType, item.notificationTitle) : item.notificationTitle;
      this.text = item.notificationBody.length > 0 ? item.notificationBody : item.text;
      this.severity = item.notificationSeverity ?? 'info';
    } else if (item.type === 'system') {
      if (!keepStream || item.systemKind !== undefined) {
        this.systemKind = item.systemKind;
        this.noticeTitle = item.rawType || this.resolveSystemTitle(item);
      }
      if (item.compactionSummary.length > 0) {
        this.text = item.compactionSummary;
      }
    }
    if (injected !== undefined || !keepStream || item.displayText.length > 0 || item.type === 'notification') {
      this.composerDisplayText = injected?.text ?? item.displayText;
    }
    this.resolveDisplayText();
    if (!keepStream || item.skills.length > 0) {
      this.skillNames = this.collectSkillNames(item.skills);
    }
    if (injected?.kind === 'skill' && injected.skillName && this.skillNames.length === 0) {
      this.skillNames = [injected.skillName];
    }
    if (!keepStream || item.attachments.length > 0) {
      this.attachmentNames = this.collectAttachmentNames(item.attachments);
      this.rawAttachments = item.attachments.slice();
    }
    if (!keepStream || item.media.length > 0) {
      this.rawMedia = item.media.slice();
    }
    let origin: UserMessageOrigin | undefined = item.origin;
    if (injected?.kind === 'cron') {
      origin = { kind: 'cron', schedule: injected.schedule || undefined };
    } else if (injected?.kind === 'skill') {
      origin = { kind: 'skill', name: injected.skillName || undefined, args: injected.args || undefined };
    }
    this.originKind = origin?.kind ?? 'user';
    this.originLabel = this.resolveOriginLabel(origin);
    if (this.text !== previousText) {
      this.textRevision += 1;
    }
    if (item.type === 'tool_call') {
      this.refreshToolPresentation();
      const effectiveRefs: ToolCallAgentRef[] = item.agentRefs.length > 0
        ? item.agentRefs
        : extractSubagentRefsFromToolOutput(item.toolName, item.output, item.taskId);
      if (!keepStream || effectiveRefs.length > 0) {
        this.setSubagentRefs(effectiveRefs);
      }
    }
    this.refreshContextImages();
  }

  // Only a trace that was actually running in this session has a real stop instant. A reasoning item
  // that arrives already ended carries no `duration_ms` and no `ended_at`; stamping `Date.now()` here
  // would turn the wall-clock gap into a fake multi-hour "已思考 Ns".
  setStreamingTail(active: boolean): void {
    const wasActive: boolean = this.isStreamingTail;
    this.isStreamingTail = active;
    if (this.kind !== 'reasoning') {
      return;
    }
    if (active) {
      if (this.reasoningStartedMs === 0) {
        this.reasoningStartedMs = Date.now();
      }
      return;
    }
    if (wasActive && this.reasoningStartedMs > 0 && this.reasoningStoppedMs === 0) {
      this.reasoningStoppedMs = Date.now();
    }
  }

  setToolMedia(media: ToolCallMedia[]): void {
    this.rawMedia = media.slice();
    this.refreshContextImages();
  }

  refreshContextImages(): void {
    const collected: ChatContextImageItem[] = [];
    const prefix: string = this.rowKey.length > 0 ? this.rowKey : (this.itemId.length > 0 ? this.itemId : 'row');
    const attImages: ChatContextImageItem[] = extractAttachmentImages(
      this.rawAttachments, this.sessionId, this.hostId, `${prefix}-att`
    );
    for (const image of attImages) {
      collected.push(image);
    }
    if (this.rawMedia.length > 0) {
      const mediaImages: ChatContextImageItem[] = extractToolMediaImages(
        this.rawMedia, this.sessionId, this.hostId, `${prefix}-media`
      );
      for (let i = 0; i < mediaImages.length; i++) {
        collected.push(mediaImages[i]);
      }
    }
    let bodyText: string = '';
    if (this.kind === 'progress') {
      bodyText = this.progressMessage;
    } else if (this.kind === 'user_message') {
      bodyText = this.displayText;
      if (this.text !== bodyText) {
        const rawImages: ChatContextImageItem[] = extractMarkdownImages(
          this.text, this.sessionId, this.hostId, `${prefix}-raw-md`, attImages
        );
        for (const image of rawImages) {
          if (image.sourceKind === 'uploaded') {
            collected.push(image);
          }
        }
      }
    } else if (this.kind === 'assistant_message' || this.kind === 'notification') {
      bodyText = this.text;
    }
    if (bodyText.indexOf('![') >= 0) {
      const mdImages: ChatContextImageItem[] = extractMarkdownImages(
        bodyText, this.sessionId, this.hostId, `${prefix}-md`, attImages
      );
      for (let i = 0; i < mdImages.length; i++) {
        collected.push(mdImages[i]);
      }
    }
    const next: ChatContextImageItem[] = dedupeContextImages(collected);
    if (!sameContextImageList(this.contextImages, next)) {
      this.contextImages = next;
    }
  }

  get combinedOutput(): string {
    if (this.liveOutput.length === 0) {
      return this.toolOutput;
    }
    if (this.toolOutput.length === 0) {
      return this.liveOutput;
    }
    return `${this.toolOutput}\n${this.liveOutput}`;
  }

  private resolveDisplayText(): void {
    const quotes: QuoteRef[] = parseQuoteRefs(this.text);
    this.quoteCount = quotes.length;
    const mentions: SessionMentionRef[] = parseSessionMentionRefs(this.text);
    this.sessionMentions = mentions;
    if (this.kind !== 'user_message') {
      this.displayText = this.composerDisplayText || (quotes.length > 0 ? stripQuoteMarkers(this.text) : this.text);
      this.fileMentions = extractMentionPaths(this.displayText);
      return;
    }
    const withoutQuotes: string = quotes.length > 0 ? stripQuoteMarkers(this.text) : this.text;
    const raw: string = mentions.length > 0 ? stripSessionMentionMarkers(withoutQuotes) : withoutQuotes;
    const preferred: string = sanitizeComposerProtocolText(stripQuoteMarkers(this.composerDisplayText));
    this.displayText = preferred || sanitizeComposerProtocolText(raw);
    this.fileMentions = extractMentionPaths(raw);
    for (const path of extractMentionPaths(preferred)) {
      if (this.fileMentions.indexOf(path) < 0) {
        this.fileMentions.push(path);
      }
    }
    this.displayText = dropTrailingMentionLines(this.displayText, this.fileMentions);
  }

  refreshToolPresentation(): void {
    const presentation: ChatToolPresentation = presentChatTool(this.toolName, this.toolInput, this.inputRawJson,
      this.displayRawJson, this.status === 'ended' && this.outcome === 'completed');
    if (this.kind === 'tool_call' || this.kind === 'progress') {
      const nextKind: ChatRowKind = isNotifyUserTool(this.toolName) ? 'progress' : 'tool_call';
      if (this.kind !== nextKind) {
        this.kind = nextKind;
      }
    }
    if (this.progressTitle !== presentation.title || this.progressMessage !== presentation.message) {
      this.progressTitle = presentation.title;
      this.progressMessage = presentation.message;
      this.progressRevision += 1;
    }
    if (this.toolSummary !== presentation.summary) {
      this.toolSummary = presentation.summary;
    }
    if (this.filePath !== presentation.path) {
      this.filePath = presentation.path;
    }
    if (this.additions !== presentation.additions) {
      this.additions = presentation.additions;
    }
    if (this.deletions !== presentation.deletions) {
      this.deletions = presentation.deletions;
    }
    if (this.hasFileCard !== presentation.hasFileCard) {
      this.hasFileCard = presentation.hasFileCard;
    }
    if (this.hasDiff !== presentation.hasDiff) {
      this.hasDiff = presentation.hasDiff;
    }
    if (this.todoItems.length > 0 || presentation.todoItems.length > 0) {
      this.todoItems = presentation.todoItems;
    }
    if (this.agentCall !== undefined || presentation.agentCall !== undefined) {
      this.agentCall = presentation.agentCall;
    }
    if (this.skillCall !== undefined || presentation.skillCall !== undefined) {
      this.skillCall = presentation.skillCall;
    }
    if (this.kind === 'progress' && (this.progressMessage.indexOf('![') >= 0 || this.contextImages.length > 0)) {
      this.refreshContextImages();
    }
  }

  setSubagentRefs(refs: ToolCallAgentRef[]): void {
    this.subagentRefCount = refs.length;
    this.resolveSubagent(refs);
  }

  // Compaction and fork boundaries carry their own labels; the summary text stays in `text`.
  private resolveSystemTitle(item: TurnItemState): string {
    if (item.systemKind === 'compaction') {
      const trigger: string = item.compactionTrigger === 'auto' ? '已自动压缩上下文' : '已压缩上下文';
      const before: number = item.tokensBefore ?? 0;
      const after: number = item.tokensAfter ?? 0;
      if (before > 0 && item.tokensAfter !== undefined) {
        const saved: number = Math.max(0, Math.round((1 - after / before) * 100));
        return `${trigger} · ${before} → ${after} tokens（节省 ${saved}%）`;
      }
      return trigger;
    }
    if (item.systemKind === 'fork_boundary') {
      return item.forkSource === 'btw' ? '侧边提问分叉边界' : '会话分叉边界';
    }
    return '系统事件';
  }

  private collectSkillNames(skills: ActivatedSkillRef[]): string[] {
    const names: string[] = [];
    for (let i = 0; i < skills.length; i++) {
      if (skills[i].name.length > 0) {
        names.push(skills[i].name);
      }
    }
    return names;
  }

  private collectAttachmentNames(attachments: MessageAttachment[]): string[] {
    const names: string[] = [];
    for (let i = 0; i < attachments.length; i++) {
      const name: string = attachments[i].name ?? attachments[i].mediaType ?? '附件';
      names.push(name);
    }
    return names;
  }

  private resolveOriginLabel(origin: UserMessageOrigin | undefined): string {
    if (origin === undefined) {
      return '';
    }
    switch (origin.kind) {
      case 'skill':
        return `技能 · ${origin.name ?? 'skill'}`;
      case 'plugin_command':
        return `插件命令 · ${origin.command ?? 'command'}`;
      case 'cron':
        return `定时任务${origin.schedule !== undefined ? ` · ${origin.schedule}` : ''}`;
      case 'hook':
        return `Hook · ${origin.hookEvent ?? 'event'}`;
      case 'goal':
        return 'Goal 目标续跑';
      case 'retry':
        return '自动重试';
      case 'system':
        return '系统触发';
      default:
        return '';
    }
  }

  private resolveSubagent(refs: ToolCallAgentRef[]): void {
    this.subagentRefs = refs.slice();
    if (refs.length === 0) {
      this.subagentLabel = '';
      this.primarySubagentId = '';
      this.primarySubagentTaskId = '';
      return;
    }
    const ref: ToolCallAgentRef = refs[0];
    this.primarySubagentId = ref.agentId;
    this.primarySubagentTaskId = ref.taskId ?? this.taskId;
    if (ref.swarmIndex !== undefined) {
      this.subagentLabel = `Swarm #${ref.swarmIndex + 1}`;
      return;
    }
    this.subagentLabel = ref.role === 'member' ? 'Swarm 成员' : '子代理';
  }
}

@ObservedV2
export class ChatSubagentSummary {
  @Trace agentId: string = '';
  @Trace taskId: string = '';
  @Trace title: string = '';
  @Trace status: TaskStatus = 'ended';
  @Trace outcome?: TaskOutcome;
  @Trace phase: string = '';
  @Trace model: string = '';
  @Trace detached: boolean = false;
  @Trace startedAt: string = '';
  @Trace endedAt: string = '';
  @Trace swarmIndex?: number;

  get isRunning(): boolean {
    return this.status === 'running';
  }
}

export function shortSubagentModel(model: string): string {
  const trimmed: string = model.trim();
  if (trimmed.length === 0) {
    return '';
  }
  const slash: number = trimmed.lastIndexOf('/');
  return slash >= 0 && slash + 1 < trimmed.length ? trimmed.substring(slash + 1) : trimmed;
}

function subagentTimestampMs(summary: ChatSubagentSummary): number {
  const raw: string = summary.startedAt.length > 0 ? summary.startedAt : summary.endedAt;
  const parsed: number = raw.length > 0 ? Date.parse(raw) : NaN;
  return Number.isFinite(parsed) ? parsed : 0;
}

export function buildChatSubagentSummaries(
  tasks: TaskState[],
  existing: ChatSubagentSummary[] = []
): ChatSubagentSummary[] {
  const prevByAgent: Map<string, ChatSubagentSummary> = new Map<string, ChatSubagentSummary>();
  for (let i: number = 0; i < existing.length; i++) {
    prevByAgent.set(existing[i].agentId, existing[i]);
  }
  const deduped: Map<string, ChatSubagentSummary> = new Map<string, ChatSubagentSummary>();
  const order: Map<string, number> = new Map<string, number>();
  for (let i: number = 0; i < tasks.length; i++) {
    const task: TaskState = tasks[i];
    if (task.kind !== 'subagent' || task.childAgentId.length === 0) {
      continue;
    }
    const agentId: string = task.childAgentId;
    const prev: ChatSubagentSummary | undefined = deduped.get(agentId);
    if (prev !== undefined && prev.isRunning && task.status !== 'running') {
      continue;
    }
    const entry: ChatSubagentSummary = prev ?? prevByAgent.get(agentId) ?? new ChatSubagentSummary();
    entry.agentId = agentId;
    entry.taskId = task.taskId;
    entry.title = task.description.trim().length > 0 ? task.description.trim() : agentId;
    entry.status = task.status;
    entry.outcome = task.outcome;
    entry.phase = task.phase ?? '';
    entry.model = task.model ?? '';
    entry.detached = task.detached;
    entry.startedAt = task.startedAt;
    entry.endedAt = task.endedAt;
    entry.swarmIndex = task.swarmIndex;
    deduped.set(agentId, entry);
    order.set(agentId, i);
  }
  const list: ChatSubagentSummary[] = Array.from(deduped.values());
  list.sort((left: ChatSubagentSummary, right: ChatSubagentSummary): number => {
    if (left.isRunning !== right.isRunning) {
      return left.isRunning ? -1 : 1;
    }
    const timeDiff: number = subagentTimestampMs(right) - subagentTimestampMs(left);
    if (timeDiff !== 0) {
      return timeDiff;
    }
    return (order.get(right.agentId) ?? 0) - (order.get(left.agentId) ?? 0);
  });
  return list;
}

function sameContextImageList(left: ChatContextImageItem[], right: ChatContextImageItem[]): boolean {
  if (left.length !== right.length) {
    return false;
  }
  for (let i = 0; i < left.length; i++) {
    const a: ChatContextImageItem = left[i];
    const b: ChatContextImageItem = right[i];
    if (a.id !== b.id || a.title !== b.title || a.sessionId !== b.sessionId || a.hostId !== b.hostId ||
      contextImageCanonicalKey(a) !== contextImageCanonicalKey(b)) {
      return false;
    }
  }
  return true;
}

export function chatRowKey(sessionId: string, turnId: string, itemId: string): string {
  return `${sessionId}::${turnId}::${itemId}`;
}

function createRow(
  sessionId: string,
  hostId: string,
  kind: ChatRowKind,
  turn: ConversationTurnState,
  item: TurnItemState
): ChatRowModel {
  const row: ChatRowModel = new ChatRowModel();
  row.kind = kind;
  row.sessionId = sessionId;
  row.hostId = hostId;
  row.turnId = turn.turnId;
  row.ordinal = turn.ordinal;
  row.turnNumber = turn.turnNumber ?? -1;
  row.rowKey = chatRowKey(sessionId, turn.turnId, item.itemId);
  row.applyItem(item);
  return row;
}

export function mapItemKind(item: TurnItemState): ChatRowKind {
  switch (item.type) {
    case 'user_message':
      return 'user_message';
    case 'reasoning':
      return 'reasoning';
    case 'tool_call':
      return isNotifyUserTool(item.toolName) ? 'progress' : 'tool_call';
    case 'notification':
      return 'notification';
    case 'system':
      return 'system';
    default:
      return 'assistant_message';
  }
}

// A tool the reader must answer keeps its own row: folding a pending decision behind an expand tap
// would hide the very thing the turn is waiting for. A finished tool that once asked for approval is
// history and folds like any other step.
function isGroupableToolRow(row: ChatRowModel): boolean {
  if (row.kind !== 'tool_call') {
    return false;
  }
  if (row.hasSubagent) {
    return false;
  }
  if (row.status === 'running' && (row.toolStage === 'awaiting_approval' || row.planReview !== undefined)) {
    return false;
  }
  return true;
}

// Some hosts open an assistant item per step and only fill it with text when the step speaks. An
// empty one carries no prose, so it neither breaks a run nor earns a placeholder inside it.
function isEmptyAssistantRow(row: ChatRowModel): boolean {
  return row.kind === 'assistant_message' && row.text.length === 0 && row.planReview === undefined;
}

function buildToolGroupRow(
  sessionId: string,
  hostId: string,
  turn: ConversationTurnState,
  run: ChatRowModel[],
  existingRows?: Map<string, ChatRowModel>
): ChatRowModel {
  // The first child fixes the identity: tools join a run in stream order, so its head stays put
  // while later steps arrive. That keeps the reader's expansion state stable mid-stream.
  const groupKey: string = `${run[0].rowKey}::tools`;
  const group: ChatRowModel = existingRows?.get(groupKey) ?? new ChatRowModel();
  group.kind = 'tool_group';
  group.sessionId = sessionId;
  group.hostId = hostId;
  group.rowKey = groupKey;
  group.itemId = groupKey;
  group.turnId = turn.turnId;
  group.ordinal = turn.ordinal;
  group.turnNumber = turn.turnNumber ?? -1;
  group.groupChildren = run;
  const childImageLists: ChatContextImageItem[][] = [];
  for (let i = 0; i < run.length; i++) {
    if (run[i].contextImages.length > 0) {
      childImageLists.push(run[i].contextImages);
    }
  }
  const mergedImages: ChatContextImageItem[] = collectGalleryImages(childImageLists);
  if (!sameContextImageList(group.contextImages, mergedImages)) {
    group.contextImages = mergedImages;
  }
  return group;
}

// Consecutive tool calls are one unit of work. A reasoning item between two tools is the thinking
// that drove the next call, so it folds into the same run; anything else (prose, a progress message,
// an approval, a system notice) ends the run and stays visible on its own. A single tool is not a
// run and keeps its own card.
function groupToolRuns(
  sessionId: string,
  hostId: string,
  turn: ConversationTurnState,
  rows: ChatRowModel[],
  existingRows?: Map<string, ChatRowModel>
): ChatRowModel[] {
  const result: ChatRowModel[] = [];
  let index: number = 0;
  while (index < rows.length) {
    if (!isGroupableToolRow(rows[index])) {
      result.push(rows[index]);
      index += 1;
      continue;
    }
    const run: ChatRowModel[] = [rows[index]];
    let pendingReasoning: ChatRowModel[] = [];
    let toolCount: number = 1;
    let runEnd: number = index + 1;
    let cursor: number = index + 1;
    while (cursor < rows.length) {
      const next: ChatRowModel = rows[cursor];
      if (next.kind === 'reasoning') {
        pendingReasoning.push(next);
        cursor += 1;
        continue;
      }
      if (isEmptyAssistantRow(next)) {
        cursor += 1;
        continue;
      }
      if (!isGroupableToolRow(next)) {
        break;
      }
      for (let p: number = 0; p < pendingReasoning.length; p++) {
        run.push(pendingReasoning[p]);
      }
      pendingReasoning = [];
      run.push(next);
      toolCount += 1;
      cursor += 1;
      runEnd = cursor;
    }
    if (toolCount < 2) {
      result.push(rows[index]);
      index += 1;
      continue;
    }
    const group: ChatRowModel = buildToolGroupRow(sessionId, hostId, turn, run, existingRows);
    group.turnCompleted = rows[index].turnCompleted;
    group.turnPromptText = rows[index].turnPromptText;
    result.push(group);
    index = runEnd;
  }
  return result;
}

function readUnmappedPrompt(item: TurnItemState): InjectedChatPrompt | undefined {
  if (item.type !== 'user_message') {
    return undefined;
  }
  if (item.origin?.kind === 'injection') {
    const prompt: InjectedChatPrompt = { kind: 'injection', text: '' };
    return prompt;
  }
  return unwrapInjectedChatPrompt(item.text);
}

function isVisibleUserMessage(item: TurnItemState, injected: InjectedChatPrompt | undefined): boolean {
  if (injected?.kind === 'injection' || (injected?.kind === 'cron' && injected.text.length === 0)) {
    return item.attachments.length > 0;
  }
  if (injected?.kind === 'task' || (injected?.text ?? item.text).trim().length > 0 ||
    item.displayText.trim().length > 0 || item.attachments.length > 0) {
    return true;
  }
  const origin = item.origin?.kind ?? 'user';
  switch (origin) {
    case 'user':
      return item.skills.length > 0;
    case 'system':
    case 'retry':
    case 'hook':
      return false;
    default:
      return true;
  }
}

export function buildTurnRows(sessionId: string, turn: ConversationTurnState,
  existingRows?: Map<string, ChatRowModel>, hostId: string = ''): ChatRowModel[] {
  const rows: ChatRowModel[] = [];
  const promptChunks: string[] = [];
  const completed: boolean = turn.status === 'ended';
  // The engine turn number is what `/fork` expects; `ordinal` also counts local system turns.
  const engineTurnNumber: number = turn.turnNumber ?? -1;
  for (let i = 0; i < turn.items.length; i++) {
    const item: TurnItemState = turn.items[i];
    const injected: InjectedChatPrompt | undefined = readUnmappedPrompt(item);
    if (item.type === 'user_message' && injected?.kind !== 'task' && injected?.kind !== 'injection') {
      const cleaned: string = sanitizeComposerProtocolText(stripQuoteMarkers(injected?.text ?? item.text)) ||
        sanitizeComposerProtocolText(stripQuoteMarkers(item.displayText));
      if (cleaned.length > 0) {
        promptChunks.push(cleaned);
      }
    }
    if (item.type === 'user_message' && ((item.placement ?? 'opener') === 'opener' || injected?.kind === 'injection') &&
      !isVisibleUserMessage(item, injected)) {
      continue;
    }
    const key: string = chatRowKey(sessionId, turn.turnId, item.itemId);
    // Rows keep their instance identity across rebuilds: `Repeat` reuses the mounted subtree for an
    // unchanged key, so handing it a fresh model would leave the card bound to an orphaned object.
    const cached: ChatRowModel | undefined = existingRows?.get(key);
    const row: ChatRowModel = cached !== undefined
      ? cached
      : createRow(sessionId, hostId, mapItemKind(item), turn, item);
    if (cached !== undefined) {
      row.sessionId = sessionId;
      row.hostId = hostId;
      row.applyItem(item, true);
    }
    row.ordinal = turn.ordinal;
    row.turnNumber = engineTurnNumber;
    row.setStreamingTail(!completed && row.isRunning && i === turn.items.length - 1);
    row.turnCompleted = completed;
    row.forkTurnNumber = engineTurnNumber;
    row.canForkFromTurn = completed && engineTurnNumber >= 0 && row.kind === 'user_message' &&
      !row.isGoalContinuationMarker;
    row.isTailAssistant = false;
    row.roundCopyText = '';
    rows.push(row);
  }
  const promptText: string = promptChunks.join('\n');
  for (const row of rows) {
    row.turnPromptText = promptText;
  }
  const renderRows: ChatRowModel[] = groupToolRuns(sessionId, hostId, turn, rows, existingRows);
  if (turn.error !== undefined) {
    const errorKey: string = chatRowKey(sessionId, turn.turnId, 'turn-error');
    const errorRow: ChatRowModel = existingRows?.get(errorKey) ?? new ChatRowModel();
    errorRow.kind = 'error';
    errorRow.turnId = turn.turnId;
    errorRow.ordinal = turn.ordinal;
    errorRow.turnNumber = turn.turnNumber ?? -1;
    errorRow.rowKey = errorKey;
    errorRow.itemId = `${turn.turnId}::turn-error`;
    errorRow.noticeTitle = turn.error.name ?? '本轮执行失败';
    errorRow.text = turn.error.message;
    errorRow.diagnostic = turn.error.statusCode !== undefined
      ? `${turn.error.code} · HTTP ${turn.error.statusCode}`
      : turn.error.code;
    errorRow.turnCompleted = completed;
    errorRow.turnPromptText = promptText;
    errorRow.status = 'ended';
    renderRows.push(errorRow);
  }
  if (turn.retry !== undefined) {
    const retryKey: string = chatRowKey(sessionId, turn.turnId, `turn-retry-${turn.retry.attempt}`);
    const retryRow: ChatRowModel = existingRows?.get(retryKey) ?? new ChatRowModel();
    retryRow.kind = 'notification';
    retryRow.severity = 'warning';
    retryRow.turnId = turn.turnId;
    retryRow.ordinal = turn.ordinal;
    retryRow.turnNumber = turn.turnNumber ?? -1;
    retryRow.rowKey = retryKey;
    retryRow.itemId = retryKey;
    retryRow.noticeTitle = `正在重试（第 ${turn.retry.attempt} / ${turn.retry.maxAttempts} 次）`;
    retryRow.text = `${turn.retry.error.message} · ${Math.round(turn.retry.delayMs / 100) / 10}s 后重试`;
    retryRow.turnCompleted = completed;
    retryRow.turnPromptText = promptText;
    retryRow.status = 'ended';
    renderRows.push(retryRow);
  }
  if (turn.endReason !== undefined && turn.status === 'ended' && turn.error === undefined) {
    const reasonKey: string = chatRowKey(sessionId, turn.turnId, 'turn-end-reason');
    const reasonRow: ChatRowModel = existingRows?.get(reasonKey) ?? new ChatRowModel();
    reasonRow.kind = 'system';
    reasonRow.turnId = turn.turnId;
    reasonRow.ordinal = turn.ordinal;
    reasonRow.turnNumber = turn.turnNumber ?? -1;
    reasonRow.rowKey = reasonKey;
    reasonRow.itemId = reasonKey;
    reasonRow.noticeTitle = resolveEndReasonLabel(turn.endReason);
    reasonRow.turnCompleted = completed;
    reasonRow.turnPromptText = promptText;
    reasonRow.status = 'ended';
    renderRows.push(reasonRow);
  }
  return renderRows;
}

class ResponseRound {
  private tail?: ChatRowModel;
  private prose: string[] = [];
  private completed: boolean = true;
  private forkTurnNumber: number = -1;

  include(turn: ConversationTurnState, rows: ChatRowModel[]): void {
    this.completed = this.completed && turn.status === 'ended';
    this.forkTurnNumber = turn.turnNumber ?? -1;
    for (const row of rows) {
      if (row.kind === 'assistant_message' && row.text.trim().length > 0) {
        this.tail = row;
        this.prose.push(row.text);
      }
    }
  }

  finish(): void {
    const tail: ChatRowModel | undefined = this.tail;
    if (tail !== undefined) {
      tail.isTailAssistant = true;
      tail.turnCompleted = this.completed;
      tail.forkTurnNumber = this.forkTurnNumber;
      tail.canForkFromTurn = this.completed && this.forkTurnNumber >= 0;
      tail.roundCopyText = this.prose.join('\n\n');
    }
  }
}

export function buildRows(sessionId: string, turns: ConversationTurnState[],
  existingRows?: Map<string, ChatRowModel>, hostId: string = ''): ChatRowModel[] {
  const rows: ChatRowModel[] = [];
  const sorted: ConversationTurnState[] = turns.slice();
  sorted.sort((left: ConversationTurnState, right: ConversationTurnState) => left.ordinal - right.ordinal);
  let round: ResponseRound = new ResponseRound();
  for (const turn of sorted) {
    const turnRows: ChatRowModel[] = buildTurnRows(sessionId, turn, existingRows, hostId);
    const opener: boolean = turnRows.some((row: ChatRowModel) =>
      row.kind === 'user_message' && row.placement === 'opener');
    const systemBoundary: boolean = turn.kind === 'system' && turnRows.some((row: ChatRowModel) =>
      row.systemKind === 'compaction' || row.systemKind === 'fork_boundary');
    if (opener || systemBoundary) {
      round.finish();
      round = new ResponseRound();
    }
    for (const row of turnRows) {
      rows.push(row);
    }
    if (!systemBoundary) {
      round.include(turn, turnRows);
    }
  }
  round.finish();
  return rows;
}

function isTurnRoundBoundary(turn: ConversationTurnState): boolean {
  if (turn.kind === 'system') {
    for (let i = 0; i < turn.items.length; i++) {
      const sk: string = turn.items[i].systemKind ?? '';
      if (sk === 'compaction' || sk === 'fork_boundary') {
        return true;
      }
    }
  }
  for (let i = 0; i < turn.items.length; i++) {
    const item: TurnItemState = turn.items[i];
    if (item.type === 'user_message' && (item.placement ?? 'opener') === 'opener') {
      const injected: InjectedChatPrompt | undefined = readUnmappedPrompt(item);
      if (isVisibleUserMessage(item, injected)) {
        return true;
      }
    }
  }
  return false;
}

export function patchTurnInRows(
  sessionId: string,
  turns: ConversationTurnState[],
  mutatedTurnIndex: number,
  currentRows: ChatRowModel[],
  rowIndex: Map<string, ChatRowModel>,
  hostId: string = ''
): ChatRowModel[] {
  if (mutatedTurnIndex < 0 || mutatedTurnIndex >= turns.length) {
    return currentRows;
  }
  const targetTurn: ConversationTurnState = turns[mutatedTurnIndex];
  // Verify local monotonicity around mutatedTurnIndex; fall back to full rebuild if out-of-order.
  if ((mutatedTurnIndex > 0 && targetTurn.ordinal < turns[mutatedTurnIndex - 1].ordinal) ||
    (mutatedTurnIndex + 1 < turns.length && turns[mutatedTurnIndex + 1].ordinal < targetTurn.ordinal)) {
    const full: ChatRowModel[] = buildRows(sessionId, turns, rowIndex, hostId);
    rowIndex.clear();
    for (let r = 0; r < full.length; r++) {
      rowIndex.set(full[r].rowKey, full[r]);
      for (let c = 0; c < full[r].groupChildren.length; c++) {
        rowIndex.set(full[r].groupChildren[c].rowKey, full[r].groupChildren[c]);
      }
    }
    return full;
  }

  // Locate existing rows belonging ONLY to targetTurn.
  let firstRowIdx: number = -1;
  let lastRowIdx: number = -1;
  for (let i = currentRows.length - 1; i >= 0; i--) {
    if (currentRows[i].turnId === targetTurn.turnId) {
      if (lastRowIdx < 0) {
        lastRowIdx = i;
      }
      firstRowIdx = i;
    } else if (firstRowIdx >= 0) {
      break;
    }
  }

  if (firstRowIdx < 0) {
    if (mutatedTurnIndex === turns.length - 1) {
      firstRowIdx = currentRows.length;
      lastRowIdx = currentRows.length - 1;
    } else {
      // Find insertion position by scanning backwards for the preceding turn that has rows.
      let insertAt: number = 0;
      for (let t = mutatedTurnIndex - 1; t >= 0; t--) {
        const prevTurnId: string = turns[t].turnId;
        let foundEnd: number = -1;
        for (let i = currentRows.length - 1; i >= 0; i--) {
          if (currentRows[i].turnId === prevTurnId) {
            foundEnd = i;
            break;
          }
        }
        if (foundEnd >= 0) {
          insertAt = foundEnd + 1;
          break;
        }
      }
      firstRowIdx = insertAt;
      lastRowIdx = insertAt - 1;
    }
  }

  // Snapshot existing rows of targetTurn ONLY so mounted instances keep object identity.
  const turnPrev: Map<string, ChatRowModel> = new Map<string, ChatRowModel>();
  for (let i = firstRowIdx; i <= lastRowIdx; i++) {
    const oldRow: ChatRowModel = currentRows[i];
    turnPrev.set(oldRow.rowKey, oldRow);
    rowIndex.delete(oldRow.rowKey);
    for (let c = 0; c < oldRow.groupChildren.length; c++) {
      const ch: ChatRowModel = oldRow.groupChildren[c];
      turnPrev.set(ch.rowKey, ch);
      rowIndex.delete(ch.rowKey);
    }
  }

  const rebuiltTurn: ChatRowModel[] = buildTurnRows(sessionId, targetTurn, turnPrev, hostId);
  for (let i = 0; i < rebuiltTurn.length; i++) {
    const row: ChatRowModel = rebuiltTurn[i];
    rowIndex.set(row.rowKey, row);
    for (let c = 0; c < row.groupChildren.length; c++) {
      rowIndex.set(row.groupChildren[c].rowKey, row.groupChildren[c]);
    }
  }

  const result: ChatRowModel[] = currentRows.slice(0, firstRowIdx);
  for (let i = 0; i < rebuiltTurn.length; i++) {
    result.push(rebuiltTurn[i]);
  }
  for (let i = lastRowIdx + 1; i < currentRows.length; i++) {
    result.push(currentRows[i]);
  }

  // Recompute ResponseRound footer metadata ONLY for the round(s) touching targetTurn.
  let roundStart: number = mutatedTurnIndex;
  while (roundStart > 0 && !isTurnRoundBoundary(turns[roundStart])) {
    roundStart -= 1;
  }
  let roundEnd: number = mutatedTurnIndex;
  while (roundEnd + 1 < turns.length && !isTurnRoundBoundary(turns[roundEnd + 1])) {
    roundEnd += 1;
  }

  // Find row slice covering [roundStart .. roundEnd] in result.
  const roundTurnById: Map<string, ConversationTurnState> = new Map<string, ConversationTurnState>();
  for (let t = roundStart; t <= roundEnd; t++) {
    roundTurnById.set(turns[t].turnId, turns[t]);
  }
  let rowStart: number = firstRowIdx;
  while (rowStart > 0 && roundTurnById.has(result[rowStart - 1].turnId)) {
    rowStart -= 1;
  }
  let rowEnd: number = firstRowIdx + rebuiltTurn.length - 1;
  while (rowEnd + 1 < result.length && roundTurnById.has(result[rowEnd + 1].turnId)) {
    rowEnd += 1;
  }

  let roundCompleted: boolean = true;
  let roundForkTurn: number = -1;
  for (let t = roundStart; t <= roundEnd; t++) {
    const turn: ConversationTurnState = turns[t];
    const isSysBoundary: boolean = turn.kind === 'system' && isTurnRoundBoundary(turn);
    if (!isSysBoundary) {
      roundCompleted = roundCompleted && turn.status === 'ended';
      roundForkTurn = turn.turnNumber ?? -1;
    }
  }
  let tailAssistant: ChatRowModel | undefined = undefined;
  const prose: string[] = [];
  for (let i = rowStart; i <= rowEnd; i++) {
    const row: ChatRowModel = result[i];
    if (row.kind === 'assistant_message') {
      if (row.isTailAssistant) {
        row.isTailAssistant = false;
      }
      if (row.canForkFromTurn) {
        row.canForkFromTurn = false;
      }
      if (row.roundCopyText.length > 0) {
        row.roundCopyText = '';
      }
      const ownerTurn: ConversationTurnState | undefined = roundTurnById.get(row.turnId);
      if (ownerTurn !== undefined) {
        row.turnCompleted = ownerTurn.status === 'ended';
      }
      if (row.text.trim().length > 0) {
        tailAssistant = row;
        prose.push(row.text);
      }
    }
  }
  if (tailAssistant !== undefined) {
    tailAssistant.isTailAssistant = true;
    tailAssistant.turnCompleted = roundCompleted;
    tailAssistant.forkTurnNumber = roundForkTurn;
    tailAssistant.canForkFromTurn = roundCompleted && roundForkTurn >= 0;
    tailAssistant.roundCopyText = prose.join('\n\n');
  }
  return result;
}

export class TransitionOwnerTracker {
  private fileOwners: Map<string, ChatRowModel> = new Map<string, ChatRowModel>();
  private diffOwners: Map<string, ChatRowModel> = new Map<string, ChatRowModel>();

  clear(): void {
    this.fileOwners.clear();
    this.diffOwners.clear();
  }

  rebuild(rows: ChatRowModel[]): void {
    this.fileOwners.clear();
    this.diffOwners.clear();
    for (let i = 0; i < rows.length; i++) {
      const row: ChatRowModel = rows[i];
      this.visitForRebuild(row);
      for (let c = 0; c < row.groupChildren.length; c++) {
        this.visitForRebuild(row.groupChildren[c]);
      }
    }
  }

  private visitForRebuild(row: ChatRowModel): void {
    if (row.hasFileCard) {
      const prev: ChatRowModel | undefined = this.fileOwners.get(row.filePath);
      if (prev !== undefined && prev !== row) {
        prev.ownsFileTransition = false;
      }
      this.fileOwners.set(row.filePath, row);
      row.ownsFileTransition = true;
    } else if (row.ownsFileTransition) {
      row.ownsFileTransition = false;
    }
    if (row.hasDiff) {
      const prevDiff: ChatRowModel | undefined = this.diffOwners.get(row.filePath);
      if (prevDiff !== undefined && prevDiff !== row) {
        prevDiff.ownsDiffTransition = false;
      }
      this.diffOwners.set(row.filePath, row);
      row.ownsDiffTransition = true;
    } else if (row.ownsDiffTransition) {
      row.ownsDiffTransition = false;
    }
  }

  updateRow(
    row: ChatRowModel,
    prevFilePath: string,
    prevHasFile: boolean,
    prevHasDiff: boolean,
    allRows?: ChatRowModel[]
  ): void {
    const fileChanged: boolean = row.filePath !== prevFilePath || row.hasFileCard !== prevHasFile;
    const diffChanged: boolean = row.filePath !== prevFilePath || row.hasDiff !== prevHasDiff;
    if (!fileChanged && !diffChanged) {
      return;
    }
    let needsFullRebuild: boolean = false;
    if (fileChanged) {
      if (prevHasFile && this.fileOwners.get(prevFilePath) === row && (!row.hasFileCard || row.filePath !== prevFilePath)) {
        row.ownsFileTransition = false;
        this.fileOwners.delete(prevFilePath);
        needsFullRebuild = true;
      }
      if (row.hasFileCard) {
        const cur: ChatRowModel | undefined = this.fileOwners.get(row.filePath);
        if (cur !== undefined && cur !== row) {
          if (allRows !== undefined) {
            needsFullRebuild = true;
          } else {
            cur.ownsFileTransition = false;
            this.fileOwners.set(row.filePath, row);
            row.ownsFileTransition = true;
          }
        } else {
          this.fileOwners.set(row.filePath, row);
          row.ownsFileTransition = true;
        }
      }
    }
    if (diffChanged) {
      if (prevHasDiff && this.diffOwners.get(prevFilePath) === row && (!row.hasDiff || row.filePath !== prevFilePath)) {
        row.ownsDiffTransition = false;
        this.diffOwners.delete(prevFilePath);
        needsFullRebuild = true;
      }
      if (row.hasDiff) {
        const curDiff: ChatRowModel | undefined = this.diffOwners.get(row.filePath);
        if (curDiff !== undefined && curDiff !== row) {
          if (allRows !== undefined) {
            needsFullRebuild = true;
          } else {
            curDiff.ownsDiffTransition = false;
            this.diffOwners.set(row.filePath, row);
            row.ownsDiffTransition = true;
          }
        } else {
          this.diffOwners.set(row.filePath, row);
          row.ownsDiffTransition = true;
        }
      }
    }
    if (needsFullRebuild && allRows !== undefined) {
      this.rebuild(allRows);
    }
  }
}

function flattenRowImageGroups(rows: ChatRowModel[]): ChatContextImageItem[][] {
  const groups: ChatContextImageItem[][] = [];
  for (let i = 0; i < rows.length; i++) {
    const row: ChatRowModel = rows[i];
    if (row.groupChildren.length > 0) {
      for (let c = 0; c < row.groupChildren.length; c++) {
        if (row.groupChildren[c].contextImages.length > 0) {
          groups.push(row.groupChildren[c].contextImages);
        }
      }
    } else if (row.contextImages.length > 0) {
      groups.push(row.contextImages);
    }
  }
  return groups;
}

export function collectSessionContextImages(rows: ChatRowModel[]): ChatContextImageItem[] {
  return collectGalleryImages(flattenRowImageGroups(rows));
}

export function resolveSessionImageGallery(
  rows: ChatRowModel[],
  clicked: ChatContextImageItem,
  fallbackList?: ChatContextImageItem[]
): ContextImageGallerySelection {
  return resolveGallerySelection(flattenRowImageGroups(rows), clicked, fallbackList);
}

export function resolveEndReasonLabel(reason: TurnEndReason): string {
  switch (reason) {
    case 'user_cancelled':
      return '本轮已被您取消';
    case 'aborted':
      return '本轮已被中断';
    case 'max_steps':
      return '已达最大步数上限';
    case 'filtered':
      return '内容已被安全策略过滤';
    case 'blocked':
      return '本轮被安全策略阻断';
    default:
      return '本轮已结束';
  }
}
