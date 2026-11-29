export interface PrivacyConsentActions {
  agree: () => Promise<boolean>;
  decline: () => Promise<void>;
  revoke: () => Promise<void>;
}

export class PrivacyConsentBridge {
  private actions?: PrivacyConsentActions;

  bind(actions: PrivacyConsentActions): () => void {
    this.actions = actions;
    return (): void => {
      if (this.actions === actions) {
        this.actions = undefined;
      }
    };
  }

  async agree(): Promise<boolean> {
    return await this.actions?.agree() ?? false;
  }

  async decline(): Promise<void> {
    await this.actions?.decline();
  }

  async revoke(): Promise<void> {
    await this.actions?.revoke();
  }
}

export const privacyConsentBridge: PrivacyConsentBridge = new PrivacyConsentBridge();
