import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  StatusPlaceholderCard
} from '@kimi/core_design';
import {
  ConnectionHealthListener,
  ConnectionHealthState,
  DataSourceProvider,
  describeChannelReadiness,
  getWorkspaceFocusStore,
  InteractionState,
  IRemoteDataSource,
  matchesSourceHost,
  MockDebugScenario,
  QuestionAnswerValue,
  QuestionItem,
  QuestionOption,
  QuestionSingleAnswer,
  RealtimeChannelReadiness,
  RemoteSourceSnapshot,
  WorkspaceFocusStore,
  WsEventListener,
  WsServerFrame
} from '@kimi/core_network';
import { shellSessionTitle, syncWindowSystemBarTheme } from './ShellControls';

const MAX_OPTION_BUTTONS: number = 3;

class MiniWsBridge implements WsEventListener {
  private readonly handler: (frame: WsServerFrame, sourceHostId?: string) => void;

  constructor(handler: (frame: WsServerFrame, sourceHostId?: string) => void) {
    this.handler = handler;
  }

  onFrame(frame: WsServerFrame, sourceHostId?: string): void {
    this.handler(frame, sourceHostId);
  }
}

class MiniHealthBridge implements ConnectionHealthListener {
  private readonly handler: (state: ConnectionHealthState) => void;

  constructor(handler: (state: ConnectionHealthState) => void) {
    this.handler = handler;
  }

  onHealthChanged(state: ConnectionHealthState, _reason?: string): void {
    this.handler(state);
  }
}

@ComponentV2
export struct OuterMiniShell {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private submitting: boolean = false;
  @Local private armedHighRiskId: string = '';
  @Local private question: QuestionItem | undefined = undefined;
  @Local private questionCount: number = 0;
  @Local private questionLoading: boolean = false;
  @Local private questionLoadedInteractionId: string = '';
  @Local private decisionNotice: string = '';
  @Local private wakeProbeInProgress: boolean = false;
  @Local private wakeProbeNotice: string = '';
  @Local private channelCanWrite: boolean = true;
  @Local private channelBlockReason: string = '';

  private wsBridge: MiniWsBridge | undefined = undefined;
  private healthBridge: MiniHealthBridge | undefined = undefined;
  private boundDataSource: IRemoteDataSource | undefined = undefined;
  private disposed: boolean = false;
  private wakeProbeSeq: number = 0;
  private questionLoadSeq: number = 0;
  private questionRevision: number = 0;
  private questionSource?: RemoteSourceSnapshot;
  private armedHighRiskSource?: RemoteSourceSnapshot;

  aboutToAppear(): void {
    this.disposed = false;
    syncWindowSystemBarTheme(this.getUIContext(), this.focus.isDarkTheme());
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    this.boundDataSource = ds;
    this.refreshChannelReadiness();
    const wsBridge: MiniWsBridge = new MiniWsBridge((frame: WsServerFrame, sourceHostId?: string): void => {
      if (!matchesSourceHost(sourceHostId, this.focus.activeHostId)) {
        return;
      }
      if (frame.type === 'interaction') {
        if (frame.sessionId === this.focus.activeSessionId &&
          frame.interaction.interactionId === this.questionLoadedInteractionId &&
          frame.interaction.status !== 'pending') {
          this.questionRevision += 1;
          this.questionLoadSeq += 1;
          this.question = undefined;
          this.questionSource = undefined;
          this.questionLoadedInteractionId = '';
          return;
        }
        void this.loadQuestion();
      }
    });
    this.wsBridge = wsBridge;
    ds.addWsListener(wsBridge);
    const healthBridge: MiniHealthBridge = new MiniHealthBridge((_state: ConnectionHealthState): void => {
      this.refreshChannelReadiness();
      void this.loadQuestion();
    });
    this.healthBridge = healthBridge;
    ds.addConnectionHealthListener(healthBridge);
    void this.loadQuestion();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.resetWakeProbe();
    this.questionRevision += 1;
    this.questionLoadSeq += 1;
    const ds: IRemoteDataSource = this.boundDataSource !== undefined
      ? this.boundDataSource
      : DataSourceProvider.getActiveDataSource();
    if (this.wsBridge !== undefined) {
      ds.removeWsListener(this.wsBridge);
      this.wsBridge = undefined;
    }
    if (this.healthBridge !== undefined) {
      ds.removeConnectionHealthListener(this.healthBridge);
      this.healthBridge = undefined;
    }
    this.boundDataSource = undefined;
  }

  @Monitor(
    'focus.pendingApprovalInteractionId',
    'focus.pendingQuestionInteractionId',
    'focus.realtimeChannelRevision',
    'focus.activeSessionId',
    'focus.activeHostId',
    'focus.activeDeviceId',
    'focus.connectionHealth',
    'focus.lastScenarioEventSeq'
  )
  onFocusStateChanged(monitor: IMonitor): void {
    const sessionChanged: boolean = monitor.dirty.includes('focus.activeSessionId') ||
      monitor.dirty.includes('focus.activeHostId') ||
      monitor.dirty.includes('focus.activeDeviceId') ||
      monitor.dirty.includes('focus.lastScenarioEventSeq');
    if (sessionChanged) {
      this.armedHighRiskId = '';
      this.armedHighRiskSource = undefined;
      this.questionRevision += 1;
      this.questionSource = undefined;
      this.question = undefined;
      this.questionLoadedInteractionId = '';
      this.decisionNotice = '';
      this.resetWakeProbe();
      this.refreshChannelReadiness();
      void this.loadQuestion();
      return;
    }
    if (monitor.dirty.includes('focus.connectionHealth') && this.focus.connectionHealth === ConnectionHealthState.ONLINE) {
      this.resetWakeProbe();
    }
    if (monitor.dirty.includes('focus.pendingApprovalInteractionId')) {
      this.armedHighRiskId = '';
      this.armedHighRiskSource = undefined;
      this.decisionNotice = '';
    }
    if (monitor.dirty.includes('focus.realtimeChannelRevision')) {
      this.refreshChannelReadiness();
    }
    if (monitor.dirty.includes('focus.pendingQuestionInteractionId')) {
      this.questionRevision += 1;
      this.decisionNotice = '';
      void this.loadQuestion();
    }
  }

  private refreshChannelReadiness(): void {
    const deviceId: string = this.focus.activeDeviceId;
    if (deviceId.length === 0) {
      this.channelCanWrite = true;
      this.channelBlockReason = '';
      return;
    }
    const ds: IRemoteDataSource = this.boundDataSource !== undefined
      ? this.boundDataSource
      : DataSourceProvider.getActiveDataSource();
    const readiness: RealtimeChannelReadiness = ds.getRealtimeChannelReadiness(deviceId, this.focus.activeHostId);
    this.channelCanWrite = readiness.canWrite;
    this.channelBlockReason = describeChannelReadiness(readiness);
    if (!this.channelCanWrite) {
      this.armedHighRiskId = '';
      this.armedHighRiskSource = undefined;
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private debugOverlayShown(): boolean {
    return this.focus.debugOverlayVisible && this.focus.isDemoMode;
  }

  private isHighRiskArmed(): boolean {
    return this.focus.pendingApprovalRiskLevel === 'high_risk' &&
      this.armedHighRiskId.length > 0 &&
      this.armedHighRiskId === this.focus.pendingApprovalInteractionId && this.armedHighRiskSource !== undefined &&
      DataSourceProvider.isRemoteSourceCurrent(this.armedHighRiskSource);
  }

  private statusDotColor(): string {
    const pal: KimiColorPalette = this.palette();
    if (this.focus.activeDeviceId.length === 0) {
      return pal.statusNeutral;
    }
    if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
      return pal.warningAmber;
    }
    if (this.focus.connectionHealth !== ConnectionHealthState.ONLINE) {
      return pal.statusNeutral;
    }
    return pal.successGreen;
  }

  private connectionSummary(): string {
    if (this.focus.activeDeviceId.length === 0) {
      return '未选择电脑';
    }
    switch (this.focus.connectionHealth) {
      case ConnectionHealthState.ONLINE:
        return '在线';
      case ConnectionHealthState.HOST_SLEEPING:
        return '电脑休眠';
      case ConnectionHealthState.CONNECTING:
      case ConnectionHealthState.RECONNECTING:
        return '正在连接';
      case ConnectionHealthState.AUTH_EXPIRED:
        return '登录已过期';
      case ConnectionHealthState.RATE_LIMITED:
        return '请求受限';
      default:
        return '连接已断开';
    }
  }

  private sessionSummary(): string {
    if (this.focus.activeSessionId.length === 0) {
      return '展开主屏后选择会话';
    }
    if (this.focus.connectionHealth !== ConnectionHealthState.ONLINE) {
      return '连接恢复后可查看会话进度';
    }
    if (this.focus.liveStreamActive || this.focus.activeTaskId.length > 0) {
      return '会话运行中';
    }
    return this.focus.hasRunningSession ? '电脑有任务在运行' : '会话待命';
  }

  private async loadQuestion(): Promise<void> {
    const seq: number = ++this.questionLoadSeq;
    const revision: number = this.questionRevision;
    if (this.disposed || !this.focus.hasPendingQuestion()) {
      this.question = undefined;
      this.questionSource = undefined;
      this.questionLoadedInteractionId = '';
      this.questionLoading = false;
      return;
    }
    const interactionId: string = this.focus.pendingQuestionInteractionId;
    if (interactionId === this.questionLoadedInteractionId && this.questionSource !== undefined &&
      DataSourceProvider.isRemoteSourceCurrent(this.questionSource)) {
      this.questionLoading = false;
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    this.question = undefined;
    this.questionSource = undefined;
    this.questionLoading = true;
    const current = (): boolean => !this.disposed && this.questionLoadSeq === seq &&
      this.questionRevision === revision && interactionId === this.focus.pendingQuestionInteractionId &&
      DataSourceProvider.isRemoteSourceCurrent(source);
    try {
      const pending: InteractionState[] = await source.source.listPendingInteractions(source.sessionId, source.hostId);
      if (!current()) {
        return;
      }
      const item: InteractionState | undefined = pending.find((entry: InteractionState): boolean =>
        entry.interactionId === interactionId && entry.kind === 'question' && entry.status === 'pending');
      const questions: QuestionItem[] | undefined = item?.questionRequest?.questions;
      this.question = questions?.[0];
      this.questionCount = questions?.length ?? 0;
      if (this.question !== undefined) {
        this.questionSource = source;
        this.questionLoadedInteractionId = interactionId;
      }
    } catch (_err) {
      if (current()) {
        this.decisionNotice = '无法读取问题，请展开主屏后重试。';
      }
    } finally {
      if (this.questionLoadSeq === seq && !this.disposed) {
        this.questionLoading = false;
      }
    }
  }

  private async handleApproval(decision: 'approved' | 'rejected'): Promise<void> {
    if (!this.channelCanWrite) {
      this.decisionNotice = this.channelBlockReason.length > 0
        ? this.channelBlockReason
        : '当前主机实时通道未就绪，暂不可审批。';
      return;
    }
    if (this.submitting || !this.focus.hasPendingApproval() || this.focus.pendingApprovalRiskLevel === 'plan_review') {
      return;
    }
    const interactionId: string = this.focus.pendingApprovalInteractionId;
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    if (decision === 'approved' && this.focus.pendingApprovalRiskLevel === 'high_risk' && !this.isHighRiskArmed()) {
      this.armedHighRiskId = interactionId;
      this.armedHighRiskSource = source;
      return;
    }
    this.submitting = true;
    try {
      await source.source.respondApproval(source.sessionId, interactionId, { kind: 'approval', decision: decision },
        source.hostId);
      if (!this.disposed && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.armedHighRiskId = '';
        this.armedHighRiskSource = undefined;
        this.decisionNotice = decision === 'approved' ? '已批准，等待电脑继续执行。' : '已拒绝该操作。';
      }
    } catch (_err) {
      if (!this.disposed && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.decisionNotice = '审批提交失败，请重试或展开主屏处理。';
      }
    } finally {
      this.submitting = false;
    }
  }

  private isMultiSelectQuestion(): boolean {
    return this.question !== undefined && this.question.multiSelect === true;
  }

  private requiresFullQuestionFlow(): boolean {
    return this.questionCount > 1 || this.isMultiSelectQuestion();
  }

  private choiceOptions(): QuestionOption[] {
    const current: QuestionItem | undefined = this.question;
    if (current === undefined) {
      return [];
    }
    const options: QuestionOption[] = [];
    for (let i = 0; i < current.options.length && i < MAX_OPTION_BUTTONS; i++) {
      options.push(current.options[i]);
    }
    return options;
  }

  private async answerWithOption(option: QuestionOption): Promise<void> {
    if (!this.channelCanWrite) {
      this.decisionNotice = this.channelBlockReason.length > 0
        ? this.channelBlockReason
        : '当前主机实时通道未就绪，暂不可提交。';
      return;
    }
    const current: QuestionItem | undefined = this.question;
    const source: RemoteSourceSnapshot | undefined = this.questionSource;
    const interactionId: string = this.questionLoadedInteractionId;
    if (this.submitting || current === undefined || source === undefined || !current.options.includes(option) ||
      interactionId !== this.focus.pendingQuestionInteractionId || !DataSourceProvider.isRemoteSourceCurrent(source) ||
      this.requiresFullQuestionFlow()) {
      return;
    }
    this.submitting = true;
    try {
      const answers: Record<string, QuestionAnswerValue> = {};
      const answer: QuestionSingleAnswer = { kind: 'single', optionId: option.id };
      answers[current.id] = answer;
      await source.source.respondQuestion(source.sessionId, interactionId, {
        kind: 'question',
        answers: answers,
        method: 'click'
      }, source.hostId);
      if (!this.disposed && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.questionRevision += 1;
        this.questionLoadSeq += 1;
        this.question = undefined;
        this.questionSource = undefined;
        this.questionLoadedInteractionId = '';
        this.decisionNotice = `已选择「${option.label}」。`;
      }
    } catch (_err) {
      if (!this.disposed && DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.decisionNotice = '答复提交失败，请重试或展开主屏回复。';
      }
    } finally {
      this.submitting = false;
    }
  }

  private resetWakeProbe(): void {
    this.wakeProbeSeq += 1;
    this.wakeProbeInProgress = false;
    this.wakeProbeNotice = '';
  }

  private async handleWakeProbe(): Promise<void> {
    if (this.submitting || this.wakeProbeInProgress) {
      return;
    }
    const source: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();
    const seq: number = ++this.wakeProbeSeq;
    this.wakeProbeInProgress = true;
    this.wakeProbeNotice = '';
    let awake: boolean;
    try {
      if (this.focus.isDemoMode) {
        const demo = DataSourceProvider.getDemoDataSource();
        await demo.applyScenario(MockDebugScenario.NORMAL_STREAMING);
        awake = true;
      } else {
        awake = await source.source.checkHealth('');
      }
    } catch (_err) {
      awake = false;
    }
    if (this.disposed || seq !== this.wakeProbeSeq) {
      return;
    }
    this.wakeProbeInProgress = false;
    if (!awake && this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING &&
      DataSourceProvider.isRemoteSourceCurrent(source)) {
      this.wakeProbeNotice = '暂未连上电脑，请唤醒后重试。';
    }
  }

  @Builder
  private renderQuestionCard(): void {
    Column({ space: KimiSpacing.SM }) {
      Text(this.questionLoading ? '正在读取待确认问题…' : 'Agent 提问待确认')
        .fontSize(KimiTypography.BODY)
        .fontWeight(600)
        .fontColor(this.palette().accentBlue)
        .width('100%')

      Text(this.question !== undefined ? this.question.question : this.focus.pendingQuestionSummary)
        .fontSize(KimiTypography.CAPTION)
        .fontColor(this.palette().textPrimary)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.decisionNotice.length > 0) {
        Text(this.decisionNotice)
          .fontSize(KimiTypography.MICRO)
          .fontColor(this.palette().textSecondary)
          .maxLines(2)
          .width('100%')
      }

      if (this.question === undefined) {
        Text('外屏暂未取到问题选项，请在主屏回复，避免误答。')
          .fontSize(KimiTypography.MICRO)
          .fontColor(this.palette().textTertiary)
          .lineHeight(16)
          .width('100%')
      } else if (this.questionCount > 1) {
        Text(`共 ${this.questionCount} 个待确认问题，请在主屏逐题完成答复，避免漏答。`)
          .fontSize(KimiTypography.MICRO)
          .fontColor(this.palette().textTertiary)
          .lineHeight(16)
          .width('100%')
      } else if (this.isMultiSelectQuestion()) {
        Text('该问题需要多选，请在主屏的输入浮卡上方完成答复。')
          .fontSize(KimiTypography.MICRO)
          .fontColor(this.palette().textTertiary)
          .lineHeight(16)
          .width('100%')
      }

      Column({ space: KimiSpacing.XXS }) {
        if (!this.channelCanWrite && this.channelBlockReason.length > 0) {
          Text(this.channelBlockReason)
            .fontSize(KimiTypography.MICRO)
            .fontColor(this.palette().warningAmber)
            .maxLines(2)
            .width('100%')
        }
        ForEach(this.choiceOptions(), (option: QuestionOption) => {
          Text(option.label)
            .fontSize(KimiTypography.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .textAlign(TextAlign.Center)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .padding({ top: 8, bottom: 8 })
            .borderRadius(KimiRadius.MD)
            .backgroundColor(this.palette().surfaceCard)
            .enabled(this.channelCanWrite && !this.submitting && !this.requiresFullQuestionFlow())
            .opacity(!this.channelCanWrite || this.submitting || this.requiresFullQuestionFlow() ? 0.45 : 1)
            .onClick(() => {
              if (!this.channelCanWrite || this.submitting || this.requiresFullQuestionFlow()) {
                return;
              }
              void this.answerWithOption(option);
            })
        }, (option: QuestionOption) => option.id)
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .padding(KimiSpacing.MD)
    .borderRadius(KimiRadius.LG)
    .backgroundColor(this.palette().surfaceSubtle)
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: KimiSpacing.SM }) {
      Row({ space: 6 }) {
        Row()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(this.statusDotColor())
        Text(this.focus.activeDeviceId.length > 0 ? this.focus.activeDeviceName : '电脑')
          .fontSize(KimiTypography.CAPTION)
          .fontWeight(600)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (!this.debugOverlayShown()) {
          Text(this.connectionSummary())
            .fontSize(KimiTypography.MICRO)
            .fontColor(this.palette().textTertiary)
        }
      }
      .width('100%')
      .padding({ right: this.debugOverlayShown() ? 64 : 0 })

      if (this.focus.hasPendingApproval()) {
        Column({ space: KimiSpacing.SM }) {
          Text(this.focus.pendingApprovalRiskLevel === 'high_risk'
            ? '高危命令拦截'
            : (this.focus.pendingApprovalRiskLevel === 'plan_review' ? '计划审阅待确认' : '命令待审批'))
            .fontSize(KimiTypography.BODY)
            .fontWeight(600)
            .fontColor(this.focus.pendingApprovalRiskLevel === 'high_risk'
              ? this.palette().dangerRed
              : this.palette().warningAmber)
            .width('100%')

          Text(`${this.focus.pendingApprovalToolName}: ${this.focus.pendingApprovalCommand}`)
            .fontSize(KimiTypography.CAPTION)
            .fontColor(this.palette().textPrimary)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .lineHeight(18)
            .layoutWeight(1)
            .width('100%')

          if (this.decisionNotice.length > 0 || (!this.channelCanWrite && this.channelBlockReason.length > 0)) {
            Text(this.decisionNotice.length > 0 ? this.decisionNotice : this.channelBlockReason)
              .fontSize(KimiTypography.MICRO)
              .fontColor(this.decisionNotice.length > 0
                ? this.palette().textSecondary
                : this.palette().warningAmber)
              .maxLines(2)
              .width('100%')
          }

          if (this.focus.pendingApprovalRiskLevel === 'plan_review') {
            Text('展开主屏查看计划并作出选择')
              .fontSize(KimiTypography.CAPTION)
              .fontColor(this.palette().textSecondary)
              .width('100%')
          } else {
            Row({ space: KimiSpacing.XS }) {
              Button('拒绝')
                .fontSize(KimiTypography.BODY)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().dangerRed)
                .backgroundColor(this.palette().dangerRedSoft)
                .borderRadius(KimiRadius.MD)
                .height(44)
                .layoutWeight(1)
                .enabled(this.channelCanWrite && !this.submitting)
                .opacity(!this.channelCanWrite || this.submitting ? 0.5 : 1)
                .onClick(() => {
                  void this.handleApproval('rejected');
                })

              Button(this.isHighRiskArmed() ? '再次确认放行' : '批准')
                .fontSize(KimiTypography.BODY)
                .fontWeight(600)
                .fontColor('#FFFFFF')
                .backgroundColor(this.focus.pendingApprovalRiskLevel === 'high_risk'
                  ? this.palette().dangerRed
                  : this.palette().accentBlue)
                .borderRadius(KimiRadius.MD)
                .height(44)
                .layoutWeight(1)
                .enabled(this.channelCanWrite && !this.submitting)
                .opacity(!this.channelCanWrite || this.submitting ? 0.5 : 1)
                .onClick(() => {
                  void this.handleApproval('approved');
                })
            }
            .width('100%')
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding(KimiSpacing.MD)
        .borderRadius(KimiRadius.LG)
        .backgroundColor(this.palette().surfaceSubtle)
      } else if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
        Column({ space: KimiSpacing.XS }) {
          StatusPlaceholderCard({
            title: '电脑休眠中 (504)',
            description: this.focus.connectionHealthReason.length > 0
              ? this.focus.connectionHealthReason
              : '唤醒宿主机后自动恢复连接，也可手动立即探活。',
            tone: 'sleeping_504',
            isDark: this.focus.isDarkTheme(),
            actionLabel: this.wakeProbeInProgress ? '正在探活…' : '重新探活',
            onAction: () => {
              void this.handleWakeProbe();
            }
          })
          if (this.wakeProbeNotice.length > 0) {
            Text(this.wakeProbeNotice)
              .fontSize(KimiTypography.CAPTION)
              .fontColor(this.palette().textSecondary)
              .textAlign(TextAlign.Center)
              .maxLines(1)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.focus.hasPendingQuestion()) {
        this.renderQuestionCard()
      } else {
        Column({ space: KimiSpacing.SM }) {
          Text(shellSessionTitle(this.focus))
            .fontSize(KimiTypography.TITLE_SM)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Text(this.sessionSummary())
            .fontSize(KimiTypography.CAPTION)
            .fontColor(this.palette().textSecondary)
            .width('100%')

          if (this.focus.activeTaskDescription.length > 0 && this.focus.activeTaskId.length > 0) {
            Text(`${this.focus.activeTaskDescription} · ${this.focus.activeTaskProgressPercent}%`)
              .fontSize(KimiTypography.CAPTION)
              .fontColor(this.palette().textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            Progress({ value: this.focus.activeTaskProgressPercent, total: 100, type: ProgressType.Linear })
              .color(this.palette().accentBlue)
              .backgroundColor(this.palette().borderHairline)
              .width('100%')
              .height(6)
          }

          if (this.focus.activeSessionId.length > 0 && this.focus.liveStreamPreviewText.length > 0) {
            Text(this.focus.liveStreamPreviewText)
              .fontSize(KimiTypography.CAPTION)
              .fontColor(this.palette().textSecondary)
              .maxLines(4)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .lineHeight(18)
              .width('100%')
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding(KimiSpacing.MD)
        .borderRadius(KimiRadius.LG)
        .backgroundColor(this.palette().surfaceSubtle)
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      left: KimiSpacing.MD,
      right: KimiSpacing.MD,
      top: Math.max(KimiSpacing.MD, this.bp.topSafeAreaVp * 0.4),
      bottom: Math.max(KimiSpacing.MD, this.bp.bottomSafeAreaVp * 0.4)
    })
    .backgroundColor(this.palette().canvasBg)
  }
}
