import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  MaterialGate
} from '@kimi/core_design';
import { getWorkspaceFocusStore, WorkspaceFocusStore } from '@kimi/core_network';
import { HdsNavDestination } from '@kit.UIDesignKit';
import {
  SettingsSubpageId,
  settingsSubpageRoute,
  settingsSubpageTitle
} from '../../models/SettingsUiTypes';
import { SettingsCenterPanel } from '../SettingsCenterPanel';
import { SettingsSubpageHost } from './SettingsSubpageHost';

export type SettingsRouteMode = 'center' | 'subpage';

@ComponentV2
export struct SettingsRouteScaffold {
  @Param mode: SettingsRouteMode = 'subpage';
  @Param page: SettingsSubpageId = 'account';

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private bp: BreakpointState = getBreakpointState();

  private readonly useHdsNavDestination: boolean = MaterialGate.isHdsNavigationSupported();

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  @Computed
  get title(): string {
    return this.mode === 'center' ? '设置' : settingsSubpageTitle(this.page);
  }

  @Computed
  get reserveVp(): number {
    return this.bp.bottomSafeAreaVp + 20;
  }

  private openRoute(routeName: string): void {
    const info: NavigationInfo | undefined = this.queryNavigationInfo();
    if (info !== undefined) {
      info.pathStack.pushPathByName(routeName, undefined, true);
    }
  }

  private popSelf(): void {
    const info: NavigationInfo | undefined = this.queryNavigationInfo();
    if (info !== undefined) {
      info.pathStack.pop(true);
    }
  }

  private closeToRoot(): void {
    this.focus.drawerOpen = false;
    const info: NavigationInfo | undefined = this.queryNavigationInfo();
    if (info !== undefined) {
      info.pathStack.clear(true);
    }
  }

  @Builder
  private renderBody(): void {
    if (this.mode === 'center') {
      SettingsCenterPanel({
        bottomReserveVp: this.reserveVp,
        onOpenRoute: (routeName: string): void => {
          this.openRoute(routeName);
        },
        onRequestClose: (): void => {
          this.popSelf();
        }
      })
    } else {
      SettingsSubpageHost({
        page: this.page,
        isModalMode: false,
        bottomReserveVp: this.reserveVp,
        onOpenRoute: (routeName: string): void => {
          this.openRoute(routeName);
        },
        onOpenSubpage: (target: SettingsSubpageId): void => {
          this.openRoute(settingsSubpageRoute(target));
        },
        onRequestClose: (): void => {
          this.closeToRoot();
        },
        onDone: (): void => {
          this.popSelf();
        }
      })
    }
  }

  build() {
    if (this.useHdsNavDestination) {
      HdsNavDestination() {
        this.renderBody()
      }
      .titleBar(MaterialGate.buildHdsSubpageTitleBarOptions(
        this.title,
        this.palette,
        this.focus.materialTier
      ))
      .backgroundColor(this.palette.canvasBg)
      .width('100%')
      .height('100%')
    } else {
      NavDestination() {
        this.renderBody()
      }
      .title(this.title)
      .backgroundColor(this.palette.canvasBg)
      .padding({ top: this.bp.topSafeAreaVp })
      .width('100%')
      .height('100%')
    }
  }
}
