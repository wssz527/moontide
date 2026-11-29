import {
  DataSourceProvider,
  DeviceListResponse,
  RelayRegion,
  RemoteApiError,
  RemoteErrorCode,
  RemoteSourceSnapshot,
  RcDevice
} from '@kimi/core_network';
import { getAppPreferencesStore, getAuthVault, RelayAccountSlot, saveAppPreferences } from '@kimi/core_storage';

const DEMO_DEVICE_IDS: string[] = ['demo-macbook-pro-m4', 'demo-studio-m2-ultra'];

function isDemoDeviceId(deviceId: string): boolean {
  const trimmed: string = deviceId.trim();
  return trimmed.length === 0 || DEMO_DEVICE_IDS.indexOf(trimmed) >= 0 || trimmed.startsWith('demo-');
}

// 设备大厅位于 feat_devices，两个业务模块之间不允许横向 import，因此这里保留一份
// 只依赖核心数据源契约的最小实现：拉真实设备列表并接管第一台在线电脑。
export async function selectOnlineRelayDevice(): Promise<string> {
  if (DataSourceProvider.getRemoteAccessState() === 'signed_out') {
    return '';
  }
  const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
  if (source.mode !== 'live_relay') {
    return '';
  }
  const ds = source.source;
  let response: DeviceListResponse;
  try {
    response = await ds.listDevices();
  } catch (_err) {
    return '';
  }
  if (!DataSourceProvider.isRemoteSourceCurrent(source, false)) {
    return '';
  }
  const candidates: RcDevice[] = [];
  for (let i: number = 0; i < response.devices.length; i++) {
    const device: RcDevice = response.devices[i];
    if (device.isDemoDevice || isDemoDeviceId(device.deviceId) || device.status === 'deactivated') {
      continue;
    }
    candidates.push(device);
  }
  let chosen: RcDevice | undefined = undefined;
  for (let i: number = 0; i < candidates.length; i++) {
    if (candidates[i].status === 'online') {
      chosen = candidates[i];
      break;
    }
  }
  if (chosen === undefined) {
    return '';
  }
  try {
    await ds.selectTarget(chosen.deviceId, '');
  } catch (_err) {
    return '';
  }
  const current: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
  if (current.mode !== source.mode || current.accountId !== source.accountId || current.region !== source.region ||
    current.deviceId !== chosen.deviceId || current.hostId.length > 0) {
    return '';
  }
  return chosen.deviceId;
}

// 记住的上次真实设备可能已被移除：切回真实模式时先用它，失败再退回自动挑选在线电脑。
export async function restoreRelayTarget(region: RelayRegion): Promise<boolean> {
  const vault = getAuthVault();
  const accountId: string = vault.getRelayAccountId(region);
  const remembered: string = DataSourceProvider.resolveRelayDeviceId(
    DataSourceProvider.getRememberedRelayTarget(region, accountId)?.deviceId ?? '',
    vault.getRememberedRelayDeviceId(region)
  );
  try {
    await DataSourceProvider.switchToLiveRelay(region, remembered);
  } catch (err) {
    if (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.TARGET_SELECTION_SUPERSEDED) {
      return false;
    }
  }
  const current: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
  if (current.region !== region || current.mode !== 'live_relay' || current.accountId !== accountId) {
    return false;
  }
  if (DataSourceProvider.getRemoteAccessState() === 'target_selected') {
    return true;
  }
  if (DataSourceProvider.getRemoteAccessState() === 'signed_out') {
    return false;
  }
  const picked: string = await selectOnlineRelayDevice();
  return picked.length > 0;
}

export async function switchToSavedRelayAccount(account: RelayAccountSlot): Promise<boolean> {
  const prefs = getAppPreferencesStore();
  prefs.relayRegion = account.region;
  prefs.dataSourceMode = 'live_relay';
  prefs.lastLiveDeviceId = '';
  prefs.lastLiveDeviceAlias = '';
  saveAppPreferences();
  return await restoreRelayTarget(account.region);
}
