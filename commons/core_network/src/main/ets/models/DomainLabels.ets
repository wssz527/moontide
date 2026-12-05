import { RealtimeChannelReadiness } from './AuthAndDeviceModels';
import { PermissionMode, RelayRegion } from './ProtocolEnvelope';
import { ThinkingEffort } from './SettingsAndCatalogModels';

export function permissionModeLabel(mode: PermissionMode | string): string {
  switch (mode) {
    case 'manual':
      return '始终询问';
    case 'yolo':
      return '必要时询问';
    case 'auto':
      return '完全自动';
    default:
      return mode.length > 0 ? mode : '始终询问';
  }
}

export function thinkingEffortLabel(key: ThinkingEffort | string): string {
  switch (key) {
    case 'off':
      return '关';
    case 'on':
      return '开启';
    case 'low':
      return '低';
    case 'medium':
      return '中';
    case 'high':
      return '高';
    case 'xhigh':
      return '超高';
    case 'max':
      return '最大';
    default:
      return key.length > 0 ? key : '默认';
  }
}

export function relayRegionLabel(region: RelayRegion): string {
  return region === 'global' ? '海外' : '国内';
}

export function relayRegionHost(region: RelayRegion): string {
  return region === 'global' ? 'code-rc.kimi.ai' : 'code-rc.kimi.com';
}

export function matchesSourceHost(sourceHostId: string | undefined, expectedHostId: string): boolean {
  return sourceHostId === undefined || sourceHostId === expectedHostId;
}

export function describeChannelReadiness(readiness: RealtimeChannelReadiness): string {
  if (readiness.canWrite) {
    return '';
  }
  const reason: string = readiness.reason !== undefined ? readiness.reason.trim() : '';
  if (reason.length > 0 && !/^[A-Z0-9_.:/\-\s]+$/.test(reason)) {
    return reason;
  }
  if (readiness.state === 'connecting') {
    return '当前主机实时通道正在连接，请稍候再操作';
  }
  if (readiness.state === 'unsupported') {
    return '当前电脑版本暂不支持此实时操作';
  }
  return '当前主机实时通道未就绪，恢复连接后可继续操作';
}
