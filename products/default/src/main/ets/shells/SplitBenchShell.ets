import { UIContext } from '@kit.ArkUI';
import { HdsNavigation, HdsSideBar } from '@kit.UIDesignKit';
import {
  BreakpointState,
  FloatingSurfaceModifier,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
  MotionCurves,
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
import { SettingsCenterPanel } from '@kimi/feat_settings';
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
export struct SplitBenchShell {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private chatController: ChatStreamController = getSharedChatStreamController();

  private readonly navPathStack: NavPathStack = new NavPathStack();
  private readonly runtime: ShellRuntime = new ShellRuntime();
  private readonly useHdsNavigation: boolean = MaterialGate.isHdsNavigationSupported();
  private readonly useHdsSideBar: boolean = MaterialGate.isHdsSideBarSupported();
  private restoreDrawerAfterSettingsClose: boolean = false;

  aboutToAppear(): void {
    this.runtime.markActive();
    this.focus.currentHoldingHand = 'right';
    this.onWideLayoutStateChanged();
    this.runtime.bindNavigationResync(
      this.navPathStack,
      (): UIContext => this.getUIContext(),
      (): boolean => this.focus.isDarkTheme()
    );
  }

  aboutToDisappear(): void {
    this.runtime.dispose();
  }

  @Monitor('focus.pendingJumpSeq')
  onSessionJumpRequested(): void {
    this.restoreDrawerAfterSettingsClose = false;
    this.navPathStack.clear(false);
  }

  @Monitor('bp.shellFormFactor', 'focus.workspaceSheetOpen')
  onWideLayoutStateChanged(): void {
    if (this.runtime.isDisposed()) {
      return;
    }
    if (this.bp.isTripleColumn) {
      this.focus.drawerOpen = false;
    }
    if (this.bp.isWideSplitLayout && this.focus.workspaceSheetOpen) {
      this.focus.workspacePanelVisible = true;
      this.focus.workspaceSheetOpen = false;
    }
  }

  @Monitor('focus.pendingSettingsRouteSeq')
  onSettingsModalRequested(): void {
    if (this.focus.pendingSettingsRouteSeq > 0) {
      this.openSettingsModal(this.focus.settingsTargetSection);
    }
  }

  @Monitor('focus.settingsModalOpen')
  onSettingsModalOpenChanged(): void {
    if (!this.focus.settingsModalOpen) {
      this.restoreDrawerAfterSettingsClose = false;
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
  get activeSideChatDotColor(): string | undefined {
    return this.runtime.sideChatDotColor(this.focus, this.palette);
  }

  @Computed
  get workspacePanelWidth(): number {
    return this.bp.isTripleColumn
      ? Math.min(430, Math.round(this.bp.widthVp * 0.34))
      : Math.min(400, Math.round(this.bp.widthVp * 0.42));
  }

  @Computed
  get settingsModalWidth(): number {
    return Math.min(580, Math.round(this.bp.widthVp * 0.72));
  }

  @Computed
  get settingsModalHeight(): number {
    return Math.min(580, Math.round(this.bp.heightVp * 0.84));
  }

  private canHostDrawer(): boolean {
    return this.bp.isWideSplitLayout && !this.bp.isTripleColumn;
  }

  private updateDrawerVisibility(open: boolean): void {
    this.runtime.updateDrawer(this.getUIContext(), this.focus, open, (): boolean => this.canHostDrawer());
  }

  private toggleDrawer(open: boolean): void {
    this.runtime.animateDrawer(this.getUIContext(), this.focus, open, (): boolean => this.canHostDrawer());
  }

  private toggleWorkspacePanel(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.focus.workspacePanelVisible = !this.focus.workspacePanelVisible;
    });
  }

  private openSettingsModal(section: SettingsSectionAnchor = ''): void {
    this.restoreDrawerAfterSettingsClose = !this.bp.isTripleColumn && this.focus.drawerOpen;
    this.focus.settingsTargetSection = section;
    this.focus.drawerOpen = false;
    this.focus.debugPanelExpanded = false;
    this.getUIContext().animateTo({ curve: MotionCurves.springSheet() }, () => {
      this.focus.settingsModalOpen = true;
    });
  }

  private closeSettingsModal(restoreDrawer: boolean = false): void {
    const shouldRestore: boolean = restoreDrawer && this.restoreDrawerAfterSettingsClose && !this.bp.isTripleColumn;
    this.restoreDrawerAfterSettingsClose = false;
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.focus.settingsModalOpen = false;
      if (shouldRestore) {
        this.updateDrawerVisibility(true);
      }
    });
  }

  private openFeatureRoute(routeName: string): void {
    // 设置模态窗保持在路由下层存活：从「关于/设备详情」返回时用户仍停留在原来的设置分组，
    // 不会因为一次二级跳转被迫退出设置。
    this.runtime.openFeatureRoute(this.navPathStack, this.focus, routeName, 'KimiSplitShell', false);
  }

  private openSessionInfo(): void {
    this.openFeatureRoute('feat_chat/session_info');
  }

  private workspaceToggleLabel(): string {
    return this.focus.workspacePanelVisible ? '隐藏工作区' : '打开工作区';
  }

  @Builder
  private renderTopMoreMenu(): void {
    buildShellTopMoreMenu({
      ui: this.getUIContext(),
      focus: this.focus,
      prefs: this.prefs,
      runtime: this.runtime,
      menuWidth: 168,
      showSideChatItem: false,
      onOpenSessionInfo: () => {
        this.openSessionInfo();
      }
    });
  }

  @Builder
  private renderTopCommandBar(): void {
    Row({ space: KimiSpacing.SM }) {
      if (!this.bp.isTripleColumn) {
        Button() {
          SymbolGlyph($r('sys.symbol.line_3_horizontal'))
            .fontSize(18)
            .fontColor([this.palette.textPrimary])
        }
        .type(ButtonType.Circle)
        .width(34)
        .height(34)
        .backgroundColor(Color.Transparent)
        .accessibilityText('打开设备与会话侧栏')
        .onClick(() => {
          this.toggleDrawer(!this.focus.drawerOpen);
        })
      }

      buildShellSessionTitleRow({
        focus: this.focus,
        prefs: this.prefs,
        onOpenInfo: () => {
          this.openSessionInfo();
        }
      })

      Button() {
        Row({ space: 5 }) {
          SymbolGlyph(this.focus.workspacePanelVisible
            ? $r('sys.symbol.rectangle_on_rectangle')
            : $r('sys.symbol.folder'))
            .fontSize(15)
            .fontColor([this.focus.workspacePanelVisible
              ? this.palette.accentBlue
              : this.palette.textPrimary])
          Text(this.workspaceToggleLabel())
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.focus.workspacePanelVisible
              ? this.palette.accentBlue
              : this.palette.textPrimary)
        }
      }
      .height(32)
      .padding({ left: 12, right: 12 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.focus.workspacePanelVisible
        ? this.palette.accentBlueSoft
        : this.palette.surfaceSubtle)
      .accessibilityText(this.focus.workspacePanelVisible ? '收起右侧工作区' : '展开右侧工作区')
      .onClick(() => {
        this.toggleWorkspacePanel();
      })

      Button() {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.message_on_message'))
            .fontSize(15)
            .fontColor([this.palette.textPrimary])
          Text('侧边提问')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette.textPrimary)
          if (this.activeSideChatDotColor !== undefined) {
            Row()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.activeSideChatDotColor)
              .flexShrink(0)
          }
        }
      }
      .height(32)
      .padding({ left: 12, right: 12 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette.surfaceSubtle)
      .enabled(this.focus.activeSessionId.length > 0)
      .opacity(this.focus.activeSessionId.length > 0 ? 1 : 0.45)
      .onClick(() => {
        this.focus.debugPanelExpanded = false;
        this.runtime.openSideChat(this.getUIContext(), this.focus);
      })

      if (this.focus.debugOverlayVisible && this.focus.isDemoMode) {
        DebugScenarioOverlay({
          mode: 'inline_trigger'
        })
      }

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
    }
    .width('100%')
    .padding({
      left: KimiSpacing.MD,
      right: KimiSpacing.MD,
      top: Math.max(8, this.bp.topSafeAreaVp + 4),
      bottom: 8
    })
    .backgroundColor(this.palette.canvasBg)
    .border({ width: { bottom: 0.5 }, color: this.palette.borderHairline })
  }

  @Builder
  private renderSidebarPanel(): void {
    DevicesSidebarPanel({
      compactMode: !this.bp.isTripleColumn,
      topInsetVp: this.bp.isTripleColumn ? 0 : this.bp.topSafeAreaVp,
      bottomInsetVp: this.bp.bottomSafeAreaVp,
      onSessionSelected: () => {
        if (!this.bp.isTripleColumn) {
          this.toggleDrawer(false);
        }
      },
      onOpenSettings: (section: SettingsSectionAnchor) => {
        this.openSettingsModal(section);
      },
      onOpenRoute: (routeName: string) => {
        this.openFeatureRoute(routeName);
      }
    })
  }

  @Builder
  private renderWorkbenchColumns(): void {
    Column() {
      this.renderTopCommandBar();
      ProtocolUpgradeNoticeBanner({
        horizontalMargin: KimiSpacing.MD,
        topMargin: 6
      })

      Row() {
        if (this.bp.isTripleColumn) {
          Column() {
            this.renderSidebarPanel();
          }
          .width(284)
          .height('100%')
          .backgroundColor(this.palette.sidebarBg)
          .border({ width: { right: 0.5 }, color: this.palette.borderHairline })
        }

        Column() {
          ChatStagePanel({
            compactMode: this.bp.heightVp < 700,
            topReserveVp: 4,
            bottomReserveVp: Math.max(6, this.bp.bottomSafeAreaVp),
            onOpenRoute: (routeName: string) => {
              this.openFeatureRoute(routeName);
            }
          })
            .layoutWeight(1)
        }
        .layoutWeight(1)
        .height('100%')
        .backgroundColor(this.palette.canvasBg)

        if (this.focus.workspacePanelVisible) {
          Column() {
            WorkspaceWorkbenchPanel({
              compactMode: this.bp.heightVp < 700,
              isSheetMode: false,
              onOpenRoute: (routeName: string) => {
                this.openFeatureRoute(routeName);
              }
            })
              .layoutWeight(1)
          }
          .width(this.workspacePanelWidth)
          .height('100%')
          .backgroundColor(this.palette.canvasBg)
          .border({ width: { left: 0.5 }, color: this.palette.borderHairline })
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvasBg)
  }

  @Builder
  private renderMainStageWithModals(): void {
    Stack({ alignContent: Alignment.Center }) {
      this.renderWorkbenchColumns();

      if (this.focus.debugOverlayVisible && this.focus.isDemoMode && this.focus.debugPanelExpanded) {
        DebugScenarioOverlay({
          mode: 'panel_only',
          panelTopMarginVp: Math.max(8, this.bp.topSafeAreaVp + 4) +
            (this.focus.workspacePanelVisible ? 104 : 46)
        })
      }

      if (this.focus.settingsModalOpen) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(this.palette.scrimOverlay)
            .onClick(() => {
              this.closeSettingsModal();
            })

          Column() {
            Row() {
              Text('设置')
                .fontSize(scaleChromeFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
                .fontWeight(600)
                .fontColor(this.palette.textPrimary)
                .layoutWeight(1)
              Button('完成')
                .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.primaryOnBrand)
                .backgroundColor(this.palette.primaryBrand)
                .borderRadius(KimiRadius.PILL)
                .height(30)
                .padding({ left: 14, right: 14 })
                .onClick(() => {
                  this.closeSettingsModal();
                })
            }
            .width('100%')
            .padding({ left: KimiSpacing.LG, right: KimiSpacing.LG, top: KimiSpacing.MD, bottom: KimiSpacing.SM })
            .border({ width: { bottom: 0.5 }, color: this.palette.borderHairline })

            SettingsCenterPanel({
              bottomReserveVp: KimiSpacing.LG,
              isModalMode: true,
              onOpenRoute: (routeName: string) => {
                this.openFeatureRoute(routeName);
              },
              onRequestClose: () => {
                this.closeSettingsModal(false);
              },
              onRequestBack: () => {
                this.closeSettingsModal(true);
              }
            })
              .layoutWeight(1)
          }
          .width(this.settingsModalWidth)
          .height(this.settingsModalHeight)
          .clip(true)
          .attributeModifier(new FloatingSurfaceModifier(
            MaterialGate.parseTier(this.focus.materialTier),
            this.focus.isDarkTheme(),
            KimiRadius.MODAL,
            true
          ))
        }
        .width('100%')
        .height('100%')
        .transition(
          TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.95, y: 0.95 }))
            .animation({ curve: MotionCurves.springSheet() })
        )
      }

      renderShellOverlays({
        focus: this.focus,
        chatController: this.chatController,
        onCloseSideChat: () => {
          this.runtime.closeSideChat(this.getUIContext(), this.focus);
        },
        onCloseSubagent: () => {
          this.runtime.closeSubagent(this.getUIContext(), this.focus, false);
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvasBg)
  }

  @Builder
  private renderWorkbenchHome(): void {
    if (!this.bp.isTripleColumn && this.useHdsSideBar) {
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
        sideBarWidth: 300,
        minSideBarWidth: 260,
        maxSideBarWidth: 340,
        minContentWidth: 480,
        sideBarColor: this.palette.sidebarBg,
        contentColor: this.palette.canvasBg,
        contentAreaMask: true,
        autoHide: true,
        isSideBarBlur: this.focus.materialTier !== 'NONE',
        swipeEnabled: true,
        scaleContentEnabled: false,
        sideBarPanelBuilder: () => {
          this.renderSidebarPanel();
        },
        contentPanelBuilder: () => {
          this.renderMainStageWithModals();
        }
      })
    } else if (!this.bp.isTripleColumn) {
      Stack({ alignContent: Alignment.TopStart }) {
        this.renderMainStageWithModals();
        if (this.focus.drawerOpen) {
          Row() {
            Column() {
              this.renderSidebarPanel();
            }
            .width(300)
            .height('100%')
            .backgroundColor(this.palette.sidebarBg)

            Blank()
              .layoutWeight(1)
              .height('100%')
              .backgroundColor(this.palette.scrimOverlay)
              .onClick(() => {
                this.toggleDrawer(false);
              })
          }
          .width('100%')
          .height('100%')
        }
      }
      .width('100%')
      .height('100%')
    } else {
      this.renderMainStageWithModals();
    }
  }

  build() {
    if (this.useHdsNavigation) {
      HdsNavigation(this.navPathStack) {
        this.renderWorkbenchHome();
      }
      .mode(NavigationMode.Stack)
      .hideTitleBar(true)
      .titleBar(MaterialGate.buildHdsHiddenTitleBarOptions(
        this.palette,
        this.bp.isFloatingWindow ? 'NONE' : this.focus.materialTier
      ))
      .backgroundColor(this.palette.canvasBg)
      .width('100%')
      .height('100%')
    } else {
      Navigation(this.navPathStack) {
        this.renderWorkbenchHome();
      }
      .mode(NavigationMode.Stack)
      .hideTitleBar(true)
      .backgroundColor(this.palette.canvasBg)
      .width('100%')
      .height('100%')
    }
  }
}
