export interface AuthCredentialRecord {
  region: 'mainland-cn' | 'global';
  cookieName: string;
  updatedAt: string;
}

export type HapticFeedbackLevel = 'reply_done' | 'approval_prompt' | 'high_risk_block';

export class AuthVaultPlaceholder {
  private hasMockSession: boolean = true;

  hasSavedCredential(): boolean {
    return this.hasMockSession;
  }

  getActiveRegion(): 'mainland-cn' | 'global' {
    return 'mainland-cn';
  }
}

export class HapticFeedbackPlaceholder {
  private lastTriggered?: HapticFeedbackLevel;

  trigger(level: HapticFeedbackLevel): void {
    this.lastTriggered = level;
  }

  getLastTriggered(): HapticFeedbackLevel | undefined {
    return this.lastTriggered;
  }
}
