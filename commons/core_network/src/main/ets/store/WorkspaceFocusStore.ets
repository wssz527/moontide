import { AppStorageV2 } from '@kit.ArkUI';
import { ConnectionHealthState } from '../models/ProtocolEnvelope';
import { MockDebugScenario } from '../datasource/MockDebugScenario';
import { buildSideChatScopeKey, SideChatDraftStore } from './SideChatDraftStore';

export type RemoteAccessState = 'demo' | 'signed_out' | 'select_device' | 'target_selected';

export type WorkspaceTabKey = 'tasks' | 'files' | 'diff';

export type ApprovalRiskLevel = 'normal' | 'high_risk' | 'plan_review';

export type FocusColorModePreference = 'system' | 'light' | 'dark';

export type FocusMaterialTier = 'EXQUISITE' | 'GENTLE' | 'NONE';

export type FocusHoldingHandSide = 'unknown' | 'left' | 'right' | 'both' | 'not_held';

export type AgentCollapsePolicy = 'auto' | 'always_collapse' | 'always_expand';

export type SettingsSectionAnchor = '' | 'appearance' | 'account' | 'devices' | 'models' | 'extensions';

export const WORKSPACE_FOCUS_STORE_KEY: string = 'KimiWorkspaceFocusStore';

@ObservedV2
export class WorkspaceFocusStore {
  @Trace activeDeviceId: string = '';
  @Trace activeDeviceName: string = '';
  @Trace activeHostId: string = '';
  @Trace activeHostName: string = '';
  @Trace activeWorkspaceId: string = '';
  @Trace activeWorkspaceName: string = '';
  @Trace activeSessionId: string = '';
  @Trace activeSessionTitle: string = '登录后选择会话';
  @Trace activeAgentId: string = 'main';

  @Trace activeGitBranch: string = '—';
  @Trace activeGitChangedCount: number = 0;

  @Trace openedFilePath: string = '';
  @Trace geometryTransitionId: string = '';
  @Trace pendingMentionFilePath: string = '';
  @Trace pendingMentionSeq: number = 0;
  @Trace pendingQuoteText: string = '';
  @Trace pendingQuoteSource: string = '';
  @Trace pendingQuoteSeq: number = 0;
  @Trace pendingSideChatSeedText: string = '';
  @Trace pendingSideChatSeedSource: string = '';
  @Trace pendingSideChatSeedSeq: number = 0;
  @Trace activeWorkspaceTab: WorkspaceTabKey = 'tasks';
  private readonly workspaceTabsBySession: Map<string, WorkspaceTabKey> = new Map<string, WorkspaceTabKey>();
  @Trace workspacePanelVisible: boolean = true;
  @Trace workspaceSheetOpen: boolean = false;
  @Trace sideChatModalOpen: boolean = false;
  readonly sideChatDrafts: SideChatDraftStore = new SideChatDraftStore();
  @Trace protocolUpgradeNoticeDismissedVersion: string = '';
  @Trace smartUiPreviewRequestSeq: number = 0;
  @Trace smartUiPreviewTitle: string = '';
  @Trace smartUiPreviewKind: string = '';
  @Trace smartUiPreviewSource: string = '';
  @Trace smartUiPreviewRawJson: string = '';
  @Trace subagentModalOpen: boolean = false;
  @Trace activeSubagentId: string = '';
  @Trace activeSubagentTitle: string = '';
  @Trace activeSubagentTaskId: string = '';
  @Trace activeSessionSubagentCount: number = 0;
  @Trace activeSessionRunningSubagentCount: number = 0;
  @Trace activeSessionPrimarySubagentId: string = '';
  @Trace activeSessionPrimarySubagentTitle: string = '';
  @Trace restoreWorkspaceSheetAfterSubagent: boolean = false;
  @Trace deviceHallOpen: boolean = false;
  @Trace authLoginSheetOpen: boolean = false;
  @Trace pendingAuthLoginRegion: string = '';
  @Trace drawerOpen: boolean = false;
  @Trace settingsModalOpen: boolean = false;
  @Trace settingsTargetSection: SettingsSectionAnchor = '';
  @Trace pendingSettingsRouteSeq: number = 0;

  private readonly unsupportedInteractionIds: Set<string> = new Set<string>();
  @Trace pendingApprovalInteractionId: string = '';
  @Trace pendingApprovalToolName: string = '';
  @Trace pendingApprovalCommand: string = '';
  @Trace pendingApprovalRiskLevel: ApprovalRiskLevel = 'normal';
  @Trace pendingQuestionInteractionId: string = '';
  @Trace pendingQuestionSummary: string = '';
  @Trace activeTaskId: string = '';
  @Trace activeTaskDescription: string = '';
  @Trace activeTaskProgressPercent: number = 0;

  @Trace connectionHealth: ConnectionHealthState = ConnectionHealthState.DISCONNECTED;
  @Trace connectionHealthReason: string = '';
  @Trace currentMockScenario: MockDebugScenario = MockDebugScenario.NORMAL_STREAMING;
  @Trace isDemoMode: boolean = false;
  @Trace remoteAccessState: RemoteAccessState = 'signed_out';
  @Trace activeDataSourceMode: string = 'live_relay';
  @Trace activeRelayRegion: string = 'mainland-cn';
  @Trace activeLocalOrigin: string = '';
  @Trace pendingLiveDeviceId: string = '';
  @Trace pendingLiveDeviceAlias: string = '';
  @Trace pendingLiveLocalOrigin: string = '';
  @Trace debugOverlayVisible: boolean = false;
  @Trace debugPanelExpanded: boolean = false;
  @Trace liveStreamPreviewText: string = '';
  @Trace liveStreamActive: boolean = false;
  @Trace hasRunningSession: boolean = false;
  @Trace appInForeground: boolean = true;
  @Trace privacyConsentAccepted: boolean = false;
  @Trace privacyConsentCheckReady: boolean = false;
  @Trace privacyRevokeRequestSeq: number = 0;
  @Trace liveViewRuntimeStatus: string = 'idle';
  @Trace liveViewStatusDetail: string = '';
  @Trace pendingJumpSessionId: string = '';
  @Trace pendingJumpInteractionId: string = '';
  @Trace pendingJumpHostId: string = '';
  @Trace pendingJumpSeq: number = 0;
  @Trace pendingJumpRefresh: boolean = false;
  @Trace notificationSessionLoading: boolean = false;
  @Trace lastScenarioEventSeq: number = 0;
  @Trace lastSessionMutationSeq: number = 0;
  @Trace lastConfigMutationSeq: number = 0;
  @Trace lastWorkspaceMutationSeq: number = 0;
  @Trace lastHostMutationSeq: number = 0;
  @Trace lastCapabilityMutationSeq: number = 0;
  @Trace lastCatalogInvalidationSeq: number = 0;
  @Trace realtimeChannelRevision: number = 0;

  @Trace colorModePreference: FocusColorModePreference = 'system';
  @Trace systemIsDark: boolean = false;
  @Trace materialTier: FocusMaterialTier = 'EXQUISITE';
  @Trace smartHoldingHandEnabled: boolean = true;
  @Trace currentHoldingHand: FocusHoldingHandSide = 'right';
  @Trace edgeFlowLightEnabled: boolean = false;
  @Trace agentCollapsePolicy: AgentCollapsePolicy = 'auto';

  openSmartUiPreview(title: string, kind: string, source: string, rawJson: string = ''): void {
    this.smartUiPreviewTitle = title;
    this.smartUiPreviewKind = kind;
    this.smartUiPreviewSource = source;
    this.smartUiPreviewRawJson = rawJson;
    this.smartUiPreviewRequestSeq += 1;
  }

  closeSmartUiPreview(): void {
    this.smartUiPreviewTitle = '';
    this.smartUiPreviewKind = '';
    this.smartUiPreviewSource = '';
    this.smartUiPreviewRawJson = '';
  }

  requestPrivacyRevoke(): void {
    if (this.privacyConsentAccepted) {
      this.privacyRevokeRequestSeq += 1;
    }
  }

  isDarkTheme(): boolean {
    if (this.colorModePreference === 'dark') {
      return true;
    }
    if (this.colorModePreference === 'light') {
      return false;
    }
    return this.systemIsDark;
  }

  isLeftHandComfort(): boolean {
    return this.smartHoldingHandEnabled && this.currentHoldingHand === 'left';
  }

  hasPendingApproval(): boolean {
    return this.pendingApprovalInteractionId.length > 0;
  }

  hasPendingQuestion(): boolean {
    return this.pendingQuestionInteractionId.length > 0;
  }

  clearRemoteFocus(sessionTitle: string = '未选择会话'): void {
    this.workspaceTabsBySession.clear();
    this.selectTarget('', '', '', '');
    this.selectSession('', '', '', sessionTitle);
    this.closeSmartUiPreview();
    this.activeWorkspaceTab = 'tasks';
    this.workspaceSheetOpen = false;
    this.sideChatModalOpen = false;
    this.clearPendingMention();
    this.clearPendingQuote();
    this.clearPendingSideChatSeed();
    this.liveStreamActive = false;
    this.liveStreamPreviewText = '';
    this.hasRunningSession = false;
  }

  requestJumpToSession(sessionId: string, interactionId: string = '', hostId: string = '', refresh: boolean = false): void {
    if (sessionId.length === 0) {
      return;
    }
    const samePendingTarget: boolean = this.pendingJumpSessionId === sessionId && this.pendingJumpHostId === hostId;
    this.pendingJumpSessionId = sessionId;
    this.pendingJumpInteractionId = interactionId;
    this.pendingJumpHostId = hostId;
    this.pendingJumpRefresh = samePendingTarget ? (this.pendingJumpRefresh || refresh) : refresh;
    this.pendingJumpSeq += 1;
  }

  clearPendingJump(): void {
    this.pendingJumpSessionId = '';
    this.pendingJumpInteractionId = '';
    this.pendingJumpHostId = '';
    this.pendingJumpRefresh = false;
  }

  @Trace remoteFocusRevision: number = 0;
  private sessionSelectionListener?: (deviceId: string, hostId: string, sessionId: string) => void;

  setSessionSelectionListener(listener: (deviceId: string, hostId: string, sessionId: string) => void): void {
    this.sessionSelectionListener = listener;
  }

  selectTarget(deviceId: string, deviceName: string, hostId: string = '', hostName: string = '本机 macOS'): void {
    if (this.activeDeviceId !== deviceId || this.activeHostId !== hostId) {
      this.remoteFocusRevision += 1;
    }
    this.activeDeviceId = deviceId;
    this.activeDeviceName = deviceName;
    this.activeHostId = hostId;
    this.activeHostName = hostName;
  }

  private workspaceTabMemoryKey(deviceId: string, hostId: string, sessionId: string): string {
    return `${deviceId}::${hostId}::${sessionId}`;
  }

  getRememberedWorkspaceTab(sessionId: string, hostId?: string, deviceId?: string): WorkspaceTabKey {
    if (sessionId.length === 0) {
      return 'tasks';
    }
    const key: string = this.workspaceTabMemoryKey(
      deviceId ?? this.activeDeviceId,
      hostId ?? this.activeHostId,
      sessionId
    );
    return this.workspaceTabsBySession.get(key) ?? 'tasks';
  }

  selectSession(
    workspaceId: string,
    workspaceName: string,
    sessionId: string,
    sessionTitle: string,
    hostId: string = ''
  ): void {
    if (this.activeSessionId !== sessionId || this.activeHostId !== hostId) {
      this.remoteFocusRevision += 1;
      this.unsupportedInteractionIds.clear();
      this.closeSmartUiPreview();
    }
    this.activeWorkspaceId = workspaceId;
    this.activeWorkspaceName = workspaceName;
    this.activeSessionId = sessionId;
    this.activeSessionTitle = sessionTitle;
    this.activeAgentId = 'main';
    if (this.activeHostId !== hostId) {
      this.activeHostName = hostId.length > 0 ? hostId : '宿主机本机';
    }
    this.activeHostId = hostId;
    this.activeWorkspaceTab = this.getRememberedWorkspaceTab(sessionId, hostId, this.activeDeviceId);
    this.activeGitBranch = '—';
    this.activeGitChangedCount = 0;
    this.openedFilePath = '';
    this.geometryTransitionId = '';
    this.activeTaskId = '';
    this.activeTaskDescription = '';
    this.activeTaskProgressPercent = 0;
    this.clearPendingApproval();
    this.clearPendingQuestion();
    this.subagentModalOpen = false;
    this.activeSubagentId = '';
    this.activeSubagentTitle = '';
    this.activeSubagentTaskId = '';
    this.activeSessionSubagentCount = 0;
    this.activeSessionRunningSubagentCount = 0;
    this.activeSessionPrimarySubagentId = '';
    this.activeSessionPrimarySubagentTitle = '';
    this.restoreWorkspaceSheetAfterSubagent = false;
    this.drawerOpen = false;
    if (sessionId.length > 0) {
      this.sessionSelectionListener?.(this.activeDeviceId, hostId, sessionId);
    }
  }

  setActiveWorkspaceTab(tab: WorkspaceTabKey): void {
    this.activeWorkspaceTab = tab;
    if (this.activeSessionId.length > 0) {
      this.workspaceTabsBySession.set(
        this.workspaceTabMemoryKey(this.activeDeviceId, this.activeHostId, this.activeSessionId),
        tab
      );
    }
  }

  openWorkspaceFile(
    filePath: string,
    focusWorkspace: boolean = true,
    transitionId: string = ''
  ): void {
    this.openedFilePath = filePath;
    this.geometryTransitionId = transitionId.length > 0 ? transitionId : `kimi_file_${filePath}`;
    this.setActiveWorkspaceTab('files');
    if (focusWorkspace) {
      this.workspacePanelVisible = true;
      this.workspaceSheetOpen = true;
    }
  }

  openWorkspaceDiff(
    filePath: string = '',
    focusWorkspace: boolean = true,
    transitionId: string = ''
  ): void {
    if (filePath.length > 0) {
      this.openedFilePath = filePath;
      this.geometryTransitionId = transitionId.length > 0 ? transitionId : `kimi_diff_${filePath}`;
    }
    this.setActiveWorkspaceTab('diff');
    if (focusWorkspace) {
      this.workspacePanelVisible = true;
      this.workspaceSheetOpen = true;
    }
  }

  openWorkspaceTasks(focusWorkspace: boolean = true): void {
    this.setActiveWorkspaceTab('tasks');
    if (focusWorkspace) {
      this.workspacePanelVisible = true;
      this.workspaceSheetOpen = true;
    }
  }

  openSideChatModal(): void {
    this.subagentModalOpen = false;
    this.restoreWorkspaceSheetAfterSubagent = false;
    this.sideChatModalOpen = true;
  }

  closeSideChatModal(): void {
    this.sideChatModalOpen = false;
  }

  getActiveSideChatScopeKey(): string {
    return buildSideChatScopeKey(this.activeDataSourceMode, this.activeRelayRegion, this.activeDeviceId,
      this.activeHostId, this.activeSessionId);
  }

  get activeSideChatHasContent(): boolean {
    return this.sideChatDrafts.hasCachedContent(this.getActiveSideChatScopeKey());
  }

  get activeSideChatGenerating(): boolean {
    return this.sideChatDrafts.isGenerating(this.getActiveSideChatScopeKey());
  }

  setSessionSubagentSummary(
    total: number,
    running: number,
    primaryAgentId: string = '',
    primaryTitle: string = ''
  ): void {
    this.activeSessionSubagentCount = total;
    this.activeSessionRunningSubagentCount = running;
    this.activeSessionPrimarySubagentId = primaryAgentId;
    this.activeSessionPrimarySubagentTitle = primaryTitle;
  }

  openSubagentModal(agentId: string = '', title: string = '', taskId: string = ''): void {
    const resolvedAgentId: string = agentId.length > 0 ? agentId : this.activeSessionPrimarySubagentId;
    if (resolvedAgentId.length === 0) {
      return;
    }
    const resolvedTitle: string = title.length > 0
      ? title
      : (resolvedAgentId === this.activeSessionPrimarySubagentId ? this.activeSessionPrimarySubagentTitle : '');
    this.restoreWorkspaceSheetAfterSubagent = this.workspaceSheetOpen;
    this.workspaceSheetOpen = false;
    this.drawerOpen = false;
    this.sideChatModalOpen = false;
    this.activeSubagentId = resolvedAgentId;
    this.activeSubagentTitle = resolvedTitle;
    this.activeSubagentTaskId = taskId;
    this.subagentModalOpen = true;
  }

  closeSubagentModal(restoreWorkspaceSheet: boolean = true): void {
    const shouldRestore: boolean = restoreWorkspaceSheet && this.restoreWorkspaceSheetAfterSubagent;
    this.restoreWorkspaceSheetAfterSubagent = false;
    this.subagentModalOpen = false;
    if (shouldRestore) {
      this.workspaceSheetOpen = true;
    }
  }

  openDeviceHall(): void {
    this.deviceHallOpen = true;
  }

  closeDeviceHall(): void {
    this.deviceHallOpen = false;
  }

  openAuthLoginSheet(region: string = ''): void {
    this.pendingAuthLoginRegion = region;
    this.drawerOpen = false;
    this.deviceHallOpen = false;
    this.settingsModalOpen = false;
    this.debugPanelExpanded = false;
    this.authLoginSheetOpen = true;
  }

  closeAuthLoginSheet(): void {
    this.pendingAuthLoginRegion = '';
    this.authLoginSheetOpen = false;
  }

  requestOpenSettings(section: SettingsSectionAnchor = ''): void {
    this.settingsTargetSection = section;
    this.drawerOpen = false;
    this.pendingSettingsRouteSeq += 1;
  }

  quoteFileToChat(filePath: string): void {
    this.pendingMentionFilePath = filePath;
    this.pendingMentionSeq += 1;
    this.workspaceSheetOpen = false;
  }

  clearPendingMention(): void {
    this.pendingMentionFilePath = '';
  }

  quoteTextToChat(text: string, source: string = ''): void {
    this.pendingQuoteText = text;
    this.pendingQuoteSource = source;
    this.pendingQuoteSeq += 1;
    this.workspaceSheetOpen = false;
    this.sideChatModalOpen = false;
    this.restoreWorkspaceSheetAfterSubagent = false;
    this.subagentModalOpen = false;
  }

  clearPendingQuote(): void {
    this.pendingQuoteText = '';
    this.pendingQuoteSource = '';
  }

  openSideChatWithQuote(text: string, source: string = ''): void {
    this.pendingSideChatSeedText = text;
    this.pendingSideChatSeedSource = source;
    this.pendingSideChatSeedSeq += 1;
    this.workspaceSheetOpen = false;
    this.openSideChatModal();
  }

  clearPendingSideChatSeed(): void {
    this.pendingSideChatSeedText = '';
    this.pendingSideChatSeedSource = '';
  }

  bumpSessionMutation(): void {
    this.lastSessionMutationSeq += 1;
  }

  bumpConfigMutation(): void {
    this.lastConfigMutationSeq += 1;
  }

  bumpWorkspaceMutation(): void {
    this.lastWorkspaceMutationSeq += 1;
  }

  bumpHostMutation(): void {
    this.lastHostMutationSeq += 1;
  }

  bumpCapabilityMutation(): void {
    this.lastCapabilityMutationSeq += 1;
  }

  bumpCatalogInvalidation(): void {
    this.lastCatalogInvalidationSeq += 1;
  }

  bumpRealtimeChannelRevision(): void {
    this.realtimeChannelRevision += 1;
  }

  setUnsupportedInteraction(interactionId: string): void {
    this.unsupportedInteractionIds.add(interactionId);
    if (this.pendingApprovalInteractionId === interactionId) {
      this.clearPendingApproval();
    }
  }

  setPendingApproval(
    interactionId: string,
    toolName: string,
    command: string,
    riskLevel: ApprovalRiskLevel
  ): void {
    if (this.unsupportedInteractionIds.has(interactionId)) {
      this.clearPendingApproval();
      return;
    }
    this.pendingApprovalInteractionId = interactionId;
    this.pendingApprovalToolName = toolName;
    this.pendingApprovalCommand = command;
    this.pendingApprovalRiskLevel = riskLevel;
  }

  clearPendingApproval(): void {
    this.pendingApprovalInteractionId = '';
    this.pendingApprovalToolName = '';
    this.pendingApprovalCommand = '';
    this.pendingApprovalRiskLevel = 'normal';
  }

  setPendingQuestion(interactionId: string, summary: string): void {
    this.pendingQuestionInteractionId = interactionId;
    this.pendingQuestionSummary = summary;
  }

  clearPendingQuestion(): void {
    this.pendingQuestionInteractionId = '';
    this.pendingQuestionSummary = '';
  }

  bumpScenarioEvent(): void {
    this.lastScenarioEventSeq += 1;
  }
}

export function getWorkspaceFocusStore(): WorkspaceFocusStore {
  const connected = AppStorageV2.connect(
    WorkspaceFocusStore,
    WORKSPACE_FOCUS_STORE_KEY,
    () => new WorkspaceFocusStore()
  );
  if (connected !== undefined) {
    return connected;
  }
  return new WorkspaceFocusStore();
}
