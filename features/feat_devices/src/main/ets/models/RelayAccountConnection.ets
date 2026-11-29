import {
  ConnectionHealthState,
  DataSourceProvider,
  DeviceListResponse,
  getWorkspaceFocusStore,
  IRemoteDataSource,
  RcDevice,
  RelayRegion,
  RelayUserProfile,
  RemoteApiError,
  RemoteErrorCode,
  RemoteSourceSnapshot,
  WorkspaceFocusStore
} from '@kimi/core_network';
import {
  AppPreferencesStore,
  getAppPreferencesStore,
  getAuthVault,
  RelayAccountSlot,
  saveAppPreferences
} from '@kimi/core_storage';
import {
  isDemoRelayDeviceId,
  resolveDeviceTone,
  resolveSyncedActiveDeviceName
} from './DevicesSidebarModels';

export type RelayLoginIntent = 'add_account' | 'pairing';

export class RelayLoginRequest {
  region: RelayRegion = 'mainland-cn';
  deviceId: string = '';
  intent: RelayLoginIntent = 'add_account';
}

export class RelayDevicePick {
  deviceId: string = '';
  alias: string = '';
  realDeviceCount: number = 0;
}

let pendingRelayLogin: RelayLoginRequest | undefined = undefined;

export function requestRelayLogin(region: RelayRegion, deviceId: string = '',
  intent: RelayLoginIntent = 'add_account'): void {
  const request: RelayLoginRequest = new RelayLoginRequest();
  request.region = region;
  request.deviceId = deviceId;
  request.intent = intent;
  pendingRelayLogin = request;
}

export function consumeRelayLoginRequest(): RelayLoginRequest | undefined {
  const request: RelayLoginRequest | undefined = pendingRelayLogin;
  pendingRelayLogin = undefined;
  return request;
}

export function peekRelayLoginRequest(): RelayLoginRequest | undefined {
  return pendingRelayLogin;
}

export function clearRelayLoginRequest(): void {
  pendingRelayLogin = undefined;
}

function realRelayDevices(devices: RcDevice[]): RcDevice[] {
  const result: RcDevice[] = [];
  for (let i: number = 0; i < devices.length; i++) {
    const device: RcDevice = devices[i];
    if (device.isDemoDevice || isDemoRelayDeviceId(device.deviceId)) {
      continue;
    }
    result.push(device);
  }
  return result;
}

export function isTargetSelectionSuperseded(error: Error): boolean {
  return error instanceof RemoteApiError && error.bizCode === RemoteErrorCode.TARGET_SELECTION_SUPERSEDED;
}

export function syncActiveDeviceFriendlyName(devices: RcDevice[]): boolean {
  const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  if (focus.isDemoMode || focus.activeDataSourceMode === 'live_local') {
    return false;
  }
  const deviceId: string = focus.activeDeviceId.trim();
  if (deviceId.length === 0 || isDemoRelayDeviceId(deviceId)) {
    return false;
  }
  const prefs: AppPreferencesStore = getAppPreferencesStore();
  const cachedAlias: string = prefs.lastLiveDeviceId === deviceId ? prefs.lastLiveDeviceAlias : '';
  const resolved: string = resolveSyncedActiveDeviceName(
    focus.activeDeviceName,
    deviceId,
    devices,
    cachedAlias
  );
  let updated: boolean = false;
  if (resolved.length > 0 && resolved !== focus.activeDeviceName) {
    focus.activeDeviceName = resolved;
    updated = true;
  }
  const bestAlias: string = resolved.length > 0
    ? resolved
    : resolveSyncedActiveDeviceName('', deviceId, devices);
  if (bestAlias.length > 0 &&
    (prefs.lastLiveDeviceId !== deviceId || prefs.lastLiveDeviceAlias !== bestAlias)) {
    prefs.lastLiveDeviceId = deviceId;
    prefs.lastLiveDeviceAlias = bestAlias;
    saveAppPreferences();
  }
  return updated;
}

export async function pickOnlineRelayDevice(isCurrent: () => boolean = (): boolean => true,
  excludedDeviceId: string = ''): Promise<RelayDevicePick> {
  const result: RelayDevicePick = new RelayDevicePick();
  const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
  const ds: IRemoteDataSource = source.source;
  if (!isCurrent() || source.mode !== 'live_relay' || DataSourceProvider.getRemoteAccessState() === 'signed_out') {
    return result;
  }
  let response: DeviceListResponse;
  try {
    response = await ds.listDevices();
  } catch (_err) {
    return result;
  }
  if (!isCurrent() || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
    return result;
  }
  const candidates: RcDevice[] = realRelayDevices(response.devices);
  result.realDeviceCount = candidates.length;
  for (let i: number = 0; i < candidates.length; i++) {
    const chosen: RcDevice = candidates[i];
    if (chosen.deviceId === excludedDeviceId || resolveDeviceTone(chosen) !== 'online') {
      continue;
    }
    try {
      await ds.selectTarget(chosen.deviceId, '');
      if (isCurrent() && DataSourceProvider.getRemoteAccessState() === 'target_selected' &&
        ds.getActiveTarget().deviceId === chosen.deviceId) {
        result.deviceId = chosen.deviceId;
        result.alias = chosen.alias;
        syncActiveDeviceFriendlyName(candidates);
      }
      return result;
    } catch (err) {
      if (isTargetSelectionSuperseded(err as Error)) {
        throw err as Error;
      }
      if (!isCurrent() || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
        return result;
      }
    }
  }
  return result;
}

export function clearRelayTarget(reason: string = '请选择一台在线电脑。'): void {
  const live = DataSourceProvider.getLiveDataSource();
  live.resetTarget();
  const focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  if (focus.isDemoMode) {
    return;
  }
  focus.clearRemoteFocus('选择电脑后打开会话');
  focus.remoteAccessState = DataSourceProvider.getRemoteAccessState();
  focus.connectionHealth = ConnectionHealthState.DISCONNECTED;
  focus.connectionHealthReason = reason;
  focus.bumpScenarioEvent();
}

function rememberedRelayDevice(region: RelayRegion, accountId: string): string {
  return DataSourceProvider.resolveRelayDeviceId(
    DataSourceProvider.getRememberedRelayTarget(region, accountId)?.deviceId ?? '',
    getAuthVault().getRememberedRelayDeviceId(region)
  );
}

export async function connectRelayAccount(region: RelayRegion, deviceId: string = '', addedAccount?: RelayAccountSlot,
  isCurrent: () => boolean = (): boolean => true): Promise<void> {
  const prefs: AppPreferencesStore = getAppPreferencesStore();
  const vault = getAuthVault();
  if (!isCurrent() || (addedAccount !== undefined && vault.getRelayAccountId(region) !== addedAccount.id)) {
    return;
  }
  prefs.relayRegion = region;
  prefs.dataSourceMode = 'live_relay';
  saveAppPreferences();

  if (addedAccount === undefined) {
    await DataSourceProvider.switchToLiveRelay(region, deviceId);
    return;
  }
  const live = DataSourceProvider.getLiveDataSource();
  const initialDeviceId: string = rememberedRelayDevice(region, addedAccount.id);
  try {
    await DataSourceProvider.switchToLiveRelay(region, deviceId);
  } catch (err) {
    if (isTargetSelectionSuperseded(err as Error) || deviceId.length > 0) {
      throw err as Error;
    }
  }
  const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
  if (!isCurrent() || source.mode !== 'live_relay' || source.region !== region || source.accountId !== addedAccount.id) {
    return;
  }
  const profile: RelayUserProfile | undefined = await live.getRelayUser().catch(() => undefined);
  if (!isCurrent() || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
    return;
  }
  if (profile !== undefined) {
    await vault.identifyRelayAccount(region, addedAccount.id, profile.userId, profile.nickname);
    if (!isCurrent() || !DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      return;
    }
  }
  if (DataSourceProvider.getRemoteAccessState() !== 'select_device') {
    return;
  }
  const remembered: string = rememberedRelayDevice(region, addedAccount.id);
  if (remembered.length > 0 && remembered !== deviceId && remembered !== initialDeviceId) {
    try {
      await live.selectTarget(remembered, '');
      if (!isCurrent() || live.getRegion() !== region || vault.getRelayAccountId(region) !== addedAccount.id) {
        return;
      }
      await DataSourceProvider.syncLiveSessionFocus(live);
      return;
    } catch (err) {
      if (isTargetSelectionSuperseded(err as Error)) {
        throw err as Error;
      }
    }
  }
  if (isCurrent() && DataSourceProvider.isRemoteSourceCurrent(source, false)) {
    const pick: RelayDevicePick = await pickOnlineRelayDevice(isCurrent, remembered);
    if (isCurrent() && pick.deviceId.length > 0 && live.getActiveTarget().deviceId === pick.deviceId) {
      await DataSourceProvider.syncLiveSessionFocus(live);
    }
  }
}
