import { pasteboard } from '@kit.BasicServicesKit';
import {
  BreakpointState,
  FloatingSurfaceModifier,
  getBreakpointState,
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
  MaterialTier,
  MotionCurves,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight,
  StatusPlaceholderCard
} from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceProvider,
  extractSmartUiFromInteraction,
  getWorkspaceFocusStore,
  IMockScenarioController,
  InteractionState,
  IRemoteDataSource,
  MockDebugScenario,
  RemoteSourceSnapshot,
  SessionSummary,
  SmartUiPayload,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { ChatRowModel, ChatSubagentSummary, resolveSessionImageGallery } from '../models/ChatRowModels';
import {
  ChatContextImageItem,
  ContextImageGallerySelection,
  ContextImageQuoteTarget,
  resolveContextImageQuoteTarget
} from '../models/ChatContextImages';
import { stripAnsiCodes } from '../models/ChatTextSegments';
import { isSoftKeyboardCompressed, shouldHideAmbientChatStrips } from '../models/ChatSlashSkillModels';
import { ChatScrollSnapshot } from '../state/ChatSessionCache';
import {
  ChatStreamController,
  ChatUndoResult,
  getSharedChatStreamController,
  resolveApprovalRisk
} from '../state/ChatStreamController';
import { LocalPromptDraft, QueueItemOrigin } from '../state/LocalPromptQueueStore';
import { UserMessageCard } from './cards/UserMessageCard';
import { AssistantMessageCard } from './cards/AssistantMessageCard';
import { ReasoningCard } from './cards/ReasoningCard';
import { ToolCallCard } from './cards/ToolCallCard';
import { ToolGroupCard } from './cards/ToolGroupCard';
import { NotifyUserCard } from './cards/NotifyUserCard';
import { SmartUiHost } from './cards/SmartUiHost';
import { RichMarkdownContent, RichSelectablePlainText } from './cards/RichMarkdownContent';
import { SelectionActionKind, selectionActionNotice } from './cards/SelectionActions';
import { ApprovalDock } from './chat/ApprovalDock';
import { ContextImageGalleryModal } from './chat/ContextImageGalleryModal';
import { GoalProgressStrip } from './chat/GoalAndModeStrips';
import { PromptQueueStrip } from './chat/PromptQueueStrip';
import { SubagentDockStrip } from './chat/SubagentDockStrip';
import { ComposerCapsule } from './composer/ComposerCapsule';

const BOTTOM_BREATHING_VP: number = 36;
const TOP_SPACER_EXTRA_VP: number = 8;
// Keeping the automatic follow inside this distance treats "almost at the bottom" as following,
// while a scroll of more than one comfortable line immediately counts as reading older content.
const BOTTOM_FOLLOW_TOLERANCE_VP: number = 48;
const FIRST_ROW_LIST_INDEX: number = 2;
const ANCHOR_RESTORE_DELAY_MS: number = 48;
// One interval for every automatic follow. Streamed batches (16ms) and in-place refreshes both ask
// for the same thing, and a shared timer keeps them from pinning inside each other's window.
const FOLLOW_MIN_INTERVAL_MS: number = 32;
const FOLLOW_LAYOUT_SETTLE_MS: number = 64;
const SCROLL_RESTORE_DELAY_MS: number = 36;
const SCROLL_RESTORE_RETRY_DELAYS_MS: number[] = [36, 120, 300];
const ANCHOR_RESTORE_SETTLE_GUARD_MS: number = 180;
const SKELETON_PULSE_INTERVAL_MS: number = 860;
const MUTATION_REFRESH_COALESCE_MS: number = 240;

@ComponentV2
struct ChatStageRowView {
  @Require @Param row: ChatRowModel;
  @Require @Param focus: WorkspaceFocusStore;
  @Param isDark: boolean = false;
  @Param compactWidth: boolean = false;
  @Param compactHeight: boolean = false;
  @Param sessionId: string = '';
  @Param hostId: string = '';
  @Param subagents: ChatSubagentSummary[] = [];
  @Param onOpenRoute?: (routeName: string) => void = undefined;
  @Param onToast?: (message: string) => void = undefined;
  @Param onUndo?: (turnId: string, promptText: string) => Promise<void> = undefined;
  @Param onFork?: (turnNumber: number) => void = undefined;
  @Param onInteractionEnded?: (source: RemoteSourceSnapshot, message: string) => void = undefined;
  @Param onPreviewImage?: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => void = undefined;
  @Param onQuoteImage?: (item: ChatContextImageItem) => void = undefined;
  @Param onOpenCompaction?: (title: string, summary: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    if (this.row.rawType.length > 0 && this.row.smartUiPayload !== undefined) {
      SmartUiHost({
        payload: this.row.smartUiPayload,
        focus: this.focus,
        isDark: this.isDark,
        row: this.row,
        hostId: this.hostId,
        compact: this.compactHeight,
        onNotice: (message: string) => {
          this.onToast?.(message);
        }
      })
    } else if (this.row.kind === 'user_message') {
      UserMessageCard({
        row: this.row,
        isDark: this.isDark,
        focus: this.focus,
        sessionId: this.sessionId,
        onUndo: (turnId: string, promptText: string): Promise<void> => {
          return this.onUndo !== undefined ? this.onUndo(turnId, promptText) : Promise.resolve();
        },
        onFork: (turnNumber: number) => {
          this.onFork?.(turnNumber);
        },
        onPreviewImage: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => {
          this.onPreviewImage?.(item, fallbackList);
        },
        onQuoteImage: (item: ChatContextImageItem) => {
          this.onQuoteImage?.(item);
        }
      })
    } else if (this.row.kind === 'assistant_message') {
      AssistantMessageCard({
        row: this.row,
        isDark: this.isDark,
        showFooter: true,
        focus: this.focus,
        sessionId: this.sessionId,
        onFork: (turnNumber: number) => {
          this.onFork?.(turnNumber);
        },
        onPreviewImage: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => {
          this.onPreviewImage?.(item, fallbackList);
        },
        onQuoteImage: (item: ChatContextImageItem) => {
          this.onQuoteImage?.(item);
        }
      })
    } else if (this.row.kind === 'reasoning') {
      ReasoningCard({
        row: this.row,
        isDark: this.isDark,
        focus: this.focus,
        isLive: this.row.isRunning
      })
    } else if (this.row.kind === 'tool_call') {
      ToolCallCard({
        row: this.row,
        isDark: this.isDark,
        focus: this.focus,
        compactWidth: this.compactWidth,
        sessionId: this.sessionId,
        subagents: this.subagents,
        onOpenRoute: this.onOpenRoute,
        onInteractionEnded: (source: RemoteSourceSnapshot, message: string) => {
          this.onInteractionEnded?.(source, message);
        },
        onPreviewImage: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => {
          this.onPreviewImage?.(item, fallbackList);
        },
        onQuoteImage: (item: ChatContextImageItem) => {
          this.onQuoteImage?.(item);
        }
      })
    } else if (this.row.kind === 'tool_group') {
      ToolGroupCard({
        row: this.row,
        isDark: this.isDark,
        focus: this.focus,
        compactWidth: this.compactWidth,
        sessionId: this.sessionId,
        onOpenRoute: this.onOpenRoute,
        onInteractionEnded: (source: RemoteSourceSnapshot, message: string) => {
          this.onInteractionEnded?.(source, message);
        },
        onPreviewImage: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => {
          this.onPreviewImage?.(item, fallbackList);
        },
        onQuoteImage: (item: ChatContextImageItem) => {
          this.onQuoteImage?.(item);
        }
      })
    } else if (this.row.kind === 'progress') {
      NotifyUserCard({
        row: this.row,
        sessionId: this.sessionId,
        isDark: this.isDark,
        onPreviewImage: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => {
          this.onPreviewImage?.(item, fallbackList);
        },
        onQuoteImage: (item: ChatContextImageItem) => {
          this.onQuoteImage?.(item);
        }
      })
    } else if (this.row.kind === 'notification') {
      Row({ space: 6 }) {
        Row()
          .width(5)
          .height(5)
          .borderRadius(3)
          .backgroundColor(this.row.severity === 'error'
            ? this.palette().dangerRed
            : (this.row.severity === 'warning' ? this.palette().warningAmber : this.palette().statusNeutral))
        Text(this.row.noticeTitle.length > 0 ? this.row.noticeTitle : '系统提示')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (stripAnsiCodes(this.row.text).length > 0) {
          Text(stripAnsiCodes(this.row.text))
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 180 })
        }
      }
      .width('100%')
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 2, bottom: 2 })
    } else if (this.row.kind === 'error') {
      Column({ space: 2 }) {
        Text(this.row.noticeTitle.length > 0 ? this.row.noticeTitle : '本轮执行失败')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().dangerRed)
          .width('100%')
        if (stripAnsiCodes(this.row.text).length > 0) {
          RichSelectablePlainText({
            text: stripAnsiCodes(this.row.text),
            fontSize: scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale),
            lineHeight: scaleLineHeight(16, this.prefs.appFontScale),
            fontColor: this.palette().textSecondary,
            selectionMode: 'fallback',
            focus: this.focus,
            sourceLabel: this.row.noticeTitle.length > 0 ? this.row.noticeTitle : '执行错误',
            onSelectionAction: (kind: SelectionActionKind) => {
              this.onToast?.(selectionActionNotice(kind));
            }
          })
        }
        if (this.row.diagnostic.length > 0) {
          RichSelectablePlainText({
            text: `诊断标识：${this.row.diagnostic}`,
            fontSize: scaleFontSize(10, this.prefs.appFontScale, 13),
            lineHeight: scaleLineHeight(14, this.prefs.appFontScale, 18),
            fontColor: this.palette().textTertiary,
            selectionMode: 'fallback',
            focus: this.focus,
            sourceLabel: '诊断标识',
            onSelectionAction: (kind: SelectionActionKind) => {
              this.onToast?.(selectionActionNotice(kind));
            }
          })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(KimiRadius.XS)
      .backgroundColor(this.palette().dangerRedSoft)
    } else if (this.row.systemKind === 'compaction') {
      Row({ space: KimiSpacing.SM }) {
        Text(this.row.noticeTitle)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .layoutWeight(1)
        if (this.row.text.length > 0) {
          Text('查看摘要')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
        }
      }
      .width('100%')
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.XS, bottom: KimiSpacing.XS })
      .constraintSize({ minHeight: 44 })
      .borderRadius(KimiRadiusScale.SMALL)
      .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
      .enabled(this.row.text.length > 0)
      .onClick(() => {
        this.onOpenCompaction?.(this.row.noticeTitle, this.row.text);
      })
    } else {
      Column({ space: 6 }) {
        Row() {
          Blank()
          Text(this.row.noticeTitle.length > 0 ? this.row.noticeTitle : '系统事件')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .padding({ left: 10, right: 10, top: 3, bottom: 3 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().surfaceSubtle)
          Blank()
        }
        .width('100%')
        if (this.row.text.length > 0) {
          Column() {
            RichSelectablePlainText({
              text: stripAnsiCodes(this.row.text),
              fontSize: scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale),
              lineHeight: scaleLineHeight(16, this.prefs.appFontScale),
              fontColor: this.palette().textTertiary,
              textAlign: TextAlign.Center,
              selectionMode: 'fallback',
              focus: this.focus,
              sourceLabel: this.row.noticeTitle.length > 0 ? this.row.noticeTitle : '系统事件',
              onSelectionAction: (kind: SelectionActionKind) => {
                this.onToast?.(selectionActionNotice(kind));
              }
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 4 })
        }
      }
      .width('100%')
      .padding({ top: 4, bottom: 4 })
    }
  }
}

@ComponentV2
export struct ChatStagePanel {
  @Param compactMode: boolean = false;
  @Param topReserveVp: number = 0;
  @Param bottomReserveVp: number = 0;
  @Param externalScroller?: ListScroller = undefined;
  @Param onOpenRoute?: (routeName: string) => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private breakpoints: BreakpointState = getBreakpointState();
  @Local private controller: ChatStreamController = getSharedChatStreamController();
  @Local private atBottom: boolean = true;
  @Local private unseenNewContent: boolean = false;
  @Local private listViewportHeight: number = 0;
  @Local private stageHeightVp: number = 0;
  @Local private slashOverlayOpen: boolean = false;
  private listViewportWidth: number = 0;
  @Local private wakingUp: boolean = false;
  @Local private skeletonPulseDim: boolean = false;
  @Local private queuedDraft?: LocalPromptDraft = undefined;
  @Local private composerSeedSeq: number = 0;
  @Local private composerSeedText: string = '';
  @Local private forkBusyTurn: number = -1;
  @Local private focusedInteractionId: string = '';
  @Local private interactionFocusSeq: number = 0;
  @Local private compactionTitle: string = '';
  @Local private compactionSummary: string = '';
  @Local private galleryVisible: boolean = false;
  @Local private galleryImages: ChatContextImageItem[] = [];
  @Local private galleryIndex: number = 0;
  // Observable so a header that reads the visible offset during a build pass stays in step with the
  // list; `onScrollIndex` still only writes on a real change, keeping the per-scroll path cheap.
  @Local private visibleStartIndex: number = 0;
  @Local private dismissedSyncNoticeText: string = '';
  private renderedRevision: number = -1;
  private boundSessionId: string = '';

  private internalScroller: ListScroller = new ListScroller();
  private anchorTimer: number = -1;
  private refreshTimer: number = -1;
  private restoreTimer: number = -1;
  private skeletonTimer: number = -1;
  private pendingScrollRestore: boolean = false;
  private pendingRestoreState?: ChatScrollSnapshot = undefined;
  private pendingHistoryRefresh: boolean = false;
  private anchorRestoreGuardUntil: number = 0;
  private touchActive: boolean = false;
  private touchScrolledUp: boolean = false;
  private touchScrolledDown: boolean = false;
  private followTimer: number = -1;
  private followLayoutTimer: number = -1;
  private jumpRequestedSeq: number = -1;
  private jumpSnapshotBaseline: number = -1;
  private lastFollowPinAt: number = 0;
  private anchorRowKey: string = '';
  private anchorY: number = 0;
  private readingAnchorRowKey: string = '';
  private readingAnchorY: number = 0;
  private readingAnchorOffsetRatio: number = 0;
  private widthAnchorTimer: number = -1;
  private widthAnchorSettleTimer: number = -1;
  private widthFollowSettleTimer: number = -1;
  private observedCompletedTurnSeq: number = 0;
  private hapticSeenInteractionIds: Set<string> = new Set<string>();
  private lastStreamTick: number = 0;
  private lastTailKey: string = '';
  private uiConsumerId: number = 0;
  // Set once the stage leaves the tree: every `await` that resumes afterwards must stop touching the
  // scroller and the controller instead of writing into whichever session is mounted next.
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.observedCompletedTurnSeq = this.controller.lastCompletedTurnSeq;
    this.seedHapticInteractions();
    this.uiConsumerId = this.controller.acquireUiConsumer();
    const sessionId: string = this.selectedSessionId();
    this.boundSessionId = sessionId;
    if (this.controller.isAttachedTo(sessionId)) {
      this.renderedRevision = -1;
      this.lastStreamTick = this.controller.streamTick;
      this.lastTailKey = this.controller.rows.length > 0
        ? this.controller.rows[this.controller.rows.length - 1].rowKey
        : '';
      this.armScrollRestoreFromCache(sessionId);
    } else {
      this.attachSession();
    }
    this.syncSkeletonPulse();
    this.onInteractionJumpChanged();
  }

  aboutToDisappear(): void {
    this.persistCurrentScrollStateForUnload();
    this.disposed = true;
    this.slashOverlayOpen = false;
    this.galleryVisible = false;
    this.galleryImages = [];
    this.galleryIndex = 0;
    this.clearFollowTimer();
    this.clearWidthResizeTimers();
    this.cancelScheduledRefresh();
    this.discardAnchor();
    this.clearRestoreTimer();
    this.stopSkeletonPulse();
    this.controller.releaseUiConsumer(this.uiConsumerId);
    this.uiConsumerId = 0;
  }

  private clampAnchorOffsetRatio(y: number, height: number): number {
    if (height <= 0) {
      return 0;
    }
    const ratio: number = y / height;
    if (ratio < -2) {
      return -2;
    }
    if (ratio > 2) {
      return 2;
    }
    return ratio;
  }

  private makeDefaultBottomSnapshot(): ChatScrollSnapshot {
    return {
      atBottom: true,
      visibleStartIndex: 0,
      unseenNewContent: false,
      anchorRowKey: '',
      anchorOffsetRatio: 0,
      savedAtMs: 0
    };
  }

  private makeCurrentScrollSnapshot(): ChatScrollSnapshot {
    return {
      atBottom: this.atBottom,
      visibleStartIndex: this.visibleStartIndex,
      unseenNewContent: this.unseenNewContent,
      anchorRowKey: this.atBottom ? '' : this.readingAnchorRowKey,
      anchorOffsetRatio: this.atBottom ? 0 : this.readingAnchorOffsetRatio,
      savedAtMs: Date.now()
    };
  }

  private clearReadingAnchor(): void {
    this.readingAnchorRowKey = '';
    this.readingAnchorY = 0;
    this.readingAnchorOffsetRatio = 0;
  }

  private persistCurrentScrollStateForUnload(): void {
    if (this.boundSessionId.length === 0) {
      return;
    }
    if (this.pendingScrollRestore && this.pendingRestoreState !== undefined) {
      const pending: ChatScrollSnapshot = this.pendingRestoreState;
      this.controller.saveUiScrollState(
        pending.atBottom,
        pending.visibleStartIndex,
        pending.unseenNewContent,
        pending.atBottom ? '' : pending.anchorRowKey,
        pending.atBottom ? 0 : pending.anchorOffsetRatio,
        this.boundSessionId
      );
      return;
    }
    if (!this.atBottom && this.controller.rows.length > 0) {
      this.sampleReadingAnchor(this.visibleStartIndex);
    }
    this.controller.saveUiScrollState(
      this.atBottom,
      this.visibleStartIndex,
      this.unseenNewContent,
      this.atBottom ? '' : this.readingAnchorRowKey,
      this.atBottom ? 0 : this.readingAnchorOffsetRatio,
      this.boundSessionId
    );
  }

  private armScrollRestoreFromCache(sessionId: string): void {
    const saved: ChatScrollSnapshot | undefined = this.controller.readSavedUiScrollState(sessionId);
    if (saved === undefined) {
      const initial: ChatScrollSnapshot = this.makeDefaultBottomSnapshot();
      this.atBottom = true;
      this.visibleStartIndex = 0;
      this.unseenNewContent = false;
      this.clearReadingAnchor();
      this.scheduleScrollRestore(initial, SCROLL_RESTORE_DELAY_MS, 0);
      return;
    }
    this.atBottom = saved.atBottom;
    this.visibleStartIndex = saved.visibleStartIndex;
    this.unseenNewContent = saved.unseenNewContent;
    this.readingAnchorRowKey = saved.atBottom ? '' : saved.anchorRowKey;
    this.readingAnchorOffsetRatio = saved.atBottom ? 0 : saved.anchorOffsetRatio;
    this.readingAnchorY = 0;
    this.scheduleScrollRestore(saved, SCROLL_RESTORE_DELAY_MS, 0);
  }

  private seedHapticInteractions(): void {
    this.hapticSeenInteractionIds.clear();
    for (let i = 0; i < this.controller.pendingApprovals.length; i++) {
      this.hapticSeenInteractionIds.add(this.controller.pendingApprovals[i].interactionId);
    }
    for (let i = 0; i < this.controller.pendingQuestions.length; i++) {
      this.hapticSeenInteractionIds.add(this.controller.pendingQuestions[i].interactionId);
    }
  }

  @Monitor('controller.lastCompletedTurnSeq')
  onTurnCompletedHaptic(): void {
    const seq: number = this.controller.lastCompletedTurnSeq;
    if (this.disposed || seq <= this.observedCompletedTurnSeq) {
      return;
    }
    this.observedCompletedTurnSeq = seq;
    if (this.focus.appInForeground && this.controller.isAttachedTo(this.selectedSessionId())) {
      void HapticFeedback.trigger('complete', this.prefs.hapticFeedbackEnabled);
    }
  }

  @Monitor('controller.pendingApprovals', 'controller.pendingQuestions')
  onPendingInteractionsHaptic(): void {
    if (this.disposed || !this.controller.isAttachedTo(this.selectedSessionId())) {
      return;
    }
    let triggerHighRisk: boolean = false;
    let triggerApproval: boolean = false;
    for (let i = 0; i < this.controller.pendingApprovals.length; i++) {
      const item: InteractionState = this.controller.pendingApprovals[i];
      if (!item.isSupported || item.kind !== 'approval') {
        continue;
      }
      if (!this.hapticSeenInteractionIds.has(item.interactionId)) {
        this.hapticSeenInteractionIds.add(item.interactionId);
        if (resolveApprovalRisk(item) === 'high_risk') {
          triggerHighRisk = true;
        } else {
          triggerApproval = true;
        }
      }
    }
    for (let i = 0; i < this.controller.pendingQuestions.length; i++) {
      const item: InteractionState = this.controller.pendingQuestions[i];
      if (!item.isSupported || item.kind !== 'question') {
        continue;
      }
      if (!this.hapticSeenInteractionIds.has(item.interactionId)) {
        this.hapticSeenInteractionIds.add(item.interactionId);
        triggerApproval = true;
      }
    }
    if (triggerHighRisk) {
      void HapticFeedback.trigger('high_risk', this.prefs.hapticFeedbackEnabled);
    } else if (triggerApproval) {
      void HapticFeedback.trigger('approval', this.prefs.hapticFeedbackEnabled);
    }
  }

  private syncActiveScrollState(): void {
    if (this.disposed || this.pendingScrollRestore || Date.now() < this.anchorRestoreGuardUntil) {
      return;
    }
    if (this.renderedRevision === this.controller.attachmentRevision &&
      this.controller.isActiveUiConsumer(this.uiConsumerId) &&
      this.boundSessionId.length > 0) {
      this.controller.saveUiScrollState(
        this.atBottom,
        this.visibleStartIndex,
        this.unseenNewContent,
        this.atBottom ? '' : this.readingAnchorRowKey,
        this.atBottom ? 0 : this.readingAnchorOffsetRatio,
        this.boundSessionId
      );
    }
  }

  @Monitor('controller.historySyncNotice')
  onHistorySyncNoticeChanged(): void {
    if (this.controller.historySyncNotice.length === 0 ||
      this.controller.historySyncNotice !== this.dismissedSyncNoticeText) {
      this.dismissedSyncNoticeText = '';
    }
  }

  @Monitor('controller.attachmentRevision')
  onAttachmentRevisionChanged(): void {
    if (this.disposed || !this.pendingScrollRestore || this.pendingRestoreState === undefined) {
      return;
    }
    if (this.boundSessionId.length > 0 && this.controller.isAttachedTo(this.boundSessionId)) {
      this.scheduleScrollRestore(this.pendingRestoreState, SCROLL_RESTORE_DELAY_MS, 0);
    }
  }

  @Monitor('focus.activeSessionId', 'focus.remoteAccessState', 'focus.activeDataSourceMode',
    'focus.lastScenarioEventSeq', 'focus.activeRelayRegion', 'focus.activeLocalOrigin',
    'focus.activeDeviceId', 'focus.activeHostId', 'focus.remoteFocusRevision')
  onSessionBindingChanged(): void {
    if (!this.disposed && !this.controller.isAttachedTo(this.selectedSessionId())) {
      this.persistCurrentScrollStateForUnload();
      this.galleryVisible = false;
      this.galleryImages = [];
      this.galleryIndex = 0;
      this.attachSession();
      this.syncSkeletonPulse();
    }
  }

  @Monitor('controller.loadState', 'focus.connectionHealth', 'focus.notificationSessionLoading')
  onStageLoadStateChanged(): void {
    this.syncSkeletonPulse();
    const sid: string = this.selectedSessionId();
    if (!this.disposed && this.controller.loadState === 'ready' &&
      this.controller.isAttachedTo(sid) &&
      this.renderedRevision !== this.controller.attachmentRevision) {
      this.boundSessionId = sid;
      if (this.pendingScrollRestore && this.pendingRestoreState !== undefined && !this.pendingRestoreState.atBottom) {
        this.scheduleScrollRestore(this.pendingRestoreState, SCROLL_RESTORE_DELAY_MS, 0);
      } else {
        this.armScrollRestoreFromCache(sid);
      }
    }
    if (!this.disposed && this.controller.loadState === 'ready' && this.focus.pendingJumpSessionId.length > 0) {
      this.onInteractionJumpChanged();
    }
  }

  @Monitor('controller.streamTick', 'controller.rows.length')
  onStreamContentUpdated(): void {
    const tailKey: string = this.controller.rows.length > 0
      ? this.controller.rows[this.controller.rows.length - 1].rowKey
      : '';
    const changed: boolean = this.controller.streamTick !== this.lastStreamTick ||
      tailKey !== this.lastTailKey;
    this.lastStreamTick = this.controller.streamTick;
    this.lastTailKey = tailKey;
    if (this.atBottom) {
      if (changed && !this.touchActive && !this.pendingScrollRestore &&
        this.renderedRevision === this.controller.attachmentRevision) {
        this.requestFollowBottom();
      }
      return;
    }
    // Prepending older history keeps the tail row unchanged, so only genuinely new streamed
    // content raises the new-message badge.
    if (changed && this.controller.rows.length > 0) {
      this.unseenNewContent = true;
      this.syncActiveScrollState();
    }
  }

  @Monitor('controller.pendingApprovals.length', 'controller.pendingQuestions.length',
    'controller.pendingUnsupportedInteractions.length',
    'controller.localQueue.drafts.length', 'controller.queuedPrompts.length', 'controller.historyReconcileRevision')
  onBottomDockChanged(): void {
    if (this.atBottom && !this.touchActive && !this.pendingScrollRestore) {
      this.requestFollowBottom();
    }
  }

  @Monitor('focus.pendingJumpSeq', 'focus.activeHostId', 'focus.remoteAccessState',
    'focus.notificationSessionLoading', 'focus.connectionHealth', 'controller.interactionSnapshotRevision',
    'controller.interactionUpdateRevision', 'controller.loadState', 'controller.attachmentRevision')
  onInteractionJumpChanged(): void {
    if (this.focusedInteractionId.length > 0 && this.controller.hasEndedInteraction(this.focusedInteractionId)) {
      this.focusedInteractionId = '';
    }
    const interactionId: string = this.focus.pendingJumpInteractionId;
    const refresh: boolean = this.focus.pendingJumpRefresh;
    if (this.disposed || this.controller.loadState !== 'ready' ||
      this.focus.pendingJumpSessionId !== this.selectedSessionId() ||
      this.focus.pendingJumpHostId !== this.focus.activeHostId ||
      !this.controller.isAttachedTo(this.focus.pendingJumpSessionId)) {
      return;
    }
    if (interactionId.length === 0) {
      this.focus.clearPendingJump();
      this.clearRestoreTimer();
      this.anchorRestoreGuardUntil = 0;
      this.scrollToBottom(false);
      if (refresh) {
        const revision: number = this.controller.attachmentRevision;
        void this.controller.refreshInPlace('jump').then(() => {
          if (this.isCurrentStage(revision) && !this.touchActive && !this.pendingScrollRestore) {
            this.atBottom = true;
            this.unseenNewContent = false;
            this.clearReadingAnchor();
            this.requestFollowBottom();
          }
        });
      }
      return;
    }
    if (this.jumpRequestedSeq !== this.focus.pendingJumpSeq) {
      this.jumpRequestedSeq = this.focus.pendingJumpSeq;
      this.jumpSnapshotBaseline = this.controller.interactionSnapshotRevision;
      void this.controller.refreshPendingInteractions();
      if (refresh) {
        void this.controller.refreshInPlace('jump');
      }
    }
    if (this.controller.interactionSnapshotRevision <= this.jumpSnapshotBaseline &&
      !this.controller.hasEndedInteraction(interactionId)) {
      return;
    }
    if (this.controller.pendingApprovals.concat(this.controller.pendingQuestions)
      .some((item: InteractionState) => item.interactionId === interactionId)) {
      this.focusedInteractionId = interactionId;
      this.interactionFocusSeq += 1;
    } else {
      this.showToast('这项操作已结束或不再需要确认');
    }
    this.focus.clearPendingJump();
  }

  @Monitor('focus.lastSessionMutationSeq', 'focus.lastConfigMutationSeq', 'focus.lastWorkspaceMutationSeq')
  onExternalMutation(): void {
    this.scheduleRefresh(false);
  }

  @Monitor('focus.realtimeChannelRevision', 'focus.connectionHealth')
  onChannelOrHealthChanged(monitor: IMonitor): void {
    this.controller.refreshChannelReadiness();
    if (!monitor.dirty.includes('focus.connectionHealth') || this.focus.activeHostId.length > 0) {
      return;
    }
    if (this.focus.connectionHealth === ConnectionHealthState.ONLINE) {
      this.scheduleRefresh(true);
    } else {
      this.controller.suspendQueueDispatch();
    }
  }

  private scheduleRefresh(history: boolean): void {
    if (this.disposed || !this.controller.isAttachedTo(this.selectedSessionId())) {
      return;
    }
    this.pendingHistoryRefresh = this.pendingHistoryRefresh || history;
    if (this.refreshTimer >= 0) {
      clearTimeout(this.refreshTimer);
    }
    this.refreshTimer = setTimeout(() => {
      this.refreshTimer = -1;
      const includeHistory: boolean = this.pendingHistoryRefresh;
      this.pendingHistoryRefresh = false;
      if (includeHistory) {
        void this.controller.refreshInPlace('mutation');
      } else {
        this.controller.refreshRuntime();
      }
    }, MUTATION_REFRESH_COALESCE_MS);
  }

  private cancelScheduledRefresh(): void {
    if (this.refreshTimer >= 0) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
    this.pendingHistoryRefresh = false;
  }

  private activeScroller(): ListScroller {
    return this.externalScroller !== undefined ? this.externalScroller : this.internalScroller;
  }

  private selectedSessionId(): string {
    return this.focus.remoteAccessState === 'signed_out' || this.focus.remoteAccessState === 'select_device'
      ? '' : this.focus.activeSessionId;
  }

  private isCurrentStage(revision: number): boolean {
    return !this.disposed && this.controller.isCurrentAttachment(revision) &&
      this.controller.isAttachedTo(this.selectedSessionId());
  }

  private attachSession(): void {
    this.atBottom = true;
    this.unseenNewContent = false;
    this.visibleStartIndex = 0;
    this.renderedRevision = -1;
    this.dismissedSyncNoticeText = '';
    this.touchActive = false;
    this.touchScrolledUp = false;
    this.touchScrolledDown = false;
    this.anchorRestoreGuardUntil = 0;
    this.queuedDraft = undefined;
    this.forkBusyTurn = -1;
    this.focusedInteractionId = '';
    this.jumpRequestedSeq = -1;
    this.wakingUp = false;
    this.composerSeedText = '';
    this.compactionTitle = '';
    this.compactionSummary = '';
    this.lastStreamTick = this.controller.streamTick;
    this.lastTailKey = '';
    this.cancelScheduledRefresh();
    this.clearFollowTimer();
    this.clearWidthResizeTimers();
    this.clearRestoreTimer();
    this.discardAnchor();
    this.clearReadingAnchor();
    this.observedCompletedTurnSeq = this.controller.lastCompletedTurnSeq;
    this.hapticSeenInteractionIds.clear();
    const targetSessionId: string = this.selectedSessionId();
    this.boundSessionId = targetSessionId;
    void this.controller.attach(targetSessionId);
    this.seedHapticInteractions();
    if (this.controller.isAttachedTo(targetSessionId) && this.controller.loadState === 'ready') {
      this.lastStreamTick = this.controller.streamTick;
      this.lastTailKey = this.controller.rows.length > 0
        ? this.controller.rows[this.controller.rows.length - 1].rowKey
        : '';
      this.armScrollRestoreFromCache(targetSessionId);
    } else {
      this.pendingScrollRestore = true;
      this.pendingRestoreState = this.makeDefaultBottomSnapshot();
    }
    this.syncSkeletonPulse();
  }

  private cancelRestoreTimerOnly(): void {
    if (this.restoreTimer >= 0) {
      clearTimeout(this.restoreTimer);
      this.restoreTimer = -1;
    }
  }

  private clearRestoreTimer(): void {
    this.cancelRestoreTimerOnly();
    this.pendingScrollRestore = false;
    this.pendingRestoreState = undefined;
  }

  private scheduleScrollRestore(saved: ChatScrollSnapshot, delayMs: number = SCROLL_RESTORE_DELAY_MS,
    attempt: number = 0): void {
    this.cancelRestoreTimerOnly();
    this.pendingScrollRestore = true;
    this.pendingRestoreState = saved;
    this.restoreTimer = setTimeout(() => {
      this.restoreTimer = -1;
      if (this.disposed) {
        return;
      }
      this.applyPendingScrollRestore(attempt);
    }, delayMs);
  }

  private resolveRestoredListIndex(saved: ChatScrollSnapshot): number {
    if (this.controller.rows.length === 0) {
      return 0;
    }
    const maxIndex: number = this.controller.rows.length + FIRST_ROW_LIST_INDEX;
    if (saved.atBottom) {
      return maxIndex;
    }
    if (saved.anchorRowKey.length > 0) {
      const rowIndex: number = this.controller.indexOfRowKey(saved.anchorRowKey);
      if (rowIndex >= 0) {
        return rowIndex + FIRST_ROW_LIST_INDEX;
      }
    }
    if (saved.visibleStartIndex <= 0) {
      return 0;
    }
    return saved.visibleStartIndex > maxIndex ? maxIndex : saved.visibleStartIndex;
  }

  private applyPendingScrollRestore(attempt: number = 0): void {
    if (this.disposed || !this.pendingScrollRestore) {
      return;
    }
    if (this.touchActive) {
      this.clearRestoreTimer();
      this.renderedRevision = this.controller.attachmentRevision;
      return;
    }
    const saved: ChatScrollSnapshot = this.pendingRestoreState ?? this.makeCurrentScrollSnapshot();
    if (saved.atBottom) {
      this.clearRestoreTimer();
      this.renderedRevision = this.controller.attachmentRevision;
      this.atBottom = true;
      this.unseenNewContent = false;
      this.clearReadingAnchor();
      this.pinToBottom(true);
      return;
    }
    if (this.controller.rows.length === 0) {
      if (attempt < SCROLL_RESTORE_RETRY_DELAYS_MS.length) {
        this.scheduleScrollRestore(saved, SCROLL_RESTORE_RETRY_DELAYS_MS[attempt], attempt + 1);
      } else {
        this.clearRestoreTimer();
        this.atBottom = false;
        this.renderedRevision = this.controller.attachmentRevision;
      }
      return;
    }
    const rowIndex: number = saved.anchorRowKey.length > 0
      ? this.controller.indexOfRowKey(saved.anchorRowKey)
      : -1;
    const targetListIndex: number = this.resolveRestoredListIndex(saved);
    const scroller: ListScroller = this.activeScroller();
    let rectHeight: number = 0;
    try {
      scroller.scrollToIndex(targetListIndex, false, ScrollAlign.START);
      const nextRect: RectResult = scroller.getItemRect(targetListIndex);
      rectHeight = nextRect.height;
    } catch (_err) {
      rectHeight = 0;
    }
    if (rectHeight <= 0) {
      if (attempt < SCROLL_RESTORE_RETRY_DELAYS_MS.length) {
        this.scheduleScrollRestore(saved, SCROLL_RESTORE_RETRY_DELAYS_MS[attempt], attempt + 1);
      } else {
        this.clearRestoreTimer();
        this.atBottom = false;
        this.renderedRevision = this.controller.attachmentRevision;
      }
      return;
    }
    if (Math.abs(saved.anchorOffsetRatio) > 0.001) {
      try {
        scroller.scrollBy(0, -(saved.anchorOffsetRatio * rectHeight));
      } catch (_err) {
      }
    }
    const resolvedRowIdx: number = rowIndex >= 0
      ? rowIndex
      : Math.max(0, Math.min(this.controller.rows.length - 1, targetListIndex - FIRST_ROW_LIST_INDEX));
    this.atBottom = false;
    this.visibleStartIndex = targetListIndex;
    this.readingAnchorRowKey = this.controller.rows[resolvedRowIdx].rowKey;
    this.readingAnchorOffsetRatio = saved.anchorOffsetRatio;
    this.readingAnchorY = saved.anchorOffsetRatio * rectHeight;
    this.anchorRestoreGuardUntil = Date.now() + ANCHOR_RESTORE_SETTLE_GUARD_MS;
    this.clearRestoreTimer();
    this.renderedRevision = this.controller.attachmentRevision;
  }

  private resolveInitialListIndex(): number {
    if (this.pendingRestoreState !== undefined) {
      return this.resolveRestoredListIndex(this.pendingRestoreState);
    }
    return this.resolveRestoredListIndex(this.makeCurrentScrollSnapshot());
  }

  private isShowingColdSkeleton(): boolean {
    if (!this.disposed && this.focus.notificationSessionLoading) {
      return true;
    }
    if (this.disposed || this.focus.remoteAccessState === 'signed_out' ||
      this.focus.remoteAccessState === 'select_device' || this.focus.activeSessionId.length === 0 ||
      this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
      return false;
    }
    return !this.controller.isAttachedTo(this.focus.activeSessionId) ||
      this.controller.loadState === 'loading' || this.controller.loadState === 'idle';
  }

  private syncSkeletonPulse(): void {
    if (!this.isShowingColdSkeleton()) {
      this.stopSkeletonPulse();
      return;
    }
    if (this.skeletonTimer >= 0) {
      return;
    }
    this.skeletonTimer = setInterval(() => {
      if (this.disposed || !this.isShowingColdSkeleton()) {
        this.stopSkeletonPulse();
        return;
      }
      this.getUIContext().animateTo({ duration: 760, curve: Curve.EaseInOut }, () => {
        this.skeletonPulseDim = !this.skeletonPulseDim;
      });
    }, SKELETON_PULSE_INTERVAL_MS);
  }

  private stopSkeletonPulse(): void {
    if (this.skeletonTimer >= 0) {
      clearInterval(this.skeletonTimer);
      this.skeletonTimer = -1;
    }
    this.skeletonPulseDim = false;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private materialTier(): MaterialTier {
    return MaterialGate.parseTier(this.focus.materialTier);
  }

  private isShortScreen(): boolean {
    return this.breakpoints.heightBp === 'sm' ||
      this.breakpoints.isCompactVerticalPhone ||
      this.compactMode;
  }

  // Explicit re-entry: sending a prompt, tapping the pill, switching session or resetting a demo
  // scenario. This is the only path that may move the list without the reader's scroll intent.
  private scrollToBottom(animated: boolean): void {
    this.clearRestoreTimer();
    this.anchorRestoreGuardUntil = 0;
    this.clearReadingAnchor();
    this.atBottom = true;
    this.unseenNewContent = false;
    this.renderedRevision = this.controller.attachmentRevision;
    this.syncActiveScrollState();
    // Returning to the bottom cancels any pending history restore: the reader already moved.
    this.discardAnchor();
    this.clearFollowTimer();
    this.pinToBottom();
    if (animated) {
      this.requestFollowBottom();
    }
  }

  private clearWidthResizeTimers(): void {
    if (this.widthAnchorTimer >= 0) {
      clearTimeout(this.widthAnchorTimer);
      this.widthAnchorTimer = -1;
    }
    if (this.widthAnchorSettleTimer >= 0) {
      clearTimeout(this.widthAnchorSettleTimer);
      this.widthAnchorSettleTimer = -1;
    }
    if (this.widthFollowSettleTimer >= 0) {
      clearTimeout(this.widthFollowSettleTimer);
      this.widthFollowSettleTimer = -1;
    }
  }

  private sampleReadingAnchor(startIndex: number = this.visibleStartIndex): void {
    if (this.disposed || this.controller.rows.length === 0) {
      return;
    }
    if (this.atBottom) {
      this.clearReadingAnchor();
      return;
    }
    let rowIndex: number = startIndex - FIRST_ROW_LIST_INDEX;
    if (rowIndex < 0) {
      rowIndex = 0;
    }
    if (rowIndex >= this.controller.rows.length) {
      rowIndex = this.controller.rows.length - 1;
    }
    this.readingAnchorRowKey = this.controller.rows[rowIndex].rowKey;
    try {
      const rect: RectResult = this.activeScroller().getItemRect(rowIndex + FIRST_ROW_LIST_INDEX);
      if (rect.height > 0) {
        this.readingAnchorY = rect.y;
        this.readingAnchorOffsetRatio = this.clampAnchorOffsetRatio(rect.y, rect.height);
      }
    } catch (_err) {
      this.readingAnchorY = 0;
      this.readingAnchorOffsetRatio = 0;
    }
  }

  private handleViewportWidthChanged(): void {
    if (this.disposed || this.touchActive || this.pendingScrollRestore || this.controller.rows.length === 0) {
      return;
    }
    this.clearWidthResizeTimers();
    const revision: number = this.controller.attachmentRevision;
    if (this.atBottom) {
      this.unseenNewContent = false;
      this.clearReadingAnchor();
      this.pinToBottom(true);
      this.widthFollowSettleTimer = setTimeout(() => {
        this.widthFollowSettleTimer = -1;
        if (this.isCurrentStage(revision) && this.atBottom && !this.touchActive && !this.pendingScrollRestore) {
          this.pinToBottom(false);
        }
      }, 140);
      return;
    }
    if (this.readingAnchorRowKey.length === 0) {
      this.sampleReadingAnchor(this.visibleStartIndex);
    }
    const anchorKey: string = this.readingAnchorRowKey;
    const anchorOffsetRatio: number = this.readingAnchorOffsetRatio;
    const anchorOffsetY: number = this.readingAnchorY;
    if (anchorKey.length === 0) {
      return;
    }
    this.anchorRestoreGuardUntil = Date.now() + 720;
    const restoreOnce = (): void => {
      if (!this.isCurrentStage(revision) || this.atBottom || this.touchActive || this.pendingScrollRestore) {
        return;
      }
      const rowIndex: number = this.controller.indexOfRowKey(anchorKey);
      if (rowIndex < 0) {
        return;
      }
      this.anchorRestoreGuardUntil = Date.now() + 600;
      try {
        const scroller: ListScroller = this.activeScroller();
        scroller.scrollToIndex(rowIndex + FIRST_ROW_LIST_INDEX, false, ScrollAlign.START);
        const nextRect: RectResult = scroller.getItemRect(rowIndex + FIRST_ROW_LIST_INDEX);
        if (nextRect.height > 0 && Math.abs(anchorOffsetRatio) > 0.001) {
          scroller.scrollBy(0, -(anchorOffsetRatio * nextRect.height));
        } else if (Math.abs(anchorOffsetY) > 1) {
          scroller.scrollBy(0, -anchorOffsetY);
        }
      } catch (_err) {
      }
    };
    this.widthAnchorTimer = setTimeout(() => {
      this.widthAnchorTimer = -1;
      restoreOnce();
    }, ANCHOR_RESTORE_DELAY_MS);
    this.widthAnchorSettleTimer = setTimeout(() => {
      this.widthAnchorSettleTimer = -1;
      restoreOnce();
    }, 140);
  }

  private discardAnchor(): void {
    if (this.anchorTimer >= 0) {
      clearTimeout(this.anchorTimer);
      this.anchorTimer = -1;
    }
    this.anchorRowKey = '';
    this.anchorY = 0;
  }

  // Every automatic follow goes through this gate: only a list that was already parked at the
  // bottom may move, so streaming frames, in-place refreshes and health flaps never override the
  // reader. One timer serves both the streamed batches and the soft refreshes, so the two paths can
  // never pin inside the same interval; a pending pin re-checks every gate when it fires.
  private requestFollowBottom(): void {
    if (!this.atBottom || this.pendingScrollRestore ||
      this.renderedRevision !== this.controller.attachmentRevision || this.touchActive) {
      return;
    }
    if (this.followTimer >= 0) {
      return;
    }
    const elapsed: number = Date.now() - this.lastFollowPinAt;
    const wait: number = elapsed >= FOLLOW_MIN_INTERVAL_MS ? 0 : FOLLOW_MIN_INTERVAL_MS - elapsed;
    this.followTimer = setTimeout(() => {
      this.followTimer = -1;
      if (this.disposed || !this.atBottom || this.touchActive || this.pendingScrollRestore ||
        this.renderedRevision !== this.controller.attachmentRevision) {
        return;
      }
      this.pinToBottom();
    }, wait);
  }

  private clearFollowTimer(): void {
    if (this.followTimer >= 0) {
      clearTimeout(this.followTimer);
      this.followTimer = -1;
    }
    if (this.followLayoutTimer >= 0) {
      clearTimeout(this.followLayoutTimer);
      this.followLayoutTimer = -1;
    }
  }

  private pinToBottom(recheck: boolean = true): void {
    this.lastFollowPinAt = Date.now();
    try {
      this.activeScroller().scrollEdge(Edge.Bottom);
    } catch (_err) {
      return;
    }
    if (!recheck || this.followLayoutTimer >= 0) {
      return;
    }
    const revision: number = this.controller.attachmentRevision;
    this.followLayoutTimer = setTimeout(() => {
      this.followLayoutTimer = -1;
      if (this.isCurrentStage(revision) && this.renderedRevision === revision &&
        this.atBottom && !this.touchActive && !this.pendingScrollRestore && !this.isNearBottom(0)) {
        this.pinToBottom(false);
      }
    }, FOLLOW_LAYOUT_SETTLE_MS);
  }

  private isNearBottom(tolerance: number = BOTTOM_FOLLOW_TOLERANCE_VP): boolean {
    try {
      if (this.activeScroller().isAtEnd()) {
        return true;
      }
    } catch (_err) {
      // Fall through to the measured distance.
    }
    if (this.listViewportHeight <= 0 || this.controller.rows.length === 0) {
      return this.atBottom;
    }
    const lastItemIndex: number = this.controller.rows.length + FIRST_ROW_LIST_INDEX;
    try {
      const rect: RectResult = this.activeScroller().getItemRect(lastItemIndex);
      if (rect.height <= 0) {
        return false;
      }
      return (rect.y + rect.height - this.listViewportHeight) <= tolerance;
    } catch (_err) {
      return false;
    }
  }

  // A finger on the list pauses automatic following before its first scroll frame arrives; without
  // this pause the 16ms follow pin can cancel the drag and the reader can never move up mid-stream.
  private handleListTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.touchActive = true;
      this.touchScrolledUp = false;
      this.touchScrolledDown = false;
      if (this.pendingScrollRestore) {
        this.clearRestoreTimer();
        this.renderedRevision = this.controller.attachmentRevision;
      }
      return;
    }
    if (event.type !== TouchType.Up && event.type !== TouchType.Cancel) {
      return;
    }
    this.touchActive = false;
    if (this.renderedRevision !== this.controller.attachmentRevision) {
      return;
    }
    const scrolledUp: boolean = this.touchScrolledUp;
    const scrolledDown: boolean = this.touchScrolledDown;
    this.touchScrolledUp = false;
    this.touchScrolledDown = false;
    // Only a gesture that genuinely moved towards the bottom may resume following. Tapping a card or
    // a link while parked a few vp above the end used to snap the reader back into follow mode.
    if (scrolledDown && this.isNearBottom()) {
      this.atBottom = true;
      this.unseenNewContent = false;
      this.clearReadingAnchor();
      this.anchorRestoreGuardUntil = 0;
      this.syncActiveScrollState();
      return;
    }
    if (scrolledUp) {
      this.atBottom = false;
      this.sampleReadingAnchor(this.visibleStartIndex);
      this.syncActiveScrollState();
    }
  }

  // Only gestures the reader drives may change the follow state. `EDGE_EFFECT` is the spring bounce
  // and `SCROLLER` / `SCROLLER_ANIMATION` are this panel's own `scrollEdge` / `scrollToIndex` calls;
  // treating either as intent would fight the user or trust a restore as a real scroll.
  private isUserScrollSource(source: ScrollSource): boolean {
    return source === ScrollSource.DRAG || source === ScrollSource.FLING ||
      source === ScrollSource.OTHER_USER_INPUT || source === ScrollSource.SCROLL_BAR ||
      source === ScrollSource.SCROLL_BAR_FLING;
  }

  // `scrollOffset` is positive when the content moves up, i.e. the reader is heading for newer
  // content at the bottom, and negative only when they are scrolling back up into history.
  private handleListScroll(offset: number, source: ScrollSource): void {
    if (this.renderedRevision !== this.controller.attachmentRevision || this.disposed) {
      return;
    }
    if (!this.isUserScrollSource(source)) {
      return;
    }
    if (offset < 0) {
      this.atBottom = false;
      this.syncActiveScrollState();
      if (this.touchActive) {
        this.touchScrolledUp = true;
        // The latest real movement decides how the gesture is judged on release; a small downward
        // jitter before the upward drag must not leave the gesture looking like a return to bottom.
        this.touchScrolledDown = false;
      }
      if (this.canLoadEarlier() && this.isNearTop()) {
        void this.loadEarlierHistory();
      }
      return;
    }
    // A zero-offset frame is a pause, not a return to the bottom: only real downward movement that
    // has already reached the end may re-enable following.
    if (offset > 0) {
      if (this.touchActive) {
        this.touchScrolledDown = true;
        this.touchScrolledUp = false;
      }
      if (this.isNearBottom()) {
        this.atBottom = true;
        this.unseenNewContent = false;
        this.clearReadingAnchor();
        this.anchorRestoreGuardUntil = 0;
        this.syncActiveScrollState();
      }
    }
  }

  private isNearTop(): boolean {
    return this.controller.rows.length > 0 && this.visibleStartIndex <= FIRST_ROW_LIST_INDEX;
  }

  private canLoadEarlier(): boolean {
    return this.controller.hasMoreHistory && !this.controller.loadingEarlier && this.controller.rows.length > 0;
  }

  private async loadEarlierHistory(): Promise<void> {
    if (!this.canLoadEarlier()) {
      return;
    }
    // Tapping the header on a short screen can happen while the list is still following the tail.
    // Reading history means leaving follow mode, otherwise the next streamed frame pins the reader
    // back to the bottom before the anchor restore has a chance to run.
    this.atBottom = false;
    this.syncActiveScrollState();
    const revision: number = this.controller.attachmentRevision;
    // The anchor is measured at the instant the merged rows land, not when the request left: during
    // the network wait the reader may keep scrolling, and restoring an older offset would yank them.
    const added: boolean = await this.controller.loadEarlierHistory(() => {
      this.captureEarlierAnchor();
    });
    if (!this.isCurrentStage(revision)) {
      return;
    }
    if (added) {
      this.scheduleAnchorRestore();
    }
  }

  // Reader anchor: the top-most visible row and its offset from the viewport edge. The list also
  // enables `maintainVisibleContentPosition`, and this record repairs the position if the platform
  // keeps the raw offset instead of the visible content.
  private captureEarlierAnchor(): void {
    this.anchorRowKey = '';
    this.anchorY = 0;
    if (this.controller.rows.length === 0) {
      return;
    }
    let rowIndex: number = this.visibleStartIndex - FIRST_ROW_LIST_INDEX;
    if (rowIndex < 0) {
      rowIndex = 0;
    }
    if (rowIndex >= this.controller.rows.length) {
      rowIndex = this.controller.rows.length - 1;
    }
    this.anchorRowKey = this.controller.rows[rowIndex].rowKey;
    try {
      const rect: RectResult = this.activeScroller().getItemRect(rowIndex + FIRST_ROW_LIST_INDEX);
      if (rect.height > 0) {
        this.anchorY = rect.y;
      }
    } catch (_err) {
      this.anchorY = 0;
    }
  }

  private scheduleAnchorRestore(): void {
    this.anchorRestoreGuardUntil = Date.now() + 600;
    if (this.anchorTimer >= 0) {
      clearTimeout(this.anchorTimer);
    }
    this.anchorTimer = setTimeout(() => {
      this.anchorTimer = -1;
      this.restoreEarlierAnchor();
    }, ANCHOR_RESTORE_DELAY_MS);
  }

  private restoreEarlierAnchor(): void {
    const key: string = this.anchorRowKey;
    if (key.length === 0) {
      return;
    }
    // The reader took over (returned to the bottom, started a gesture) or the stage is gone: the
    // anchor is stale and forcing it would move the list against their intent.
    if (this.disposed || this.atBottom || this.touchActive ||
      this.renderedRevision !== this.controller.attachmentRevision) {
      this.discardAnchor();
      return;
    }
    this.anchorRowKey = '';
    const rowIndex: number = this.controller.indexOfRowKey(key);
    if (rowIndex < 0) {
      return;
    }
    this.anchorRestoreGuardUntil = Date.now() + 600;
    try {
      const scroller: ListScroller = this.activeScroller();
      scroller.scrollToIndex(rowIndex + FIRST_ROW_LIST_INDEX, false, ScrollAlign.START);
      if (Math.abs(this.anchorY) > 1) {
        scroller.scrollBy(0, -this.anchorY);
      }
    } catch (_err) {
      // The list layout may still be settling; the visible position stays where the reader left it.
    }
  }

  private planRow(): ChatRowModel | undefined {
    const approvals: InteractionState[] = this.controller.pendingApprovals;
    const active: InteractionState | undefined = approvals.find((item: InteractionState) =>
      item.interactionId === this.focusedInteractionId) ?? approvals[0];
    if (active?.approvalRequest?.toolName !== 'ExitPlanMode') {
      return undefined;
    }
    return this.controller.findPlanReviewRow(active.interactionId, active.toolCallId);
  }

  private async handleUndoTurn(turnId: string, promptText: string): Promise<void> {
    if (!this.controller.channelCanWrite) {
      this.showToast(this.controller.channelBlockReason.length > 0
        ? this.controller.channelBlockReason
        : '当前主机实时通道未就绪，暂不可撤回');
      return;
    }
    const revision: number = this.controller.attachmentRevision;
    const result: ChatUndoResult = await this.controller.undoTurn(turnId);
    if (!this.isCurrentStage(revision)) {
      return;
    }
    if (result !== 'removed') {
      this.showToast(result === 'not_allowed' ? '此回合不可撤回' : (result === 'history_changed'
        ? '会话历史已变更，请确认最新内容后重试' : '撤回失败，请确认电脑在线后重试'));
      return;
    }
    if (promptText.length > 0) {
      this.composerSeedText = promptText;
      this.composerSeedSeq += 1;
    }
    this.scrollToBottom(false);
  }

  // Forking from a bubble sends the engine turn number, which is the only value the host accepts for
  // history forks. The confirmation uses a toast because `selectSession` resets every composer-local
  // notice and would otherwise swallow the success message.
  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({
        message: message,
        duration: 2200
      });
    } catch (_err) {
      // The switch already happened; a missing toast must not surface as a fork failure.
    }
  }

  private async handleForkFromTurn(turnNumber: number): Promise<void> {
    if (this.forkBusyTurn >= 0 || turnNumber < 0) {
      return;
    }
    if (!this.controller.channelCanWrite) {
      this.showToast(this.controller.channelBlockReason.length > 0
        ? this.controller.channelBlockReason
        : '当前主机实时通道未就绪，暂不可分叉会话');
      return;
    }
    this.forkBusyTurn = turnNumber;
    const revision: number = this.controller.attachmentRevision;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.selectedSessionId(),
      this.focus.activeHostId);
    try {
      const created: SessionSummary = await source.source.forkSession(source.sessionId,
        { turnIndex: turnNumber }, source.hostId);
      if (!this.isCurrentStage(revision)) {
        return;
      }
      const title: string = created.title.length > 0 ? created.title : '新分支会话';
      this.focus.selectSession(
        this.focus.activeWorkspaceId,
        this.focus.activeWorkspaceName,
        created.id,
        title,
        this.focus.activeHostId
      );
      this.showToast(`已从第 ${turnNumber} 轮分叉并切换会话`);
    } catch (_err) {
      if (this.isCurrentStage(revision)) {
        this.showToast('分叉失败，请确认电脑在线后重试');
      }
    } finally {
      if (this.isCurrentStage(revision)) {
        this.forkBusyTurn = -1;
      }
    }
  }

  private async handleQueuedSend(promptId: string, origin: QueueItemOrigin): Promise<void> {
    const revision: number = this.controller.attachmentRevision;
    const sent: boolean = origin === 'local'
      ? await this.controller.sendLocalQueued(promptId)
      : await this.controller.steerQueued(promptId);
    if (sent && this.isCurrentStage(revision)) {
      this.scrollToBottom(false);
    }
  }

  private handleEditQueued(promptId: string): void {
    const draft: LocalPromptDraft | undefined = this.controller.editLocalQueued(promptId);
    if (draft !== undefined) {
      this.queuedDraft = draft;
    }
  }

  private async handleRetryWakeup(): Promise<void> {
    if (this.wakingUp) {
      return;
    }
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    const revision: number = this.controller.attachmentRevision;
    this.wakingUp = true;
    try {
      const mockController: IMockScenarioController | undefined = ds.getMockScenarioController();
      if (mockController !== undefined) {
        await mockController.applyScenario(MockDebugScenario.NORMAL_STREAMING);
        return;
      }
      const healthy: boolean = await ds.checkHealth();
      if (!this.isCurrentStage(revision)) {
        return;
      }
      if (healthy) {
        this.focus.connectionHealth = ConnectionHealthState.ONLINE;
        this.focus.connectionHealthReason = '';
        void this.controller.refreshInPlace('reconnect');
      } else {
        this.focus.connectionHealth = ConnectionHealthState.HOST_SLEEPING;
      }
    } catch (_err) {
      if (this.isCurrentStage(revision)) {
        this.focus.connectionHealth = ConnectionHealthState.HOST_SLEEPING;
      }
    } finally {
      if (this.isCurrentStage(revision)) {
        this.wakingUp = false;
      }
    }
  }

  // Identity plus the card type is the whole key. Collapse policy, expansion, selection and busy
  // flags live on the row or in the store, so tapping a card never re-keys the list and never
  // rebuilds its siblings; `kind` stays because a tool row may only resolve to `NotifyUser` after
  // its name arrives, and that genuinely replaces the card.
  private rowListKey(item: ChatRowModel): string {
    return `${this.focus.activeDataSourceMode}::${this.focus.activeDeviceId}::${this.focus.activeHostId}::${this.focus.activeSessionId}::${item.rowKey}::${item.kind}`;
  }

  private openImageGallery(clicked: ChatContextImageItem, fallbackList?: ChatContextImageItem[]): void {
    const selection: ContextImageGallerySelection = resolveSessionImageGallery(
      this.controller.rows,
      clicked,
      fallbackList
    );
    if (selection.images.length === 0) {
      return;
    }
    this.galleryImages = selection.images;
    this.galleryIndex = selection.initialIndex;
    this.galleryVisible = true;
  }

  private closeImageGallery(): void {
    if (!this.galleryVisible) {
      return;
    }
    this.galleryVisible = false;
    this.galleryImages = [];
    this.galleryIndex = 0;
  }

  private quoteContextImage(item: ChatContextImageItem, closeGallery: boolean): void {
    const target: ContextImageQuoteTarget = resolveContextImageQuoteTarget(item);
    if (target.kind === 'mention_file') {
      this.focus.quoteFileToChat(target.filePath);
    } else {
      this.focus.quoteTextToChat(target.quoteText, target.quoteSource);
    }
    this.showToast('已引用图片到输入框');
    if (closeGallery) {
      this.closeImageGallery();
    }
  }

  private async copyCompactionSummary(): Promise<void> {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,
        this.compactionSummary);
      await pasteboard.getSystemPasteboard().setData(data);
      this.showToast('已复制摘要');
    } catch (_err) {
      this.showToast('复制摘要失败');
    }
  }

  @Builder
  private renderCompactionSummary(): void {
    Column({ space: KimiSpacing.SM }) {
      Row({ space: KimiSpacing.SM }) {
        Text('上下文压缩摘要')
          .fontSize(scaleChromeFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
        Button('复制摘要', { type: ButtonType.Normal })
          .backgroundColor(this.palette().surfaceSubtle)
          .fontColor(this.palette().textPrimary)
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .borderRadius(KimiRadiusScale.PILL)
          .constraintSize({ minHeight: 44 })
          .onClick(() => {
            void this.copyCompactionSummary();
          })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(KimiTypography.CAPTION)
            .fontColor([this.palette().textSecondary])
        }
        .width(44)
        .height(44)
        .backgroundColor(this.palette().surfaceSubtle)
        .accessibilityText('关闭摘要')
        .onClick(() => {
          this.compactionSummary = '';
        })
      }
      .width('100%')
      Text(this.compactionTitle)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')
      Scroll() {
        RichMarkdownContent({
          text: this.compactionSummary,
          contentKey: `compaction-${this.compactionTitle}-${this.compactionSummary.length}-${this.prefs.appFontScale}`,
          isDark: this.focus.isDarkTheme(),
          focus: this.focus,
          sessionId: this.focus.activeSessionId,
          hostId: this.focus.activeHostId,
          sourceLabel: '上下文压缩摘要',
          selectable: true,
          bodyFontSize: KimiTypography.BODY,
          bodyLineHeight: 22,
          blockSpacing: 8,
          compactHeadings: true,
          mutedTone: false,
          showBlockActions: false,
          renderImages: false,
          onNotice: (message: string) => {
            this.showToast(message);
          },
          onSelectionAction: (_kind: SelectionActionKind) => {
            this.compactionSummary = '';
          }
        })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
  }

  @Builder
  private renderScrollPill(): void {
    Row({ space: 5 }) {
      if (this.unseenNewContent) {
        Row()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.palette().textSecondary)
        Text('有新消息')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
      } else {
        SymbolGlyph($r('sys.symbol.arrow_down'))
          .fontSize(12)
          .fontColor([this.palette().textPrimary])
        Text('回到底部')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
      }
    }
    .padding({ left: 12, right: 12, top: 7, bottom: 7 })
    .attributeModifier(new FloatingSurfaceModifier(
      this.materialTier(),
      this.focus.isDarkTheme(),
      KimiRadius.PILL,
      true
    ))
    .margin({ bottom: 10, left: 16, right: 16 })
    .onClick(() => {
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
        this.scrollToBottom(true);
      });
    })
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.scale({ x: 0.92, y: 0.92 }))
      .animation({ curve: MotionCurves.springMicro() }))
  }

  private shouldShowHistorySyncNotice(): boolean {
    return this.controller.historySyncNotice.length > 0 &&
      this.controller.historySyncNotice !== this.dismissedSyncNoticeText;
  }

  @Builder
  private renderHistorySyncNoticeCapsule(): void {
    Row() {
      Row({ space: 4 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
            .fontSize(12)
            .fontColor([this.palette().warningAmber])
            .flexShrink(0)
          Text(this.controller.historySyncNotice)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().warningAmber)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 200 })
          Text('重试')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().warningAmber)
            .flexShrink(0)
        }
        .padding({ left: 10, right: 6, top: 6, bottom: 6 })
        .constraintSize({ minHeight: 36 })
        .alignItems(VerticalAlign.Center)
        .accessibilityText(`${this.controller.historySyncNotice}，点击重试同步`)
        .onClick(() => {
          void this.controller.refreshInPlace('retry');
        })

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.palette().warningAmber])
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .borderRadius(KimiRadius.PILL)
        .accessibilityText('关闭同步提示')
        .onClick(() => {
          this.dismissedSyncNoticeText = this.controller.historySyncNotice;
        })
      }
      .padding({ right: 2 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().warningAmberSoft)
      .border({ width: 0.5, color: this.palette().warningAmber })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD })
    .position({ x: 0, y: this.topReserveVp + 6 })
    .hitTestBehavior(HitTestMode.Transparent)
    .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
  }

  @Builder
  private renderHistoryHeader(): void {
    Row({ space: 6 }) {
      if (this.controller.loadingEarlier) {
        LoadingProgress()
          .width(12)
          .height(12)
          .color(this.palette().textSecondary)
        Text('正在加载更早的历史…')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      } else if (this.controller.earlierError.length > 0) {
        Text(this.controller.earlierError)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().warningAmber)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Row() {
          Text('重试')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
        }
        .padding({ left: 8, right: 8, top: 2, bottom: 2 })
        .borderRadius(KimiRadiusScale.SMALL)
        .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme()))
        .onClick(() => {
          void this.loadEarlierHistory();
        })
      } else if (this.controller.hasMoreHistory) {
        Row() {
          Text('加载更早历史')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
        }
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .borderRadius(KimiRadiusScale.SMALL)
        .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme()))
        .onClick(() => {
          void this.loadEarlierHistory();
        })
      } else {
        Text('已到会话开头')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: 2, bottom: 6 })
  }

  @Builder
  private renderOnboarding(title: string, description: string, actionLabel: string, onAction: () => void): void {
    Column() {
      StatusPlaceholderCard({
        tone: 'empty',
        title: title,
        description: description,
        actionLabel: actionLabel,
        isDark: this.focus.isDarkTheme(),
        fontScale: this.prefs.appFontScale,
        onAction: onAction
      })
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: this.topReserveVp, bottom: this.bottomReserveVp })
  }

  @Builder
  private renderSleepingState(): void {
    Column() {
      StatusPlaceholderCard({
        tone: 'sleeping_504',
        title: '宿主机已休眠或合盖',
        description: this.focus.connectionHealthReason.length > 0
          ? this.focus.connectionHealthReason
          : '目标电脑暂时无法响应公网请求，请唤醒电脑后再次探活。',
        diagnosticCode: 'HTTP_504_GATEWAY_TIMEOUT',
        actionLabel: this.wakingUp ? '正在重新探活…' : '重新探活',
        isDark: this.focus.isDarkTheme(),
        fontScale: this.prefs.appFontScale,
        onAction: () => {
          void this.handleRetryWakeup();
        }
      })
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding(KimiSpacing.MD)
  }

  @Builder
  private renderErrorState(): void {
    Column() {
      StatusPlaceholderCard({
        tone: 'error',
        title: '无法加载会话内容',
        description: this.controller.errorText,
        diagnosticCode: 'SESSION_LOAD_FAILED',
        actionLabel: '重新加载',
        isDark: this.focus.isDarkTheme(),
        fontScale: this.prefs.appFontScale,
        onAction: () => {
          this.attachSession();
        }
      })
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding(KimiSpacing.MD)
  }

  private skeletonBarFill(): string {
    return this.focus.isDarkTheme() ? '#2E2E2E' : '#E4E7ED';
  }

  private skeletonCardFill(): string {
    return this.focus.isDarkTheme() ? '#1E1E1E' : '#F2F4F7';
  }

  private skeletonCardBorder(): string {
    return this.focus.isDarkTheme() ? '#303030' : '#DFE3EA';
  }

  @Builder
  private skeletonBar(width: string, height: number): void {
    Row()
      .width(width)
      .height(height)
      .borderRadius(KimiRadiusScale.SMALL)
      .backgroundColor(this.skeletonBarFill())
  }

  @Builder
  private renderSessionSkeleton(): void {
    Column({ space: KimiSpacing.MD }) {
      Row({ space: 8 }) {
        LoadingProgress()
          .width(18)
          .height(18)
          .color(this.palette().accentBlue)
        Text('正在加载会话消息…')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ top: 4, bottom: 4 })

      Column({ space: KimiSpacing.SM }) {
        Row() {
          Column({ space: 6 }) {
            this.skeletonBar('100%', 12)
            this.skeletonBar('68%', 12)
          }
          .width('62%')
          .padding(KimiSpacing.SM)
          .borderRadius(KimiRadiusScale.MEDIUM)
          .backgroundColor(this.skeletonCardFill())
          .border({ width: 1, color: this.skeletonCardBorder() })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .justifyContent(FlexAlign.End)

        Column({ space: 8 }) {
          this.skeletonBar('94%', 13)
          this.skeletonBar('82%', 13)
          this.skeletonBar('88%', 13)
          this.skeletonBar('46%', 13)
        }
        .width('100%')
        .padding(KimiSpacing.SM)
        .borderRadius(KimiRadiusScale.MEDIUM)
        .backgroundColor(this.skeletonCardFill())
        .border({ width: 1, color: this.skeletonCardBorder() })
        .alignItems(HorizontalAlign.Start)

        Column({ space: 8 }) {
          this.skeletonBar('38%', 11)
          this.skeletonBar('90%', 12)
          this.skeletonBar('72%', 12)
        }
        .width('100%')
        .padding(KimiSpacing.SM)
        .borderRadius(KimiRadiusScale.MEDIUM)
        .backgroundColor(this.skeletonCardFill())
        .border({ width: 1, color: this.skeletonCardBorder() })
        .alignItems(HorizontalAlign.Start)

        Column({ space: 8 }) {
          this.skeletonBar('86%', 13)
          this.skeletonBar('60%', 13)
        }
        .width('100%')
        .padding({ left: 4, right: 4 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .opacity(this.skeletonPulseDim ? 0.56 : 1)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: this.topReserveVp + KimiSpacing.MD })
    .layoutWeight(1)
    .accessibilityText('正在加载会话消息')
  }

  @Builder
  private renderRefreshingCapsule(): void {
    Row() {
      Row({ space: 6 }) {
        LoadingProgress()
          .width(12)
          .height(12)
          .color(this.palette().accentBlue)
        Text('正在同步最新消息…')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
      }
      .padding({ left: 10, right: 12, top: 5, bottom: 5 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().surfaceCard)
      .border({ width: 0.5, color: this.palette().borderHairline })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .position({ x: 0, y: this.topReserveVp + 6 })
    .hitTestBehavior(HitTestMode.None)
    .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
  }

  @Builder
  private renderStream(): void {
    // The scroll-to-bottom pill lives inside the list's own Stack above the bottom dock, and the
    // list keeps a bottom breathing spacer, so the pill can never cover the composer or last card.
    Stack({
      alignContent: this.focus.isLeftHandComfort() ? Alignment.BottomStart : Alignment.BottomEnd
    }) {
      List({
        space: this.isShortScreen() ? KimiSpacing.SM : KimiSpacing.MD,
        scroller: this.activeScroller(),
        initialIndex: this.resolveInitialListIndex()
      }) {
        ListItem() {
          Column()
            .width('100%')
            .height(this.topReserveVp + TOP_SPACER_EXTRA_VP)
        }
        .width('100%')

        if (this.controller.rows.length === 0) {
          ListItem() {
            StatusPlaceholderCard({
              tone: 'empty',
              title: '还没有对话内容',
              description: '在下方输入框向远端电脑提问，或点击 ＋ 引用文件。',
              isDark: this.focus.isDarkTheme(),
              fontScale: this.prefs.appFontScale
            })
          }
          .width('100%')
        }

        if (this.controller.rows.length > 0) {
          ListItem() {
            this.renderHistoryHeader()
          }
          .width('100%')
        }

        Repeat<ChatRowModel>(this.controller.rows)
          .each((repeatItem: RepeatItem<ChatRowModel>) => {
            ListItem() {
              ChatStageRowView({
                row: repeatItem.item,
                focus: this.focus,
                isDark: this.focus.isDarkTheme(),
                compactWidth: !this.breakpoints.isWideSplitLayout,
                compactHeight: this.isShortScreen(),
                sessionId: this.focus.activeSessionId,
                hostId: this.focus.activeHostId,
                subagents: this.controller.subagents,
                onOpenRoute: this.onOpenRoute,
                onToast: (message: string) => {
                  this.showToast(message);
                },
                onUndo: (turnId: string, promptText: string): Promise<void> => {
                  return this.handleUndoTurn(turnId, promptText);
                },
                onFork: (turnNumber: number) => {
                  void this.handleForkFromTurn(turnNumber);
                },
                onInteractionEnded: (source: RemoteSourceSnapshot, message: string) => {
                  this.handleInteractionEnded(source, message);
                },
                onPreviewImage: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => {
                  this.openImageGallery(item, fallbackList);
                },
                onQuoteImage: (item: ChatContextImageItem) => {
                  this.quoteContextImage(item, false);
                },
                onOpenCompaction: (title: string, summary: string) => {
                  this.compactionTitle = title;
                  this.compactionSummary = summary;
                }
              })
            }
            .width('100%')
          })
          .key((item: ChatRowModel, _index: number) => this.rowListKey(item))
          .virtualScroll({ totalCount: this.controller.rows.length, reusable: false })

        ListItem() {
          Column()
            .width('100%')
            .height(this.isShortScreen() ? 18 : BOTTOM_BREATHING_VP)
        }
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .cachedCount(8)
      .maintainVisibleContentPosition(true)
      .onAreaChange((previous: Area, area: Area) => {
        const rev: number = this.controller.attachmentRevision;
        const prevW: number = typeof previous.width === 'number' && previous.width > 0
          ? previous.width
          : this.listViewportWidth;
        const nextW: number = typeof area.width === 'number' ? area.width : 0;
        this.listViewportHeight = typeof area.height === 'number' ? area.height : 0;
        this.listViewportWidth = nextW;
        if (this.pendingScrollRestore) {
          this.applyPendingScrollRestore(0);
        } else {
          this.renderedRevision = rev;
          if (prevW > 0 && nextW > 0 && Math.abs(prevW - nextW) > 1) {
            this.handleViewportWidthChanged();
          } else if (previous.height !== area.height) {
            this.requestFollowBottom();
          }
        }
      })
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.clearWidthResizeTimers();
        }
        this.handleListTouch(event);
      })
      .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource) => {
        this.handleListScroll(offset, source);
      })
      .onScrollIndex((start: number, _end: number) => {
        if (this.pendingScrollRestore || Date.now() < this.anchorRestoreGuardUntil) {
          return;
        }
        if (start !== this.visibleStartIndex) {
          this.visibleStartIndex = start;
          if (!this.atBottom) {
            this.sampleReadingAnchor(start);
          }
          this.syncActiveScrollState();
        } else if (!this.atBottom) {
          this.sampleReadingAnchor(start);
        }
      })
      .onScrollStop(() => {
        if (this.disposed || this.pendingScrollRestore || Date.now() < this.anchorRestoreGuardUntil) {
          return;
        }
        if (!this.atBottom) {
          this.sampleReadingAnchor(this.visibleStartIndex);
          this.syncActiveScrollState();
        }
      })
      .onReachStart(() => {
        if (this.renderedRevision !== this.controller.attachmentRevision || this.disposed ||
          Date.now() < this.anchorRestoreGuardUntil) {
          return;
        }
        if (!this.atBottom && this.canLoadEarlier()) {
          void this.loadEarlierHistory();
        }
      })

      if (this.controller.isRefreshing && this.controller.rows.length > 0) {
        this.renderRefreshingCapsule()
      } else if (this.shouldShowHistorySyncNotice()) {
        this.renderHistorySyncNoticeCapsule()
      }

      if (!this.atBottom && this.controller.rows.length > 0) {
        this.renderScrollPill()
      }
    }
    .layoutWeight(1)
    .width('100%')
    .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
  }

  private handleInteractionEnded(source: RemoteSourceSnapshot, message: string): void {
    if (!this.controller.isAttachedTo(source.sessionId) || source.hostId !== this.focus.activeHostId ||
      !DataSourceProvider.isRemoteSourceCurrent(source)) {
      return;
    }
    this.showToast(message);
    void this.controller.refreshPendingInteractions(source);
  }

  @Builder
  private renderSubagentStrip(): void {
    if (this.controller.subagents.length > 0) {
      SubagentDockStrip({
        subagents: this.controller.subagents,
        sessionId: this.focus.activeSessionId,
        isDark: this.focus.isDarkTheme(),
        compactHeight: this.isShortScreen(),
        onOpenSubagent: (agentId: string, title: string, taskId: string) => {
          this.getUIContext().animateTo({ curve: MotionCurves.springSheet() }, () => {
            this.focus.openWorkspaceTasks(false);
            this.focus.openSubagentModal(agentId, title, taskId);
          });
        }
      })
    }
  }

  @Builder
  private renderGoalStrip(): void {
    if (this.controller.runtime.goal !== undefined) {
      Column() {
        GoalProgressStrip({
          runtime: this.controller.runtime,
          sessionId: this.focus.activeSessionId,
          hostId: this.focus.activeHostId,
          focusRevision: this.focus.remoteFocusRevision,
          isDark: this.focus.isDarkTheme(),
          compactHeight: this.isShortScreen(),
          writeEnabled: this.controller.channelCanWrite
        })
      }
      .width('100%')
      .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, bottom: 6 })
    }
  }

  private unsupportedSmartUiPayloads(): SmartUiPayload[] {
    const result: SmartUiPayload[] = [];
    for (let i = 0; i < this.controller.pendingUnsupportedInteractions.length; i++) {
      const payload: SmartUiPayload | null = extractSmartUiFromInteraction(
        this.controller.pendingUnsupportedInteractions[i]
      );
      if (payload !== null) {
        result.push(payload);
      }
    }
    return result;
  }

  @Builder
  private renderUnsupportedInteractions(): void {
    if (this.unsupportedSmartUiPayloads().length > 0) {
      Column({ space: 6 }) {
        ForEach(this.unsupportedSmartUiPayloads(), (payload: SmartUiPayload) => {
          SmartUiHost({
            payload: payload,
            focus: this.focus,
            isDark: this.focus.isDarkTheme(),
            hostId: this.focus.activeHostId,
            compact: this.isShortScreen(),
            onNotice: (message: string) => {
              this.showToast(message);
            }
          })
        }, (payload: SmartUiPayload) => `unsupported-interaction-${payload.interactionId}`)
      }
      .width('100%')
      .margin({ bottom: 6 })
    }
  }

  private effectiveBottomReserveVp(): number {
    if (isSoftKeyboardCompressed(this.stageHeightVp, this.breakpoints.heightVp)) {
      return Math.min(this.bottomReserveVp, 4);
    }
    return this.bottomReserveVp;
  }

  private shouldShowAmbientStrips(): boolean {
    return !shouldHideAmbientChatStrips(
      this.slashOverlayOpen,
      this.stageHeightVp,
      this.breakpoints.heightVp
    );
  }

  @Builder
  private renderBottomDock(): void {
    Column() {
      this.renderUnsupportedInteractions()

      PromptQueueStrip({
        items: this.controller.queueStripItems(),
        isDark: this.focus.isDarkTheme(),
        streaming: this.controller.isStreaming,
        localBusy: this.controller.localQueue.sendingId.length > 0,
        remoteBusyId: this.controller.remoteSendingId,
        writeEnabled: this.controller.channelCanWrite,
        notice: this.controller.localQueue.notice || this.controller.remoteQueueNotice,
        onDispatch: (itemId: string, origin: QueueItemOrigin) => {
          void this.handleQueuedSend(itemId, origin);
        },
        onEdit: (promptId: string) => {
          this.handleEditQueued(promptId);
        },
        onCancel: (promptId: string) => {
          this.controller.cancelLocalQueued(promptId);
        },
        onDismissNotice: () => {
          this.controller.localQueue.notice = '';
          this.controller.remoteQueueNotice = '';
        }
      })

      ApprovalDock({
        approvals: this.controller.pendingApprovals,
        questions: this.controller.pendingQuestions,
        sessionId: this.focus.activeSessionId,
        hostId: this.focus.activeHostId,
        hostName: this.focus.activeHostName,
        focusedInteractionId: this.focusedInteractionId,
        focusSeq: this.interactionFocusSeq,
        planRow: this.planRow(),
        isDark: this.focus.isDarkTheme(),
        materialTier: this.materialTier(),
        leftHandComfort: this.focus.isLeftHandComfort(),
        compactHeight: this.isShortScreen(),
        stageHeightVp: this.stageHeightVp,
        windowHeightVp: this.breakpoints.heightVp,
        topReserveVp: this.topReserveVp,
        writeEnabled: this.controller.channelCanWrite,
        writeDisabledReason: this.controller.channelBlockReason,
        onInteractionEnded: (source: RemoteSourceSnapshot, message: string) => this.handleInteractionEnded(source, message)
      })

      ComposerCapsule({
        sessionId: this.focus.activeSessionId,
        focus: this.focus,
        runtime: this.controller.runtime,
        isDark: this.focus.isDarkTheme(),
        materialTier: this.materialTier(),
        compactHeight: this.isShortScreen(),
        stageHeightVp: this.stageHeightVp,
        topReserveVp: this.topReserveVp,
        streaming: this.controller.isStreaming,
        contextPercent: this.controller.contextPercent,
        completedTurnSeq: this.controller.lastCompletedTurnSeq,
        seedSeq: this.composerSeedSeq,
        seedText: this.composerSeedText,
        queueController: this.controller,
        confirmedDirectId: this.controller.localQueue.confirmedDirectId,
        queuedDraft: this.queuedDraft,
        writeEnabled: this.controller.channelCanWrite,
        writeDisabledReason: this.controller.channelBlockReason,
        onStopRequested: () => {
          void this.controller.cancelCurrentTurn();
        },
        onPromptSubmitted: () => {
          void this.controller.syncQueue();
          this.scrollToBottom(false);
        },
        onCompactionRequested: () => {
          this.scheduleRefresh(true);
        },
        onSlashOverlayChanged: (visible: boolean) => {
          this.slashOverlayOpen = visible;
        }
      })
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, bottom: this.effectiveBottomReserveVp() })
  }

  @Builder
  private renderImageGalleryCover(): void {
    ContextImageGalleryModal({
      images: this.galleryImages,
      initialIndex: this.galleryIndex,
      isDark: this.focus.isDarkTheme(),
      topSafeAreaVp: this.breakpoints.topSafeAreaVp,
      bottomSafeAreaVp: this.breakpoints.bottomSafeAreaVp,
      avoidNavBar: false,
      onClose: () => {
        this.closeImageGallery();
      },
      onQuote: (item: ChatContextImageItem) => {
        this.quoteContextImage(item, true);
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        if (this.focus.notificationSessionLoading) {
          this.renderSessionSkeleton()
        } else if (this.focus.remoteAccessState === 'signed_out') {
          this.renderOnboarding('尚未登录远程账号', '登录后连接电脑并打开会话。', '登录远程账号', () => {
            this.focus.openAuthLoginSheet();
          })
        } else if (this.focus.remoteAccessState === 'select_device') {
          this.renderOnboarding('已登录，请选择一台在线电脑', '', '选择电脑', () => {
            if (!this.breakpoints.isTripleColumn) {
              this.focus.drawerOpen = true;
            }
            this.focus.openDeviceHall();
          })
        } else if (this.focus.activeSessionId.length === 0) {
          this.renderOnboarding('暂未选择会话', '在侧栏打开已有会话，或新建一个会话。', '打开会话列表', () => {
            this.focus.drawerOpen = true;
          })
        } else if (!this.controller.isAttachedTo(this.focus.activeSessionId) ||
          this.controller.loadState === 'loading' || this.controller.loadState === 'idle') {
          if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
            this.renderSleepingState()
          } else {
            this.renderSessionSkeleton()
          }
        } else {
          Column() {
            if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
              this.renderSleepingState()
            } else if (this.controller.loadState === 'failed') {
              this.renderErrorState()
            } else {
              this.renderStream()
              if (this.shouldShowAmbientStrips()) {
                this.renderSubagentStrip()
                this.renderGoalStrip()
              }
            }
            this.renderBottomDock()
          }
          .width('100%')
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().canvasBg)
      .onAreaChange((_previous: Area, area: Area) => {
        const nextHeight: number = typeof area.height === 'number' ? area.height : 0;
        if (nextHeight > 0 && Math.abs(nextHeight - this.stageHeightVp) >= 2) {
          this.stageHeightVp = nextHeight;
        }
      })
      .bindSheet(this.compactionSummary.length > 0, this.renderCompactionSummary(), {
        height: this.isShortScreen() ? '64%' : '72%',
        preferType: this.breakpoints.isWideSplitLayout ? SheetType.CENTER : SheetType.BOTTOM,
        dragBar: true,
        showClose: false,
        onWillDismiss: (action: DismissSheetAction) => {
          this.compactionSummary = '';
          action.dismiss();
        }
      })
    }
    .width('100%')
    .height('100%')
    .bindContentCover(this.galleryVisible && this.galleryImages.length > 0, this.renderImageGalleryCover(), {
      modalTransition: ModalTransition.ALPHA,
      onWillDismiss: (action: DismissContentCoverAction) => {
        this.closeImageGallery();
        action.dismiss();
      },
      onDisappear: () => {
        if (this.galleryVisible) {
          this.closeImageGallery();
        }
      }
    })
  }
}
