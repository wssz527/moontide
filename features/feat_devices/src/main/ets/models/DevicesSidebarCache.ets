import { RcDevice, RemoteSourceSnapshot, SessionSummary, SshHostItem, WorkspaceItem } from '@kimi/core_network';
import { SessionFilterTab } from './DevicesSidebarModels';

const SIDEBAR_TARGET_LIMIT: number = 12;

export interface DevicesSidebarQuotaSnapshot {
  planLabel: string;
  quotaStatusHint: string;
  ratio5h: number;
  ratio7d: number;
  quotaUnavailable: boolean;
}

export interface DevicesSidebarSnapshot {
  devices: RcDevice[];
  sshHosts: SshHostItem[];
  workspaces: WorkspaceItem[];
  activeSessions: SessionSummary[];
  archivedSessions: SessionSummary[];
  activeHasMore: boolean;
  activeNextPageToken: string;
  activeLoadedPages?: number;
  archivedHasMore: boolean;
  archivedNextPageToken: string;
  archivedLoadedPages?: number;
  quota: DevicesSidebarQuotaSnapshot;
  filterTab: SessionFilterTab;
  collapsedWorkspaceIds: string[];
  cachedAtMs: number;
}

export function devicesSidebarSourceTargetKey(source: RemoteSourceSnapshot, localOrigin: string = ''): string {
  return JSON.stringify([source.mode, source.region, source.accountId, source.deviceId, source.hostId,
    localOrigin, source.sourceRevision]);
}

export class DevicesSidebarCache {
  private readonly entries: Map<string, DevicesSidebarSnapshot> = new Map<string, DevicesSidebarSnapshot>();

  get(sourceTargetKey: string): DevicesSidebarSnapshot | undefined {
    const snapshot: DevicesSidebarSnapshot | undefined = this.entries.get(sourceTargetKey);
    if (snapshot !== undefined) {
      this.entries.delete(sourceTargetKey);
      this.entries.set(sourceTargetKey, snapshot);
    }
    return snapshot;
  }

  set(sourceTargetKey: string, snapshot: DevicesSidebarSnapshot): void {
    this.entries.delete(sourceTargetKey);
    this.entries.set(sourceTargetKey, snapshot);
    if (this.entries.size > SIDEBAR_TARGET_LIMIT) {
      const oldest = this.entries.keys().next();
      if (!oldest.done) {
        this.entries.delete(oldest.value);
      }
    }
  }

  isFresh(sourceTargetKey: string, maxAgeMs: number): boolean {
    const snapshot: DevicesSidebarSnapshot | undefined = this.entries.get(sourceTargetKey);
    return snapshot !== undefined && Date.now() - snapshot.cachedAtMs <= maxAgeMs;
  }

  delete(sourceTargetKey: string): void {
    this.entries.delete(sourceTargetKey);
  }

  clearAll(): void {
    this.entries.clear();
  }
}

const devicesSidebarCache: DevicesSidebarCache = new DevicesSidebarCache();

export function getDevicesSidebarCache(): DevicesSidebarCache {
  return devicesSidebarCache;
}
