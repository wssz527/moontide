import { SettingsRouteScaffold } from '../components/common/SettingsRouteScaffold';

@Builder
export function settingsAccountRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'account' });
}

@Builder
export function settingsFeedbackRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'feedback' });
}

@Builder
export function settingsUserAgreementRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'user_agreement' });
}

@Builder
export function settingsPrivacyPolicyRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'privacy_policy' });
}

@Builder
export function settingsDeveloperRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'developer' });
}

@Builder
export function settingsDefaultsRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'defaults' });
}

@Builder
export function settingsDefaultModelRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'default_model' });
}

@Builder
export function settingsSecondaryModelRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'secondary_model' });
}

@Builder
export function settingsProvidersRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'providers' });
}

@Builder
export function settingsDevicesRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'devices' });
}

@Builder
export function settingsSshHostEditorRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'ssh_host_editor' });
}

@Builder
export function settingsArchivedSessionsRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'archived_sessions' });
}

@Builder
export function settingsCleanupSessionsRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'cleanup_sessions' });
}
