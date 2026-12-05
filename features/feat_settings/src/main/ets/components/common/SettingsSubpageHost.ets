import { SettingsSubpageId } from '../../models/SettingsUiTypes';
import { AccountQuotaSubpage } from '../subpages/AccountQuotaSubpage';
import { AboutSubpage } from '../subpages/AboutSubpage';
import { FeedbackSubpage } from '../subpages/FeedbackSubpage';
import { LegalDocumentSubpage } from '../subpages/LegalDocumentSubpage';
import { DeveloperOptionsSubpage } from '../subpages/DeveloperOptionsSubpage';
import { NewSessionDefaultsSubpage } from '../subpages/NewSessionDefaultsSubpage';
import { ModelSelectionSubpage } from '../subpages/ModelSelectionSubpage';
import { ProvidersSubpage } from '../subpages/ProvidersSubpage';
import { DevicesSshSubpage } from '../subpages/DevicesSshSubpage';
import { SshHostEditorSubpage } from '../subpages/SshHostEditorSubpage';
import { SessionMaintenanceSubpage } from '../subpages/SessionMaintenanceSubpage';

@ComponentV2
export struct SettingsSubpageHost {
  @Param page: SettingsSubpageId = 'account';
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;
  @Param onOpenRoute?: (routeName: string) => void = undefined;
  @Param onOpenSubpage?: (page: SettingsSubpageId) => void = undefined;
  @Param onRequestClose?: () => void = undefined;
  @Param onDone?: () => void = undefined;

  private forwardOpenSubpage(target: SettingsSubpageId): void {
    if (this.onOpenSubpage !== undefined) {
      this.onOpenSubpage(target);
    }
  }

  build() {
    if (this.page === 'account') {
      AccountQuotaSubpage({
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (this.page === 'about') {
      AboutSubpage({
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp,
        onOpenDeveloper: (): void => {
          this.forwardOpenSubpage('developer');
        },
        onOpenSubpage: (target: SettingsSubpageId): void => {
          this.forwardOpenSubpage(target);
        }
      })
    } else if (this.page === 'feedback') {
      FeedbackSubpage({
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (this.page === 'user_agreement') {
      LegalDocumentSubpage({
        kind: 'user_agreement',
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (this.page === 'privacy_policy') {
      LegalDocumentSubpage({
        kind: 'privacy_policy',
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (this.page === 'developer') {
      DeveloperOptionsSubpage({
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (this.page === 'defaults') {
      NewSessionDefaultsSubpage({
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp,
        onOpenSubpage: (target: SettingsSubpageId): void => {
          this.forwardOpenSubpage(target);
        }
      })
    } else if (this.page === 'default_model') {
      ModelSelectionSubpage({
        mode: 'default',
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (this.page === 'secondary_model') {
      ModelSelectionSubpage({
        mode: 'secondary',
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (this.page === 'providers') {
      ProvidersSubpage({
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (this.page === 'ssh_host_editor') {
      SshHostEditorSubpage({
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp,
        onDone: this.onDone
      })
    } else if (this.page === 'archived_sessions') {
      SessionMaintenanceSubpage({
        kind: 'archived',
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else if (this.page === 'cleanup_sessions') {
      SessionMaintenanceSubpage({
        kind: 'cleanup',
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp
      })
    } else {
      DevicesSshSubpage({
        isModalMode: this.isModalMode,
        bottomReserveVp: this.bottomReserveVp,
        onOpenRoute: this.onOpenRoute,
        onOpenSubpage: (target: SettingsSubpageId): void => {
          this.forwardOpenSubpage(target);
        },
        onRequestClose: this.onRequestClose
      })
    }
  }
}
