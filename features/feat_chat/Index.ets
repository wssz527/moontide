export { ChatStagePanel } from './src/main/ets/components/ChatStagePanel';
export { ChatStageStub } from './src/main/ets/components/ChatStageStub';

export {
  ChatLoadState,
  ChatStreamController,
  getSharedChatStreamController,
  resolveApprovalRisk
} from './src/main/ets/state/ChatStreamController';

export { ChatScrollSnapshot, ChatSessionCache, ChatSessionSnapshot } from './src/main/ets/state/ChatSessionCache';
export {
  ComposerDraftSnapshot,
  ComposerSessionDraftStore,
  getComposerSessionDraftStore
} from './src/main/ets/state/ComposerSessionDraftStore';

export {
  ChatRowKind,
  ChatRowModel,
  buildRows,
  buildTurnRows,
  collectSessionContextImages,
  extractMentionPaths,
  resolveSessionImageGallery
} from './src/main/ets/models/ChatRowModels';
export {
  isDiffToolName,
  isFileToolName
} from './src/main/ets/models/ChatToolPresentation';

export {
  ChatContextImageItem,
  ChatContextImageSourceKind,
  ContextImageGallerySelection,
  ContextImageQuoteKind,
  ContextImageQuoteTarget,
  buildMarkdownContextImage,
  classifyMarkdownImageSource,
  collectGalleryImages,
  contextImageCanonicalKey,
  contextImageSourceLabel,
  dedupeContextImages,
  extractAttachmentImages,
  extractMarkdownImages,
  extractToolMediaImages,
  inferImageMimeType,
  isImageFileName,
  isImageMimeType,
  resolveContextImageQuoteTarget,
  resolveGallerySelection,
  resolveSessionMediaFileId,
  stripLeadingDotSlash
} from './src/main/ets/models/ChatContextImages';

export {
  ChatInlineKind,
  ChatInlineRun,
  ChatTableCell,
  ChatTableColumnAlign,
  ChatTableModel,
  ChatTableRow,
  ChatTextLine,
  ChatTextSegment,
  ChatTextSegmentKind,
  buildChatTextLines,
  codeColumnCount,
  effectiveTableColumnWidth,
  firstMeaningfulLine,
  formatLatexMath,
  headingFontSize,
  splitChatText
} from './src/main/ets/models/ChatTextSegments';

export {
  QuoteRef,
  buildQuoteMarkdown,
  parseQuoteRefs,
  quoteChipLabel,
  quoteLabelOf,
  stripQuoteMarkers
} from './src/main/ets/models/ChatQuoteModels';

export {
  SELECTION_MENU_QUOTE_ID,
  SELECTION_MENU_SIDE_CHAT_ID,
  SelectionActionKind,
  SelectionSource,
  applySelectionAction,
  sliceSelectedText
} from './src/main/ets/components/cards/SelectionActions';

export {
  LinkOpenOutcome,
  asAbilityContext,
  linkFailureHint,
  openExternalLink
} from './src/main/ets/components/cards/LinkOpener';

export {
  ComposerChip,
  ComposerChipKind,
  ComposerSheetView,
  ComputerFileTab,
  ModelOptionEntry,
  PERMISSION_MODE_OPTIONS,
  PermissionModeOption,
  THINKING_EFFORT_OPTIONS,
  ThinkingEffortKey,
  ThinkingEffortOption,
  buildFileChip,
  buildSessionChip,
  fileBaseName,
  findModelOption,
  findSwitchRule,
  isVisibleRemotePrompt,
  permissionModeLabel,
  promoteEffortForModel,
  promptPreview,
  promptTextOf,
  resolveAllowedEfforts,
  thinkingEffortLabel
} from './src/main/ets/models/ChatComposerModels';

export { QuestionDraft, createDrafts } from './src/main/ets/models/ChatInteractionModels';

export { ApprovalDock } from './src/main/ets/components/chat/ApprovalDock';
export { GoalProgressStrip } from './src/main/ets/components/chat/GoalAndModeStrips';
export { PromptQueueStrip } from './src/main/ets/components/chat/PromptQueueStrip';
export { ComposerCapsule } from './src/main/ets/components/composer/ComposerCapsule';
export { ComposerActionSheet } from './src/main/ets/components/composer/ComposerActionSheet';
export {
  ChipCommentEditorPanel,
  ComputerFileBrowserPanel,
  ComputerFileEntry,
  ModelAndThinkingPanel,
  ModelSwitchConfirmSheetPanel,
  PermissionPickerSheetPanel,
  PhoneUploadPanel,
  SessionMentionCandidate,
  SessionMentionPickerPanel,
  buildBrowseRequest,
  buildSearchRequest,
  gitStatusLabel,
  mapGitEntries,
  mapSearchHits,
  normalizeEntryList,
  projectDirectoryLevel,
  tabLabel
} from './src/main/ets/components/composer/ComposerSheetPanels';
export { UserMessageCard } from './src/main/ets/components/cards/UserMessageCard';
export { AssistantMessageCard } from './src/main/ets/components/cards/AssistantMessageCard';
export { ReasoningCard } from './src/main/ets/components/cards/ReasoningCard';
export { ToolCallCard } from './src/main/ets/components/cards/ToolCallCard';
export { ToolGroupCard } from './src/main/ets/components/cards/ToolGroupCard';
export { NotifyUserCard } from './src/main/ets/components/cards/NotifyUserCard';
export { PlanReviewCard } from './src/main/ets/components/cards/PlanReviewCard';
export { AskUserQuestionCard } from './src/main/ets/components/cards/AskUserQuestionCard';
export { RichMarkdownContent } from './src/main/ets/components/cards/RichMarkdownContent';
export { SmartUiHost } from './src/main/ets/components/cards/SmartUiHost';

export {
  ChatProgressContent,
  ChatToolFamily,
  ChatToolPresentation,
  isNotifyUserTool,
  normalizeToolName,
  presentChatTool,
  scanJsonStringField,
  toolDisplayName,
  toolFamilyOf
} from './src/main/ets/models/ChatToolPresentation';
