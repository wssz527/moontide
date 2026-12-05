import { SettingsRouteScaffold } from '../components/common/SettingsRouteScaffold';

@Builder
export function settingsAboutRouteBuilder(): void {
  SettingsRouteScaffold({ page: 'about' });
}
