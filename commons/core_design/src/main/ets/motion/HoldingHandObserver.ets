import motion from '@ohos.multimodalAwareness.motion';
import { deviceInfo } from '@kit.BasicServicesKit';

export type HoldingHandSide = 'unknown' | 'left' | 'right' | 'both' | 'not_held';

export type HoldingHandChangeHandler = (side: HoldingHandSide) => void;

export class HoldingHandObserver {
  private active: boolean = false;
  private boundCallback?: (status: motion.HoldingHandStatus) => void;
  private lastErrorSummary: string = '';

  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.MultimodalAwareness.Motion') &&
        deviceInfo.sdkApiVersion >= 20;
    } catch (_err) {
      return false;
    }
  }

  static mapHoldingHandStatus(status: motion.HoldingHandStatus): HoldingHandSide {
    if (canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      switch (status) {
        case motion.HoldingHandStatus.LEFT_HAND_HELD:
          return 'left';
        case motion.HoldingHandStatus.RIGHT_HAND_HELD:
          return 'right';
        case motion.HoldingHandStatus.BOTH_HANDS_HELD:
          return 'both';
        case motion.HoldingHandStatus.NOT_HELD:
          return 'not_held';
        default:
          return 'unknown';
      }
    }
    return 'unknown';
  }

  start(handler: HoldingHandChangeHandler): boolean {
    if (this.active) {
      return true;
    }
    if (canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      if (deviceInfo.sdkApiVersion < 20) {
        this.lastErrorSummary = 'API version below 20 does not support holdingHandChanged';
        return false;
      }
      const listener = (status: motion.HoldingHandStatus): void => {
        handler(HoldingHandObserver.mapHoldingHandStatus(status));
      };
      try {
        motion.on('holdingHandChanged', listener);
        this.boundCallback = listener;
        this.active = true;
        this.lastErrorSummary = '';
        return true;
      } catch (err) {
        this.lastErrorSummary = `holdingHandChanged unavailable: ${String(err)}`;
        this.active = false;
        this.boundCallback = undefined;
        return false;
      }
    }
    this.lastErrorSummary = 'Device does not expose SystemCapability.MultimodalAwareness.Motion';
    return false;
  }

  stop(): void {
    if (!this.active) {
      return;
    }
    try {
      if (canIUse('SystemCapability.MultimodalAwareness.Motion')) {
        if (this.boundCallback !== undefined) {
          motion.off('holdingHandChanged', this.boundCallback);
        } else {
          motion.off('holdingHandChanged');
        }
      }
    } catch (_err) {
      // Ignore teardown errors when sensor service is already released.
    } finally {
      this.active = false;
      this.boundCallback = undefined;
    }
  }

  isRunning(): boolean {
    return this.active;
  }

  getLastErrorSummary(): string {
    return this.lastErrorSummary;
  }
}
