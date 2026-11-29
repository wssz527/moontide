import { getWorkspaceFocusStore, WorkspaceFocusStore } from '@kimi/core_network';
import { popActiveSettingsModalSubpage } from '@kimi/feat_settings';
import { AdaptiveRootShell } from '../shells/AdaptiveRootShell';
import { syncWindowSystemBarTheme } from '../shells/ShellControls';

@Entry
@ComponentV2
struct Index {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();

  private systemBarResyncTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncSystemBar(true);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearSystemBarResyncTimer();
  }

  onPageShow(): void {
    this.syncSystemBar(true);
  }

  @Monitor('focus.colorModePreference', 'focus.systemIsDark', 'focus.drawerOpen', 'focus.settingsModalOpen')
  onSystemBarStateChanged(): void {
    this.syncSystemBar(true);
  }

  private clearSystemBarResyncTimer(): void {
    if (this.systemBarResyncTimer >= 0) {
      clearTimeout(this.systemBarResyncTimer);
      this.systemBarResyncTimer = -1;
    }
  }

  private syncSystemBar(withDeferredResync: boolean): void {
    if (this.disposed) {
      return;
    }
    syncWindowSystemBarTheme(this.getUIContext(), this.focus.isDarkTheme());
    if (!withDeferredResync) {
      return;
    }
    this.clearSystemBarResyncTimer();
    this.systemBarResyncTimer = setTimeout((): void => {
      this.systemBarResyncTimer = -1;
      if (!this.disposed) {
        syncWindowSystemBarTheme(this.getUIContext(), this.focus.isDarkTheme());
      }
    }, 60);
  }

  onBackPress(): boolean {
    if (this.focus.smartUiPreviewRequestSeq > 0 && this.focus.smartUiPreviewKind.length > 0) {
      this.focus.closeSmartUiPreview();
      return true;
    }
    if (this.focus.subagentModalOpen) {
      this.focus.closeSubagentModal();
      return true;
    }
    if (this.focus.sideChatModalOpen) {
      this.focus.closeSideChatModal();
      return true;
    }
    if (this.focus.settingsModalOpen) {
      if (!popActiveSettingsModalSubpage()) {
        this.focus.settingsModalOpen = false;
      }
      return true;
    }
    if (this.focus.workspaceSheetOpen) {
      this.focus.workspaceSheetOpen = false;
      return true;
    }
    if (this.focus.drawerOpen) {
      this.focus.drawerOpen = false;
      return true;
    }
    return false;
  }

  build() {
    Stack() {
      AdaptiveRootShell()
    }
    .width('100%')
    .height('100%')
  }
}
