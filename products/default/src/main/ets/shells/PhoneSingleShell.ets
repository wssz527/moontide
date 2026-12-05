import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { LengthMetrics, UIContext } from '@kit.ArkUI';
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
  scaleChromeFontSize
} from '@kimi/core_design';
import {
  getWorkspaceFocusStore,
  SettingsSectionAnchor,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  ChatStagePanel,
  ChatStreamController,
  getSharedChatStreamController
} from '@kimi/feat_chat';
import { DevicesSidebarPanel } from '@kimi/feat_devices';
import { anchorToSubpage, SettingsSubpageId, settingsSubpageRoute } from '@kimi/feat_settings';
import {
  syncSideChatForFocusChange,
  syncSideChatForRealtimeChannelChange,
  WorkspaceWorkbenchPanel
} from '@kimi/feat_workspace';
import { DebugScenarioOverlay } from '../components/DebugScenarioOverlay';
import { ProtocolUpgradeNoticeBanner } from '../components/ProtocolUpgradeNoticeBanner';
import { buildShellSessionTitleRow, buildShellTopMoreMenu } from './ShellChrome';
import { renderShellOverlays } from './ShellOverlays';
import { ShellRuntime } from './ShellRuntime';

@ComponentV2
export struct PhoneSingleShell {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private chatController: ChatStreamController = getSharedChatStreamController();

  private readonly navPathStack: NavPathStack = new NavPathStack();
  private readonly chatListScroller: ListScroller = new ListScroller();
  private readonly holdingHandObserver: HoldingHandObserver = new HoldingHandObserver();
  private readonly runtime: ShellRuntime = new ShellRuntime();

  private readonly useHdsNavigation: boolean = MaterialGate.isHdsNavigationSupported();
  private readonly useHdsSideBar: boolean = MaterialGate.isHdsSideBarSupported();

  aboutToAppear(): void {
    this.runtime.markActive();
    this.syncHoldingHandSubscription();
    this.runtime.bindNavigationResync(
      this.navPathStack,
      (): UIContext => this.getUIContext(),
      (): boolean => this.focus.isDarkTheme()
    );
  }

  aboutToDisappear(): void {
    this.runtime.dispose();
    this.holdingHandObserver.stop();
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

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  @Computed
  get headerContentHeight(): number {
    return this.bp.isCompactVerticalPhone ? 48 : 52;
  }

  @Computed
  get totalHeaderReserveVp(): number {
    return this.bp.topSafeAreaVp + this.headerContentHeight;
  }

  @Computed
  get sidebarTopInsetVp(): number {
    // HDS 标题栏常驻，抽屉内容要给它让出高度；降级路径的自绘标题栏会被抽屉整个盖住。
    return this.useHdsNavigation ? this.totalHeaderReserveVp : this.bp.topSafeAreaVp;
  }

  @Computed
  get activeSideChatDotColor(): string | undefined {
    return this.runtime.sideChatDotColor(this.focus, this.palette);
  }

  @Computed
  get changesLabel(): string {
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

  @Computed
  get workspaceSheetHeight(): number {
    const target: number = Math.round(this.bp.heightVp * 0.86);
    const maxCap: number = Math.round(this.bp.heightVp * 0.90);
    return Math.min(maxCap, Math.max(420, target));
  }

  private syncHoldingHandSubscription(): void {
    if (!this.runtime.isDisposed() && this.focus.privacyConsentAccepted && this.focus.smartHoldingHandEnabled) {
      this.holdingHandObserver.start((side: HoldingHandSide) => {
        if (!this.runtime.isDisposed() && this.focus.privacyConsentAccepted && this.focus.smartHoldingHandEnabled) {
          this.focus.currentHoldingHand = side;
        }
      });
    } else {
      this.holdingHandObserver.stop();
    }
  }

  private canHostDrawer(): boolean {
    return this.bp.shellFormFactor === 'phone_single';
  }

  private updateDrawerVisibility(open: boolean): void {
    this.runtime.updateDrawer(this.getUIContext(), this.focus, open, (): boolean => this.canHostDrawer());
  }

  private setDrawerOpen(open: boolean): void {
    this.runtime.animateDrawer(this.getUIContext(), this.focus, open, (): boolean => this.canHostDrawer());
  }

  private openWorkspaceSheet(): void {
    this.focus.drawerOpen = false;
    this.focus.debugPanelExpanded = false;
    this.focus.workspaceSheetOpen = true;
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
          hilog.error(0x0000, 'KimiPhoneShell', 'pushDestinationByName(%{public}s) failed: %{public}d %{public}s',
            targetRoute, err.code, err.message);
        });
    }
  }

  private openFeatureRoute(routeName: string): void {
    this.runtime.openFeatureRoute(this.navPathStack, this.focus, routeName, 'KimiPhoneShell', true);
  }

  private resolveChangesLabel(): string {
    return this.changesLabel;
  }

  private openSessionInfo(): void {
    this.openFeatureRoute('feat_chat/session_info');
  }

  @Builder
  private renderTopMoreMenu(): void {
    buildShellTopMoreMenu({
      ui: this.getUIContext(),
      focus: this.focus,
      prefs: this.prefs,
      runtime: this.runtime,
      menuWidth: 196,
      showSideChatItem: true,
      onOpenSessionInfo: () => {
        this.openSessionInfo();
      }
    });
  }

  @Builder
  private renderSingleLayerHeader(): void {
    Row({ space: KimiSpacing.XS }) {
      Button() {
        SymbolGlyph($r('sys.symbol.line_3_horizontal'))
          .fontSize(19)
          .fontColor([this.palette.textPrimary])
      }
      .type(ButtonType.Circle)
      .width(36)
      .height(36)
      .backgroundColor(Color.Transparent)
      .accessibilityText('打开设备与会话侧栏')
      .onClick(() => {
        this.setDrawerOpen(!this.focus.drawerOpen);
      })

      buildShellSessionTitleRow({
        focus: this.focus,
        prefs: this.prefs,
        onOpenInfo: () => {
          this.openSessionInfo();
        }
      })

      Button() {
        Row({ space: 5 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(this.focus.activeGitChangedCount > 0
              ? this.palette.progressFill
              : this.palette.statusNeutral)
          Text(this.resolveChangesLabel())
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .height(30)
      .padding({ left: 10, right: 10 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette.surfaceSubtle)
      .accessibilityText('打开工作区任务、文件与改动')
      .onClick(() => {
        this.openWorkspaceSheet();
      })

      Stack({ alignContent: Alignment.TopEnd }) {
        Button() {
          SymbolGlyph($r('sys.symbol.more'))
            .fontSize(18)
            .fontColor([this.palette.textPrimary])
        }
        .type(ButtonType.Circle)
        .width(34)
        .height(34)
        .backgroundColor(Color.Transparent)
        .accessibilityText('会话菜单')
        .bindMenu(this.renderTopMoreMenu())

        if (this.activeSideChatDotColor !== undefined) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor(this.activeSideChatDotColor)
            .margin({ top: 4, right: 4 })
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width(34)
      .height(34)
    }
    .width('100%')
    .height(this.headerContentHeight)
    .padding({
      left: Math.max(KimiSpacing.SM, this.bp.cornerInsetVp / 2),
      right: Math.max(KimiSpacing.SM, this.bp.cornerInsetVp / 2)
    })
    .alignItems(VerticalAlign.Center)
  }

  private resolveTitleBarOptions(): HdsNavigationTitleBarOptions {
    const contentStyle: HdsTitleBarContentStyle = MaterialGate.buildHdsTitleBarContentStyle(this.palette);
    const floating: boolean = this.bp.isFloatingWindow;
    const hdsMat = MaterialGate.resolveHdsMaterialParams(
      floating ? MaterialTier.NONE : MaterialGate.parseTier(this.focus.materialTier)
    );
    const titleBg: ResourceColor = floating ? this.palette.canvasBg : Color.Transparent;
    const scrollBg: ResourceColor = floating
      ? this.palette.canvasBg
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
      topInsetVp: this.sidebarTopInsetVp,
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

  private shouldShowPhoneDebugOverlay(): boolean {
    return this.focus.debugOverlayVisible &&
      this.focus.isDemoMode &&
      !this.focus.sideChatModalOpen &&
      !this.focus.subagentModalOpen &&
      !this.focus.drawerOpen &&
      !this.focus.workspaceSheetOpen;
  }

  @Builder
  private renderPhoneDebugOverlayRow(): void {
    if (this.shouldShowPhoneDebugOverlay()) {
      Row() {
        Blank()
          .hitTestBehavior(HitTestMode.None)
        DebugScenarioOverlay({
          isOuterMini: false,
          showCollapsedPill: true
        })
      }
      .width('100%')
      .padding({
        top: 4,
        right: Math.max(12, this.bp.cornerInsetVp / 2)
      })
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  private renderChatContent(): void {
    if (this.useHdsNavigation) {
      Stack({ alignContent: Alignment.Top }) {
        ChatStagePanel({
          compactMode: this.bp.isCompactVerticalPhone,
          topReserveVp: this.totalHeaderReserveVp,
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
            .backgroundColor(this.palette.canvasBg)
            .hitTestBehavior(HitTestMode.None)
        }

        Column() {
          ProtocolUpgradeNoticeBanner({
            horizontalMargin: KimiSpacing.SM,
            topMargin: 0
          })
          this.renderPhoneDebugOverlayRow()
        }
        .width('100%')
        .padding({ top: this.totalHeaderReserveVp + 4 })
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .height('100%')
    } else {
      Stack({ alignContent: Alignment.TopStart }) {
        ChatStagePanel({
          compactMode: this.bp.isCompactVerticalPhone,
          topReserveVp: this.totalHeaderReserveVp,
          bottomReserveVp: Math.max(8, this.bp.bottomSafeAreaVp),
          externalScroller: this.chatListScroller,
          onOpenRoute: (routeName: string) => {
            this.openFeatureRoute(routeName);
          }
        })
          .width('100%')
          .height('100%')

        Column() {
          Column() {
            this.renderSingleLayerHeader();
            ProtocolUpgradeNoticeBanner({
              horizontalMargin: KimiSpacing.SM,
              topMargin: 4
            })
          }
          .width('100%')
          .padding({ top: this.bp.topSafeAreaVp })
          .backgroundColor(this.palette.canvasBg)
          .backgroundBlurStyle(MaterialGate.resolveFallbackBlurStyle(
            this.bp.isFloatingWindow ? MaterialTier.NONE : MaterialGate.parseTier(this.focus.materialTier)
          ), {
            colorMode: this.focus.isDarkTheme() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT
          })

          this.renderPhoneDebugOverlayRow()
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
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
          sideBarColor: this.palette.sidebarBg,
          contentColor: this.palette.canvasBg,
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
              .backgroundColor(this.palette.sidebarBg)

              Blank()
                .layoutWeight(1)
                .height('100%')
                .backgroundColor(this.palette.scrimOverlay)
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
        .backgroundColor(this.palette.canvasBg)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvasBg)
    .bindSheet(this.focus.workspaceSheetOpen, this.renderWorkspaceSheetContent(), {
      height: this.workspaceSheetHeight,
      preferType: SheetType.BOTTOM,
      dragBar: true,
      showClose: false,
      enableOutsideInteractive: false,
      // 半模态内的搜索/日志等输入在键盘弹起时先缩高度而不是被推出屏幕。
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      onDisappear: () => {
        if (!this.runtime.isDisposed() && !this.bp.isWideSplitLayout) {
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
        .backgroundColor(this.palette.canvasBg)
        .width('100%')
        .height('100%')
      } else {
        Navigation(this.navPathStack) {
          this.renderHomeStage();
        }
        .mode(NavigationMode.Stack)
        .hideTitleBar(true)
        .backgroundColor(this.palette.canvasBg)
        .width('100%')
        .height('100%')
      }

      renderShellOverlays({
        focus: this.focus,
        chatController: this.chatController,
        onCloseSideChat: () => {
          this.runtime.closeSideChat(this.getUIContext(), this.focus);
        },
        onCloseSubagent: () => {
          this.runtime.closeSubagent(this.getUIContext(), this.focus, true);
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvasBg)
  }
}
