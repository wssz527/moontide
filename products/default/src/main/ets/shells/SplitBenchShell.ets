import { BusinessError } from '@kit.BasicServicesKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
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
  ConnectionHealthState,
  getWorkspaceFocusStore,
  SettingsSectionAnchor,
  TurnItemState,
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
  SideChatBtwModal,
  SubagentDetailModal,
  syncSideChatForFocusChange,
  syncSideChatForRealtimeChannelChange,
  WorkspaceWorkbenchPanel
} from '@kimi/feat_workspace';
import { ProtocolUpgradeNoticeBanner } from '../components/ProtocolUpgradeNoticeBanner';
import { runSessionMenuAction, SideChatMarkdownHost } from './PhoneSingleShell';
import { dismissDrawerKeyboard, shellSessionTitle, syncWindowSystemBarTheme } from './ShellControls';

@ComponentV2
export struct SplitBenchShell {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private chatController: ChatStreamController = getSharedChatStreamController();

  private readonly navPathStack: NavPathStack = new NavPathStack();
  private readonly useHdsNavigation: boolean = MaterialGate.isHdsNavigationSupported();
  private readonly useHdsSideBar: boolean = MaterialGate.isHdsSideBarSupported();
  private restoreDrawerAfterSettingsClose: boolean = false;
  private systemBarResyncTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.focus.currentHoldingHand = 'right';
    this.onSidebarLayoutChanged();
    this.onWorkspaceSheetRequested();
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
    this.restoreDrawerAfterSettingsClose = false;
    this.navPathStack.clear(false);
  }

  @Monitor('bp.shellFormFactor')
  onSidebarLayoutChanged(): void {
    if (!this.disposed && this.bp.isTripleColumn) {
      this.focus.drawerOpen = false;
    }
  }

  @Monitor('focus.workspaceSheetOpen')
  onWorkspaceSheetRequested(): void {
    if (!this.disposed && this.bp.isWideSplitLayout && this.focus.workspaceSheetOpen) {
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

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private updateDrawerVisibility(open: boolean): void {
    if (this.disposed || !this.bp.isWideSplitLayout || this.bp.isTripleColumn) {
      return;
    }
    if (open && !this.focus.drawerOpen) {
      dismissDrawerKeyboard(this.getUIContext());
    }
    this.focus.drawerOpen = open;
  }

  private toggleDrawer(open: boolean): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springGesture() }, () => {
      this.updateDrawerVisibility(open);
    });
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
      this.focus.closeSubagentModal(false);
    });
  }

  private openFeatureRoute(routeName: string): void {
    this.focus.drawerOpen = false;
    this.focus.debugPanelExpanded = false;
    // 设置模态窗保持在路由下层存活：从「关于/设备详情」返回时用户仍停留在原来的设置分组，
    // 不会因为一次二级跳转被迫退出设置。
    this.navPathStack.pushDestinationByName(routeName, undefined, true)
      .catch((err: BusinessError) => {
        hilog.error(0x0000, 'KimiSplitShell', 'pushDestinationByName(%{public}s) failed: %{public}d %{public}s', routeName, err.code, err.message);
      });
  }

  private openSessionInfo(): void {
    this.openFeatureRoute('feat_chat/session_info');
  }

  private workspaceToggleLabel(): string {
    return this.focus.workspacePanelVisible ? '隐藏工作区' : '打开工作区';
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

  @Builder
  private renderTopMoreMenu(): void {
    Menu() {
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
    .width(168)
  }

  @Builder
  private renderTopCommandBar(): void {
    Row({ space: KimiSpacing.SM }) {
      if (!this.bp.isTripleColumn) {
        Button() {
          SymbolGlyph($r('sys.symbol.line_3_horizontal'))
            .fontSize(18)
            .fontColor([this.palette().textPrimary])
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
          SymbolGlyph(this.focus.workspacePanelVisible
            ? $r('sys.symbol.rectangle_on_rectangle')
            : $r('sys.symbol.folder'))
            .fontSize(15)
            .fontColor([this.focus.workspacePanelVisible
              ? this.palette().accentBlue
              : this.palette().textPrimary])
          Text(this.workspaceToggleLabel())
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.focus.workspacePanelVisible
              ? this.palette().accentBlue
              : this.palette().textPrimary)
        }
      }
      .height(32)
      .padding({ left: 12, right: 12 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.focus.workspacePanelVisible
        ? this.palette().accentBlueSoft
        : this.palette().surfaceSubtle)
      .accessibilityText(this.focus.workspacePanelVisible ? '收起右侧工作区' : '展开右侧工作区')
      .onClick(() => {
        this.toggleWorkspacePanel();
      })

      Button() {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.message_on_message'))
            .fontSize(15)
            .fontColor([this.palette().textPrimary])
          Text('侧边提问')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textPrimary)
          if (this.focus.activeSideChatGenerating || this.focus.activeSideChatHasContent) {
            Row()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.focus.activeSideChatGenerating
                ? this.palette().accentBlue
                : this.palette().statusNeutral)
              .flexShrink(0)
          }
        }
      }
      .height(32)
      .padding({ left: 12, right: 12 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().surfaceSubtle)
      .enabled(this.focus.activeSessionId.length > 0)
      .opacity(this.focus.activeSessionId.length > 0 ? 1 : 0.45)
      .onClick(() => {
        this.openSideChatModal();
      })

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
    }
    .width('100%')
    .padding({
      left: KimiSpacing.MD,
      right: KimiSpacing.MD,
      top: Math.max(8, this.bp.topSafeAreaVp + 4),
      bottom: 8
    })
    .backgroundColor(this.palette().canvasBg)
    .border({ width: { bottom: 0.5 }, color: this.palette().borderHairline })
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
  private renderBtwMarkdown(item: TurnItemState): void {
    SideChatMarkdownHost({ item: item })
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
          .backgroundColor(this.palette().sidebarBg)
          .border({ width: { right: 0.5 }, color: this.palette().borderHairline })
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
        .backgroundColor(this.palette().canvasBg)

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
          .width(this.bp.isTripleColumn
            ? Math.min(430, Math.round(this.bp.widthVp * 0.34))
            : Math.min(400, Math.round(this.bp.widthVp * 0.42)))
          .height('100%')
          .backgroundColor(this.palette().canvasBg)
          .border({ width: { left: 0.5 }, color: this.palette().borderHairline })
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
  }

  @Builder
  private renderMainStageWithModals(): void {
    Stack({ alignContent: Alignment.Center }) {
      this.renderWorkbenchColumns();

      if (this.focus.settingsModalOpen) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(this.palette().scrimOverlay)
            .onClick(() => {
              this.closeSettingsModal();
            })

          Column() {
            Row() {
              Text('设置')
                .fontSize(scaleChromeFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
                .fontWeight(600)
                .fontColor(this.palette().textPrimary)
                .layoutWeight(1)
              Button('完成')
                .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().primaryOnBrand)
                .backgroundColor(this.palette().primaryBrand)
                .borderRadius(KimiRadius.PILL)
                .height(30)
                .padding({ left: 14, right: 14 })
                .onClick(() => {
                  this.closeSettingsModal();
                })
            }
            .width('100%')
            .padding({ left: KimiSpacing.LG, right: KimiSpacing.LG, top: KimiSpacing.MD, bottom: KimiSpacing.SM })
            .border({ width: { bottom: 0.5 }, color: this.palette().borderHairline })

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
          .width(Math.min(580, Math.round(this.bp.widthVp * 0.72)))
          .height(Math.min(580, Math.round(this.bp.heightVp * 0.84)))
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
        sideBarColor: this.palette().sidebarBg,
        contentColor: this.palette().canvasBg,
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
            .backgroundColor(this.palette().sidebarBg)

            Blank()
              .layoutWeight(1)
              .height('100%')
              .backgroundColor(this.palette().scrimOverlay)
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
        this.palette(),
        this.bp.isFloatingWindow ? 'NONE' : this.focus.materialTier
      ))
      .backgroundColor(this.palette().canvasBg)
      .width('100%')
      .height('100%')
    } else {
      Navigation(this.navPathStack) {
        this.renderWorkbenchHome();
      }
      .mode(NavigationMode.Stack)
      .hideTitleBar(true)
      .backgroundColor(this.palette().canvasBg)
      .width('100%')
      .height('100%')
    }
  }
}
