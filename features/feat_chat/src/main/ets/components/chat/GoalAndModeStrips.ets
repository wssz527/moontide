import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize
} from '@kimi/core_design';
import {
  AgentRuntimeState,
  DataSourceProvider,
  GoalControlAction,
  GoalState,
  RemoteSourceSnapshot
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';

@ComponentV2
export struct GoalProgressStrip {
  @Require @Param runtime: AgentRuntimeState;
  @Require @Param sessionId: string;
  @Param hostId: string = '';
  @Param focusRevision: number = 0;
  @Param isDark: boolean = false;
  @Param compactHeight: boolean = false;
  @Param writeEnabled: boolean = true;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private busy: boolean = false;

  @Monitor('sessionId', 'hostId', 'focusRevision')
  onSessionChanged(): void {
    this.busy = false;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private goal(): GoalState | undefined {
    return this.runtime.goal;
  }

  private goalIsVisible(): boolean {
    return this.runtime.goal !== undefined;
  }

  private objectiveText(): string {
    const goal: GoalState | undefined = this.runtime.goal;
    return goal !== undefined ? goal.objective : '';
  }

  private goalStatus(): string {
    const goal: GoalState | undefined = this.runtime.goal;
    return goal !== undefined ? goal.status : 'complete';
  }

  private statusLabel(): string {
    const goal: GoalState | undefined = this.goal();
    if (goal === undefined) {
      return '';
    }
    switch (goal.status) {
      case 'paused':
        return '已暂停';
      case 'blocked':
        return '受阻';
      case 'complete':
        return '已完成';
      default:
        return '推进中';
    }
  }

  private statusColor(): string {
    const goal: GoalState | undefined = this.goal();
    if (goal === undefined) {
      return this.palette().textTertiary;
    }
    if (goal.status === 'complete') {
      return this.palette().successGreen;
    }
    if (goal.status === 'paused' || goal.status === 'blocked') {
      return this.palette().warningAmber;
    }
    return this.palette().accentBlue;
  }

  private doneTodos(): number {
    let done: number = 0;
    for (let i = 0; i < this.runtime.todos.length; i++) {
      if (this.runtime.todos[i].status === 'done') {
        done += 1;
      }
    }
    return done;
  }

  private async control(action: GoalControlAction): Promise<void> {
    if (this.busy || !this.writeEnabled) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.sessionId, this.hostId);
    this.busy = true;
    try {
      await source.source.updateSessionProfile(source.sessionId, { agentConfig: { goalControl: action } }, source.hostId);
    } catch (_err) {
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        try {
          this.getUIContext().getPromptAction().showToast({ message: '目标状态更新失败，请稍后重试' });
        } catch (_toastError) {
          return;
        }
      }
    } finally {
      if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.busy = false;
      }
    }
  }

  @Builder
  private renderControl(label: string, tone: string, fill: ResourceColor, action: GoalControlAction): void {
    Text(label)
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
      .fontColor(tone)
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(fill)
      .enabled(this.writeEnabled && !this.busy)
      .opacity(this.writeEnabled && !this.busy ? 1 : 0.45)
      .onClick(() => {
        void this.control(action);
      })
  }

  build() {
    if (this.goalIsVisible()) {
      Row({ space: 8 }) {
        Row()
          .width(5)
          .height(5)
          .borderRadius(3)
          .backgroundColor(this.statusColor())
        Text('Goal')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
        Text(this.statusLabel())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.statusColor())
        Text(this.objectiveText())
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.runtime.todos.length > 0 && !this.compactHeight) {
          Text(`${this.doneTodos()}/${this.runtime.todos.length}`)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
        }
        if (this.goalStatus() === 'active') {
          this.renderControl('暂停', this.palette().textSecondary, this.palette().surfaceSubtle, 'pause')
        } else if (this.goalStatus() !== 'complete') {
          this.renderControl('继续', this.palette().accentBlue, this.palette().accentBlueSoft, 'resume')
        }
        this.renderControl('取消', this.palette().textTertiary, Color.Transparent, 'cancel')
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
      .borderRadius(KimiRadius.SM)
      .backgroundColor(this.palette().surfaceSubtle)
      .animation({ curve: MotionCurves.springMicro() })
    }
  }
}
