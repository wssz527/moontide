import { WantAgent } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { liveViewManager } from '@kit.LiveViewKit';
import { notificationManager } from '@kit.NotificationKit';
import { WorkspaceFocusStore } from '@kimi/core_network';

const LIVE_VIEW_ID: number = 14001;
const LIVE_VIEW_EVENT: string = 'PROGRESS';
const LIVE_VIEW_CAPSULE_ICON: string = 'live_capsule_icon.png';
const LIVE_VIEW_CAPSULE_BG: string = '#FF1783FF';
const STOP_RETRY_DELAYS_MS: number[] = [500, 1500];
const LIVE_VIEW_NOT_FOUND: number = 1003500009;
const LIVE_VIEW_ENDED: number = 1003500010;

export interface LiveViewPresentation {
  key: string;
  title: string;
  status: string;
  detail: string;
  open: () => Promise<WantAgent>;
  decisionButtons?: () => Promise<notificationManager.NotificationActionButton[]>;
}

export class LiveViewBridge {
  private readonly focus: WorkspaceFocusStore;
  private enabled: boolean = false;
  private desired?: LiveViewPresentation;
  private displayedKey: string = '';
  private syncing: boolean = false;
  private dirty: boolean = false;
  private available?: boolean;
  private unsupported: boolean = false;
  private foregroundRetryRequested: boolean = false;
  private unavailableCode?: number;
  private stopPending: boolean = false;
  private stopAttempts: number = 0;
  private stopRetryTimer: number = -1;

  constructor(focus: WorkspaceFocusStore) {
    this.focus = focus;
  }

  show(enabled: boolean, presentation?: LiveViewPresentation): void {
    if (this.enabled !== enabled && !this.unsupported) {
      this.available = undefined;
      this.unavailableCode = undefined;
    }
    if (this.enabled !== enabled || this.desired?.key !== presentation?.key) {
      this.resetStopRetries();
    }
    this.enabled = enabled;
    this.desired = presentation;
    this.requestSync();
  }

  notifyAppForeground(): void {
    if (this.enabled && !this.unsupported) {
      this.foregroundRetryRequested = true;
      this.requestSync();
    }
  }

  private requestSync(): void {
    this.dirty = true;
    if (!this.syncing) {
      void this.sync();
    }
  }

  private setStatus(status: string, detail: string = ''): void {
    this.focus.liveViewRuntimeStatus = status;
    this.focus.liveViewStatusDetail = detail;
  }

  private async sync(): Promise<void> {
    this.syncing = true;
    try {
      while (this.dirty) {
        this.dirty = false;
        await this.apply();
      }
    } finally {
      this.syncing = false;
    }
  }

  private async apply(): Promise<void> {
    if (this.foregroundRetryRequested) {
      this.foregroundRetryRequested = false;
      if (!this.unsupported && this.available === false) {
        this.available = undefined;
        this.unavailableCode = undefined;
      }
      if (this.stopPending) {
        this.resetStopRetries();
      }
    }
    try {
      if (this.stopPending || !this.enabled || this.desired === undefined) {
        if (!await this.stop() || this.dirty) {
          return;
        }
      }
      if (!this.enabled) {
        this.setStatus('disabled', '已在应用设置中关闭实况窗。');
        return;
      }
      if (this.available === undefined) {
        if (!canIUse('SystemCapability.LiveView.LiveViewService')) {
          this.available = false;
          this.unsupported = true;
          this.unavailableCode = 801;
        } else {
          this.available = await liveViewManager.isLiveViewEnabled();
          this.unavailableCode = this.available ? undefined : 1003500004;
        }
      }
      if (!this.available) {
        this.showUnavailableStatus();
        return;
      }
      if (this.dirty) {
        return;
      }
      const desired: LiveViewPresentation | undefined = this.desired;
      if (desired === undefined) {
        this.setStatus('idle');
      } else if (desired.key !== this.displayedKey) {
        const view: liveViewManager.LiveView = await this.build(desired);
        if (this.desired?.key !== desired.key || !this.enabled) {
          return;
        }
        await this.publish(view);
        this.displayedKey = desired.key;
        this.setStatus('active', desired.status);
      }
    } catch (error) {
      this.available = false;
      this.unavailableCode = (error as BusinessError).code;
      this.unsupported = this.unavailableCode === 801;
      if (await this.stop()) {
        this.showUnavailableStatus();
      }
    }
  }

  private showUnavailableStatus(): void {
    const code: number | undefined = this.unavailableCode;
    if (code === 1003500005 || code === 201 || code === 202) {
      this.setStatus('permission_restricted', '当前应用版本未获得实况窗权限，可通过系统通知查看和处理请求。');
    } else if (code === 1003500004) {
      this.setStatus('disabled', '系统当前未为此应用启用实况窗，可通过系统通知查看。');
    } else if (code === 801) {
      this.setStatus('unsupported', '此设备不支持实况窗，可通过系统通知查看。');
    } else {
      this.setStatus('error', '实况窗暂时不可用，可通过系统通知查看。');
    }
  }

  private async build(presentation: LiveViewPresentation): Promise<liveViewManager.LiveView> {
    const open: WantAgent = await presentation.open();
    const safeTitle: string = presentation.title.trim().length > 0 ? presentation.title.trim() : '月引';
    const safeStatus: string = presentation.status.trim().length > 0 ? presentation.status.trim() : '运行中';
    const safeDetail: string = presentation.detail.trim().length > 0 ? presentation.detail.trim() : safeStatus;
    const buttons: liveViewManager.ServiceButton[] = [];
    const decisions: notificationManager.NotificationActionButton[] = await presentation.decisionButtons?.() ?? [];
    for (const decision of decisions) {
      buttons.push({ name: decision.title, clickAction: decision.wantAgent });
    }
    if (buttons.length === 0) {
      buttons.push({ name: '查看', clickAction: open });
    }
    const layout: liveViewManager.LayoutData = {
      layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_DEFAULT,
      serviceButtons: buttons,
      isServiceButtonsDisplayed: buttons.length > 0
    };
    const capsule: liveViewManager.TextCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
      status: 1,
      icon: LIVE_VIEW_CAPSULE_ICON,
      backgroundColor: LIVE_VIEW_CAPSULE_BG,
      title: safeStatus
    };
    const view: liveViewManager.LiveView = {
      id: LIVE_VIEW_ID,
      event: LIVE_VIEW_EVENT,
      isMute: true,
      liveViewData: {
        primary: {
          title: safeTitle,
          content: [{ text: safeDetail }],
          keepTime: 0,
          clickAction: open,
          extensionData: { clickAction: open },
          layoutData: layout
        },
        capsule: capsule
      }
    };
    if (deviceInfo.apiAvailable('26.0.0')) {
      view.lifeCycleMode = liveViewManager.LifeCycleMode.AUTO_STOP_WHEN_APP_TERMINATE;
    }
    return view;
  }

  private async publish(view: liveViewManager.LiveView): Promise<void> {
    let result: liveViewManager.LiveViewResult;
    if (this.displayedKey.length > 0) {
      try {
        result = await liveViewManager.updateLiveView(view);
      } catch (error) {
        const code: number = (error as BusinessError).code;
        if (code !== LIVE_VIEW_NOT_FOUND && code !== LIVE_VIEW_ENDED) {
          throw error as Error;
        }
        result = await liveViewManager.startLiveView(view);
      }
    } else {
      try {
        result = await liveViewManager.startLiveView(view);
      } catch (error) {
        if ((error as BusinessError).code !== 1003500006) {
          throw error as Error;
        }
        result = await liveViewManager.updateLiveView(view);
      }
    }
    if (result.resultCode !== 0) {
      this.displayedKey = 'partial';
      throw new Error('Live View update was incomplete');
    }
  }

  private async stop(): Promise<boolean> {
    if (this.displayedKey.length === 0) {
      return true;
    }
    if (this.stopRetryTimer >= 0 || this.stopAttempts > STOP_RETRY_DELAYS_MS.length) {
      return false;
    }
    const view: liveViewManager.LiveView = {
      id: LIVE_VIEW_ID,
      event: LIVE_VIEW_EVENT,
      liveViewData: {
        primary: { keepTime: 0 },
        capsule: { type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT, status: -1 }
      }
    };
    let code: number;
    try {
      const result: liveViewManager.LiveViewResult = await liveViewManager.stopLiveView(view);
      code = result.resultCode;
    } catch (error) {
      code = (error as BusinessError).code;
    }
    if (code === 0 || code === LIVE_VIEW_NOT_FOUND || code === LIVE_VIEW_ENDED) {
      this.displayedKey = '';
      this.stopPending = false;
      this.resetStopRetries();
      return true;
    }
    this.stopPending = true;
    this.setStatus('error', '暂时无法关闭实况窗，可通过系统通知查看当前会话。');
    const delay: number | undefined = STOP_RETRY_DELAYS_MS[this.stopAttempts];
    this.stopAttempts += 1;
    if (delay !== undefined) {
      this.stopRetryTimer = setTimeout(() => {
        this.stopRetryTimer = -1;
        this.requestSync();
      }, delay);
    }
    return false;
  }

  private resetStopRetries(): void {
    this.stopAttempts = 0;
    if (this.stopRetryTimer >= 0) {
      clearTimeout(this.stopRetryTimer);
      this.stopRetryTimer = -1;
    }
  }
}
