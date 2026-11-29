import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  MaterialGate
} from '@kimi/core_design';
import { getWorkspaceFocusStore, WorkspaceFocusStore } from '@kimi/core_network';
import { HdsNavDestination } from '@kit.UIDesignKit';
import { SettingsSubpageId, settingsSubpageRoute } from '../models/SettingsUiTypes';
import { AboutSubpage } from '../components/subpages/AboutSubpage';

@Builder
export function settingsAboutRouteBuilder(): void {
  SettingsAboutRoutePage();
}

@ComponentV2
export struct SettingsAboutRoutePage {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private bp: BreakpointState = getBreakpointState();

  private readonly useHdsNavDestination: boolean = MaterialGate.isHdsNavigationSupported();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private openSubpage(target: SettingsSubpageId): void {
    const info: NavigationInfo | undefined = this.queryNavigationInfo();
    if (info !== undefined) {
      info.pathStack.pushPathByName(settingsSubpageRoute(target), undefined, true);
    }
  }

  private reserveVp(): number {
    return this.bp.bottomSafeAreaVp + 20;
  }

  build() {
    if (this.useHdsNavDestination) {
      HdsNavDestination() {
        AboutSubpage({
          bottomReserveVp: this.reserveVp(),
          onOpenDeveloper: (): void => {
            this.openSubpage('developer');
          },
          onOpenSubpage: (target: SettingsSubpageId): void => {
            this.openSubpage(target);
          }
        })
      }
      .titleBar(MaterialGate.buildHdsSubpageTitleBarOptions('关于与反馈', this.palette(), this.focus.materialTier))
      .backgroundColor(this.palette().canvasBg)
      .width('100%')
      .height('100%')
    } else {
      NavDestination() {
        AboutSubpage({
          bottomReserveVp: this.reserveVp(),
          onOpenDeveloper: (): void => {
            this.openSubpage('developer');
          },
          onOpenSubpage: (target: SettingsSubpageId): void => {
            this.openSubpage(target);
          }
        })
      }
      .title('关于与反馈')
      .backgroundColor(this.palette().canvasBg)
      .padding({ top: this.bp.topSafeAreaVp })
      .width('100%')
      .height('100%')
    }
  }
}
