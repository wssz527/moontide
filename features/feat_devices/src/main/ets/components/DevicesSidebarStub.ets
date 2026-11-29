import { DevicesSidebarPanel } from './DevicesSidebarPanel';
import { SettingsSectionAnchor } from '@kimi/core_network';

@ComponentV2
export struct DevicesSidebarStub {
  @Param compactMode: boolean = false;
  @Param topInsetVp: number = 0;
  @Param bottomInsetVp: number = 0;
  @Param onSessionSelected?: () => void = undefined;
  @Param onOpenSettings?: (section: SettingsSectionAnchor) => void = undefined;
  @Param onOpenRoute?: (routeName: string) => void = undefined;

  build() {
    DevicesSidebarPanel({
      compactMode: this.compactMode,
      topInsetVp: this.topInsetVp,
      bottomInsetVp: this.bottomInsetVp,
      onSessionSelected: this.onSessionSelected,
      onOpenSettings: this.onOpenSettings,
      onOpenRoute: this.onOpenRoute
    })
  }
}
