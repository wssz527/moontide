import { WorkspaceWorkbenchPanel } from './WorkspaceWorkbenchPanel';

@ComponentV2
export struct WorkspacePanelStub {
  @Param compactMode: boolean = false;
  @Param isSheetMode: boolean = false;
  @Param onRequestCloseSheet?: () => void = undefined;
  @Param onOpenRoute?: (routeName: string) => void = undefined;

  build() {
    WorkspaceWorkbenchPanel({
      compactMode: this.compactMode,
      isSheetMode: this.isSheetMode,
      onRequestCloseSheet: this.onRequestCloseSheet,
      onOpenRoute: this.onOpenRoute
    })
  }
}
