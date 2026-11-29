import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  MaterialGate
} from '@kimi/core_design';
import { getWorkspaceFocusStore, WorkspaceFocusStore } from '@kimi/core_network';
import { HdsNavDestination } from '@kit.UIDesignKit';
import { SettingsSubpageId, settingsSubpageRoute, settingsSubpageTitle } from '../models/SettingsUiTypes';
import { AccountQuotaSubpage } from '../components/subpages/AccountQuotaSubpage';
import { FeedbackSubpage } from '../components/subpages/FeedbackSubpage';
import { LegalDocumentSubpage } from '../components/subpages/LegalDocumentSubpage';
import { DeveloperOptionsSubpage } from '../components/subpages/DeveloperOptionsSubpage';
import { NewSessionDefaultsSubpage } from '../components/subpages/NewSessionDefaultsSubpage';
import { ModelSelectionSubpage } from '../components/subpages/ModelSelectionSubpage';
import { ProvidersSubpage } from '../components/subpages/ProvidersSubpage';
import { DevicesSshSubpage } from '../components/subpages/DevicesSshSubpage';
import { SshHostEditorSubpage } from '../components/subpages/SshHostEditorSubpage';
import { SessionMaintenanceSubpage } from '../components/subpages/SessionMaintenanceSubpage';

@Builder
export function settingsAccountRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'account' });
}

@Builder
export function settingsFeedbackRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'feedback' });
}

@Builder
export function settingsUserAgreementRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'user_agreement' });
}

@Builder
export function settingsPrivacyPolicyRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'privacy_policy' });
}

@Builder
export function settingsDeveloperRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'developer' });
}

@Builder
export function settingsDefaultsRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'defaults' });
}

@Builder
export function settingsDefaultModelRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'default_model' });
}

@Builder
export function settingsSecondaryModelRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'secondary_model' });
}

@Builder
export function settingsProvidersRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'providers' });
}

@Builder
export function settingsDevicesRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'devices' });
}

@Builder
export function settingsSshHostEditorRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'ssh_host_editor' });
}

@Builder
export function settingsArchivedSessionsRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'archived_sessions' });
}

@Builder
export function settingsCleanupSessionsRouteBuilder(): void {
  SettingsSubpageRouteHost({ page: 'cleanup_sessions' });
}

@ComponentV2
struct SettingsSubpageRouteHost {
  @Param page: SettingsSubpageId = 'account';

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

  private reserveVp(): number {
    return this.bp.bottomSafeAreaVp + 20;
  }

  @Builder
  private renderPageContent(): void {
    if (this.page === 'account') {
      AccountQuotaSubpage({ bottomReserveVp: this.reserveVp() })
    } else if (this.page === 'feedback') {
      FeedbackSubpage({ bottomReserveVp: this.reserveVp() })
    } else if (this.page === 'user_agreement') {
      LegalDocumentSubpage({ kind: 'user_agreement', bottomReserveVp: this.reserveVp() })
    } else if (this.page === 'privacy_policy') {
      LegalDocumentSubpage({ kind: 'privacy_policy', bottomReserveVp: this.reserveVp() })
    } else if (this.page === 'developer') {
      DeveloperOptionsSubpage({ bottomReserveVp: this.reserveVp() })
    } else if (this.page === 'defaults') {
      NewSessionDefaultsSubpage({
        bottomReserveVp: this.reserveVp(),
        onOpenSubpage: (target: SettingsSubpageId): void => {
          this.openRoute(settingsSubpageRoute(target));
        }
      })
    } else if (this.page === 'default_model') {
      ModelSelectionSubpage({ mode: 'default', bottomReserveVp: this.reserveVp() })
    } else if (this.page === 'secondary_model') {
      ModelSelectionSubpage({ mode: 'secondary', bottomReserveVp: this.reserveVp() })
    } else if (this.page === 'providers') {
      ProvidersSubpage({ bottomReserveVp: this.reserveVp() })
    } else if (this.page === 'ssh_host_editor') {
      SshHostEditorSubpage({
        bottomReserveVp: this.reserveVp(),
        onDone: (): void => {
          this.popSelf();
        }
      })
    } else if (this.page === 'archived_sessions') {
      SessionMaintenanceSubpage({ kind: 'archived', bottomReserveVp: this.reserveVp() })
    } else if (this.page === 'cleanup_sessions') {
      SessionMaintenanceSubpage({ kind: 'cleanup', bottomReserveVp: this.reserveVp() })
    } else {
      DevicesSshSubpage({
        bottomReserveVp: this.reserveVp(),
        onOpenRoute: (routeName: string): void => {
          this.openRoute(routeName);
        },
        onOpenSubpage: (target: SettingsSubpageId): void => {
          this.openRoute(settingsSubpageRoute(target));
        },
        onRequestClose: (): void => {
          this.closeToRoot();
        }
      })
    }
  }

  build() {
    if (this.useHdsNavDestination) {
      HdsNavDestination() {
        this.renderPageContent()
      }
      .titleBar(MaterialGate.buildHdsSubpageTitleBarOptions(
        settingsSubpageTitle(this.page),
        this.palette(),
        this.focus.materialTier
      ))
      .backgroundColor(this.palette().canvasBg)
      .width('100%')
      .height('100%')
    } else {
      NavDestination() {
        this.renderPageContent()
      }
      .title(settingsSubpageTitle(this.page))
      .backgroundColor(this.palette().canvasBg)
      .padding({ top: this.bp.topSafeAreaVp })
      .width('100%')
      .height('100%')
    }
  }
}
