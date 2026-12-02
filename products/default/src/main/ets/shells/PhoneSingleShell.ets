import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { LengthMetrics, PromptAction, SymbolGlyphModifier, UIContext } from '@kit.ArkUI';
import {
  HdsNavigation,
  HdsNavigationTitleBarOptions,
  HdsNavigationTitleMode,
  HdsSideBar,
  HdsTitleBarContentStyle,
  ScrollEffectType
} from '@kit.UIDesignKit';
import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  HoldingHandObserver,
  HoldingHandSide,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
  MaterialTier,
  MotionCurves,
  scaleChromeFontSize
} from '@kimi/core_design';
import {
  AgentTurnsPage,
  ConnectionHealthState,
  ConversationTurnState,
  DataSourceProvider,
  getWorkspaceFocusStore,
  RemoteSourceSnapshot,
  SessionSummary,
  SettingsSectionAnchor,
  TurnItemState,
  TurnItemType,
  TurnKind,
  TurnStatus,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, DocumentSaveResult, getAppPreferencesStore, saveBytesWithSystemPicker } from '@kimi/core_storage';
import {
  ChatStagePanel,
  ChatStreamController,
  getSharedChatStreamController,
  RichMarkdownContent
} from '@kimi/feat_chat';
import { DevicesSidebarPanel } from '@kimi/feat_devices';
import { anchorToSubpage, SettingsSubpageId, settingsSubpageRoute } from '@kimi/feat_settings';
import {
  SideChatBtwModal,
  sideChatItemMarkdownText,
  SubagentDetailModal,
  syncSideChatForFocusChange,
  syncSideChatForRealtimeChannelChange,
  WorkspaceWorkbenchPanel
} from '@kimi/feat_workspace';
import { ProtocolUpgradeNoticeBanner } from '../components/ProtocolUpgradeNoticeBanner';
import { dismissDrawerKeyboard, shellSessionTitle, syncWindowSystemBarTheme } from './ShellControls';

type SessionMenuAction = 'fork' | 'export';

interface DemoExportItem {
  itemId: string;
  type: TurnItemType;
  text: string;
  tool: string;
  input: string;
  output: string;
  note: string;
  error: string;
}

interface DemoExportTurn {
  turnId: string;
  turnNumber?: number;
  kind: TurnKind;
  status: TurnStatus;
  startedAt: string;
  endedAt: string;
  items: DemoExportItem[];
}

interface DemoExportTranscript {
  sessionId: string;
  turns: DemoExportTurn[];
}

function demoTranscriptBytes(sessionId: string, transcript: AgentTurnsPage): ArrayBuffer {
  const record: DemoExportTranscript = {
    sessionId: sessionId,
    turns: transcript.turns.map((turn: ConversationTurnState): DemoExportTurn => ({
      turnId: turn.turnId,
      turnNumber: turn.turnNumber,
      kind: turn.kind,
      status: turn.status,
      startedAt: turn.startedAt,
      endedAt: turn.endedAt,
      items: turn.items.map((item: TurnItemState): DemoExportItem => ({
        itemId: item.itemId,
        type: item.type,
        text: item.text || item.compactionSummary || item.notificationBody,
        tool: item.toolName,
        input: item.inputText,
        output: item.output,
        note: item.note,
        error: item.error
      }))
    }))
  };
  const encoded: Uint8Array = new util.TextEncoder().encodeInto(JSON.stringify(record, undefined, 2));
  const content: ArrayBuffer = new ArrayBuffer(encoded.byteLength);
  new Uint8Array(content).set(encoded);
  return content;
}

function showSessionMenuToast(prompt: PromptAction, message: string): void {
  try {
    prompt.showToast({ message: message });
  } catch (err) {
    hilog.warn(0x0000, 'KimiSessionMenu', 'Toast failed: %{public}d', (err as BusinessError).code);
  }
}

let sessionMenuBusy: boolean = false;

export async function runSessionMenuAction(ui: UIContext, focus: WorkspaceFocusStore,
  action: SessionMenuAction): Promise<void> {
  const sessionId: string = focus.activeSessionId;
  if (sessionMenuBusy || sessionId.length === 0) {
    return;
  }
  const hostId: string = focus.activeHostId;
  const workspaceId: string = focus.activeWorkspaceId;
  const workspaceName: string = focus.activeWorkspaceName;
  const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(sessionId, hostId);
  const prompt = ui.getPromptAction();
  sessionMenuBusy = true;
  try {
    if (action === 'fork') {
      const created: SessionSummary = await source.source.forkSession(sessionId, undefined, source.hostId);
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        focus.selectSession(workspaceId, workspaceName, created.id, created.title, hostId);
        showSessionMenuToast(prompt, '已分叉会话并切换');
      } else {
        showSessionMenuToast(prompt, '已分叉会话');
      }
      return;
    }

    const context = ui.getHostContext();
    if (context === undefined) {
      return;
    }
    const isDemo: boolean = source.mode === 'mock_demo';
    let content: ArrayBuffer;
    if (isDemo) {
      const transcript: AgentTurnsPage = await source.source.listAgentTurns(sessionId, 'main', undefined, undefined,
        source.hostId);
      content = demoTranscriptBytes(sessionId, transcript);
    } else {
      content = await source.source.exportSessionArchive(sessionId, undefined, source.hostId);
    }
    const safeId: string = sessionId.replace(/[^a-zA-Z0-9_-]/g, '_');
    const name: string = `kimi-session-${safeId}.${isDemo ? 'json' : 'zip'}`;
    const result: DocumentSaveResult = await saveBytesWithSystemPicker(context, name, content);
    if (result.status === 'saved') {
      showSessionMenuToast(prompt, '已保存会话记录');
    } else if (result.status === 'failed') {
      showSessionMenuToast(prompt, result.failure === 'write'
        ? '会话记录未完整写入，请重试' : '无法打开保存面板，请重试');
    }
  } catch (_err) {
    showSessionMenuToast(prompt, action === 'fork' ? '无法分叉会话，请确认电脑在线' : '无法导出会话记录，请重试');
  } finally {
    sessionMenuBusy = false;
  }
}

@ComponentV2
export struct SideChatMarkdownHost {
  @Require @Param item: TurnItemState;
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private resolvedText(): string {
    const cleaned: string = sideChatItemMarkdownText(this.item);
    return cleaned.length > 0 ? cleaned : (this.item.status === 'running' ? '…' : '（空内容）');
  }

  build() {
    RichMarkdownContent({
      text: this.resolvedText(),
      contentKey: `${this.item.itemId}-${this.item.status}-${this.prefs.appFontScale}`,
      isDark: this.focus.isDarkTheme(),
      focus: this.focus,
      sessionId: this.focus.activeSessionId,
      hostId: this.focus.activeHostId,
      sourceLabel: '侧边提问',
      selectable: this.item.status !== 'running',
      bodyFontSize: this.item.type === 'reasoning' ? KimiTypography.CAPTION : KimiTypography.BODY,
      bodyLineHeight: this.item.type === 'reasoning' ? 20 : 22,
      blockSpacing: 8,
      compactHeadings: true,
      mutedTone: this.item.type === 'reasoning',
      showBlockActions: false
    })
  }
}

@ComponentV2
export struct PhoneSingleShell {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private chatController: ChatStreamController = getSharedChatStreamController();

  private readonly navPathStack: NavPathStack = new NavPathStack();
  private readonly chatListScroller: ListScroller = new ListScroller();
  private readonly holdingHandObserver: HoldingHandObserver = new HoldingHandObserver();

  private readonly useHdsNavigation: boolean = MaterialGate.isHdsNavigationSupported();
  private readonly useHdsSideBar: boolean = MaterialGate.isHdsSideBarSupported();
  private systemBarResyncTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncHoldingHandSubscription();
    this.navPathStack.setInterception({
      didShow: (_from: NavDestinationContext | NavBar, _to: NavDestinationContext | NavBar,
        _operation: NavigationOperation, _isAnimated: boolean): void => {
        this.resyncSystemBar();
      }
    });
    this.resyncSystemBar();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearSystemBarResyncTimer();
    this.holdingHandObserver.stop();
  }

  private clearSystemBarResyncTimer(): void {
    if (this.systemBarResyncTimer >= 0) {
      clearTimeout(this.systemBarResyncTimer);
      this.systemBarResyncTimer = -1;
    }
  }

  private resyncSystemBar(): void {
    if (this.disposed) {
      return;
    }
    syncWindowSystemBarTheme(this.getUIContext(), this.focus.isDarkTheme());
    this.clearSystemBarResyncTimer();
    this.systemBarResyncTimer = setTimeout((): void => {
      this.systemBarResyncTimer = -1;
      if (!this.disposed) {
        syncWindowSystemBarTheme(this.getUIContext(), this.focus.isDarkTheme());
      }
    }, 60);
  }

  @Monitor('focus.pendingJumpSeq')
  onSessionJumpRequested(): void {
    this.navPathStack.clear(false);
  }

  @Monitor('focus.smartHoldingHandEnabled', 'focus.privacyConsentAccepted')
  onSmartHoldingHandChanged(): void {
    this.syncHoldingHandSubscription();
  }

  @Monitor('focus.pendingSettingsRouteSeq')
  onSettingsRouteRequested(): void {
    if (this.focus.pendingSettingsRouteSeq > 0) {
      this.openSettingsPage(this.focus.settingsTargetSection);
    }
  }

  @Monitor('focus.activeSessionId', 'focus.activeDeviceId', 'focus.activeHostId',
    'focus.activeDataSourceMode', 'focus.activeRelayRegion', 'focus.remoteAccessState',
    'focus.remoteFocusRevision')
  onSideChatContextChanged(): void {
    syncSideChatForFocusChange();
  }

  @Monitor('focus.realtimeChannelRevision')
  onSideChatRealtimeChannelChanged(): void {
    syncSideChatForRealtimeChannelChange();
  }

  private syncHoldingHandSubscription(): void {
    if (!this.disposed && this.focus.privacyConsentAccepted && this.focus.smartHoldingHandEnabled) {
      this.holdingHandObserver.start((side: HoldingHandSide) => {
        if (!this.disposed && this.focus.privacyConsentAccepted && this.focus.smartHoldingHandEnabled) {
          this.focus.currentHoldingHand = side;
        }
      });
    } else {
      this.holdingHandObserver.stop();
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private headerContentHeight(): number {
    return this.bp.isCompactVerticalPhone ? 48 : 52;
  }

  private totalHeaderReserveVp(): number {
    return this.bp.topSafeAreaVp + this.headerContentHeight();
  }

  private sidebarTopInsetVp(): number {
    // HDS 标题栏常驻，抽屉内容要给它让出高度；降级路径的自绘标题栏会被抽屉整个盖住。
    return this.useHdsNavigation ? this.totalHeaderReserveVp() : this.bp.topSafeAreaVp;
  }

  private updateDrawerVisibility(open: boolean): void {
    if (this.disposed || this.bp.shellFormFactor !== 'phone_single') {
      return;
    }
    if (open && !this.focus.drawerOpen) {
      dismissDrawerKeyboard(this.getUIContext());
    }
    this.focus.drawerOpen = open;
  }

  private setDrawerOpen(open: boolean): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springGesture() }, () => {
      this.updateDrawerVisibility(open);
    });
  }

  private openWorkspaceSheet(): void {
    this.focus.drawerOpen = false;
    this.focus.workspaceSheetOpen = true;
  }

  private openSideChatModal(): void {
    this.focus.drawerOpen = false;
    this.getUIContext().animateTo({ curve: MotionCurves.springSheet() }, () => {
      this.focus.openSideChatModal();
    });
  }

  private closeSideChatModal(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.focus.closeSideChatModal();
    });
  }

  private closeSubagentModal(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.focus.closeSubagentModal(true);
    });
  }

  private openSettingsPage(section: SettingsSectionAnchor = ''): void {
    this.focus.drawerOpen = false;
    this.focus.workspaceSheetOpen = false;
    this.focus.debugPanelExpanded = false;
    const directSubpage: SettingsSubpageId | undefined = section.length > 0 ? anchorToSubpage(section) : undefined;
    const targetRoute: string = directSubpage !== undefined
      ? settingsSubpageRoute(directSubpage)
      : 'feat_settings/center';
    this.focus.settingsTargetSection = directSubpage !== undefined ? '' : section;
    const names: string[] = this.navPathStack.getAllPathName();
    if (names.length === 0 || names[names.length - 1] !== targetRoute) {
      this.navPathStack.pushDestinationByName(targetRoute, undefined, true)
        .catch((err: BusinessError) => {
          hilog.error(0x0000, 'KimiPhoneShell', 'pushDestinationByName(%{public}s) failed: %{public}d %{public}s', targetRoute, err.code, err.message);
        });
    }
  }

  private openFeatureRoute(routeName: string): void {
    this.focus.drawerOpen = false;
    this.focus.workspaceSheetOpen = false;
    this.focus.debugPanelExpanded = false;
    this.navPathStack.pushDestinationByName(routeName, undefined, true)
      .catch((err: BusinessError) => {
        hilog.error(0x0000, 'KimiPhoneShell', 'pushDestinationByName(%{public}s) failed: %{public}d %{public}s', routeName, err.code, err.message);
      });
  }

  private resolveChangesLabel(): string {
    const rawBranch: string = this.focus.activeGitBranch.length > 0 ? this.focus.activeGitBranch : 'main';
    const slashIdx: number = rawBranch.lastIndexOf('/');
    const tail: string = slashIdx >= 0 && slashIdx < rawBranch.length - 1
      ? rawBranch.substring(slashIdx + 1)
      : rawBranch;
    const shortBranch: string = tail.length > 10
      ? `${tail.substring(0, 4)}…${tail.substring(tail.length - 5)}`
      : tail;
    if (this.focus.activeGitChangedCount > 0) {
      return `${shortBranch} · ${this.focus.activeGitChangedCount}`;
    }
    return shortBranch;
  }

  private openSessionInfo(): void {
    this.openFeatureRoute('feat_chat/session_info');
  }

  private resolveWorkspaceSheetHeight(): number {
    const target: number = Math.round(this.bp.heightVp * 0.86);
    const maxCap: number = Math.round(this.bp.heightVp * 0.90);
    return Math.min(maxCap, Math.max(420, target));
  }

  private openPrimarySubagentModal(): void {
    if (this.focus.activeSessionPrimarySubagentId.length === 0) {
      return;
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springSheet() }, () => {
      this.focus.openWorkspaceTasks(false);
      this.focus.openSubagentModal(
        this.focus.activeSessionPrimarySubagentId,
        this.focus.activeSessionPrimarySubagentTitle
      );
    });
  }

  private resolveSubagentMenuLabel(): string {
    const total: number = this.focus.activeSessionSubagentCount;
    const running: number = this.focus.activeSessionRunningSubagentCount;
    if (running > 0) {
      return `子代理 (${running}/${total} 运行)`;
    }
    if (total > 0) {
      return `子代理 (${total})`;
    }
    return '子代理 (暂无)';
  }

  private sideChatStatusDotColor(): string | undefined {
    if (this.focus.activeSideChatGenerating) {
      return this.palette().accentBlue;
    }
    if (this.focus.activeSideChatHasContent) {
      return this.palette().statusNeutral;
    }
    return undefined;
  }

  @Builder
  private renderTopMoreMenu(): void {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.message_on_message')).fontSize(16),
        content: '侧边提问',
        symbolEndIcon: this.sideChatStatusDotColor() !== undefined
          ? new SymbolGlyphModifier($r('sys.symbol.circle_fill'))
            .fontSize(8)
            .fontColor([this.sideChatStatusDotColor()!])
          : undefined
      })
        .enabled(this.focus.activeSessionId.length > 0)
        .onClick(() => {
          this.openSideChatModal();
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.person_2')).fontSize(16),
        content: this.resolveSubagentMenuLabel()
      })
        .enabled(this.focus.activeSessionId.length > 0 && this.focus.activeSessionSubagentCount > 0)
        .onClick(() => {
          this.openPrimarySubagentModal();
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.info_circle')).fontSize(16),
        content: '会话详情'
      })
        .enabled(this.focus.activeSessionId.length > 0)
        .onClick(() => {
          this.openSessionInfo();
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_triangle_divide')).fontSize(16),
        content: '分叉会话'
      })
        .enabled(this.focus.activeSessionId.length > 0)
        .onClick(() => {
          void runSessionMenuAction(this.getUIContext(), this.focus, 'fork');
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.doc_text')).fontSize(16),
        content: '导出记录'
      })
        .enabled(this.focus.activeSessionId.length > 0)
        .onClick(() => {
          void runSessionMenuAction(this.getUIContext(), this.focus, 'export');
        })
    }
    .font({
      size: scaleChromeFontSize(KimiTypography.BODY, this.prefs.appFontScale),
      weight: FontWeight.Regular
    })
    .width(196)
  }

  @Builder
  private renderSingleLayerHeader(): void {
    Row({ space: KimiSpacing.XS }) {
      Button() {
        SymbolGlyph($r('sys.symbol.line_3_horizontal'))
          .fontSize(19)
          .fontColor([this.palette().textPrimary])
      }
      .type(ButtonType.Circle)
      .width(36)
      .height(36)
      .backgroundColor(Color.Transparent)
      .accessibilityText('打开设备与会话侧栏')
      .onClick(() => {
        this.setDrawerOpen(!this.focus.drawerOpen);
      })

      Row() {
        Row({ space: 5 }) {
          if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(4)
              .backgroundColor(this.palette().warningAmber)
              .flexShrink(0)
          }
          Text(shellSessionTitle(this.focus))
            .fontSize(scaleChromeFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
            .fontWeight(600)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)

          if (this.focus.activeSessionId.length > 0) {
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(11)
              .fontColor([this.palette().textTertiary])
              .flexShrink(0)
          }
        }
        .constraintSize({ minHeight: 36, maxWidth: '100%' })
        .padding({ left: 2, right: 6 })
        .borderRadius(KimiRadius.XS)
        .alignItems(VerticalAlign.Center)
        .enabled(this.focus.activeSessionId.length > 0)
        .accessibilityText(this.focus.activeSessionId.length > 0 ? '查看会话信息与上下文' : '未选择会话')
        .onClick(() => {
          this.openSessionInfo();
        })
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)
      .justifyContent(FlexAlign.Start)

      Button() {
        Row({ space: 5 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(this.focus.activeGitChangedCount > 0
              ? this.palette().progressFill
              : this.palette().statusNeutral)
          Text(this.resolveChangesLabel())
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .height(30)
      .padding({ left: 10, right: 10 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().surfaceSubtle)
      .accessibilityText('打开工作区任务、文件与改动')
      .onClick(() => {
        this.openWorkspaceSheet();
      })

      Stack({ alignContent: Alignment.TopEnd }) {
        Button() {
          SymbolGlyph($r('sys.symbol.more'))
            .fontSize(18)
            .fontColor([this.palette().textPrimary])
        }
        .type(ButtonType.Circle)
        .width(34)
        .height(34)
        .backgroundColor(Color.Transparent)
        .accessibilityText('会话菜单')
        .bindMenu(this.renderTopMoreMenu())

        if (this.sideChatStatusDotColor() !== undefined) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor(this.sideChatStatusDotColor()!)
            .margin({ top: 4, right: 4 })
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width(34)
      .height(34)
    }
    .width('100%')
    .height(this.headerContentHeight())
    .padding({
      left: Math.max(KimiSpacing.SM, this.bp.cornerInsetVp / 2),
      right: Math.max(KimiSpacing.SM, this.bp.cornerInsetVp / 2)
    })
    .alignItems(VerticalAlign.Center)
  }

  private resolveTitleBarOptions(): HdsNavigationTitleBarOptions {
    const contentStyle: HdsTitleBarContentStyle = MaterialGate.buildHdsTitleBarContentStyle(this.palette());
    const floating: boolean = this.bp.isFloatingWindow;
    const hdsMat = MaterialGate.resolveHdsMaterialParams(
      floating ? MaterialTier.NONE : MaterialGate.parseTier(this.focus.materialTier)
    );
    const titleBg: ResourceColor = floating ? this.palette().canvasBg : Color.Transparent;
    const scrollBg: ResourceColor = floating
      ? this.palette().canvasBg
      : (this.focus.isDarkTheme() ? '#CC121212' : '#CCFFFFFF');
    return {
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: false,
      style: {
        scrollEffectOpts: {
          enableScrollEffect: !floating,
          scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR,
          blurEffectiveStartOffset: LengthMetrics.vp(0),
          blurEffectiveEndOffset: LengthMetrics.vp(32)
        },
        systemMaterialEffect: hdsMat,
        originalStyle: {
          backgroundStyle: {
            backgroundColor: titleBg
          },
          contentStyle: contentStyle
        },
        scrollEffectStyle: {
          backgroundStyle: {
            backgroundColor: scrollBg
          },
          contentStyle: contentStyle
        }
      },
      content: {
        stackBuilder: () => {
          this.renderSingleLayerHeader();
        }
      }
    };
  }

  @Builder
  private renderWorkspaceSheetContent(): void {
    Column() {
      WorkspaceWorkbenchPanel({
        compactMode: this.bp.isCompactVerticalPhone,
        isSheetMode: true,
        onRequestCloseSheet: () => {
          this.focus.workspaceSheetOpen = false;
        },
        onOpenRoute: (routeName: string) => {
          this.openFeatureRoute(routeName);
        }
      })
        .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .padding({ bottom: Math.max(8, this.bp.bottomSafeAreaVp / 2) })
  }

  @Builder
  private renderSidebarContent(): void {
    DevicesSidebarPanel({
      compactMode: this.bp.isCompactVerticalPhone,
      topInsetVp: this.sidebarTopInsetVp(),
      bottomInsetVp: this.bp.bottomSafeAreaVp,
      onSessionSelected: () => {
        this.setDrawerOpen(false);
      },
      onOpenSettings: (section: SettingsSectionAnchor) => {
        this.openSettingsPage(section);
      },
      onOpenRoute: (routeName: string) => {
        this.openFeatureRoute(routeName);
      }
    })
  }

  @Builder
  private renderBtwMarkdown(item: TurnItemState): void {
    SideChatMarkdownHost({ item: item })
  }

  @Builder
  private renderChatContent(): void {
    if (this.useHdsNavigation) {
      Stack({ alignContent: Alignment.Top }) {
        ChatStagePanel({
          compactMode: this.bp.isCompactVerticalPhone,
          topReserveVp: this.totalHeaderReserveVp(),
          bottomReserveVp: Math.max(8, this.bp.bottomSafeAreaVp),
          externalScroller: this.chatListScroller,
          onOpenRoute: (routeName: string) => {
            this.openFeatureRoute(routeName);
          }
        })
          .width('100%')
          .height('100%')

        if (this.bp.isFloatingWindow && this.bp.topSafeAreaVp > 0) {
          Row()
            .width('100%')
            .height(this.bp.topSafeAreaVp)
            .backgroundColor(this.palette().canvasBg)
            .hitTestBehavior(HitTestMode.None)
        }

        ProtocolUpgradeNoticeBanner({
          horizontalMargin: KimiSpacing.SM,
          topMargin: this.totalHeaderReserveVp() + 4
        })
      }
      .width('100%')
      .height('100%')
    } else {
      Stack({ alignContent: Alignment.TopStart }) {
        ChatStagePanel({
          compactMode: this.bp.isCompactVerticalPhone,
          topReserveVp: this.totalHeaderReserveVp(),
          bottomReserveVp: Math.max(8, this.bp.bottomSafeAreaVp),
          externalScroller: this.chatListScroller,
          onOpenRoute: (routeName: string) => {
            this.openFeatureRoute(routeName);
          }
        })
          .width('100%')
          .height('100%')

        Column() {
          this.renderSingleLayerHeader();
          ProtocolUpgradeNoticeBanner({
            horizontalMargin: KimiSpacing.SM,
            topMargin: 4
          })
        }
        .width('100%')
        .padding({ top: this.bp.topSafeAreaVp })
        .backgroundColor(this.palette().canvasBg)
        .backgroundBlurStyle(MaterialGate.resolveFallbackBlurStyle(
          this.bp.isFloatingWindow ? MaterialTier.NONE : MaterialGate.parseTier(this.focus.materialTier)
        ), {
          colorMode: this.focus.isDarkTheme() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT
        })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  private renderHomeStage(): void {
    Stack({ alignContent: Alignment.Center }) {
      if (this.useHdsSideBar) {
        HdsSideBar({
          isShowSideBar: this.focus.drawerOpen,
          $isShowSideBar: (val: boolean) => {
            this.updateDrawerVisibility(val === this.focus.drawerOpen ? !val : val);
          },
          onChange: (val: boolean) => {
            this.updateDrawerVisibility(val);
          },
          sideBarContainerType: SideBarContainerType.Overlay,
          sideBarPosition: SideBarPosition.Start,
          sideBarWidth: Math.min(316, Math.round(this.bp.widthVp * 0.84)),
          minSideBarWidth: 260,
          maxSideBarWidth: 340,
          minContentWidth: 200,
          sideBarColor: this.palette().sidebarBg,
          contentColor: this.palette().canvasBg,
          contentAreaMask: true,
          autoHide: true,
          isSideBarBlur: this.focus.materialTier !== 'NONE',
          swipeEnabled: true,
          scaleContentEnabled: true,
          sideBarPanelBuilder: () => {
            this.renderSidebarContent();
          },
          contentPanelBuilder: () => {
            this.renderChatContent();
          }
        })
      } else {
        Stack({ alignContent: Alignment.TopStart }) {
          this.renderChatContent();

          if (this.focus.drawerOpen) {
            Row() {
              Column() {
                this.renderSidebarContent();
              }
              .width(Math.min(316, Math.round(this.bp.widthVp * 0.84)))
              .height('100%')
              .backgroundColor(this.palette().sidebarBg)

              Blank()
                .layoutWeight(1)
                .height('100%')
                .backgroundColor(this.palette().scrimOverlay)
                .onClick(() => {
                  this.setDrawerOpen(false);
                })
            }
            .width('100%')
            .height('100%')
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette().canvasBg)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
    .bindSheet(this.focus.workspaceSheetOpen, this.renderWorkspaceSheetContent(), {
      height: this.resolveWorkspaceSheetHeight(),
      preferType: SheetType.BOTTOM,
      dragBar: true,
      showClose: false,
      enableOutsideInteractive: false,
      // 半模态内的搜索/日志等输入在键盘弹起时先缩高度而不是被推出屏幕。
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      onDisappear: () => {
        if (!this.disposed && !this.bp.isWideSplitLayout) {
          this.focus.workspaceSheetOpen = false;
        }
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.useHdsNavigation) {
        HdsNavigation(this.navPathStack) {
          this.renderHomeStage();
        }
        .mode(NavigationMode.Stack)
        .titleMode(HdsNavigationTitleMode.MINI)
        .hideBackButton(true)
        // 标题栏常驻：不再跟随抽屉开合切换显隐，否则开合瞬间会闪隐并多触发一次布局。
        .hideTitleBar(false)
        .bindToScrollable([this.chatListScroller])
        .titleBar(this.resolveTitleBarOptions())
        .backgroundColor(this.palette().canvasBg)
        .width('100%')
        .height('100%')
      } else {
        Navigation(this.navPathStack) {
          this.renderHomeStage();
        }
        .mode(NavigationMode.Stack)
        .hideTitleBar(true)
        .backgroundColor(this.palette().canvasBg)
        .width('100%')
        .height('100%')
      }

      if (this.focus.sideChatModalOpen) {
        SideChatBtwModal({
          currentModel: this.chatController.runtime.model,
          currentThinking: this.chatController.runtime.thinking,
          currentPermissionMode: this.chatController.runtime.permissionMode,
          renderItemMarkdown: (item: TurnItemState): void => {
            this.renderBtwMarkdown(item);
          },
          onClose: () => {
            this.closeSideChatModal();
          }
        })
          .transition(
            TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
              .animation({ curve: MotionCurves.springSheet() })
          )
      }

      if (this.focus.subagentModalOpen) {
        SubagentDetailModal({
          onClose: () => {
            this.closeSubagentModal();
          }
        })
          .transition(
            TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
              .animation({ curve: MotionCurves.springSheet() })
          )
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
  }
}
