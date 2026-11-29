import { JSON as ArkJson } from '@kit.ArkTS';
import { PersistenceV2 } from '@kit.ArkUI';
import { RelayRegion } from '../models/ProtocolEnvelope';

export interface RelayTargetSelection {
  region: RelayRegion;
  accountId: string;
  deviceId: string;
  hostId: string;
  sessionId: string;
}

const RELAY_TARGET_KEY: string = 'KimiRelayTargetStore';

@ObservedV2
export class RelayTargetStore {
  @Trace selectionsJson: string = '[]';

  private selections(): RelayTargetSelection[] {
    try {
      const stored: RelayTargetSelection[] = ArkJson.parse(this.selectionsJson) as RelayTargetSelection[];
      return Array.isArray(stored) ? stored : [];
    } catch (_err) {
      return [];
    }
  }

  getSelection(region: RelayRegion, accountId: string): RelayTargetSelection | undefined {
    return this.selections().find((item: RelayTargetSelection): boolean =>
      item.region === region && item.accountId === accountId);
  }

  rememberSelection(target: RelayTargetSelection): void {
    const items: RelayTargetSelection[] = this.selections();
    const index: number = items.findIndex((item: RelayTargetSelection): boolean =>
      item.region === target.region && item.accountId === target.accountId);
    if (index >= 0) {
      const old: RelayTargetSelection = items[index];
      if (old.deviceId === target.deviceId && old.hostId === target.hostId && old.sessionId === target.sessionId) {
        return;
      }
      items[index] = target;
    } else {
      items.push(target);
    }
    this.selectionsJson = ArkJson.stringify(items);
    try {
      PersistenceV2.save(RELAY_TARGET_KEY);
    } catch (_err) {
    }
  }
}

const memoryStore: RelayTargetStore = new RelayTargetStore();

export function getRelayTargetStore(): RelayTargetStore {
  try {
    return PersistenceV2.connect(RelayTargetStore, RELAY_TARGET_KEY, () => new RelayTargetStore()) ?? memoryStore;
  } catch (_err) {
    return memoryStore;
  }
}
