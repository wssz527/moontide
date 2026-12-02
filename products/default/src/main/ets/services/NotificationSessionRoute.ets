import { Want, WantAgent, wantAgent } from '@kit.AbilityKit';
import { DataSourceProvider, RemoteSourceSnapshot, SessionSummary, WorkspaceFocusStore } from '@kimi/core_network';

const OPEN_SESSION: string = 'open_session';
export const INTERACTION_DECISION_ACTION: string = 'com.kimi.code.remote.ACTION_INTERACTION_DECISION';

type NotificationDecision = 'approve' | 'deny';

export class NotificationSessionRoute {
  readonly sessionId: string;
  readonly hostId: string;
  readonly interactionId: string;
  readonly deviceId: string;
  readonly mode: string;
  readonly region: string;
  readonly accountId: string;
  readonly localOrigin: string;

  constructor(sessionId: string, hostId: string, interactionId: string, deviceId: string, mode: string, region: string,
    accountId: string, localOrigin: string) {
    this.sessionId = sessionId;
    this.hostId = hostId;
    this.interactionId = interactionId;
    this.deviceId = deviceId;
    this.mode = mode;
    this.region = region;
    this.accountId = accountId;
    this.localOrigin = localOrigin;
  }

  matchesConnection(snapshot: RemoteSourceSnapshot, localOrigin: string): boolean {
    return this.mode === snapshot.mode && this.region === snapshot.region && this.accountId === snapshot.accountId &&
      (this.mode !== 'live_relay' || this.accountId.length > 0) &&
      (this.mode !== 'live_local' || (this.localOrigin.length > 0 && this.localOrigin === localOrigin));
  }
}

export function readNotificationRoute(want: Want): NotificationSessionRoute | undefined {
  const params = want.parameters;
  if (params?.['kimiRouteAction'] !== OPEN_SESSION || typeof params['sessionId'] !== 'string' ||
    params['sessionId'].length === 0 || typeof params['hostId'] !== 'string' ||
    typeof params['interactionId'] !== 'string' || typeof params['deviceId'] !== 'string' ||
    params['deviceId'].length === 0) {
    return undefined;
  }
  const field = (key: string): string => typeof params[key] === 'string' ? params[key] as string : '';
  return new NotificationSessionRoute(field('sessionId'), field('hostId'), field('interactionId'),
    field('deviceId'), field('mode'), field('region'), field('accountId'), field('localOrigin'));
}

export function makeOpenSessionAgent(bundleName: string, route: NotificationSessionRoute,
  requestCode: number): Promise<WantAgent> {
  const want: Want = {
    bundleName: bundleName,
    moduleName: 'default',
    abilityName: 'EntryAbility',
    parameters: {
      kimiRouteAction: OPEN_SESSION,
      sessionId: route.sessionId,
      hostId: route.hostId,
      interactionId: route.interactionId,
      deviceId: route.deviceId,
      mode: route.mode,
      region: route.region,
      accountId: route.accountId,
      localOrigin: route.localOrigin
    }
  };
  return wantAgent.getWantAgent({
    wants: [want],
    actionType: wantAgent.OperationType.START_ABILITY,
    requestCode: requestCode,
    actionFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG]
  });
}

export function makeInteractionDecisionAgent(bundleName: string, route: NotificationSessionRoute,
  decision: NotificationDecision, nonce: string, requestCode: number): Promise<WantAgent> {
  const want: Want = {
    action: INTERACTION_DECISION_ACTION,
    bundleName: bundleName,
    parameters: {
      sessionId: route.sessionId,
      hostId: route.hostId,
      interactionId: route.interactionId,
      deviceId: route.deviceId,
      mode: route.mode,
      region: route.region,
      accountId: route.accountId,
      localOrigin: route.localOrigin,
      decision: decision,
      nonce: nonce
    }
  };
  return wantAgent.getWantAgent({
    wants: [want],
    actionType: wantAgent.OperationType.SEND_COMMON_EVENT,
    requestCode: requestCode,
    actionFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG]
  });
}

export function dismissSessionJumpOverlays(focus: WorkspaceFocusStore): void {
  focus.drawerOpen = false;
  focus.deviceHallOpen = false;
  focus.settingsModalOpen = false;
  focus.workspaceSheetOpen = false;
  focus.debugPanelExpanded = false;
  focus.closeSideChatModal();
  focus.closeSubagentModal(false);
  focus.closeAuthLoginSheet();
}

export async function focusNotificationSession(focus: WorkspaceFocusStore, route: NotificationSessionRoute,
  isLatest: () => boolean): Promise<void> {
  const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(route.sessionId, route.hostId);
  if (!route.matchesConnection(snapshot, focus.activeLocalOrigin) || route.deviceId !== snapshot.deviceId) {
    throw new Error('Notification source changed');
  }
  if (!isLatest()) {
    return;
  }
  const sameSession: boolean = focus.activeSessionId === snapshot.sessionId && focus.activeHostId === snapshot.hostId;
  dismissSessionJumpOverlays(focus);
  focus.notificationSessionLoading = !sameSession;
  if (sameSession) {
    focus.requestJumpToSession(snapshot.sessionId, route.interactionId, snapshot.hostId, true);
  }
  try {
    const session: SessionSummary = await snapshot.source.getSession(snapshot.sessionId, true, snapshot.hostId);
    if (!isLatest() || !DataSourceProvider.isRemoteSourceCurrent(snapshot) ||
      !route.matchesConnection(snapshot, focus.activeLocalOrigin)) {
      return;
    }
    if (session.id !== snapshot.sessionId || session.archived ||
      (session.hostId.length > 0 && session.hostId !== snapshot.hostId)) {
      throw new Error('Session response did not match the notification route');
    }
    if (!sameSession) {
      focus.selectSession(session.workspaceId, session.cwd, snapshot.sessionId, session.title, snapshot.hostId);
      focus.activeGitBranch = session.git?.branch ?? '—';
      focus.requestJumpToSession(snapshot.sessionId, route.interactionId, snapshot.hostId, false);
    } else if (session.git?.branch !== undefined && session.git.branch.length > 0) {
      focus.activeGitBranch = session.git.branch;
    }
  } finally {
    if (isLatest()) {
      focus.notificationSessionLoading = false;
    }
  }
}
