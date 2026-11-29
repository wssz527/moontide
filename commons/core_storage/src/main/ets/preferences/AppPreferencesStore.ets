import { PersistenceV2 } from '@kit.ArkUI';
import { CURRENT_PRIVACY_POLICY_VERSION } from '../legal/LegalPolicies';

export type ColorModePreference = 'system' | 'light' | 'dark';

export type PersistedMaterialTier = 'EXQUISITE' | 'GENTLE' | 'NONE';

export type PersistedAgentCollapsePolicy = 'auto' | 'always_collapse' | 'always_expand';

export type PersistedDataSourceMode = 'mock_demo' | 'live_relay' | 'live_local';

export type PersistedRelayRegion = 'mainland-cn' | 'global';

export type RunningSendBehavior = 'queue' | 'steer';

export type AppFontScale = 'small' | 'standard' | 'large' | 'xlarge';

export type CompletedSessionGroupMode = 'project' | 'time';

export const APP_PREFERENCES_KEY: string = 'KimiAppPreferencesStore';
const RECENT_SKILL_LIMIT: number = 5;

@ObservedV2
export class AppPreferencesStore {
  @Trace runningSendBehavior: RunningSendBehavior = 'queue';
  @Trace appFontScale: AppFontScale = 'standard';
  @Trace hapticFeedbackEnabled: boolean = true;
  @Trace labContextInspectorEnabled: boolean = true;
  @Trace labSessionMentionsEnabled: boolean = true;
  @Trace colorModePreference: ColorModePreference = 'system';
  @Trace materialTier: PersistedMaterialTier = 'EXQUISITE';
  @Trace smartHoldingHandEnabled: boolean = true;
  @Trace edgeFlowLightEnabled: boolean = false;
  @Trace mockDebugOverlayEnabled: boolean = false;
  @Trace developerModeUnlocked: boolean = false;
  @Trace lastSelectedDeviceId: string = '';
  @Trace lastSelectedSessionId: string = '';
  @Trace pinnedSessionIds: string[] = [];
  @Trace pinnedWorkspaceIds: string[] = [];
  @Trace customWorkspaceOrder: string[] = [];
  @Trace completedGroupMode: CompletedSessionGroupMode = 'project';
  @Trace expandedCompletedWorkspaceKeys: string[] = [];
  @Trace recentSkillIds: string[] = [];
  @Trace notifyTaskComplete: boolean = true;
  @Trace notifyInteraction: boolean = true;
  @Trace notifyBackgroundOnly: boolean = true;
  @Trace liveViewEnabled: boolean = true;
  @Trace customUpdateManifestUrl: string = '';
  // The protocol exposes no favorite/pinned flag for models, so the composer keeps its own list.
  @Trace favoriteModelIds: string[] = [];
  @Trace agentCollapsePolicy: PersistedAgentCollapsePolicy = 'auto';
  @Trace dataSourceMode: PersistedDataSourceMode = 'live_relay';
  @Trace relayRegion: PersistedRelayRegion = 'mainland-cn';
  @Trace localServerOrigin: string = '';
  @Trace lastLiveDeviceId: string = '';
  @Trace lastLiveDeviceAlias: string = '';
  @Trace privacyAgreedVersion: string = '';
  @Trace privacyLocallyRevoked: boolean = false;
  @Trace privacyCredentialCleanupPending: boolean = false;

  normalizeForcedPreferences(): void {
    if (!this.labContextInspectorEnabled) {
      this.labContextInspectorEnabled = true;
    }
    if (!this.labSessionMentionsEnabled) {
      this.labSessionMentionsEnabled = true;
    }
    if (this.materialTier !== 'EXQUISITE') {
      this.materialTier = 'EXQUISITE';
    }
  }

  isContextInspectorEnabled(): boolean {
    return true;
  }

  isSessionMentionsEnabled(): boolean {
    return true;
  }

  isMaterialFollowSystem(): boolean {
    return true;
  }

  recordRecentSkill(skillId: string): void {
    if (skillId.trim().length === 0) {
      return;
    }
    this.recentSkillIds = [skillId, ...this.recentSkillIds.filter((id: string) => id !== skillId)]
      .slice(0, RECENT_SKILL_LIMIT);
    saveAppPreferences();
  }

  getRecentSkillIds(): string[] {
    return this.recentSkillIds.slice();
  }

  setCompletedGroupMode(mode: CompletedSessionGroupMode): void {
    if (this.completedGroupMode !== mode) {
      this.completedGroupMode = mode;
      saveAppPreferences();
    }
  }

  isCompletedProjectExpanded(projectKey: string): boolean {
    return this.expandedCompletedWorkspaceKeys.includes(projectKey);
  }

  toggleCompletedProjectExpanded(projectKey: string): void {
    this.setCompletedProjectExpanded(projectKey, !this.isCompletedProjectExpanded(projectKey));
  }

  setCompletedProjectExpanded(projectKey: string, expanded: boolean): void {
    if (this.isCompletedProjectExpanded(projectKey) === expanded) {
      return;
    }
    this.expandedCompletedWorkspaceKeys = expanded
      ? this.expandedCompletedWorkspaceKeys.concat([projectKey])
      : this.expandedCompletedWorkspaceKeys.filter((key: string) => key !== projectKey);
    saveAppPreferences();
  }

  hasAgreedPrivacyPolicy(): boolean {
    return this.privacyAgreedVersion === CURRENT_PRIVACY_POLICY_VERSION;
  }

  agreePrivacyPolicy(): void {
    this.privacyAgreedVersion = CURRENT_PRIVACY_POLICY_VERSION;
    this.privacyLocallyRevoked = false;
    saveAppPreferences();
  }

  revokePrivacyPolicy(): void {
    this.privacyAgreedVersion = '';
    this.privacyLocallyRevoked = true;
    saveAppPreferences();
  }

  clearLocalDirectPreference(): void {
    this.localServerOrigin = '';
    if (this.dataSourceMode === 'live_local') {
      this.dataSourceMode = 'live_relay';
      this.lastLiveDeviceId = '';
      this.lastLiveDeviceAlias = '';
    }
    saveAppPreferences();
  }

  isWorkspacePinned(workspaceId: string): boolean {
    return this.pinnedWorkspaceIds.indexOf(workspaceId) >= 0;
  }

  toggleWorkspacePin(workspaceId: string): boolean {
    if (workspaceId.length === 0) {
      return false;
    }
    const pinned: boolean = this.isWorkspacePinned(workspaceId);
    this.pinnedWorkspaceIds = pinned
      ? this.pinnedWorkspaceIds.filter((id: string) => id !== workspaceId)
      : this.pinnedWorkspaceIds.concat([workspaceId]);
    saveAppPreferences();
    return !pinned;
  }

  setCustomWorkspaceOrder(workspaceIds: string[]): void {
    this.customWorkspaceOrder = Array.from(new Set<string>(workspaceIds.filter((id: string) => id.length > 0)));
    saveAppPreferences();
  }

  isFavoriteModel(modelId: string): boolean {
    return this.favoriteModelIds.indexOf(modelId) >= 0;
  }

  // Returns the favorite state after the toggle.
  toggleFavoriteModel(modelId: string): boolean {
    if (modelId.length === 0) {
      return false;
    }
    const favorited: boolean = this.isFavoriteModel(modelId);
    this.favoriteModelIds = favorited
      ? this.favoriteModelIds.filter((id: string) => id !== modelId)
      : this.favoriteModelIds.concat([modelId]);
    saveAppPreferences();
    return !favorited;
  }
}

export function saveAppPreferences(): void {
  try {
    PersistenceV2.save(APP_PREFERENCES_KEY);
  } catch (_err) {
  }
}

export function getAppPreferencesStore(): AppPreferencesStore {
  try {
    const connected = PersistenceV2.connect(
      AppPreferencesStore,
      APP_PREFERENCES_KEY,
      () => new AppPreferencesStore()
    );
    if (connected !== undefined) {
      connected.normalizeForcedPreferences();
      return connected;
    }
  } catch (_err) {
  }
  return new AppPreferencesStore();
}
