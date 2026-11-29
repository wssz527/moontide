import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  MaterialGate
} from '@kimi/core_design';
import { getWorkspaceFocusStore, WorkspaceFocusStore } from '@kimi/core_network';
import { HdsNavDestination } from '@kit.UIDesignKit';
import { SettingsCenterPanel } from '../components/SettingsCenterPanel';

@Builder
export function settingsCenterRouteBuilder(): void {
  SettingsCenterRoutePage();
}

@ComponentV2
export struct SettingsCenterRoutePage {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private bp: BreakpointState = getBreakpointState();

  private readonly useHdsNavDestination: boolean = MaterialGate.isHdsNavigationSupported();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private openRoute(routeName: string): void {
    const info: NavigationInfo | undefined = this.queryNavigationInfo();
    if (info !== undefined) {
      info.pathStack.pushPathByName(routeName, undefined, true);
    }
  }

  private closeSelf(): void {
    const info: NavigationInfo | undefined = this.queryNavigationInfo();
    if (info !== undefined) {
      info.pathStack.pop(true);
    }
  }

  private reserveVp(): number {
    return this.bp.bottomSafeAreaVp + 20;
  }

  build() {
    if (this.useHdsNavDestination) {
      HdsNavDestination() {
        SettingsCenterPanel({
          bottomReserveVp: this.reserveVp(),
          onOpenRoute: (routeName: string): void => {
            this.openRoute(routeName);
          },
          onRequestClose: (): void => {
            this.closeSelf();
          }
        })
      }
      .titleBar(MaterialGate.buildHdsSubpageTitleBarOptions('设置', this.palette(), this.focus.materialTier))
      .backgroundColor(this.palette().canvasBg)
      .width('100%')
      .height('100%')
    } else {
      NavDestination() {
        SettingsCenterPanel({
          bottomReserveVp: this.reserveVp(),
          onOpenRoute: (routeName: string): void => {
            this.openRoute(routeName);
          },
          onRequestClose: (): void => {
            this.closeSelf();
          }
        })
      }
      .title('设置')
      .backgroundColor(this.palette().canvasBg)
      .padding({ top: this.bp.topSafeAreaVp })
      .width('100%')
      .height('100%')
    }
  }
}
