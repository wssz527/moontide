import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { UIContext } from '@kit.ArkUI';
import { KimiColorPalette, MotionCurves } from '@kimi/core_design';
import { WorkspaceFocusStore } from '@kimi/core_network';
import { dismissDrawerKeyboard, syncWindowSystemBarTheme } from './ShellControls';

export function resolveSubagentMenuLabel(focus: WorkspaceFocusStore): string {
  const total: number = focus.activeSessionSubagentCount;
  const running: number = focus.activeSessionRunningSubagentCount;
  if (running > 0) {
    return `子代理 (${running}/${total} 运行)`;
  }
  if (total > 0) {
    return `子代理 (${total})`;
  }
  return '子代理 (暂无)';
}

export function resolveSideChatDotColor(focus: WorkspaceFocusStore, palette: KimiColorPalette): string | undefined {
  if (focus.activeSideChatGenerating) {
    return palette.accentBlue;
  }
  if (focus.activeSideChatHasContent) {
    return palette.statusNeutral;
  }
  return undefined;
}

export class ShellRuntime {
  private systemBarResyncTimer: number = -1;
  private disposed: boolean = false;

  isDisposed(): boolean {
    return this.disposed;
  }

  markActive(): void {
    this.disposed = false;
  }

  dispose(): void {
    this.disposed = true;
    this.clearSystemBarResyncTimer();
  }

  clearSystemBarResyncTimer(): void {
    if (this.systemBarResyncTimer >= 0) {
      clearTimeout(this.systemBarResyncTimer);
      this.systemBarResyncTimer = -1;
    }
  }

  resyncSystemBar(ui: UIContext, isDark: boolean, resolveLatestDark?: () => boolean): void {
    if (this.disposed) {
      return;
    }
    syncWindowSystemBarTheme(ui, isDark);
    this.clearSystemBarResyncTimer();
    this.systemBarResyncTimer = setTimeout((): void => {
      this.systemBarResyncTimer = -1;
      if (!this.disposed) {
        const latestDark: boolean = resolveLatestDark !== undefined ? resolveLatestDark() : isDark;
        syncWindowSystemBarTheme(ui, latestDark);
      }
    }, 60);
  }

  bindNavigationResync(navPathStack: NavPathStack, getUi: () => UIContext, isDark: () => boolean): void {
    navPathStack.setInterception({
      didShow: (_from: NavDestinationContext | NavBar, _to: NavDestinationContext | NavBar,
        _operation: NavigationOperation, _isAnimated: boolean): void => {
        this.resyncSystemBar(getUi(), isDark(), isDark);
      }
    });
    this.resyncSystemBar(getUi(), isDark(), isDark);
  }

  openSideChat(ui: UIContext, focus: WorkspaceFocusStore): void {
    focus.drawerOpen = false;
    ui.animateTo({ curve: MotionCurves.springSheet() }, () => {
      focus.openSideChatModal();
    });
  }

  closeSideChat(ui: UIContext, focus: WorkspaceFocusStore): void {
    ui.animateTo({ curve: MotionCurves.springMicro() }, () => {
      focus.closeSideChatModal();
    });
  }

  closeSubagent(ui: UIContext, focus: WorkspaceFocusStore, reopenWorkspaceSheet: boolean): void {
    ui.animateTo({ curve: MotionCurves.springMicro() }, () => {
      focus.closeSubagentModal(reopenWorkspaceSheet);
    });
  }

  openPrimarySubagent(ui: UIContext, focus: WorkspaceFocusStore): void {
    if (focus.activeSessionPrimarySubagentId.length === 0) {
      return;
    }
    ui.animateTo({ curve: MotionCurves.springSheet() }, () => {
      focus.openWorkspaceTasks(false);
      focus.openSubagentModal(
        focus.activeSessionPrimarySubagentId,
        focus.activeSessionPrimarySubagentTitle
      );
    });
  }

  subagentMenuLabel(focus: WorkspaceFocusStore): string {
    return resolveSubagentMenuLabel(focus);
  }

  sideChatDotColor(focus: WorkspaceFocusStore, palette: KimiColorPalette): string | undefined {
    return resolveSideChatDotColor(focus, palette);
  }

  updateDrawer(ui: UIContext, focus: WorkspaceFocusStore, open: boolean, canHostDrawer: () => boolean): void {
    if (this.disposed || !canHostDrawer()) {
      return;
    }
    if (open && !focus.drawerOpen) {
      dismissDrawerKeyboard(ui);
    }
    focus.drawerOpen = open;
  }

  animateDrawer(ui: UIContext, focus: WorkspaceFocusStore, open: boolean, canHostDrawer: () => boolean): void {
    ui.animateTo({ curve: MotionCurves.springGesture() }, () => {
      this.updateDrawer(ui, focus, open, canHostDrawer);
    });
  }

  openFeatureRoute(
    navPathStack: NavPathStack,
    focus: WorkspaceFocusStore,
    routeName: string,
    logTag: string,
    closeWorkspaceSheet: boolean
  ): void {
    focus.drawerOpen = false;
    if (closeWorkspaceSheet) {
      focus.workspaceSheetOpen = false;
    }
    focus.debugPanelExpanded = false;
    navPathStack.pushDestinationByName(routeName, undefined, true)
      .catch((err: BusinessError) => {
        hilog.error(0x0000, logTag, 'pushDestinationByName(%{public}s) failed: %{public}d %{public}s',
          routeName, err.code, err.message);
      });
  }
}
