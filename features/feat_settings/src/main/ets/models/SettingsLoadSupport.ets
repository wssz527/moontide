export type SettingsLoadState = 'loading' | 'ready' | 'empty' | 'failed';

export const SETTINGS_RELOAD_MERGE_WINDOW_MS: number = 250;

export class SettingsReloadCoalescer {
  private readonly windowMs: number;
  private readonly action: () => void;
  private timerId: number = -1;

  constructor(windowMs: number, action: () => void) {
    this.windowMs = windowMs;
    this.action = action;
  }

  schedule(): void {
    if (this.timerId >= 0) {
      return;
    }
    this.timerId = setTimeout((): void => {
      this.timerId = -1;
      this.action();
    }, this.windowMs);
  }

  cancel(): void {
    if (this.timerId >= 0) {
      clearTimeout(this.timerId);
      this.timerId = -1;
    }
  }
}

export class AsyncSlot<T> {
  value: T | undefined = undefined;
  failed: boolean = false;
}
