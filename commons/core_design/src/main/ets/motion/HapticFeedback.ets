import { vibrator } from '@kit.SensorServiceKit';

export type HapticTier = 'selection' | 'complete' | 'approval' | 'high_risk';

export class HapticFeedback {
  static async trigger(tier: HapticTier, enabled: boolean): Promise<void> {
    if (!enabled || !canIUse('SystemCapability.Sensors.MiscDevice')) {
      return;
    }
    let duration: number = 14;
    switch (tier) {
      case 'complete': duration = 26; break;
      case 'approval': duration = 45; break;
      case 'high_risk': duration = 80; break;
    }
    try {
      await vibrator.startVibration({ type: 'time', duration: duration }, { usage: 'touch' });
    } catch (_error) {
    }
  }
}
