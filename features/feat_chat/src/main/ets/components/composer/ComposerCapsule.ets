import { util } from '@kit.ArkTS';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  BreakpointState,
  FloatingSurfaceModifier,
  getBreakpointState,
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiTypography,
  MaterialTier,
  MotionCurves,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ActivatedSkillRef,
  AgentRuntimeState,
  DataSourceProvider,
  FsListResponse,
  FsSearchResponse,
  GitStatusResponse,
  IRemoteDataSource,
  ModelAliasItem,
  ModelSwitchConfirmConfig,
  ModelSwitchConfirmRule,
  PredictPromptResponse,
  PromptPredictionCancelReason,
  QuoteRef,
  RealtimeChannelReadiness,
  SessionListQuery,
  SessionListResponse,
  ThinkingEffort,
  ThinkingSpec,
  buildQuoteMarkdown,
  buildSessionMentionMarkdown,
  formatAttachmentCommentBlock,
  formatFileChipCommentMarkdown,
  quoteChipLabel,
  quoteLabelOf,
  PermissionMode,
  PromptContentPart,
  PromptFilePart,
  PromptTextPart,
  RemoteApiError,
  RemoteErrorCode,
  RemoteSourceSnapshot,
  CompactSessionRequest,
  SessionAgentConfigPatch,
  SessionSummary,
  SkillItem,
  SubmitPromptRequest,
  UploadedFileMeta,
  UploadFilePayload,
  UpdateSessionProfileResult,
  WorkspaceFocusStore,
  WorkspaceItem
} from '@kimi/core_network';
import {
  ComposerChip,
  ComputerFileTab,
  ModelOptionEntry,
  buildFileChip,
  buildSessionChip,
  describeChatChannelReadiness,
  fileBaseName,
  findModelOption,
  findSwitchRule,
  formatModelThinkingSummary,
  permissionModeLabel,
  resolveAllowedEfforts,
  resolveModelThinkingSpec,
  selectThinkingEffortForModel,
  thinkingEffortLabel
} from '../../models/ChatComposerModels';
import {
  computeComposerSheetMaxHeight,
  computeSlashOverlayScrollMaxHeight,
  extractActiveSlashQuery,
  KEYCODE_DPAD_DOWN,
  KEYCODE_DPAD_UP,
  KEYCODE_ENTER,
  KEYCODE_ESCAPE,
  KEYCODE_NUMPAD_ENTER,
  RankedSkillSuggestion,
  rankAndFilterSkills,
  SkillHighlightSegment,
  SLASH_SKILL_SUGGESTION_LIMIT,
  SlashQueryMatch,
  stepSlashHighlightIndex,
  stripSlashQueryFromText
} from '../../models/ChatSlashSkillModels';
import {
  ChipCommentEditorPanel,
  ComputerFileEntry,
  ComputerFileBrowserPanel,
  RuntimeSettingsPanel,
  PermissionPickerSheetPanel,
  PhoneUploadPanel,
  SessionMentionCandidate,
  SessionMentionPickerPanel,
  buildBrowseRequest,
  buildSearchRequest,
  mapGitEntries,
  mapSearchHits,
  normalizeEntryList,
  projectDirectoryLevel
} from './ComposerSheetPanels';
import { ComposerActionSheet } from './ComposerActionSheet';
import { PhoneAttachmentSource, pickPhoneAttachments, readPhoneAttachment } from './PhoneAttachmentPicker';
import { phoneAttachmentName, uploadedAttachmentPart } from '../../models/PhoneAttachmentModels';
import { ChatStreamController } from '../../state/ChatStreamController';
import {
  ComposerDraftSnapshot,
  getComposerSessionDraftStore,
  nextComposerDraftOwnerId
} from '../../state/ComposerSessionDraftStore';
import {
  EXPIRED_ATTACHMENT_NOTICE,
  LocalPromptDraft,
  LocalSessionPromptQueue,
  chatTargetKey,
  joinDraftText,
  promptAccepted
} from '../../state/LocalPromptQueueStore';

type ComposerPanel =
  'closed' | 'add' | 'computer_files' | 'phone_upload' | 'session_mentions' | 'chip_comment' | 'runtime' | 'permission';

const NO_MODEL_TARGETS: string[] = [];
const NOTICE_TIMEOUT_MS: number = 2600;

const EMPTY_SWITCH_RULE: ModelSwitchConfirmRule = {
  from: '',
  to: NO_MODEL_TARGETS,
  sessionType: 'default',
  hint: { en: '', zh: '' }
};

const EMPTY_SWITCH_CONFIG: ModelSwitchConfirmConfig = {
  enable: false,
  rules: []
};

const TRANSPARENT_FILL: string = '#00000000';
// A config edit in settings usually lands as several mutations in a row (default model, permission,
// collapse policy). One trailing catalog reload per burst keeps a single write from fanning out into
// several identical reads.
const CATALOG_RELOAD_COALESCE_MS: number = 220;

// Models, switch rules and session skills are independent reads, so one batch fills the add sheet and
// the runtime panel in a single pass instead of three sequential updates.
class CatalogBatch {
  models: ModelOptionEntry[] = [];
  modelsOk: boolean = false;
  switchConfig: ModelSwitchConfirmConfig = EMPTY_SWITCH_CONFIG;
  switchOk: boolean = false;
  skills: SkillItem[] = [];
}

@ComponentV2
export struct ComposerCapsule {
  @Require @Param sessionId: string;
  @Require @Param focus: WorkspaceFocusStore;
  @Require @Param runtime: AgentRuntimeState;
  @Param isDark: boolean = false;
  @Param materialTier: MaterialTier = MaterialTier.EXQUISITE;
  @Param compactHeight: boolean = false;
  @Param stageHeightVp: number = 0;
  @Param topReserveVp: number = 0;
  @Param streaming: boolean = false;
  @Param contextPercent: number = 0;
  @Param seedSeq: number = 0;
  @Param seedText: string = '';
  @Param completedTurnSeq: number = 0;
  @Param queueController?: ChatStreamController = undefined;
  @Param confirmedDirectId: string = '';
  @Param queuedDraft?: LocalPromptDraft = undefined;
  @Param writeEnabled: boolean = true;
  @Param writeDisabledReason: string = '';
  @Param onStopRequested?: () => void = undefined;
  @Param onPromptSubmitted?: () => void = undefined;
  @Param onCompactionRequested?: () => void = undefined;
  @Param onSlashOverlayChanged?: (visible: boolean) => void = undefined;

  @Local private text: string = '';
  @Local private chips: ComposerChip[] = [];
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private panel: ComposerPanel = 'closed';
  @Local private renderedSheetPanel: ComposerPanel = 'add';
  @Local private focusContext: boolean = false;
  @Local private runtimePresentation: number = 0;
  @Local private sending: boolean = false;
  @Local private notice: string = '';
  @Local private sendError: string = '';
  @Local private attachmentBusy: boolean = false;
  @Local private attachmentStatus: string = '';
  @Local private activeSessionId: string = '';

  // Quote chips carry the raw selection separately from `chips` so removing a chip cannot lose the
  // exact text the protocol has to encode on send.
  @Local private quoteRefs: QuoteRef[] = [];
  @Local private commentTargetKind: '' | 'quote' | 'chip' = '';
  @Local private commentQuoteIndex: number = -1;
  @Local private commentChipId: string = '';

  @Local private predictionText: string = '';
  @Local private sessionMentionCandidates: SessionMentionCandidate[] = [];
  @Local private sessionMentionLoading: boolean = false;
  @Local private sessionMentionError: string = '';

  @Local private browserTab: ComputerFileTab = 'recent';
  @Local private browserEntries: ComputerFileEntry[] = [];
  @Local private browserLoading: boolean = false;
  @Local private browserPath: string = '';
  @Local private browserQuery: string = '';
  @Local private selectedPaths: string[] = [];
  @Local private gitSummary: string = '';

  @Local private modelOptions: ModelOptionEntry[] = [];
  @Local private activeThinkingSpec?: ThinkingSpec = undefined;
  @Local private localChannelCanWrite: boolean = true;
  @Local private localChannelBlockReason: string = '';
  @Local private switchConfig: ModelSwitchConfirmConfig = EMPTY_SWITCH_CONFIG;
  @Local private switchConfirmOpen: boolean = false;
  @Local private pendingRuleView: ModelSwitchConfirmRule = EMPTY_SWITCH_RULE;
  @Local private pendingModelId: string = '';
  @Local private switchBusy: boolean = false;
  @Local private favoriteModelIds: string[] = [];
  @Local private preferences: AppPreferencesStore = getAppPreferencesStore();
  private crossGenConfirmedBeforeSend: boolean = false;

  @Local private skillEntries: SkillItem[] = [];
  @Local private skillsLoading: boolean = false;
  @Local private goalDraft: string = '';
  @Local private goalInputOpen: boolean = false;
  @Local private sheetFocusSkills: boolean = false;
  @Local private sheetInitialSkillQuery: string = '';
  @Local private slashDismissedForText: string = '';
  @Local private slashSelectedIndex: number = 0;
  @Local private sheetBusy: string = '';
  @Local private sheetMessage: string = '';
  @Local private compactInstruction: string = '';
  @Local private compactEditorOpen: boolean = false;

  private lastMentionSeq: number = 0;
  private lastQuoteSeq: number = 0;
  private lastQueuedDraftId: string = '';
  private sendSeq: number = 0;
  private retryRequest?: SubmitPromptRequest;
  private retrySignature: string = '';
  private uploadSources: Map<string, RemoteSourceSnapshot> = new Map<string, RemoteSourceSnapshot>();
  private searchTimer: number = -1;
  private noticeTimer: number = -1;
  private catalogTimer: number = -1;
  // Every catalog read carries a generation. A switch, a newer batch or leaving the page invalidates
  // the pending generations so a slow answer can never write a previous session's models or rules.
  private catalogSeq: number = 0;
  private thinkingSpecSeq: number = 0;
  private thinkingSpecsByModel: Map<string, ThinkingSpec> = new Map<string, ThinkingSpec>();
  private browserSeq: number = 0;
  private attachmentSeq: number = 0;
  private sessionMentionSeq: number = 0;
  private predictionSeq: number = 0;
  private activePredictionId: string = '';
  private predictionSource?: RemoteSourceSnapshot = undefined;
  private observedCompletedTurnSeq: number = 0;
  private currentDraftKey: string = '';
  private readonly draftOwnerId: number = nextComposerDraftOwnerId();
  private lastReportedSlashVisible: boolean = false;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.sending = false;
    this.attachmentBusy = false;
    this.observedCompletedTurnSeq = this.queueController?.lastCompletedTurnSeq ?? 0;
    this.activeSessionId = this.resolveSessionId();
    this.currentDraftKey = this.buildDraftKey(this.activeSessionId);
    getComposerSessionDraftStore().claimOwner(this.currentDraftKey, this.draftOwnerId);
    this.favoriteModelIds = this.preferences.favoriteModelIds.slice();
    this.lastMentionSeq = 0;
    this.lastQuoteSeq = 0;
    this.restoreSessionDraft(this.currentDraftKey, this.activeSessionId);
    this.absorbPendingMention();
    this.absorbPendingQuote();
    this.absorbSeed();
    this.restoreQueuedDraft();
    this.refreshChannelReadiness();
    this.loadCatalog(this.activeSessionId);
    void this.syncActiveThinkingSpec(this.runtime.model);
    this.syncSlashOverlayVisibility();
  }

  @Monitor('text', 'panel', 'slashDismissedForText')
  onSlashOverlayTriggerChanged(): void {
    this.syncSlashOverlayVisibility();
  }

  private syncSlashOverlayVisibility(): void {
    const visible: boolean = this.isSlashOverlayVisible();
    if (visible !== this.lastReportedSlashVisible) {
      this.lastReportedSlashVisible = visible;
      this.onSlashOverlayChanged?.(visible);
    }
  }

  @Monitor('focus.realtimeChannelRevision')
  onRealtimeChannelChanged(): void {
    this.refreshChannelReadiness();
  }

  @Monitor('runtime.model')
  onRuntimeModelChanged(): void {
    void this.syncActiveThinkingSpec(this.runtime.model);
  }

  private refreshChannelReadiness(): void {
    const deviceId: string = this.focus.activeDeviceId;
    if (deviceId.length === 0) {
      this.localChannelCanWrite = true;
      this.localChannelBlockReason = '';
      return;
    }
    const readiness: RealtimeChannelReadiness = this.activeDataSource().getRealtimeChannelReadiness(
      deviceId,
      this.focus.activeHostId
    );
    this.localChannelCanWrite = readiness.canWrite;
    this.localChannelBlockReason = describeChatChannelReadiness(readiness);
  }

  private effectiveWriteEnabled(): boolean {
    return this.writeEnabled && this.localChannelCanWrite;
  }

  private effectiveWriteDisabledReason(): string {
    if (this.writeDisabledReason.length > 0) {
      return this.writeDisabledReason;
    }
    return this.localChannelBlockReason;
  }

  private async syncActiveThinkingSpec(modelId: string): Promise<void> {
    const trimmed: string = modelId.trim();
    if (trimmed.length === 0) {
      this.activeThinkingSpec = undefined;
      return;
    }
    const cached: ThinkingSpec | undefined = this.thinkingSpecsByModel.get(trimmed);
    const localOption: ModelOptionEntry | undefined = findModelOption(this.modelOptions, trimmed);
    if (cached !== undefined) {
      this.activeThinkingSpec = cached;
      return;
    }
    if (localOption !== undefined) {
      this.activeThinkingSpec = localOption.thinkingSpec;
    }
    const sessionId: string = this.resolveSessionId();
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, this.focus.activeHostId);
    const seq: number = ++this.thinkingSpecSeq;
    try {
      const spec: ThinkingSpec = await source.source.getThinkingSpec(trimmed, source.hostId);
      if (this.disposed || seq !== this.thinkingSpecSeq || !DataSourceProvider.isRemoteSourceCurrent(source)) {
        return;
      }
      this.thinkingSpecsByModel.set(trimmed, spec);
      if (this.runtime.model === trimmed) {
        this.activeThinkingSpec = spec;
      }
    } catch (_err) {
      if (!this.disposed && seq === this.thinkingSpecSeq && this.runtime.model === trimmed) {
        this.activeThinkingSpec = resolveModelThinkingSpec(findModelOption(this.modelOptions, trimmed));
      }
    }
  }

  // Undo hands the original prompt back to the composer through this sequence bump.
  @Monitor('seedSeq', 'queuedDraft')
  onExternalDraftChanged(monitor: IMonitor): void {
    if (monitor.dirty.includes('seedSeq')) {
      this.absorbSeed();
    }
    if (monitor.dirty.includes('queuedDraft')) {
      this.restoreQueuedDraft();
    }
  }

  private absorbSeed(): void {
    if (this.seedSeq <= 0 || this.seedText.length === 0) {
      return;
    }
    this.text = this.seedText;
    this.persistSessionDraft(this.currentDraftKey);
    this.notice = '';
  }

  private restoreQueuedDraft(): void {
    const draft: LocalPromptDraft | undefined = this.queuedDraft;
    if (draft === undefined || this.lastQueuedDraftId === draft.id) {
      return;
    }
    this.lastQueuedDraftId = draft.id;
    this.text = joinDraftText(draft.editText, this.text);
    for (const chip of draft.chips) {
      this.upsertChip(chip);
      if (chip.kind === 'upload' && draft.source !== undefined) {
        this.uploadSources.set(chip.value, draft.source);
      }
    }
    const restoredQuotes: QuoteRef[] = draft.quoteRefs.map((ref: QuoteRef, idx: number) => {
      const mergedComment: string = idx === 0 && ref.comment.length === 0 && draft.quoteComment.trim().length > 0
        ? draft.quoteComment.trim()
        : ref.comment;
      return new QuoteRef(ref.fullText, ref.source, mergedComment, ref.label);
    });
    this.quoteRefs = restoredQuotes.concat(this.quoteRefs);
    this.cancelPrediction('user_input');
    this.persistSessionDraft(this.currentDraftKey);
    this.sendError = '';
    this.notice = '已恢复排队消息，可编辑后重新发送';
    this.flashNoticeLater();
  }

  aboutToDisappear(): void {
    this.cancelPrediction('session_changed');
    const store = getComposerSessionDraftStore();
    if (store.isOwner(this.currentDraftKey, this.draftOwnerId)) {
      if (this.hasPersistableDraft()) {
        this.persistSessionDraft(this.currentDraftKey);
        this.uploadSources.clear();
      } else {
        store.delete(this.currentDraftKey);
        this.releaseUnsentUploads();
      }
      store.releaseOwner(this.currentDraftKey, this.draftOwnerId);
    } else {
      this.uploadSources.clear();
    }
    this.disposed = true;
    if (this.lastReportedSlashVisible) {
      this.lastReportedSlashVisible = false;
      this.onSlashOverlayChanged?.(false);
    }
    this.sendSeq += 1;
    this.attachmentSeq += 1;
    this.catalogSeq += 1;
    this.sessionMentionSeq += 1;
    this.invalidateBrowser();
    if (this.noticeTimer >= 0) {
      clearTimeout(this.noticeTimer);
      this.noticeTimer = -1;
    }
    if (this.catalogTimer >= 0) {
      clearTimeout(this.catalogTimer);
      this.catalogTimer = -1;
    }
  }

  @Monitor('focus.pendingMentionSeq', 'focus.pendingQuoteSeq')
  onComposerInjectionChanged(monitor: IMonitor): void {
    if (monitor.dirty.includes('focus.pendingMentionSeq')) {
      this.absorbPendingMention();
    }
    if (monitor.dirty.includes('focus.pendingQuoteSeq')) {
      this.absorbPendingQuote();
    }
  }

  // A model catalog or provider switch in settings invalidates the cached option list and the
  // switch-confirm rules, so reload them without dropping the draft text.
  @Monitor('focus.lastConfigMutationSeq')
  onConfigMutated(): void {
    if (!DataSourceProvider.getActiveDataSource().getCapabilities().experimentalPromptPrediction) {
      this.cancelPrediction('dismissed');
    }
    if (this.sending) {
      return;
    }
    this.scheduleCatalogReload();
  }

  private scheduleCatalogReload(): void {
    if (this.catalogTimer >= 0) {
      clearTimeout(this.catalogTimer);
    }
    this.catalogTimer = setTimeout(() => {
      this.catalogTimer = -1;
      this.loadCatalog(this.resolveSessionId());
    }, CATALOG_RELOAD_COALESCE_MS);
  }

  @Monitor('focus.activeSessionId', 'focus.activeHostId', 'focus.activeDeviceId', 'focus.activeDataSourceMode',
    'focus.activeRelayRegion', 'focus.activeLocalOrigin', 'focus.lastScenarioEventSeq', 'focus.remoteFocusRevision')
  onSessionSwitched(): void {
    this.cancelPrediction('session_changed');
    this.observedCompletedTurnSeq = this.queueController?.lastCompletedTurnSeq ?? 0;
    const previousKey: string = this.currentDraftKey;
    const nextSessionId: string = this.resolveSessionId();
    const nextKey: string = this.buildDraftKey(nextSessionId);
    const store = getComposerSessionDraftStore();
    if (store.isOwner(previousKey, this.draftOwnerId)) {
      if (this.hasPersistableDraft()) {
        this.persistSessionDraft(previousKey);
        this.uploadSources.clear();
      } else {
        store.delete(previousKey);
        this.releaseUnsentUploads();
      }
      store.releaseOwner(previousKey, this.draftOwnerId);
    } else {
      this.uploadSources.clear();
    }
    this.retryRequest = undefined;
    this.retrySignature = '';
    this.sendError = '';
    this.sendSeq += 1;
    this.sending = false;
    this.attachmentSeq += 1;
    this.attachmentBusy = false;
    this.attachmentStatus = '';
    this.activeSessionId = nextSessionId;
    this.currentDraftKey = nextKey;
    store.claimOwner(this.currentDraftKey, this.draftOwnerId);
    this.text = '';
    this.chips = [];
    this.quoteRefs = [];
    this.clearCommentEditorTarget();
    this.sessionMentionCandidates = [];
    this.sessionMentionLoading = false;
    this.sessionMentionError = '';
    this.sessionMentionSeq += 1;
    this.skillEntries = [];
    this.compactInstruction = '';
    this.compactEditorOpen = false;
    this.switchBusy = false;
    this.crossGenConfirmedBeforeSend = false;
    this.closePanel();
    this.notice = '';
    this.sheetBusy = '';
    this.goalInputOpen = false;
    this.selectedPaths = [];
    this.browserPath = '';
    this.browserQuery = '';
    this.modelOptions = [];
    this.activeThinkingSpec = undefined;
    this.thinkingSpecSeq += 1;
    this.thinkingSpecsByModel.clear();
    this.switchConfig = EMPTY_SWITCH_CONFIG;
    this.refreshChannelReadiness();
    this.restoreSessionDraft(this.currentDraftKey, this.activeSessionId);
    // A queued reload belongs to the session being left; the fresh load below supersedes it.
    if (this.catalogTimer >= 0) {
      clearTimeout(this.catalogTimer);
      this.catalogTimer = -1;
    }
    this.loadCatalog(this.activeSessionId);
    void this.syncActiveThinkingSpec(this.runtime.model);
  }

  private buildDraftKey(sessionId: string): string {
    const trimmedSession: string = sessionId.trim();
    if (trimmedSession.length === 0 || this.focus.remoteAccessState === 'signed_out' ||
      this.focus.remoteAccessState === 'select_device') {
      return '';
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(trimmedSession, this.focus.activeHostId);
    return JSON.stringify([chatTargetKey(source, this.focus.activeLocalOrigin), this.focus.lastScenarioEventSeq, trimmedSession]);
  }

  private hasPersistableDraft(): boolean {
    return this.text.length > 0 || this.selectedPaths.length > 0 || this.chips.length > 0 ||
      this.quoteRefs.length > 0;
  }

  private persistSessionDraft(key: string): void {
    if (key.length === 0) {
      return;
    }
    const store = getComposerSessionDraftStore();
    if (!store.isOwner(key, this.draftOwnerId)) {
      return;
    }
    if (!this.hasPersistableDraft()) {
      store.delete(key);
      return;
    }
    store.set(key, {
      draftText: this.text,
      selectedFiles: this.selectedPaths.slice(),
      chips: this.chips.slice(),
      quoteRefs: this.quoteRefs.slice(),
      quoteComment: ''
    });
  }

  private restoreSessionDraft(key: string, sessionId: string): void {
    if (key.length === 0) {
      return;
    }
    const snapshot: ComposerDraftSnapshot | undefined = getComposerSessionDraftStore().get(key);
    if (snapshot === undefined) {
      return;
    }
    this.text = snapshot.draftText;
    this.selectedPaths = snapshot.selectedFiles.slice();
    this.chips = snapshot.chips.slice();
    const legacyComment: string = snapshot.quoteComment !== undefined ? snapshot.quoteComment.trim() : '';
    this.quoteRefs = snapshot.quoteRefs !== undefined
      ? snapshot.quoteRefs.map((ref: QuoteRef, idx: number) =>
        new QuoteRef(
          ref.fullText,
          ref.source,
          idx === 0 && ref.comment.length === 0 && legacyComment.length > 0 ? legacyComment : ref.comment,
          ref.label
        ))
      : [];
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, this.focus.activeHostId);
    for (let i: number = 0; i < this.chips.length; i++) {
      if (this.chips[i].kind === 'upload') {
        this.uploadSources.set(this.chips[i].value, source);
      }
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private resolveSessionId(): string {
    return this.focus.activeSessionId.length > 0 ? this.focus.activeSessionId : this.sessionId;
  }

  private absorbPendingMention(): void {
    const seq: number = this.focus.pendingMentionSeq;
    if (seq === this.lastMentionSeq) {
      return;
    }
    this.lastMentionSeq = seq;
    const path: string = this.focus.pendingMentionFilePath;
    if (path.length === 0) {
      return;
    }
    this.upsertChip(buildFileChip(path));
    this.focus.clearPendingMention();
    this.notice = `已引用 ${fileBaseName(path)}`;
    this.flashNoticeLater();
  }

  // `quoteTextToChat` bumps `pendingQuoteSeq`; the text and source are read once and then cleared so
  // a later session switch cannot resurrect a stale selection.
  private absorbPendingQuote(): void {
    const seq: number = this.focus.pendingQuoteSeq;
    if (seq === this.lastQuoteSeq) {
      return;
    }
    this.lastQuoteSeq = seq;
    const quoted: string = this.focus.pendingQuoteText;
    if (quoted.length === 0) {
      return;
    }
    const source: string = this.focus.pendingQuoteSource;
    this.quoteRefs = this.quoteRefs.concat([new QuoteRef(quoted, source, '', quoteLabelOf(quoted))]);
    this.cancelPrediction('user_input');
    this.persistSessionDraft(this.currentDraftKey);
    this.focus.clearPendingQuote();
    this.notice = this.quoteRefs.length > 1
      ? `已引用 ${this.quoteRefs.length} 处片段，点按芯片可单独备注`
      : '已引用所选片段，点按芯片可单独备注';
    this.flashNoticeLater();
  }

  private flashNoticeLater(): void {
    if (this.noticeTimer >= 0) {
      clearTimeout(this.noticeTimer);
    }
    this.noticeTimer = setTimeout(() => {
      this.noticeTimer = -1;
      this.notice = '';
    }, NOTICE_TIMEOUT_MS);
  }

  private clearCommentEditorTarget(): void {
    this.commentTargetKind = '';
    this.commentQuoteIndex = -1;
    this.commentChipId = '';
  }

  private openQuoteCommentEditor(index: number): void {
    if (index < 0 || index >= this.quoteRefs.length) {
      return;
    }
    this.commentTargetKind = 'quote';
    this.commentQuoteIndex = index;
    this.commentChipId = '';
    this.setPanel('chip_comment');
  }

  private openChipCommentEditor(chip: ComposerChip): void {
    this.commentTargetKind = 'chip';
    this.commentQuoteIndex = -1;
    this.commentChipId = chip.chipId;
    this.setPanel('chip_comment');
  }

  private activeCommentQuote(): QuoteRef | undefined {
    if (this.commentTargetKind !== 'quote' || this.commentQuoteIndex < 0 ||
      this.commentQuoteIndex >= this.quoteRefs.length) {
      return undefined;
    }
    return this.quoteRefs[this.commentQuoteIndex];
  }

  private activeCommentChip(): ComposerChip | undefined {
    if (this.commentTargetKind !== 'chip' || this.commentChipId.length === 0) {
      return undefined;
    }
    return this.chips.find((chip: ComposerChip) => chip.chipId === this.commentChipId);
  }

  private saveActiveComment(comment: string): void {
    const trimmed: string = comment.trim();
    if (this.commentTargetKind === 'quote') {
      const idx: number = this.commentQuoteIndex;
      if (idx >= 0 && idx < this.quoteRefs.length) {
        const current: QuoteRef = this.quoteRefs[idx];
        const updated: QuoteRef = new QuoteRef(current.fullText, current.source, trimmed, current.label);
        const next: QuoteRef[] = this.quoteRefs.slice();
        next[idx] = updated;
        this.quoteRefs = next;
        this.persistSessionDraft(this.currentDraftKey);
      }
    } else if (this.commentTargetKind === 'chip') {
      const chip: ComposerChip | undefined = this.activeCommentChip();
      if (chip !== undefined) {
        chip.comment = trimmed;
        this.chips = this.chips.slice();
        this.persistSessionDraft(this.currentDraftKey);
      }
    }
    this.closePanel();
  }

  private removeActiveCommentTarget(): void {
    if (this.commentTargetKind === 'quote') {
      this.removeQuote(this.commentQuoteIndex);
    } else if (this.commentTargetKind === 'chip' && this.commentChipId.length > 0) {
      this.removeChip(this.commentChipId);
    }
    this.closePanel();
  }

  private removeQuote(index: number): void {
    this.quoteRefs = this.quoteRefs.filter((_ref: QuoteRef, i: number) => i !== index);
    if (this.commentTargetKind === 'quote' && this.commentQuoteIndex === index) {
      this.clearCommentEditorTarget();
    }
    this.persistSessionDraft(this.currentDraftKey);
  }

  private upsertChip(chip: ComposerChip): void {
    this.cancelPrediction('user_input');
    for (let i = 0; i < this.chips.length; i++) {
      if (this.chips[i].chipId === chip.chipId) {
        return;
      }
    }
    this.chips = this.chips.concat([chip]);
    this.persistSessionDraft(this.currentDraftKey);
  }

  private removeChip(chipId: string): void {
    if (this.sending) {
      return;
    }
    const removed: ComposerChip | undefined = this.chips.find((chip: ComposerChip) => chip.chipId === chipId);
    if (removed?.kind === 'upload') {
      const source: RemoteSourceSnapshot | undefined = this.uploadSources.get(removed.value);
      this.uploadSources.delete(removed.value);
      if (source !== undefined && this.retryRequest === undefined) {
        this.deleteStagedUpload(removed.value, source);
      }
    }
    this.chips = this.chips.filter((chip: ComposerChip) => chip.chipId !== chipId);
    if (removed?.kind === 'file') {
      this.selectedPaths = this.selectedPaths.filter((path: string) => path !== removed.value);
    }
    if (this.commentTargetKind === 'chip' && this.commentChipId === chipId) {
      this.clearCommentEditorTarget();
    }
    this.persistSessionDraft(this.currentDraftKey);
  }

  private deleteStagedUpload(id: string, source: RemoteSourceSnapshot): void {
    if (DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      void source.source.deleteUploadedFile(id, source.hostId).catch(() => false);
    }
  }

  private releaseUnsentUploads(): void {
    if (this.retryRequest === undefined) {
      this.uploadSources.forEach((source: RemoteSourceSnapshot, id: string) => this.deleteStagedUpload(id, source));
    }
    this.uploadSources.clear();
  }

  private modeChips(): ComposerChip[] {
    const result: ComposerChip[] = [];
    if (this.runtime.planMode) {
      result.push(new ComposerChip('skill', 'Plan', 'plan', 'mode-plan-on', 'mode'));
    }
    if (this.runtime.goal !== undefined) {
      result.push(new ComposerChip('skill', 'Goal', 'goal', `mode-goal-${this.runtime.goal.status}`, 'mode'));
    }
    if (this.runtime.swarmMode) {
      result.push(new ComposerChip('skill', 'Swarm', 'swarm', 'mode-swarm-on', 'mode'));
    }
    if (this.runtime.towerMode) {
      result.push(new ComposerChip('skill', 'Tower', 'tower', 'mode-tower-on', 'mode'));
    }
    return result;
  }

  private modeChipColor(): string {
    return this.palette().textPrimary;
  }

  private modeChipFill(): string {
    return this.palette().selectionFill;
  }

  private chipTone(chip: ComposerChip): string {
    if (chip.kind === 'file') {
      return this.palette().accentBlue;
    }
    if (chip.kind === 'session') {
      return this.palette().donePurple;
    }
    if (chip.kind === 'skill') {
      return this.palette().textPrimary;
    }
    return this.palette().textSecondary;
  }

  private chipFill(chip: ComposerChip): string {
    if (chip.kind === 'file') {
      return this.palette().accentBlueSoft;
    }
    if (chip.kind === 'session') {
      return this.palette().donePurpleSoft;
    }
    if (chip.kind === 'skill') {
      return this.palette().surfaceSubtle;
    }
    return this.palette().surfaceSubtle;
  }

  @Monitor('completedTurnSeq', 'runtime.status', 'focus.appInForeground',
    'focus.pendingApprovalInteractionId', 'focus.pendingQuestionInteractionId', 'runtime.planMode')
  onPromptPredictionConditionsChanged(): void {
    if (this.disposed) {
      return;
    }
    if (this.runtime.status === 'running' || this.streaming) {
      this.cancelPrediction('new_turn');
      return;
    }
    if (!this.canShowPredictionNow()) {
      if (this.predictionText.length > 0 || this.activePredictionId.length > 0) {
        this.cancelPrediction('dismissed');
      }
      return;
    }
    const seq: number = this.completedTurnSeq > 0
      ? this.completedTurnSeq
      : (this.queueController?.lastCompletedTurnSeq ?? 0);
    if (seq > this.observedCompletedTurnSeq) {
      this.observedCompletedTurnSeq = seq;
      void this.requestPromptPrediction();
    }
  }

  private canShowPredictionNow(): boolean {
    if (this.disposed || !this.focus.appInForeground || this.streaming || this.sending ||
      this.runtime.status !== 'idle') {
      return false;
    }
    if (this.focus.hasPendingApproval() || this.focus.hasPendingQuestion()) {
      return false;
    }
    const controller: ChatStreamController | undefined = this.queueController;
    if (controller !== undefined && (controller.pendingApprovals.length > 0 ||
      controller.pendingQuestions.length > 0 || controller.localQueue.hasPending() ||
      controller.queuedPrompts.length > 0)) {
      return false;
    }
    if (this.text.trim().length > 0 || this.chips.length > 0 || this.quoteRefs.length > 0) {
      return false;
    }
    if (this.runtime.planMode || this.runtime.goal !== undefined) {
      return false;
    }
    return this.resolveSessionId().length > 0;
  }

  private async requestPromptPrediction(): Promise<void> {
    if (!this.canShowPredictionNow()) {
      return;
    }
    const sessionId: string = this.resolveSessionId();
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, this.focus.activeHostId);
    if (!source.source.getCapabilities().experimentalPromptPrediction) {
      return;
    }
    this.cancelPrediction('new_turn');
    const predictionId: string = util.generateRandomUUID();
    const seq: number = ++this.predictionSeq;
    const completedTurnNumber: number = this.queueController?.lastCompletedTurnNumber ?? -1;
    const expectedTurnId: number = completedTurnNumber >= 0 ? completedTurnNumber + 1 : 0;
    this.activePredictionId = predictionId;
    this.predictionSource = source;
    try {
      const result: PredictPromptResponse = await source.source.predictPrompt(
        source.sessionId,
        { predictionId: predictionId, expectedTurnId: expectedTurnId },
        source.hostId
      );
      if (this.disposed || seq !== this.predictionSeq || this.activePredictionId !== predictionId ||
        !DataSourceProvider.isRemoteSourceCurrent(source) || !this.canShowPredictionNow()) {
        if (this.activePredictionId === predictionId) {
          this.activePredictionId = '';
          this.predictionSource = undefined;
        }
        return;
      }
      const suggestion: string = result.prediction.trim();
      if (suggestion.length > 0) {
        this.predictionText = suggestion;
      } else {
        this.activePredictionId = '';
        this.predictionSource = undefined;
      }
    } catch (_err) {
      if (seq === this.predictionSeq && this.activePredictionId === predictionId) {
        this.activePredictionId = '';
        this.predictionSource = undefined;
        this.predictionText = '';
      }
    }
  }

  private cancelPrediction(reason: PromptPredictionCancelReason): void {
    const predictionId: string = this.activePredictionId;
    const source: RemoteSourceSnapshot | undefined = this.predictionSource;
    this.predictionSeq += 1;
    this.activePredictionId = '';
    this.predictionSource = undefined;
    this.predictionText = '';
    if (predictionId.length > 0 && source !== undefined && source.sessionId.length > 0) {
      void source.source.cancelPromptPrediction(
        source.sessionId,
        { predictionId: predictionId, reason: reason },
        source.hostId
      ).catch(() => false);
    }
  }

  private applyPrediction(): void {
    const suggestion: string = this.predictionText.trim();
    if (suggestion.length === 0) {
      return;
    }
    void HapticFeedback.trigger('selection', this.preferences.hapticFeedbackEnabled);
    this.predictionSeq += 1;
    this.activePredictionId = '';
    this.predictionSource = undefined;
    this.predictionText = '';
    this.text = suggestion;
    this.persistSessionDraft(this.currentDraftKey);
  }

  private openSessionMentionPicker(): void {
    this.setPanel('session_mentions');
    void this.loadSessionMentionCandidates();
  }

  private async loadSessionMentionCandidates(): Promise<void> {
    const currentSessionId: string = this.resolveSessionId();
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(currentSessionId,
      this.focus.activeHostId);
    const seq: number = ++this.sessionMentionSeq;
    this.sessionMentionLoading = true;
    this.sessionMentionError = '';
    try {
      const workspaceMap: Map<string, string> = new Map<string, string>();
      try {
        const workspaces: WorkspaceItem[] = await source.source.listWorkspaces(false);
        for (let i = 0; i < workspaces.length; i++) {
          workspaceMap.set(workspaces[i].id, workspaces[i].name);
        }
      } catch (_wsErr) {
      }
      const query: SessionListQuery = {
        pageSize: 80,
        archived: 'false'
      };
      const listResp: SessionListResponse = await source.source.listSessions(query);
      if (this.disposed || seq !== this.sessionMentionSeq || !DataSourceProvider.isRemoteSourceCurrent(source)) {
        return;
      }
      const candidates: SessionMentionCandidate[] = [];
      for (let i = 0; i < listResp.items.length; i++) {
        const item: SessionSummary = listResp.items[i];
        if (item.id === currentSessionId || item.id.length === 0) {
          continue;
        }
        const wsName: string = workspaceMap.get(item.workspaceId) ?? '';
        candidates.push(new SessionMentionCandidate(
          item.id,
          item.workspaceId,
          item.title.length > 0 ? item.title : item.id,
          wsName,
          item.updatedAt
        ));
      }
      this.sessionMentionCandidates = candidates;
    } catch (_err) {
      if (!this.disposed && seq === this.sessionMentionSeq) {
        this.sessionMentionError = '会话列表读取失败，请确认电脑在线后重试';
      }
    } finally {
      if (!this.disposed && seq === this.sessionMentionSeq) {
        this.sessionMentionLoading = false;
      }
    }
  }

  private selectedSessionMentionIds(): string[] {
    const ids: string[] = [];
    for (let i = 0; i < this.chips.length; i++) {
      if (this.chips[i].kind === 'session') {
        ids.push(this.chips[i].value);
      }
    }
    return ids;
  }

  private pickSessionMention(candidate: SessionMentionCandidate): void {
    void HapticFeedback.trigger('selection', this.preferences.hapticFeedbackEnabled);
    this.upsertChip(buildSessionChip(
      candidate.workspaceId,
      candidate.sessionId,
      candidate.title,
      candidate.workspaceName
    ));
    this.closePanel();
    this.notice = `已引用会话 ${candidate.title}`;
    this.flashNoticeLater();
  }

  // Models, switch rules and session skills answer independently. All three start together under one
  // generation, but the model list and the cross-generation rules publish as soon as they are ready:
  // a slow or hanging skills read must not leave the sheet showing "no models". Skills commit on their
  // own arrival and own the `skillsLoading` flag.
  private loadCatalog(sessionId: string): void {
    const target: string = sessionId.length > 0 ? sessionId : this.resolveSessionId();
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(target, this.focus.activeHostId);
    const seq: number = ++this.catalogSeq;
    this.skillsLoading = true;
    void this.loadModelCatalog(seq, source);
    void this.loadSessionSkills(seq, source);
  }

  private isCatalogCurrent(seq: number, source: RemoteSourceSnapshot): boolean {
    return !this.disposed && seq === this.catalogSeq && source.sessionId === this.resolveSessionId() &&
      DataSourceProvider.isRemoteSourceCurrent(source);
  }

  private async loadModelCatalog(seq: number, source: RemoteSourceSnapshot): Promise<void> {
    const batch: CatalogBatch = new CatalogBatch();
    const reads: Promise<void>[] = [
      this.readModelsInto(batch, source),
      this.readSwitchConfigInto(batch, source)
    ];
    await Promise.all(reads);
    if (!this.isCatalogCurrent(seq, source)) {
      return;
    }
    this.modelOptions = batch.modelsOk ? batch.models : [];
    if (batch.switchOk) {
      this.switchConfig = batch.switchConfig;
    }
    void this.syncActiveThinkingSpec(this.runtime.model);
  }

  private async loadSessionSkills(seq: number, source: RemoteSourceSnapshot): Promise<void> {
    const batch: CatalogBatch = new CatalogBatch();
    await this.readSkillsInto(batch, source);
    if (this.isCatalogCurrent(seq, source)) {
      this.skillEntries = batch.skills;
      this.skillsLoading = false;
    }
  }

  private async readModelsInto(batch: CatalogBatch, source: RemoteSourceSnapshot): Promise<void> {
    try {
      const models: ModelAliasItem[] = await source.source.listModels(source.hostId);
      const mapped: ModelOptionEntry[] = [];
      for (let i: number = 0; i < models.length; i++) {
        mapped.push(new ModelOptionEntry(models[i]));
      }
      batch.models = mapped;
      batch.modelsOk = true;
    } catch (_err) {
      // A failed catalog read keeps the previous behavior of an empty option list.
    }
  }

  private async readSwitchConfigInto(batch: CatalogBatch, source: RemoteSourceSnapshot): Promise<void> {
    try {
      batch.switchConfig = await source.source.getModelSwitchConfirmConfig(source.hostId);
      batch.switchOk = true;
    } catch (_err) {
      // Cross-generation rules stay as last read.
    }
  }

  private async readSkillsInto(batch: CatalogBatch, source: RemoteSourceSnapshot): Promise<void> {
    try {
      batch.skills = await source.source.listSessionSkills(source.sessionId, source.hostId);
    } catch (_err) {
      batch.skills = [];
    }
  }

  private activeDataSource(): IRemoteDataSource {
    return DataSourceProvider.getActiveDataSource();
  }

  private currentModelOption(): ModelOptionEntry | undefined {
    return findModelOption(this.modelOptions, this.runtime.model);
  }

  private modelShortLabel(): string {
    const option: ModelOptionEntry | undefined = this.currentModelOption();
    if (option !== undefined) {
      return option.shortName;
    }
    return this.runtime.model.length > 0 ? this.runtime.model : '选择模型';
  }

  private currentThinkingSpec(): ThinkingSpec {
    return resolveModelThinkingSpec(this.currentModelOption(), this.activeThinkingSpec);
  }

  private modelThinkingLabel(): string {
    return formatModelThinkingSummary(this.modelShortLabel(), this.runtime.thinking, this.currentThinkingSpec());
  }

  private placeholderText(): string {
    if (!this.effectiveWriteEnabled()) {
      return '当前主机实时通道未就绪…';
    }
    if (this.streaming) {
      return this.preferences.runningSendBehavior === 'steer'
        ? '输入消息立即插队…'
        : '输入消息加入排队…';
    }
    return '输入消息…';
  }

  private hasPayload(): boolean {
    if (this.text.trim().length > 0) {
      return true;
    }
    if (this.quoteRefs.length > 0) {
      return true;
    }
    for (let i = 0; i < this.chips.length; i++) {
      if (this.chips[i].kind !== 'skill') {
        return true;
      }
    }
    return false;
  }

  private canSend(): boolean {
    return this.effectiveWriteEnabled() && !this.sending && !this.attachmentBusy && this.hasPayload();
  }

  private buildContentParts(): PromptContentPart[] {
    const parts: PromptContentPart[] = [];
    const mentions: string[] = [];
    const fileComments: string[] = [];
    const attachmentComments: string[] = [];
    const sessionMentions: string[] = [];
    for (let i = 0; i < this.chips.length; i++) {
      const chip: ComposerChip = this.chips[i];
      if (chip.kind === 'file') {
        mentions.push(`@${chip.value}`);
        if (chip.comment.trim().length > 0) {
          fileComments.push(formatFileChipCommentMarkdown(chip.value, chip.label, chip.comment));
        }
      } else if (chip.kind === 'upload') {
        if (chip.comment.trim().length > 0) {
          attachmentComments.push(formatAttachmentCommentBlock(chip.label, chip.comment));
        }
      } else if (chip.kind === 'session') {
        sessionMentions.push(buildSessionMentionMarkdown({
          workspaceId: chip.workspaceId,
          sessionId: chip.value,
          title: chip.label,
          workspaceName: chip.badge
        }));
      }
    }
    const segments: string[] = [];
    // Quotes lead the text part: each quote carries its own comment in the desktop `?source=...?comment=` format.
    for (let q = 0; q < this.quoteRefs.length; q++) {
      const ref: QuoteRef = this.quoteRefs[q];
      segments.push(buildQuoteMarkdown(ref.fullText, ref.source, ref.comment));
    }
    for (let i = 0; i < fileComments.length; i++) {
      segments.push(fileComments[i]);
    }
    for (let i = 0; i < attachmentComments.length; i++) {
      segments.push(attachmentComments[i]);
    }
    for (let i = 0; i < sessionMentions.length; i++) {
      segments.push(sessionMentions[i]);
    }
    const trimmed: string = this.text.trim();
    if (trimmed.length > 0) {
      segments.push(trimmed);
    }
    for (let i = 0; i < mentions.length; i++) {
      segments.push(mentions[i]);
    }
    const body: string = segments.join('\n');
    if (body.length > 0) {
      const textPart: PromptTextPart = { type: 'text', text: body };
      parts.push(textPart);
    }
    for (let i = 0; i < this.chips.length; i++) {
      const chip: ComposerChip = this.chips[i];
      if (chip.kind === 'upload') {
        parts.push(uploadedAttachmentPart(chip));
      } else if (chip.kind === 'file') {
        const filePart: PromptFilePart = { type: 'file', path: chip.value };
        parts.push(filePart);
      }
    }
    return parts;
  }

  private collectSkillRefs(): ActivatedSkillRef[] {
    const refs: ActivatedSkillRef[] = [];
    for (let i = 0; i < this.chips.length; i++) {
      const chip: ComposerChip = this.chips[i];
      if (chip.kind === 'skill' && chip.badge !== 'mode') {
        refs.push({ name: chip.value });
      }
    }
    return refs;
  }

  private clearSentDraft(): void {
    this.retryRequest = undefined;
    this.retrySignature = '';
    this.uploadSources.clear();
    this.sendError = '';
    this.crossGenConfirmedBeforeSend = false;
    this.text = '';
    this.selectedPaths = [];
    this.chips = [];
    this.quoteRefs = [];
    this.clearCommentEditorTarget();
    if (this.currentDraftKey.length > 0) {
      getComposerSessionDraftStore().delete(this.currentDraftKey);
    }
  }

  private promptSignature(parts: PromptContentPart[], skills: ActivatedSkillRef[]): string {
    return JSON.stringify([parts, skills]);
  }

  @Monitor('confirmedDirectId')
  onDirectPromptConfirmed(): void {
    if (this.sending || this.retryRequest === undefined || this.confirmedDirectId !== this.retryRequest.promptId) {
      return;
    }
    if (this.retrySignature === this.promptSignature(this.buildContentParts(), this.collectSkillRefs())) {
      this.clearSentDraft();
    } else {
      this.retryRequest = undefined;
      this.retrySignature = '';
      this.sendError = '';
    }
    this.notice = '电脑已收到消息';
    this.flashNoticeLater();
  }

  private async sendPrompt(): Promise<void> {
    if (!this.canSend()) {
      return;
    }
    const sessionId: string = this.resolveSessionId();
    const controller: ChatStreamController | undefined = this.queueController;
    if (sessionId.length === 0 || (controller !== undefined && !controller.isAttachedTo(sessionId))) {
      return;
    }
    void HapticFeedback.trigger('selection', this.preferences.hapticFeedbackEnabled);
    this.cancelPrediction('new_turn');
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, this.focus.activeHostId);
    const parts: PromptContentPart[] = this.buildContentParts();
    const skillRefs: ActivatedSkillRef[] = this.collectSkillRefs();
    const signature: string = this.promptSignature(parts, skillRefs);
    const retry: SubmitPromptRequest | undefined = this.retrySignature === signature ? this.retryRequest : undefined;
    const id: string = retry?.promptId ?? util.generateRandomUUID();
    const request: SubmitPromptRequest = retry ?? {
      content: parts,
      agentId: 'main',
      promptId: id,
      model: this.runtime.model,
      thinking: this.runtime.thinking,
      permissionMode: this.runtime.permissionMode,
      swarmMode: this.runtime.swarmMode
    };
    if (retry === undefined && skillRefs.length > 0) {
      request.skills = skillRefs;
    }
    const isRunning: boolean = this.streaming || (controller !== undefined &&
      (controller.isStreaming || controller.runtime.status === 'running'));
    const preferSteer: boolean = isRunning && this.preferences.runningSendBehavior === 'steer';
    const draft: LocalPromptDraft = new LocalPromptDraft(id, request, this.text, this.chips,
      this.quoteRefs, '', source.hostId, source);
    if (retry === undefined && !preferSteer && controller?.enqueueIfBusy(draft, sessionId, this.streaming) === true) {
      this.clearSentDraft();
      this.notice = this.streaming || controller.isStreaming || controller.localQueue.sendingId.length > 0
        ? '已加入排队，本轮结束后自动发送'
        : '已加入排队，可在排队区手动发送';
      this.flashNoticeLater();
      this.onPromptSubmitted?.();
      return;
    }
    this.sending = true;
    this.sendError = '';
    this.retryRequest = request;
    this.retrySignature = signature;
    const seq: number = ++this.sendSeq;
    const queue: LocalSessionPromptQueue | undefined = controller?.localQueue;
    if (retry === undefined) {
      queue?.trackDirect(id);
    }
    try {
      if (retry !== undefined) {
        await controller?.syncQueue();
        if (!this.isCurrentSend(seq, source)) {
          return;
        }
        if (queue?.confirmedDirectId === id) {
          this.clearSentDraft();
          this.notice = '电脑已收到消息';
          this.flashNoticeLater();
          return;
        }
      }
      const submitted = preferSteer
        ? await source.source.steerPrompt(source.sessionId, request, source.hostId)
        : await source.source.submitPrompt(source.sessionId, request, source.hostId);
      if (!this.isCurrentSend(seq, source)) {
        return;
      }
      if (!promptAccepted(submitted) && queue?.confirmedDirectId !== id) {
        this.retryRequest = undefined;
        this.retrySignature = '';
        this.sendError = submitted.status === 'blocked' ? '远端未接受消息，请检查内容后重试' : '消息发送失败，请重试';
        return;
      }
      this.clearSentDraft();
      this.notice = preferSteer
        ? '已立即插队发送'
        : (submitted.status === 'queued' ? '已加入远端排队' : '');
      if (this.notice.length > 0) {
        this.flashNoticeLater();
      }
      this.onPromptSubmitted?.();
    } catch (err) {
      if (this.isCurrentSend(seq, source)) {
        if (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.FILE_ID_NOT_FOUND) {
          this.retryRequest = undefined;
          this.retrySignature = '';
          this.sendError = EXPIRED_ATTACHMENT_NOTICE;
        } else {
          this.sendError = '发送失败，请检查电脑连接后重试';
          void controller?.syncQueue();
        }
      }
    } finally {
      if (this.isCurrentSend(seq, source)) {
        this.sending = false;
        this.onDirectPromptConfirmed();
      }
    }
  }

  private isCurrentSend(seq: number, source: RemoteSourceSnapshot): boolean {
    return !this.disposed && seq === this.sendSeq && source.sessionId === this.resolveSessionId() &&
      DataSourceProvider.isRemoteSourceCurrent(source);
  }

  private async stopStreaming(): Promise<void> {
    if (!this.effectiveWriteEnabled()) {
      this.sendError = this.effectiveWriteDisabledReason() || '当前主机实时通道未就绪，暂不可停止生成';
      return;
    }
    if (this.onStopRequested !== undefined) {
      this.onStopRequested();
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.resolveSessionId(),
      this.focus.activeHostId);
    try {
      await source.source.cancelSession(source.sessionId, { agentId: 'main' }, source.hostId);
    } catch (_err) {
      this.sendError = '中断请求失败';
    }
  }

  private async patchAgentConfig(patch: SessionAgentConfigPatch): Promise<boolean> {
    if (!this.effectiveWriteEnabled()) {
      this.sheetMessage = this.effectiveWriteDisabledReason() || '当前主机实时通道未就绪，暂不可修改配置';
      this.showToast(this.sheetMessage);
      return false;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.resolveSessionId(),
      this.focus.activeHostId);
    try {
      const updated: UpdateSessionProfileResult = await source.source.updateSessionProfile(source.sessionId,
        { agentConfig: patch }, source.hostId);
      if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source)) {
        return false;
      }
      this.runtime.model = updated.agent.model;
      this.runtime.thinking = updated.agent.thinking;
      this.runtime.permissionMode = updated.agent.permissionMode;
      this.runtime.planMode = updated.agent.planMode;
      this.runtime.swarmMode = updated.agent.swarmMode;
      this.runtime.towerMode = updated.agent.towerMode;
      if (patch.goalControl !== undefined || patch.goalObjective !== undefined || updated.agent.goal !== undefined) {
        this.runtime.goal = updated.agent.goal;
      }
      this.focus.bumpSessionMutation();
      return true;
    } catch (_err) {
      if (!this.disposed && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.sheetMessage = '配置更新失败，请确认电脑在线';
        this.showToast(this.sheetMessage);
      }
      return false;
    }
  }

  private async applySheetChange(
    busyKey: string,
    pendingLabel: string,
    successLabel: string,
    patch: SessionAgentConfigPatch
  ): Promise<boolean> {
    if (this.sheetBusy.length > 0) {
      return false;
    }
    this.sheetBusy = busyKey;
    this.sheetMessage = pendingLabel;
    const sessionId: string = this.resolveSessionId();
    const ok: boolean = await this.patchAgentConfig(patch);
    if (this.disposed || sessionId !== this.resolveSessionId()) {
      return false;
    }
    if (ok) {
      void HapticFeedback.trigger('selection', this.preferences.hapticFeedbackEnabled);
      this.sheetMessage = successLabel;
      this.showToast(successLabel);
    }
    this.sheetBusy = '';
    return ok;
  }

  private async pickPermission(mode: PermissionMode, closeAfter: boolean): Promise<void> {
    if (mode === this.runtime.permissionMode) {
      if (closeAfter) {
        this.closePanel();
      }
      return;
    }
    const ok: boolean = await this.applySheetChange(
      `permission:${mode}`,
      `正在切换权限为${permissionModeLabel(mode)}…`,
      `权限已切换为${permissionModeLabel(mode)}`,
      { permissionMode: mode }
    );
    if (ok && closeAfter) {
      this.closePanel();
    }
  }

  private toggleFavoriteModel(modelId: string): void {
    const favorited: boolean = this.preferences.toggleFavoriteModel(modelId);
    this.favoriteModelIds = this.preferences.favoriteModelIds.slice();
    const target: ModelOptionEntry | undefined = findModelOption(this.modelOptions, modelId);
    const name: string = target !== undefined ? target.displayName : modelId;
    this.notice = favorited ? `已收藏 ${name}` : `已取消收藏 ${name}`;
    this.flashNoticeLater();
  }

  private permissionSymbol(): Resource {
    if (this.runtime.permissionMode === 'auto') {
      return $r('sys.symbol.bolt_shield_fill');
    }
    if (this.runtime.permissionMode === 'yolo') {
      return $r('sys.symbol.bolt_shield');
    }
    return $r('sys.symbol.lock_shield');
  }

  private permissionTone(): string {
    if (this.runtime.permissionMode === 'auto') {
      return this.palette().dangerRed;
    }
    if (this.runtime.permissionMode === 'yolo') {
      return this.palette().warningAmber;
    }
    return this.palette().textTertiary;
  }

  private permissionToneFill(): string {
    if (this.runtime.permissionMode === 'auto') {
      return this.palette().dangerRedSoft;
    }
    if (this.runtime.permissionMode === 'yolo') {
      return this.palette().warningAmberSoft;
    }
    return TRANSPARENT_FILL;
  }

  private openPermissionPanel(): void {
    if (this.panel === 'permission') {
      this.closePanel();
      return;
    }
    this.setPanel('permission');
    if (this.sheetBusy.length === 0) {
      this.sheetMessage = '';
    }
  }

  private handleTextChange(value: string): void {
    const previous: string = this.text;
    this.text = value;
    if (this.slashDismissedForText.length > 0 && this.slashDismissedForText !== value) {
      this.slashDismissedForText = '';
    }
    this.slashSelectedIndex = 0;
    if (value.length > 0) {
      this.cancelPrediction('user_input');
    }
    if (value.length === previous.length + 1) {
      const typed: string = value.charAt(value.length - 1);
      const prefix: string = value.substring(0, value.length - 1);
      if (typed === '@' && (prefix.length === 0 || prefix.endsWith(' ') || prefix.endsWith('\n'))) {
        this.text = prefix;
        this.persistSessionDraft(this.currentDraftKey);
        this.openComputerFileBrowser();
        return;
      }
    }
    this.persistSessionDraft(this.currentDraftKey);
  }

  @Computed
  get computedSlashMatch(): SlashQueryMatch {
    if (this.panel !== 'closed' || this.slashDismissedForText === this.text) {
      return { active: false, query: '', startIndex: -1, endIndex: -1 };
    }
    return extractActiveSlashQuery(this.text);
  }

  @Computed
  get computedSlashSuggestions(): RankedSkillSuggestion[] {
    const match: SlashQueryMatch = this.computedSlashMatch;
    if (!match.active) {
      return [];
    }
    return rankAndFilterSkills(
      this.skillEntries,
      match.query,
      this.preferences.recentSkillIds,
      SLASH_SKILL_SUGGESTION_LIMIT
    );
  }

  private activeSlashMatch(): SlashQueryMatch {
    return this.computedSlashMatch;
  }

  private isSlashOverlayVisible(): boolean {
    return this.computedSlashMatch.active;
  }

  private slashOverlayScrollMaxHeight(): number {
    const hasTopChips: boolean = this.modeChips().length > 0 || this.chips.length > 0 || this.quoteRefs.length > 0;
    return computeSlashOverlayScrollMaxHeight(
      this.stageHeightVp,
      this.topReserveVp,
      this.compactHeight,
      hasTopChips
    );
  }

  private slashSuggestions(): RankedSkillSuggestion[] {
    return this.computedSlashSuggestions;
  }

  private openAddPanelForSkillSearch(query: string): void {
    this.sheetInitialSkillQuery = query;
    this.openAddPanel(true);
  }

  private handleComposerKeyEvent(event: KeyEvent): void {
    if (event.type !== KeyType.Down || !this.isSlashOverlayVisible()) {
      return;
    }
    if (event.keyCode === KEYCODE_ESCAPE) {
      this.slashDismissedForText = this.text;
      event.stopPropagation();
      return;
    }
    const suggestions: RankedSkillSuggestion[] = this.slashSuggestions();
    if (suggestions.length === 0) {
      return;
    }
    if (event.keyCode === KEYCODE_DPAD_DOWN) {
      this.slashSelectedIndex = stepSlashHighlightIndex(this.slashSelectedIndex, suggestions.length, 1);
      event.stopPropagation();
      return;
    }
    if (event.keyCode === KEYCODE_DPAD_UP) {
      this.slashSelectedIndex = stepSlashHighlightIndex(this.slashSelectedIndex, suggestions.length, -1);
      event.stopPropagation();
      return;
    }
    if (event.keyCode === KEYCODE_ENTER || event.keyCode === KEYCODE_NUMPAD_ENTER) {
      const idx: number = Math.min(Math.max(0, this.slashSelectedIndex), suggestions.length - 1);
      void this.activateSkill(suggestions[idx].skill.name);
      event.stopPropagation();
    }
  }

  private usePopover(): boolean {
    return this.bp.widthVp >= 840;
  }

  private shortPanelMaxHeight(popover: boolean): number {
    return computeComposerSheetMaxHeight(this.stageHeightVp, this.bp.heightVp, popover);
  }

  private setPanel(next: ComposerPanel): void {
    this.panel = next;
    if (next !== 'closed') {
      this.renderedSheetPanel = next;
    }
  }

  private effectiveSheetPanel(): ComposerPanel {
    return this.panel !== 'closed' ? this.panel : this.renderedSheetPanel;
  }

  private sheetVisible(): boolean {
    return this.panel !== 'closed' && (!this.usePopover() || this.panel === 'computer_files' ||
      this.panel === 'chip_comment');
  }

  private openAddPanel(focusSkills: boolean = false): void {
    if (this.panel === 'computer_files') {
      this.invalidateBrowser();
    }
    this.sheetFocusSkills = focusSkills;
    this.setPanel('add');
    if (this.sheetBusy.length === 0) {
      this.sheetMessage = '';
    }
  }

  private openRuntimePanel(focusContext: boolean): void {
    // PersistenceV2 may finish restoring after the first mount, so re-read favorites on every open.
    this.favoriteModelIds = this.preferences.favoriteModelIds.slice();
    this.focusContext = focusContext;
    this.compactEditorOpen = false;
    this.compactInstruction = '';
    this.runtimePresentation += 1;
    this.setPanel('runtime');
    if (this.sheetBusy.length === 0) {
      this.sheetMessage = '';
    }
  }

  private cancelBrowserPendingWork(): void {
    this.browserSeq += 1;
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
    this.browserLoading = false;
  }

  private cleanupClosedSheetState(): void {
    if (this.panel !== 'closed') {
      return;
    }
    this.invalidateBrowser();
    this.clearCommentEditorTarget();
    this.sheetFocusSkills = false;
    this.sheetInitialSkillQuery = '';
    this.focusContext = false;
    if (!this.switchBusy) {
      this.switchConfirmOpen = false;
      this.pendingModelId = '';
    }
    this.sheetMessage = '';
  }

  private closePanel(): void {
    const closingSheet: boolean = this.sheetVisible();
    this.panel = 'closed';
    if (closingSheet) {
      // Keep the sheet body mounted until `onDisappear` finishes so dismissing never flashes blank.
      this.cancelBrowserPendingWork();
      return;
    }
    this.cleanupClosedSheetState();
  }

  private openComputerFileBrowser(): void {
    this.setPanel('computer_files');
    this.browserTab = 'recent';
    this.selectedPaths = [];
    void this.loadRecentChanges();
  }

  private invalidateBrowser(): void {
    this.browserSeq += 1;
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
    this.browserLoading = false;
    this.browserEntries = [];
    this.gitSummary = '';
  }

  private isBrowserCurrent(seq: number, source: RemoteSourceSnapshot): boolean {
    return !this.disposed && this.panel === 'computer_files' && seq === this.browserSeq &&
      source.sessionId === this.resolveSessionId() && DataSourceProvider.isRemoteSourceCurrent(source);
  }

  private async loadRecentChanges(): Promise<void> {
    this.invalidateBrowser();
    const seq: number = this.browserSeq;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.resolveSessionId(),
      this.focus.activeHostId);
    this.browserLoading = true;
    try {
      const status: GitStatusResponse = await source.source.getGitStatus(source.sessionId, undefined, source.hostId);
      if (this.isBrowserCurrent(seq, source)) {
        this.browserEntries = mapGitEntries(status);
        this.gitSummary = `${status.branch} · +${status.additions} / -${status.deletions}`;
      }
    } catch (_err) {
      return;
    } finally {
      if (this.isBrowserCurrent(seq, source)) {
        this.browserLoading = false;
      }
    }
  }

  // The demo data source returns one flat file tree, so drilling down projects the visible level
  // from path prefixes and synthesizes the intermediate directories the user can tap through.
  private async loadDirectory(path: string): Promise<void> {
    this.invalidateBrowser();
    const seq: number = this.browserSeq;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.resolveSessionId(),
      this.focus.activeHostId);
    this.browserPath = path;
    this.browserLoading = true;
    try {
      const response: FsListResponse = await source.source.listSessionFiles(source.sessionId,
        buildBrowseRequest(path), source.hostId);
      if (this.isBrowserCurrent(seq, source)) {
        this.browserEntries = projectDirectoryLevel(normalizeEntryList(response.items), path);
      }
    } catch (_err) {
      return;
    } finally {
      if (this.isBrowserCurrent(seq, source)) {
        this.browserLoading = false;
      }
    }
  }

  private scheduleSearch(query: string): void {
    this.invalidateBrowser();
    this.browserQuery = query;
    if (query.trim().length === 0) {
      return;
    }
    const seq: number = this.browserSeq;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.resolveSessionId(),
      this.focus.activeHostId);
    this.browserLoading = true;
    this.searchTimer = setTimeout(() => {
      this.searchTimer = -1;
      if (this.isBrowserCurrent(seq, source)) {
        void this.runSearch(query);
      }
    }, 180);
  }

  private async runSearch(query: string): Promise<void> {
    this.invalidateBrowser();
    const trimmed: string = query.trim();
    if (trimmed.length === 0) {
      return;
    }
    const seq: number = this.browserSeq;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.resolveSessionId(),
      this.focus.activeHostId);
    this.browserLoading = true;
    try {
      const response: FsSearchResponse = await source.source.searchSessionFiles(source.sessionId,
        buildSearchRequest(trimmed), source.hostId);
      if (this.isBrowserCurrent(seq, source)) {
        this.browserEntries = mapSearchHits(response.items);
      }
    } catch (_err) {
      return;
    } finally {
      if (this.isBrowserCurrent(seq, source)) {
        this.browserLoading = false;
      }
    }
  }

  private toggleBrowserSelection(entry: ComputerFileEntry): void {
    if (entry.isDirectory) {
      return;
    }
    if (this.selectedPaths.indexOf(entry.path) >= 0) {
      this.selectedPaths = this.selectedPaths.filter((path: string) => path !== entry.path);
    } else {
      this.selectedPaths = this.selectedPaths.concat([entry.path]);
    }
    this.persistSessionDraft(this.currentDraftKey);
  }

  private confirmComputerFiles(): void {
    for (let i = 0; i < this.selectedPaths.length; i++) {
      this.upsertChip(buildFileChip(this.selectedPaths[i]));
    }
    this.notice = `已引用 ${this.selectedPaths.length} 个电脑文件`;
    this.flashNoticeLater();
    this.closePanel();
  }

  private isCurrentUpload(seq: number, source: RemoteSourceSnapshot): boolean {
    return !this.disposed && seq === this.attachmentSeq && source.sessionId === this.resolveSessionId() &&
      DataSourceProvider.isRemoteSourceCurrent(source);
  }

  private async addAttachments(source: PhoneAttachmentSource): Promise<void> {
    if (this.attachmentBusy || this.sending || this.resolveSessionId().length === 0) {
      return;
    }
    const seq: number = ++this.attachmentSeq;
    const origin: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.resolveSessionId(),
      this.focus.activeHostId);
    this.attachmentBusy = true;
    this.attachmentStatus = '';
    let uploaded: number = 0;
    const errors: string[] = [];
    try {
      const uris: string[] = await pickPhoneAttachments(source, this.getUIContext().getHostContext());
      if (uris.length === 0) {
        return;
      }
      // Photo picker URIs must be opened outside the picker completion callback.
      await new Promise<void>((resolve) => {
        setTimeout(() => resolve(), 0);
      });
      for (let i: number = 0; i < uris.length; i++) {
        if (!this.isCurrentUpload(seq, origin)) {
          return;
        }
        const uri: string = uris[i];
        const name: string = phoneAttachmentName(uri);
        this.attachmentStatus = `正在上传 ${i + 1}/${uris.length} · ${name}`;
        let payload: UploadFilePayload;
        try {
          payload = await readPhoneAttachment(uri);
        } catch (err) {
          const message: string = (err as Error).message;
          errors.push(message?.startsWith(name) ? message : `${name} 读取失败，请重新选择`);
          continue;
        }
        if (!this.isCurrentUpload(seq, origin)) {
          return;
        }
        try {
          const meta: UploadedFileMeta = await origin.source.uploadFile(payload, origin.hostId);
          if (!this.isCurrentUpload(seq, origin)) {
            this.deleteStagedUpload(meta.id, origin);
            return;
          }
          this.uploadSources.set(meta.id, origin);
          this.upsertChip(new ComposerChip('upload', payload.fileName, meta.id,
            `upload-${meta.id}`, payload.mimeType, meta.size));
          uploaded += 1;
        } catch (_err) {
          errors.push(`${name} 上传失败，请检查电脑连接后重试`);
        }
      }
    } catch (_err) {
      errors.push('无法打开系统选择器，请重试');
    } finally {
      if (this.isCurrentUpload(seq, origin)) {
        this.attachmentBusy = false;
        this.attachmentStatus = errors.join('\n');
        if (errors.length > 0) {
          this.sendError = errors[0];
          if (uploaded > 0) {
            this.notice = `已上传 ${uploaded} 个附件`;
            this.flashNoticeLater();
          }
        } else if (uploaded > 0) {
          this.sendError = '';
          this.notice = `已上传 ${uploaded} 个附件`;
          this.flashNoticeLater();
          if (this.panel === 'phone_upload') {
            this.closePanel();
          }
        }
      }
    }
  }

  private async activateSkill(name: string): Promise<void> {
    if (this.sheetBusy.length > 0) {
      return;
    }
    if (!this.effectiveWriteEnabled()) {
      this.sheetMessage = this.effectiveWriteDisabledReason() || '当前主机实时通道未就绪，暂不可激活 Skill';
      return;
    }
    const sessionId: string = this.resolveSessionId();
    const hostId: string = this.focus.activeHostId;
    const ds: IRemoteDataSource = this.activeDataSource();
    this.sheetBusy = `skill:${name}`;
    this.sheetMessage = `正在激活 ${name}…`;
    try {
      const result = await ds.activateSkill(sessionId, name, undefined, hostId || undefined);
      if (sessionId !== this.resolveSessionId()) {
        return;
      }
      if (result.activated) {
        this.preferences.recordRecentSkill(name);
        const slashMatch: SlashQueryMatch = extractActiveSlashQuery(this.text);
        if (slashMatch.active) {
          this.text = stripSlashQueryFromText(this.text, slashMatch);
          this.persistSessionDraft(this.currentDraftKey);
        }
        this.slashSelectedIndex = 0;
        this.slashDismissedForText = '';
        this.upsertChip(new ComposerChip('skill', name, name, `skill-${name}`));
        this.notice = `已激活 Skill ${name}`;
        this.flashNoticeLater();
        this.closePanel();
      } else {
        this.sheetMessage = `Skill ${name} 激活失败`;
      }
    } catch (_err) {
      if (sessionId === this.resolveSessionId()) {
        this.sheetMessage = `Skill ${name} 激活失败`;
      }
    } finally {
      if (sessionId === this.resolveSessionId()) {
        this.sheetBusy = '';
      }
    }
  }

  private async resolveTargetThinkingSpec(modelId: string, source: RemoteSourceSnapshot): Promise<ThinkingSpec> {
    const cached: ThinkingSpec | undefined = this.thinkingSpecsByModel.get(modelId);
    if (cached !== undefined) {
      return cached;
    }
    const target: ModelOptionEntry | undefined = findModelOption(this.modelOptions, modelId);
    try {
      const remoteSpec: ThinkingSpec = await source.source.getThinkingSpec(modelId, source.hostId);
      if (!this.disposed && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.thinkingSpecsByModel.set(modelId, remoteSpec);
      }
      return remoteSpec;
    } catch (_err) {
      return resolveModelThinkingSpec(target);
    }
  }

  private async resolveNextEffortForModel(modelId: string, source: RemoteSourceSnapshot): Promise<ThinkingEffort> {
    const spec: ThinkingSpec = await this.resolveTargetThinkingSpec(modelId, source);
    return selectThinkingEffortForModel(spec, this.runtime.thinking);
  }

  private requestModelSwitch(modelId: string): void {
    if (!this.effectiveWriteEnabled()) {
      this.sheetMessage = this.effectiveWriteDisabledReason() || '当前主机实时通道未就绪，暂不可切换模型';
      return;
    }
    const target: ModelOptionEntry | undefined = findModelOption(this.modelOptions, modelId);
    if (target === undefined || modelId === this.runtime.model || this.sheetBusy.length > 0) {
      return;
    }
    if (!this.crossGenConfirmedBeforeSend) {
      const rule: ModelSwitchConfirmRule | undefined = findSwitchRule(
        this.switchConfig,
        this.runtime.model,
        modelId
      );
      if (rule !== undefined) {
        this.pendingRuleView = rule;
        this.pendingModelId = modelId;
        this.switchConfirmOpen = true;
        return;
      }
    }
    void this.applyModelSwitchWithSpec(modelId, false);
  }

  private async applyModelSwitchWithSpec(modelId: string, markCrossGenConfirmed: boolean = false): Promise<void> {
    if (modelId.length === 0 || !this.effectiveWriteEnabled()) {
      return;
    }
    const sessionId: string = this.resolveSessionId();
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, this.focus.activeHostId);
    this.switchBusy = true;
    this.pendingModelId = modelId;
    this.sheetBusy = 'model';
    this.sheetMessage = `正在切换到 ${modelId}…`;
    const effort: ThinkingEffort = await this.resolveNextEffortForModel(modelId, source);
    if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source)) {
      if (!this.disposed) {
        this.switchBusy = false;
        this.sheetBusy = '';
      }
      return;
    }
    const ok: boolean = await this.patchAgentConfig({ model: modelId, thinking: effort });
    if (sessionId !== this.resolveSessionId()) {
      return;
    }
    if (ok) {
      if (markCrossGenConfirmed) {
        this.crossGenConfirmedBeforeSend = true;
      }
      const spec: ThinkingSpec | undefined = this.thinkingSpecsByModel.get(modelId);
      if (spec !== undefined) {
        this.activeThinkingSpec = spec;
      }
      this.sheetMessage = `已切换至 ${modelId}`;
      this.showToast(this.sheetMessage);
      this.switchConfirmOpen = false;
    }
    if (!this.switchConfirmOpen) {
      this.pendingModelId = '';
    }
    this.switchBusy = false;
    this.sheetBusy = '';
  }

  private async switchWithNewSession(): Promise<void> {
    const modelId: string = this.pendingModelId;
    if (modelId.length === 0 || !this.effectiveWriteEnabled()) {
      return;
    }
    const sessionId: string = this.resolveSessionId();
    const workspaceId: string = this.focus.activeWorkspaceId;
    const workspaceName: string = this.focus.activeWorkspaceName;
    const hostId: string = this.focus.activeHostId;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, hostId);
    this.switchBusy = true;
    this.sheetMessage = '';
    const effort: ThinkingEffort = await this.resolveNextEffortForModel(modelId, source);
    if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source)) {
      if (!this.disposed) {
        this.switchBusy = false;
        this.sheetBusy = '';
      }
      return;
    }
    try {
      const created: SessionSummary = await source.source.createSession({
        title: `${this.focus.activeSessionTitle} · ${modelId}`,
        workspaceId: workspaceId,
        agentConfig: { model: modelId, thinking: effort }
      }, hostId || undefined);
      if (sessionId !== this.resolveSessionId() || hostId !== this.focus.activeHostId) {
        return;
      }
      this.focus.selectSession(workspaceId, workspaceName, created.id, created.title, hostId);
      this.showToast('已新建会话并切换模型');
    } catch (_err) {
      this.sheetMessage = '新建会话失败，请确认电脑在线';
      this.switchBusy = false;
      return;
    }
    this.switchBusy = false;
    this.sheetBusy = '';
    this.sheetMessage = '';
    this.closePanel();
  }

  private async switchWithCompact(): Promise<void> {
    const modelId: string = this.pendingModelId;
    if (modelId.length === 0 || !this.effectiveWriteEnabled()) {
      return;
    }
    const sessionId: string = this.resolveSessionId();
    const hostId: string = this.focus.activeHostId;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, hostId);
    this.switchBusy = true;
    this.sheetBusy = 'model';
    this.sheetMessage = '正在压缩上下文并切换模型…';
    const effort: ThinkingEffort = await this.resolveNextEffortForModel(modelId, source);
    if (this.disposed || !DataSourceProvider.isRemoteSourceCurrent(source)) {
      if (!this.disposed) {
        this.switchBusy = false;
        this.sheetBusy = '';
      }
      return;
    }
    try {
      await source.source.compactSession(sessionId, { instruction: '跨代模型切换前压缩上下文' }, hostId || undefined);
      if (this.disposed || sessionId !== this.resolveSessionId() || hostId !== this.focus.activeHostId) {
        return;
      }
      this.onCompactionRequested?.();
      const ok: boolean = await this.patchAgentConfig({ model: modelId, thinking: effort });
      if (ok) {
        const spec: ThinkingSpec | undefined = this.thinkingSpecsByModel.get(modelId);
        if (spec !== undefined) {
          this.activeThinkingSpec = spec;
        }
        this.crossGenConfirmedBeforeSend = true;
        this.sheetMessage = '已压缩上下文并切换模型';
        this.showToast(this.sheetMessage);
        this.pendingModelId = '';
        this.switchConfirmOpen = false;
      }
    } catch (_err) {
      if (sessionId === this.resolveSessionId()) {
        this.sheetMessage = '压缩并切换失败，请确认电脑在线';
      }
    } finally {
      if (sessionId === this.resolveSessionId()) {
        this.switchBusy = false;
        this.sheetBusy = '';
      }
    }
  }

  private async runCompact(instruction: string): Promise<void> {
    if (this.sheetBusy.length > 0 || this.runtime.compacting) {
      return;
    }
    if (!this.effectiveWriteEnabled()) {
      this.sheetMessage = this.effectiveWriteDisabledReason() || '当前主机实时通道未就绪，暂不可压缩上下文';
      return;
    }
    const text: string = instruction.trim();
    const sessionId: string = this.resolveSessionId();
    const hostId: string = this.focus.activeHostId;
    this.sheetBusy = 'compact';
    this.sheetMessage = '正在请求压缩上下文…';
    const ds: IRemoteDataSource = this.activeDataSource();
    try {
      const request: CompactSessionRequest = text.length > 0
        ? { instruction: text }
        : {};
      await ds.compactSession(sessionId, request, hostId || undefined);
      if (this.disposed || sessionId !== this.resolveSessionId()) {
        return;
      }
      this.sheetMessage = '已开始压缩，进度会显示在上下文指示器上';
      this.showToast('已开始压缩上下文');
      this.onCompactionRequested?.();
      this.compactInstruction = '';
      this.compactEditorOpen = false;
      this.focus.bumpSessionMutation();
    } catch (_err) {
      if (sessionId === this.resolveSessionId()) {
        this.sheetMessage = '当前会话暂不可压缩，请确认电脑在线且上下文足够';
        this.showToast('当前会话暂不可压缩');
      }
    } finally {
      if (sessionId === this.resolveSessionId()) {
        this.sheetBusy = '';
      }
    }
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({
        message: message,
        duration: 2000
      });
    } catch (_err) {
      // Toast is best-effort; the panel-local status line already carries the same result.
    }
  }

  private async applyGoal(): Promise<void> {
    const objective: string = this.goalDraft.trim();
    if (objective.length === 0) {
      this.goalInputOpen = false;
      return;
    }
    if (this.sheetBusy.length > 0) {
      return;
    }
    this.sheetBusy = 'goal';
    this.sheetMessage = '正在启动 Goal…';
    const ok: boolean = await this.patchAgentConfig({ goalObjective: objective });
    if (ok) {
      this.sheetMessage = 'Goal 已启动';
      this.showToast(this.sheetMessage);
      this.goalDraft = '';
      this.goalInputOpen = false;
    }
    this.sheetBusy = '';
  }

  private async toggleMode(value: string): Promise<void> {
    if (this.sheetBusy.length > 0) {
      return;
    }
    if (value === 'plan') {
      const next: boolean = !this.runtime.planMode;
      await this.applySheetChange(
        'plan',
        next ? '正在开启 Plan…' : '正在关闭 Plan…',
        next ? 'Plan 已开启' : 'Plan 已关闭',
        { planMode: next }
      );
      return;
    }
    if (value === 'swarm') {
      const next: boolean = !this.runtime.swarmMode;
      await this.applySheetChange(
        'swarm',
        next ? '正在开启 Swarm…' : '正在关闭 Swarm…',
        next ? 'Swarm 已开启' : 'Swarm 已关闭',
        { swarmMode: next }
      );
      return;
    }
    if (value === 'tower') {
      const next: boolean = !this.runtime.towerMode;
      await this.applySheetChange(
        'tower',
        next ? '正在开启 Tower…' : '正在关闭 Tower…',
        next ? 'Tower 已开启' : 'Tower 已关闭',
        { towerMode: next }
      );
      return;
    }
    if (value === 'goal') {
      if (this.runtime.goal !== undefined) {
        await this.applySheetChange('goal', '正在取消 Goal…', 'Goal 已取消', { goalControl: 'cancel' });
        return;
      }
      this.goalDraft = '';
      this.goalInputOpen = true;
      this.closePanel();
    }
  }

  private commentPreview(comment: string): string {
    const trimmed: string = comment.trim().replace(/\s+/g, ' ');
    if (trimmed.length === 0) {
      return '';
    }
    return trimmed.length > 10 ? `${trimmed.substring(0, 10)}…` : trimmed;
  }

  private isCommentableChip(chip: ComposerChip): boolean {
    return chip.badge !== 'mode' && (chip.kind === 'file' || chip.kind === 'upload');
  }

  @Builder
  private renderChip(chip: ComposerChip): void {
    Row({ space: 5 }) {
      Row({ space: 5 }) {
        if (chip.kind === 'file') {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(11)
            .fontColor([this.chipTone(chip)])
        } else if (chip.kind === 'upload') {
          SymbolGlyph($r('sys.symbol.paperclip'))
            .fontSize(11)
            .fontColor([this.chipTone(chip)])
        } else if (chip.kind === 'session') {
          SymbolGlyph($r('sys.symbol.message_on_message'))
            .fontSize(11)
            .fontColor([this.chipTone(chip)])
        } else if (chip.badge === 'mode') {
          Row()
            .width(5)
            .height(5)
            .borderRadius(3)
            .backgroundColor(this.palette().textSecondary)
        } else {
          SymbolGlyph($r('sys.symbol.wand_and_stars'))
            .fontSize(11)
            .fontColor([this.chipTone(chip)])
        }

        Text(chip.label)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.preferences.appFontScale, 13))
          .fontColor(chip.badge === 'mode' ? this.modeChipColor() : this.chipTone(chip))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: chip.comment.trim().length > 0 ? 116 : 150 })

        if (this.isCommentableChip(chip) && chip.comment.trim().length > 0) {
          Text(`· ${this.commentPreview(chip.comment)}`)
            .fontSize(scaleChromeFontSize(10, this.preferences.appFontScale))
            .fontColor(this.palette().accentBlue)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 88 })
        }
      }
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (chip.badge === 'mode') {
          void this.toggleMode(chip.value);
          return;
        }
        if (this.isCommentableChip(chip) || chip.kind === 'session') {
          this.openChipCommentEditor(chip);
          return;
        }
        this.removeChip(chip.chipId);
      })

      if (chip.badge !== 'mode') {
        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(10)
            .fontColor([this.palette().textTertiary])
        }
        .width(24)
        .height(24)
        .justifyContent(FlexAlign.Center)
        .accessibilityText(`移除 ${chip.label}`)
        .onClick(() => {
          this.removeChip(chip.chipId);
        })
      }
    }
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(chip.badge === 'mode' ? this.modeChipFill() : this.chipFill(chip))
    .border(this.isCommentableChip(chip) && chip.comment.trim().length > 0
      ? { width: 0.75, color: this.palette().accentBlue }
      : { width: 0, color: Color.Transparent })
    .accessibilityText(chip.badge === 'mode'
      ? `${chip.label} 模式已开启，点击关闭`
      : (this.isCommentableChip(chip)
        ? `${chip.label}${chip.comment.trim().length > 0 ? `，已备注：${chip.comment.trim()}` : ''}，点按编辑独立备注`
        : `${chip.label}`))
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
      .animation({ curve: MotionCurves.springMicro() }))
  }

  @Builder
  private renderTopChips(): void {
    Scroll() {
      Row({ space: 6 }) {
        ForEach(this.modeChips(), (chip: ComposerChip) => {
          this.renderChip(chip)
        }, (chip: ComposerChip) => chip.chipId)
        ForEach(this.chips, (chip: ComposerChip) => {
          this.renderChip(chip)
        }, (chip: ComposerChip) => chip.chipId)
      }
      .padding({ left: 2, right: 2 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .align(Alignment.Start)
  }

  @Builder
  private renderSendButton(): void {
    Row() {
      if (this.streaming && !this.hasPayload()) {
        SymbolGlyph($r('sys.symbol.stop_circle'))
          .fontSize(18)
          .fontColor([this.palette().primaryBrand])
      } else if (this.streaming) {
        SymbolGlyph(this.preferences.runningSendBehavior === 'steer'
          ? $r('sys.symbol.bolt_fill')
          : $r('sys.symbol.paperplane'))
          .fontSize(17)
          .fontColor([this.preferences.runningSendBehavior === 'steer'
            ? this.palette().warningAmber
            : this.palette().accentBlue])
      } else if (this.canSend()) {
        SymbolGlyph($r('sys.symbol.arrow_up'))
          .fontSize(18)
          .fontColor([this.palette().primaryOnBrand])
      } else {
        SymbolGlyph($r('sys.symbol.arrow_up'))
          .fontSize(18)
          .fontColor([this.palette().textTertiary])
      }
    }
    .width(34)
    .height(34)
    .justifyContent(FlexAlign.Center)
    .borderRadius(17)
    .backgroundColor(this.streaming && !this.hasPayload()
      ? this.palette().dangerRedSoft
      : (this.streaming
        ? (this.preferences.runningSendBehavior === 'steer'
          ? this.palette().warningAmberSoft
          : this.palette().accentBlueSoft)
        : (this.canSend() ? this.palette().primaryBrand : this.palette().surfaceSubtle)))
    .accessibilityText(this.streaming && !this.hasPayload()
      ? (this.effectiveWriteEnabled() ? '停止生成' : '当前通道未就绪，暂不可停止')
      : (this.streaming
        ? (this.preferences.runningSendBehavior === 'steer' ? '立即插队发送' : '加入排队发送')
        : '发送消息'))
    .opacity(this.streaming && !this.hasPayload() && !this.effectiveWriteEnabled() ? 0.4 : 1)
    .enabled(this.streaming && !this.hasPayload() ? this.effectiveWriteEnabled() : this.canSend())
    .animation({ curve: MotionCurves.springMicro() })
    .onClick(() => {
      if (this.streaming && !this.hasPayload()) {
        void this.stopStreaming();
        return;
      }
      void this.sendPrompt();
    })
  }

  @Builder
  private renderQuoteChip(ref: QuoteRef, index: number): void {
    Row({ space: 5 }) {
      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.message_on_message'))
          .fontSize(11)
          .fontColor([ref.comment.trim().length > 0 ? this.palette().accentBlue : this.palette().textSecondary])
        Text(quoteChipLabel(ref))
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.preferences.appFontScale, 13))
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: ref.comment.trim().length > 0 ? 120 : 168 })
        if (ref.comment.trim().length > 0) {
          Text(`· ${this.commentPreview(ref.comment)}`)
            .fontSize(scaleChromeFontSize(10, this.preferences.appFontScale))
            .fontColor(this.palette().accentBlue)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 88 })
        }
      }
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.openQuoteCommentEditor(index);
      })

      Row() {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(10)
          .fontColor([this.palette().textTertiary])
      }
      .width(24)
      .height(24)
      .justifyContent(FlexAlign.Center)
      .accessibilityText('移除引用')
      .onClick(() => {
        this.removeQuote(index);
      })
    }
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .borderRadius(KimiRadius.PILL)
    .backgroundColor(ref.comment.trim().length > 0 ? this.palette().accentBlueSoft : this.palette().surfaceSubtle)
    .border(ref.comment.trim().length > 0
      ? { width: 0.75, color: this.palette().accentBlue }
      : { width: 0, color: Color.Transparent })
    .accessibilityText(`引用片段 ${quoteChipLabel(ref)}，点按编辑独立备注`)
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
      .animation({ curve: MotionCurves.springMicro() }))
  }

  @Builder
  private renderQuoteChips(): void {
    Scroll() {
      Row({ space: 6 }) {
        ForEach(this.quoteRefs, (ref: QuoteRef, index: number) => {
          this.renderQuoteChip(ref, index)
        }, (ref: QuoteRef, index: number) => `quote-${index}-${ref.fullText.length}-${ref.source}-${ref.comment.length}`)
      }
      .padding({ left: 2, right: 2 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .align(Alignment.Start)
  }

  @Builder
  private renderPredictionBar(): void {
    Row({ space: 6 }) {
      Text(this.predictionText)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.preferences.appFontScale, 15))
        .fontColor(this.palette().textTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .onClick(() => {
          this.applyPrediction();
        })

      Text('填入')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.preferences.appFontScale, 13))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().accentBlue)
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .constraintSize({ minHeight: 36 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.palette().accentBlueSoft)
        .onClick(() => {
          this.applyPrediction();
        })

      Row() {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(12)
          .fontColor([this.palette().textTertiary])
      }
      .width(36)
      .height(36)
      .justifyContent(FlexAlign.Center)
      .borderRadius(KimiRadiusScale.PILL)
      .accessibilityText('关闭预测建议')
      .onClick(() => {
        this.cancelPrediction('dismissed');
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 8, right: 6, top: 4, bottom: 4 })
    .borderRadius(KimiRadiusScale.SMALL)
    .backgroundColor(this.palette().surfaceSubtle)
    .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
  }

  // Compact context gauge: a ring plus a percentage that turns amber at 70% and red at 90%, and
  // shows the compaction state while the host reports it.
  @Builder
  private renderContextGauge(): void {
    Row({ space: 4 }) {
      Stack() {
        Progress({ value: this.contextPercent, total: 100, type: ProgressType.Ring })
          .width(15)
          .height(15)
          .color(this.contextTone())
          .backgroundColor(this.palette().progressTrack)
          .style({ strokeWidth: 2.2 })
      }
      .width(15)
      .height(15)

      Text(this.runtime.compacting
        ? '压缩中'
        : (this.contextPercent > 0 ? `${this.contextPercent}%` : '—'))
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.preferences.appFontScale))
        .fontColor(this.contextTone())
        .maxLines(1)
    }
    .padding({ left: 6, right: 8, top: 4, bottom: 4 })
    .borderRadius(KimiRadiusScale.PILL)
    .attributeModifier(new RowPressFeedback(this.isDark, this.contextToneFill()))
    .animation({ curve: MotionCurves.springMicro() })
    .accessibilityText('上下文用量')
    .onClick(() => {
      this.openRuntimePanel(true);
    })
    .bindPopup(this.usePopover() && this.panel === 'runtime' && this.focusContext, {
      builder: this.renderRuntimePopover(),
      placement: Placement.TopRight,
      targetSpace: 8,
      popupColor: this.popoverSurfaceColor(),
      backgroundBlurStyle: BlurStyle.NONE,
      onStateChange: (event) => {
        if (!event.isVisible && this.panel === 'runtime' && this.focusContext) {
          this.closePanel();
        }
      }
    })
  }

  private contextTone(): string {
    if (this.runtime.compacting) {
      return this.palette().textSecondary;
    }
    if (this.contextPercent >= 90) {
      return this.palette().dangerRed;
    }
    if (this.contextPercent >= 70) {
      return this.palette().warningAmber;
    }
    return this.palette().textSecondary;
  }

  private contextToneFill(): string {
    if (this.runtime.compacting) {
      return this.palette().surfaceSubtle;
    }
    if (this.contextPercent >= 90) {
      return this.palette().dangerRedSoft;
    }
    if (this.contextPercent >= 70) {
      return this.palette().warningAmberSoft;
    }
    return this.palette().surfaceSubtle;
  }

  @Builder
  private renderPermissionBadge(): void {
    Row() {
      SymbolGlyph(this.permissionSymbol())
        .fontSize(15)
        .fontColor([this.permissionTone()])
    }
    .width(30)
    .height(30)
    .justifyContent(FlexAlign.Center)
    .borderRadius(KimiRadiusScale.PILL)
    .attributeModifier(new RowPressFeedback(this.isDark, this.permissionToneFill()))
    .animation({ curve: MotionCurves.springMicro() })
    .accessibilityText(`权限 ${permissionModeLabel(this.runtime.permissionMode)}，点击切换`)
    .onClick(() => {
      this.openPermissionPanel();
    })
    .bindPopup(this.usePopover() && this.panel === 'permission', {
      builder: this.renderPermissionPopover(),
      placement: Placement.TopLeft,
      targetSpace: 8,
      popupColor: this.popoverSurfaceColor(),
      backgroundBlurStyle: BlurStyle.NONE,
      onStateChange: (event) => {
        if (!event.isVisible && this.panel === 'permission') {
          this.closePanel();
        }
      }
    })
  }

  @Builder
  private renderPermissionPanel(): void {
    PermissionPickerSheetPanel({
      currentMode: this.runtime.permissionMode,
      isDark: this.isDark,
      busy: this.sheetBusy.length > 0,
      writeEnabled: this.effectiveWriteEnabled(),
      writeDisabledReason: this.effectiveWriteDisabledReason(),
      statusMessage: this.sheetMessage,
      showBack: false,
      onPickMode: (mode: PermissionMode) => {
        void this.pickPermission(mode, true);
      }
    })
  }

  private popoverSurfaceColor(): string {
    return this.isDark ? '#F51E1E1E' : '#FAFFFFFF';
  }

  @Builder
  private renderPermissionPopover(): void {
    Column() {
      this.renderPermissionPanel()
    }
    .width(320)
    .backgroundColor(this.popoverSurfaceColor())
    .borderRadius(KimiRadiusScale.LARGE)
    .border({ width: 0.5, color: this.palette().borderHairline })
    .shadow({
      radius: 20,
      color: this.isDark ? '#66000000' : '#1A000000',
      offsetX: 0,
      offsetY: 6
    })
    .clip(true)
  }

  @Builder
  private renderControlRow(): void {
    Row({ space: 8 }) {
      Row() {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(16)
          .fontColor([this.palette().textSecondary])
      }
      .width(34)
      .height(34)
      .justifyContent(FlexAlign.Center)
      .borderRadius(KimiRadiusScale.PILL)
      .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
      .accessibilityText('添加内容')
      .onClick(() => {
        this.openAddPanel();
      })
      .bindPopup(this.usePopover() && (this.panel === 'add' || this.panel === 'phone_upload' ||
        this.panel === 'session_mentions'), {
        builder: this.renderAddPopover(),
        placement: Placement.TopRight,
        targetSpace: 8,
        popupColor: this.popoverSurfaceColor(),
        backgroundBlurStyle: BlurStyle.NONE,
        onStateChange: (event) => {
          if (!event.isVisible && (this.panel === 'add' || this.panel === 'phone_upload' ||
            this.panel === 'session_mentions')) {
            this.closePanel();
          }
        }
      })

      this.renderPermissionBadge()

      Row() {
        Row() {
          Text(this.modelThinkingLabel())
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.preferences.appFontScale))
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
        }
        .constraintSize({ minHeight: 34, maxWidth: '100%' })
        .height(34)
        .padding({ left: 6, right: 6 })
        .alignItems(VerticalAlign.Center)
        .borderRadius(KimiRadiusScale.SMALL)
        .attributeModifier(new RowPressFeedback(this.isDark))
        .onClick(() => {
          this.openRuntimePanel(false);
        })
        .bindPopup(this.usePopover() && this.panel === 'runtime' && !this.focusContext, {
          builder: this.renderRuntimePopover(),
          placement: Placement.TopRight,
          targetSpace: 8,
          popupColor: this.popoverSurfaceColor(),
          backgroundBlurStyle: BlurStyle.NONE,
          onStateChange: (event) => {
            if (!event.isVisible && this.panel === 'runtime' && !this.focusContext) {
              this.closePanel();
            }
          }
        })
      }
      .layoutWeight(1)
      .height(34)
      .alignItems(VerticalAlign.Center)
      .justifyContent(FlexAlign.Start)

      if (this.preferences.isContextInspectorEnabled()) {
        this.renderContextGauge()
      }

      this.renderSendButton()
    }
    .width('100%')
    .height(38)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderGoalInline(): void {
    Row({ space: 6 }) {
      TextInput({ text: this.goalDraft, placeholder: '输入 Goal 目标…' })
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.preferences.appFontScale))
        .constraintSize({ minHeight: 32 })
        .layoutWeight(1)
        .borderRadius(KimiRadius.XS)
        .backgroundColor(this.palette().surfaceSubtle)
        .enabled(this.sheetBusy !== 'goal')
        .onChange((value: string) => {
          this.goalDraft = value;
        })
      Text(this.sheetBusy === 'goal' ? '开启中…' : '开启')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.preferences.appFontScale))
        .fontColor(this.palette().primaryOnBrand)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .borderRadius(KimiRadius.PILL)
        .backgroundColor(this.palette().primaryBrand)
        .onClick(() => {
          void this.applyGoal();
        })
      Text('取消')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.preferences.appFontScale))
        .fontColor(this.palette().textTertiary)
        .onClick(() => {
          this.goalInputOpen = false;
        })
    }
    .width('100%')
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: 4 }))
      .animation({ curve: MotionCurves.springMicro() }))
  }

  @Builder
  private sheetComputerFiles(): void {
    ComputerFileBrowserPanel({
      entries: this.browserEntries,
      selectedPaths: this.selectedPaths,
      isDark: this.isDark,
      loading: this.browserLoading,
      activeTab: this.browserTab,
      breadcrumb: this.browserPath,
      searchQuery: this.browserQuery,
      gitSummary: this.gitSummary,
      busy: false,
      onTabChange: (tab: ComputerFileTab) => {
        this.browserTab = tab;
        if (tab === 'recent') {
          void this.loadRecentChanges();
        } else if (tab === 'browse') {
          void this.loadDirectory(this.browserPath);
        } else {
          void this.runSearch(this.browserQuery);
        }
      },
      onToggleEntry: (entry: ComputerFileEntry) => {
        this.toggleBrowserSelection(entry);
      },
      onNavigate: (path: string) => {
        this.browserTab = 'browse';
        void this.loadDirectory(path);
      },
      onBreadcrumbTo: (path: string) => {
        this.browserTab = 'browse';
        void this.loadDirectory(path);
      },
      onSearchChange: (query: string) => {
        this.scheduleSearch(query);
      },
      onConfirm: () => {
        this.confirmComputerFiles();
      },
      onBack: () => {
        this.openAddPanel();
      }
    })
      .layoutWeight(1)
  }

  @Builder
  private renderAddPanel(maxHeight: number): void {
    Scroll() {
      if (this.effectiveSheetPanel() === 'phone_upload') {
        PhoneUploadPanel({
          isDark: this.isDark,
          busy: this.attachmentBusy,
          status: this.attachmentStatus,
          onPick: (source: PhoneAttachmentSource) => {
            void this.addAttachments(source);
          },
          onBack: () => {
            this.openAddPanel();
          }
        })
      } else if (this.effectiveSheetPanel() === 'session_mentions') {
        SessionMentionPickerPanel({
          candidates: this.sessionMentionCandidates,
          selectedSessionIds: this.selectedSessionMentionIds(),
          isDark: this.isDark,
          loading: this.sessionMentionLoading,
          errorMessage: this.sessionMentionError,
          onPick: (candidate: SessionMentionCandidate) => {
            this.pickSessionMention(candidate);
          },
          onBack: () => {
            this.openAddPanel();
          }
        })
      } else {
        ComposerActionSheet({
          isDark: this.isDark,
          focusSkills: this.sheetFocusSkills,
          initialSkillQuery: this.sheetInitialSkillQuery,
          recentSkillIds: this.preferences.recentSkillIds,
          showSessionMention: this.preferences.isSessionMentionsEnabled(),
          runtime: this.runtime,
          skills: this.skillEntries,
          skillsLoading: this.skillsLoading,
          sheetBusy: this.sheetBusy,
          writeEnabled: this.effectiveWriteEnabled(),
          writeDisabledReason: this.effectiveWriteDisabledReason(),
          statusMessage: this.sheetMessage,
          onOpenComputerFiles: () => {
            this.openComputerFileBrowser();
          },
          onOpenPhoneUpload: () => {
            this.setPanel('phone_upload');
          },
          onOpenSessionMentions: () => {
            this.openSessionMentionPicker();
          },
          onActivateSkill: (name: string) => {
            void this.activateSkill(name);
          },
          onToggleMode: (value: string) => {
            void this.toggleMode(value);
          }
        })
      }
    }
    .width('100%')
    .constraintSize({ maxHeight: maxHeight })
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.TopStart)
  }

  @Builder
  private renderChipCommentPanel(): void {
    if (this.commentTargetKind === 'quote' && this.activeCommentQuote() !== undefined) {
      ChipCommentEditorPanel({
        kindLabel: '文本引用',
        targetTitle: this.activeCommentQuote()!.sourceLabel.length > 0
          ? `来源：${this.activeCommentQuote()!.sourceLabel}`
          : '引用片段',
        targetSummary: this.activeCommentQuote()!.fullText,
        targetMeta: '',
        readOnlyPreview: false,
        initialComment: this.activeCommentQuote()!.comment,
        isDark: this.isDark,
        onSave: (comment: string) => {
          this.saveActiveComment(comment);
        },
        onRemove: () => {
          this.removeActiveCommentTarget();
        },
        onClose: () => {
          this.closePanel();
        }
      })
    } else if (this.commentTargetKind === 'chip' && this.activeCommentChip() !== undefined) {
      ChipCommentEditorPanel({
        kindLabel: this.activeCommentChip()!.kind === 'file'
          ? '电脑文件'
          : (this.activeCommentChip()!.kind === 'upload' ? '上传附件' : '会话引用'),
        targetTitle: this.activeCommentChip()!.label,
        targetSummary: this.activeCommentChip()!.kind === 'file'
          ? this.activeCommentChip()!.value
          : (this.activeCommentChip()!.kind === 'session'
            ? (this.activeCommentChip()!.badge.length > 0
              ? `工作区：${this.activeCommentChip()!.badge}`
              : '将此会话作为参考上下文附带在消息中')
            : (this.activeCommentChip()!.badge.length > 0 ? this.activeCommentChip()!.badge : '已上传至远端电脑')),
        targetMeta: this.activeCommentChip()!.kind === 'session'
          ? `会话 ID：${this.activeCommentChip()!.value}`
          : (this.activeCommentChip()!.size > 0
            ? `大小：${Math.max(1, Math.round(this.activeCommentChip()!.size / 1024))} KB`
            : ''),
        readOnlyPreview: this.activeCommentChip()!.kind === 'session',
        initialComment: this.activeCommentChip()!.comment,
        isDark: this.isDark,
        onSave: (comment: string) => {
          this.saveActiveComment(comment);
        },
        onRemove: () => {
          this.removeActiveCommentTarget();
        },
        onClose: () => {
          this.closePanel();
        }
      })
    }
  }

  @Builder
  private renderRuntimePanel(maxHeight: number, isPopover: boolean): void {
    RuntimeSettingsPanel({
      models: this.modelOptions,
      runtime: this.runtime,
      allowedEfforts: resolveAllowedEfforts(this.currentModelOption(), this.activeThinkingSpec),
      favoriteIds: this.favoriteModelIds,
      isDark: this.isDark,
      isPopover: isPopover,
      busyKey: this.sheetBusy,
      writeEnabled: this.effectiveWriteEnabled(),
      writeDisabledReason: this.effectiveWriteDisabledReason(),
      statusMessage: this.sheetMessage,
      pendingModelId: this.pendingModelId,
      contextPercent: this.contextPercent,
      focusContext: this.focusContext,
      presentation: this.runtimePresentation,
      confirmOpen: this.switchConfirmOpen,
      confirmBusy: this.switchBusy,
      confirmRule: this.pendingRuleView,
      onConfirmNewSession: () => {
        void this.switchWithNewSession();
      },
      onConfirmCompact: () => {
        void this.switchWithCompact();
      },
      onConfirmDirectly: () => {
        const modelId: string = this.pendingModelId;
        void this.applyModelSwitchWithSpec(modelId, true);
      },
      onConfirmCancel: () => {
        if (!this.switchBusy) {
          this.switchConfirmOpen = false;
          this.pendingModelId = '';
          this.sheetMessage = '';
        }
      },
      maxHeight: maxHeight,
      compactEditorOpen: this.compactEditorOpen,
      compactInstruction: this.compactInstruction,
      onPickModel: (modelId: string) => {
        this.requestModelSwitch(modelId);
      },
      onPickEffort: (effort: string) => {
        if (effort !== this.runtime.thinking) {
          void this.applySheetChange(
            `thinking:${effort}`,
            `正在切换思考强度到${thinkingEffortLabel(effort)}…`,
            `思考强度已切换为${thinkingEffortLabel(effort)}`,
            { thinking: effort }
          );
        }
      },
      onPickMode: (mode: PermissionMode) => {
        void this.pickPermission(mode, false);
      },
      onToggleFavorite: (modelId: string) => {
        this.toggleFavoriteModel(modelId);
      },
      onCompactInstructionChange: (value: string) => {
        this.compactInstruction = value;
      },
      onToggleCompactEditor: () => {
        this.compactEditorOpen = !this.compactEditorOpen;
      },
      onCompact: (instruction: string) => {
        void this.runCompact(instruction);
      }
    })
  }

  @Builder
  private renderAddPopover(): void {
    Column() {
      this.renderAddPanel(this.shortPanelMaxHeight(true))
    }
    .width(352)
    .padding({ top: 4 })
    .backgroundColor(this.popoverSurfaceColor())
    .borderRadius(KimiRadiusScale.LARGE)
    .border({ width: 0.5, color: this.palette().borderHairline })
    .shadow({
      radius: 20,
      color: this.isDark ? '#66000000' : '#1A000000',
      offsetX: 0,
      offsetY: 6
    })
    .clip(true)
  }

  @Builder
  private renderRuntimePopover(): void {
    Column() {
      this.renderRuntimePanel(this.shortPanelMaxHeight(true), true)
    }
    .width(368)
    .backgroundColor(this.popoverSurfaceColor())
    .borderRadius(KimiRadiusScale.LARGE)
    .border({ width: 0.5, color: this.palette().borderHairline })
    .shadow({
      radius: 20,
      color: this.isDark ? '#66000000' : '#1A000000',
      offsetX: 0,
      offsetY: 6
    })
    .clip(true)
  }

  @Builder
  private renderSlashSkillOverlay(): void {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        Text(this.activeSlashMatch().query.length > 0
          ? `匹配 Skill · /${this.activeSlashMatch().query}`
          : '快捷调用 Skill')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.preferences.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.palette().textTertiary])
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .borderRadius(KimiRadiusScale.PILL)
        .accessibilityText('关闭 Skill 联想')
        .onClick(() => {
          this.slashDismissedForText = this.text;
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 6, right: 2 })

      if (this.skillsLoading && this.skillEntries.length === 0) {
        Row({ space: 6 }) {
          LoadingProgress()
            .width(12)
            .height(12)
            .color(this.palette().textSecondary)
          Text('正在加载 Skills…')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.preferences.appFontScale))
            .fontColor(this.palette().textTertiary)
        }
        .width('100%')
        .padding({ left: 6, right: 6, top: 6, bottom: 6 })
      } else if (this.slashSuggestions().length === 0) {
        Row({ space: 8 }) {
          Text('没有匹配的 Skill')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.preferences.appFontScale))
            .fontColor(this.palette().textSecondary)
            .layoutWeight(1)
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(12)
              .fontColor([this.palette().accentBlue])
            Text('打开 + 面板搜索')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.preferences.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accentBlue)
              .maxLines(1)
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(KimiRadiusScale.PILL)
          .attributeModifier(new RowPressFeedback(this.isDark, this.palette().accentBlueSoft))
          .onClick(() => {
            this.openAddPanelForSkillSearch(this.activeSlashMatch().query);
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 6, right: 4, top: 4, bottom: 4 })
      } else {
        Scroll() {
          Column({ space: 2 }) {
            ForEach(this.slashSuggestions(), (entry: RankedSkillSuggestion, index: number) => {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.wand_and_stars'))
                  .fontSize(13)
                  .fontColor([entry.isRecent ? this.palette().accentBlue : this.palette().textSecondary])
                  .flexShrink(0)
                Column({ space: 1 }) {
                  Row({ space: 6 }) {
                    Text() {
                      ForEach(entry.nameSegments, (seg: SkillHighlightSegment) => {
                        Span(seg.text)
                          .fontColor(seg.matched ? this.palette().accentBlue : this.palette().textPrimary)
                          .fontWeight(seg.matched ? FontWeight.Bold : FontWeight.Medium)
                      }, (seg: SkillHighlightSegment, segIdx: number) => `${segIdx}-${seg.matched ? 1 : 0}-${seg.text}`)
                    }
                    .fontSize(scaleFontSize(13, this.preferences.appFontScale))
                    .lineHeight(scaleLineHeight(18, this.preferences.appFontScale))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ minWidth: 0 })
                    .flexShrink(1)

                    if (entry.isRecent) {
                      Text('最近')
                        .fontSize(scaleChromeFontSize(10, this.preferences.appFontScale))
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette().accentBlue)
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .borderRadius(KimiRadiusScale.PILL)
                        .backgroundColor(this.palette().accentBlueSoft)
                        .flexShrink(0)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (entry.skill.description.length > 0) {
                    Text() {
                      ForEach(entry.descriptionSegments, (seg: SkillHighlightSegment) => {
                        Span(seg.text)
                          .fontColor(seg.matched ? this.palette().accentBlue : this.palette().textTertiary)
                          .fontWeight(seg.matched ? FontWeight.Medium : FontWeight.Regular)
                      }, (seg: SkillHighlightSegment, segIdx: number) => `${segIdx}-${seg.matched ? 1 : 0}-${seg.text}`)
                    }
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.preferences.appFontScale))
                    .lineHeight(scaleLineHeight(15, this.preferences.appFontScale))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.sheetBusy === `skill:${entry.skill.name}`) {
                  LoadingProgress()
                    .width(12)
                    .height(12)
                    .color(this.palette().textSecondary)
                    .flexShrink(0)
                }
              }
              .width('100%')
              .constraintSize({ minHeight: 36 })
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .borderRadius(KimiRadiusScale.SMALL)
              .attributeModifier(new RowPressFeedback(
                this.isDark,
                index === this.slashSelectedIndex ? this.palette().selectionFill : '#00000000'
              ))
              .enabled(this.effectiveWriteEnabled() && this.sheetBusy.length === 0)
              .opacity(this.effectiveWriteEnabled() ? 1 : 0.5)
              .onClick(() => {
                if (this.effectiveWriteEnabled()) {
                  void this.activateSkill(entry.skill.name);
                }
              })
            }, (entry: RankedSkillSuggestion) =>
              `slash-${entry.skill.name}:${entry.skill.path}:${entry.isRecent ? 1 : 0}:${this.activeSlashMatch().query}`)
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: this.slashOverlayScrollMaxHeight() })
        .scrollBar(BarState.Auto)
        .align(Alignment.TopStart)
      }
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 6, bottom: 6 })
    .borderRadius(KimiRadiusScale.LARGE)
    .backgroundColor(this.popoverSurfaceColor())
    .border({ width: 0.5, color: this.palette().borderStrong })
    .shadow({
      radius: 16,
      color: this.isDark ? '#66000000' : '#18000000',
      offsetX: 0,
      offsetY: -2
    })
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: 6 }))
      .animation({ curve: MotionCurves.springMicro() }))
  }

  @Builder
  private renderSheetBody(): void {
    if (this.effectiveSheetPanel() === 'computer_files') {
      Column() {
        this.sheetComputerFiles()
      }
      .size({ width: '100%', height: '100%' })
    } else if (this.effectiveSheetPanel() === 'chip_comment') {
      this.renderChipCommentPanel()
    } else if (this.effectiveSheetPanel() === 'permission') {
      this.renderPermissionPanel()
    } else if (this.effectiveSheetPanel() === 'runtime') {
      this.renderRuntimePanel(this.shortPanelMaxHeight(false), false)
    } else {
      this.renderAddPanel(this.shortPanelMaxHeight(false))
    }
  }

  @Builder
  private renderComposerInput(): void {
    Column({ space: 6 }) {
      if (this.goalInputOpen) {
        this.renderGoalInline()
      }

      if (this.quoteRefs.length > 0) {
        this.renderQuoteChips()
      }

      if (this.modeChips().length > 0 || this.chips.length > 0) {
        this.renderTopChips()
      }

      if (this.predictionText.length > 0 && this.text.length === 0 && this.chips.length === 0 &&
        this.quoteRefs.length === 0) {
        this.renderPredictionBar()
      }

      TextArea({ text: this.text, placeholder: this.placeholderText() })
        .enabled(!this.sending)
        .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.preferences.appFontScale, 20))
        .lineHeight(scaleLineHeight(22, this.preferences.appFontScale, 28))
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textTertiary)
        .backgroundColor(Color.Transparent)
        .borderRadius(0)
        .padding({ left: 4, right: 4, top: 4, bottom: 4 })
        .constraintSize({ minHeight: 34, maxHeight: this.compactHeight ? 96 : 118 })
        .barState(BarState.Auto)
        .flexShrink(0)
        .width('100%')
        .onChange((value: string) => {
          this.handleTextChange(value);
        })
        .onKeyEvent((event: KeyEvent) => {
          this.handleComposerKeyEvent(event);
        })

      this.renderControlRow()
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 6 })
    .margin({ bottom: 8 })
    .attributeModifier(new FloatingSurfaceModifier(
      this.materialTier,
      this.isDark,
      KimiRadius.COMPOSER,
      true
    ))
  }

  build() {
    Column({ space: 4 }) {
      if (this.isSlashOverlayVisible()) {
        this.renderSlashSkillOverlay()
      }
      if (this.sendError.length > 0 || this.notice.length > 0 ||
        (!this.effectiveWriteEnabled() && this.effectiveWriteDisabledReason().length > 0)) {
        Text(this.sendError.length > 0
          ? this.sendError
          : (!this.effectiveWriteEnabled() && this.effectiveWriteDisabledReason().length > 0
            ? this.effectiveWriteDisabledReason()
            : this.notice))
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.preferences.appFontScale))
          .lineHeight(16)
          .fontColor(this.sendError.length > 0 || !this.effectiveWriteEnabled()
            ? this.palette().warningAmber
            : this.palette().textSecondary)
          .maxLines(2)
          .width('100%')
          .padding({ left: 10, right: 10, top: 2, bottom: 2 })
          .flexShrink(0)
      }
      this.renderComposerInput()
    }
    .width('100%')
    .bindSheet(this.sheetVisible(), this.renderSheetBody(), {
      height: this.effectiveSheetPanel() === 'computer_files' ? (this.compactHeight ? '82%' : '88%') : SheetSize.FIT_CONTENT,
      preferType: (this.effectiveSheetPanel() === 'chip_comment' ||
        this.effectiveSheetPanel() === 'computer_files') && this.usePopover()
        ? SheetType.CENTER
        : SheetType.BOTTOM,
      dragBar: true,
      showClose: false,
      enableOutsideInteractive: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      onWillDismiss: (action: DismissSheetAction) => {
        this.closePanel();
        action.dismiss();
      },
      onDisappear: () => {
        if (this.panel !== 'closed') {
          this.panel = 'closed';
        }
        this.cleanupClosedSheetState();
      }
    })
  }
}
