import { SettingsRouteScaffold } from '../components/common/SettingsRouteScaffold';

@Builder
export function settingsCenterRouteBuilder(): void {
  SettingsRouteScaffold({ mode: 'center' });
}
