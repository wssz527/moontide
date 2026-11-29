import {
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  PressableRow,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight,
  StatusPlaceholderCard
} from '@kimi/core_design';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  AgentRuntimeState,
  DataSourceProvider,
  ConnectionHealthState,
  RealtimeChannelReadiness,
  RemoteSessionSubscription,
  RemoteSourceSnapshot,
  SessionTaskLoadState,
  SessionTasksSnapshot,
  TaskState,
  TodoItemState,
  getWorkspaceFocusStore,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  buildTodoProgress,
  describeChannelReadinessReason,
  describeWorkspaceError,
  resolveToneColor,
  resolveToneSoftColor,
  resolveWorkspaceBlockReason,
  runningTaskCount,
  syncTaskNodes,
  TaskNode,
  TodoProgress,
  todoStatusGlyph,
  todoStatusLabel,
  WorkspaceErrorInfo,
  WorkspaceLiveSignals
} from './WorkspaceModels';
import { WsNoticeCard, WsSkeleton } from './WorkspaceUiKit';

const LOG_VIEWPORT_HEIGHT: number = 210;
const LOG_VIEWPORT_HEIGHT_COMPACT: number = 148;
const LOG_VIEWPORT_HEIGHT_SPLIT: number = 380;
const LOG_VIEWPORT_HEIGHT_SPLIT_COMPACT: number = 240;
const SPLIT_LIST_WIDTH: number = 210;

@ComponentV2
struct TodoRowItem {
  @Param todo: TodoItemState = new TodoItemState();
  @Param isDark: boolean = false;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private toneColor(status: string): string {
    if (status === 'done') {
      return this.palette().successGreen;
    }
    if (status === 'in_progress') {
      return this.palette().warningAmber;
    }
    return this.palette().textTertiary;
  }

  private softColor(status: string): string {
    if (status === 'done') {
      return this.palette().successGreenSoft;
    }
    if (status === 'in_progress') {
      return this.palette().warningAmberSoft;
    }
    return this.palette().surfaceSubtle;
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      if (this.todo.status === 'in_progress') {
        LoadingProgress()
          .width(11)
          .height(11)
          .color(this.palette().warningAmber)
      } else {
        Text(todoStatusGlyph(this.todo.status))
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.toneColor(this.todo.status))
          .width(12)
          .textAlign(TextAlign.Center)
      }

      Text(this.todo.title)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.todo.status === 'done'
          ? this.palette().textTertiary
          : this.palette().textPrimary)
        .decoration({
          type: this.todo.status === 'done' ? TextDecorationType.LineThrough : TextDecorationType.None
        })
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .layoutWeight(1)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Text(todoStatusLabel(this.todo.status))
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.toneColor(this.todo.status))
        .padding({ left: 6, right: 6, top: 1, bottom: 1 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.softColor(this.todo.status))
        .flexShrink(0)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: 3, bottom: 3 })
  }
}

@ComponentV2
struct TaskNodeRowItem {
  @Require @Param node: TaskNode;
  @Param isDark: boolean = false;
  @Param selected: boolean = false;
  @Param expanded: boolean = false;
  @Param progressText: string = '';
  @Param canControl: boolean = true;
  @Param taskLocked: boolean = false;
  @Param stopBusy: boolean = false;
  @Param bgBusy: boolean = false;
  @Param stopArmed: boolean = false;
  @Param onSelectOrToggle?: (node: TaskNode) => void = undefined;
  @Param onOpenSubagent?: (node: TaskNode) => void = undefined;
  @Param onStopTask?: (node: TaskNode) => void = undefined;
  @Param onBackgroundTask?: (node: TaskNode) => void = undefined;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    PressableRow({
      isDark: this.isDark,
      selected: this.selected,
      showSelectionBar: true,
      minHeight: KimiRowHeight.REGULAR,
      horizontalPadding: 6,
      radius: KimiRadiusScale.MEDIUM,
      accessibilityLabel: this.node.description,
      accessibilityHint: this.node.isSubagent ? '查看子代理执行过程' : '查看任务详情与实时日志',
      onTap: () => {
        if (this.node.isSubagent && this.node.childAgentId.length > 0) {
          this.onOpenSubagent?.(this.node);
          return;
        }
        this.onSelectOrToggle?.(this.node);
      }
    }) {
      Column({ space: KimiSpacing.XXS }) {
        Row({ space: KimiSpacing.XS }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(resolveToneColor(this.node.statusTone, this.palette()))

          Text(this.node.isSubagent ? '↳' : '›')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)

          Text(this.node.description)
            .fontSize(scaleFontSize(13, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
            .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.selected
              ? this.palette().textStrong
              : this.palette().textPrimary)
            .layoutWeight(1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')

        Flex({ wrap: FlexWrap.Wrap }) {
          if (this.node.isRunning) {
            LoadingProgress()
              .width(11)
              .height(11)
              .margin({ right: 6, bottom: 3 })
              .color(this.palette().warningAmber)
          }
          Text(this.node.kindLabel)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .margin({ right: 6, bottom: 3 })
          Text(this.node.statusLabel)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(resolveToneColor(this.node.statusTone, this.palette()))
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(resolveToneSoftColor(this.node.statusTone, this.palette()))
            .margin({ right: 6, bottom: 3 })
          if (this.node.durationLabel.length > 0) {
            Text(this.node.durationLabel)
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontFamily('HarmonyOS Sans Mono')
              .fontColor(this.palette().textTertiary)
              .margin({ right: 6, bottom: 3 })
          }
          if (this.node.isRunning) {
            Text(this.progressText)
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .margin({ right: 6, bottom: 3 })
          }
          if (this.node.detached) {
            Text('已转后台')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.palette().surfaceSubtle)
              .margin({ right: 6, bottom: 3 })
          }
        }
        .width('100%')

        if (this.node.isRunning) {
          Row({ space: KimiSpacing.XS }) {
            Text(this.stopBusy ? '停止中…' : (this.stopArmed ? '确认停止' : '停止'))
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().dangerRed)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.palette().dangerRedSoft)
              .enabled(this.canControl && (!this.taskLocked || this.stopBusy))
              .opacity(!this.canControl || (this.taskLocked && !this.stopBusy) ? 0.4 : 1)
              .onClick(() => {
                this.onStopTask?.(this.node);
              })
            if (!this.node.detached) {
              Text(this.bgBusy ? '转后台中…' : '转后台')
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(KimiRadiusScale.PILL)
                .backgroundColor(this.palette().surfaceSubtle)
                .enabled(this.canControl && !this.taskLocked)
                .opacity(!this.canControl || this.taskLocked ? 0.4 : 1)
                .onClick(() => {
                  this.onBackgroundTask?.(this.node);
                })
            }
            Blank()
          }
          .width('100%')
        }

        if (this.node.isSubagent && this.node.childAgentId.length > 0) {
          Row({ space: KimiSpacing.XS }) {
            Text(this.node.childAgentId)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontFamily('HarmonyOS Sans Mono')
              .fontColor(this.palette().textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text('查看过程 ›')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accentLink)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.palette().surfaceSubtle)
              .onClick(() => {
                this.onOpenSubagent?.(this.node);
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        if (this.expanded) {
          Column({ space: KimiSpacing.XXS }) {
            if (this.node.command.length > 0) {
              Text(this.node.command)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                .fontFamily('HarmonyOS Sans Mono')
                .fontColor(this.palette().textSecondary)
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                .borderRadius(KimiRadiusScale.SMALL)
                .backgroundColor(this.palette().canvasBg)
                .width('100%')
            }
            if (this.node.model.length > 0) {
              Text(`${this.node.model} · 思考 ${this.node.thinking.length > 0 ? this.node.thinking : 'off'}`)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontFamily('HarmonyOS Sans Mono')
                .fontColor(this.palette().textTertiary)
            }
            if (this.node.resultSummary.length > 0) {
              Text(this.node.resultSummary)
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
                .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                .width('100%')
            }
            if (this.node.error.length > 0) {
              Text(this.node.error)
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                .fontColor(this.palette().dangerRed)
                .width('100%')
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ top: 2 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: this.node.isSubagent ? 10 : 0,
        top: KimiSpacing.XS,
        bottom: KimiSpacing.XS
      })
    }
  }
}

@ComponentV2
export struct TasksWorkbenchTab {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Param isDark: boolean = false;
  @Param splitMode: boolean = false;
  @Param compactMode: boolean = false;
  @Param isSheetMode: boolean = false;
  @Param bottomReserveVp: number = 16;
  @Param signals: WorkspaceLiveSignals = new WorkspaceLiveSignals();
  @Param refreshSeq: number = 0;

  @Local private tasks: TaskState[] = [];
  @Local private nodes: TaskNode[] = [];
  @Local private todos: TodoItemState[] = [];
  @Local private todosLoaded: boolean = false;
  @Local private todosFailed: boolean = false;
  @Local private todosWaiting: boolean = false;
  @Local private todoError: string = '';
  @Local private taskLoadState: SessionTaskLoadState = 'syncing';
  @Local private listenerConfirmed: boolean = false;
  @Local private channelCanWrite: boolean = true;
  @Local private channelBlockReason: string = '';
  @Local private selectedTaskId: string = '';
  @Local private logText: string = '';
  @Local private expandedTaskIds: string[] = [];
  @Local private loading: boolean = false;
  @Local private sleeping: boolean = false;
  @Local private errorTitle: string = '';
  @Local private errorText: string = '';
  @Local private errorDiag: string = '';
  @Local private accessNotice: string = '';
  @Local private nowMs: number = Date.now();
  @Local private actionTaskId: string = '';
  @Local private actionKind: 'stop' | 'background' | '' = '';
  @Local private armedStopTaskId: string = '';
  @Local private actionNotice: string = '';

  @Local private watchedTaskId: string = '';
  @Local private watchConnecting: boolean = false;
  @Local private watchRecovering: boolean = false;
  @Local private watchError: string = '';
  @Local private outputHasGap: boolean = false;

  private watchRevision: number = 0;
  private watchSnapshot?: RemoteSourceSnapshot;
  private watchTask?: TaskState;
  private logOffset: number = 0;
  private streamRevision: number = 0;
  private runtimeSubscription?: RemoteSessionSubscription;
  private pendingRuntimeSubscription?: Promise<void>;
  private clockTimer: number = -1;
  private readonly logScroller: Scroller = new Scroller();
  private disposed: boolean = false;
  private loadSeq: number = 0;
  private todoSeq: number = 0;

  aboutToAppear(): void {
    this.disposed = false;
    this.refreshChannelReadiness();
    this.clockTimer = setInterval(() => {
      // 没有运行中的任务时无需每秒重算时长，省掉空转刷新。
      if (this.disposed || runningTaskCount(this.nodes) === 0) {
        return;
      }
      this.nowMs = Date.now();
      this.nodes = syncTaskNodes(this.nodes, this.tasks, this.nowMs);
    }, 1000);
    if (this.focus.activeWorkspaceTab !== 'tasks') {
      return;
    }
    void this.reloadAll();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadSeq += 1;
    this.todoSeq += 1;
    if (this.clockTimer >= 0) {
      clearInterval(this.clockTimer);
      this.clockTimer = -1;
    }
    this.releaseTaskWatch();
    this.releaseRuntimeStream();
  }

  // 会话、受控电脑或数据源变化：先按旧会话退订任务流，再清空清单与日志并作废在途请求。
  @Monitor(
    'focus.activeSessionId',
    'focus.activeDeviceId',
    'focus.activeHostId',
    'focus.activeDataSourceMode',
    'focus.remoteFocusRevision'
  )
  onTargetChanged(): void {
    this.releaseTaskWatch();
    this.releaseRuntimeStream();
    this.loadSeq += 1;
    this.todoSeq += 1;
    this.resetAllState();
    this.refreshChannelReadiness();
    if (this.focus.activeWorkspaceTab === 'tasks') {
      void this.reloadAll();
    }
  }

  private resetAllState(): void {
    this.tasks = [];
    this.nodes = [];
    this.todos = [];
    this.todosLoaded = false;
    this.todosFailed = false;
    this.todosWaiting = false;
    this.todoError = '';
    this.taskLoadState = 'syncing';
    this.listenerConfirmed = false;
    this.selectedTaskId = '';
    this.clearLog();
    this.actionTaskId = '';
    this.actionKind = '';
    this.expandedTaskIds = [];
    this.errorTitle = '';
    this.errorText = '';
    this.errorDiag = '';
    this.loading = false;
    this.armedStopTaskId = '';
    this.actionNotice = '';
  }

  @Monitor('focus.activeWorkspaceTab')
  onTabChanged(): void {
    if (this.focus.activeWorkspaceTab === 'tasks') {
      this.refreshChannelReadiness();
      void this.reloadAll();
    } else {
      this.releaseTaskWatch();
      this.releaseRuntimeStream();
      this.loadSeq += 1;
      this.todoSeq += 1;
      this.loading = false;
    }
  }

  @Monitor('focus.realtimeChannelRevision')
  onRealtimeChannelChanged(): void {
    this.refreshChannelReadiness();
    if (!this.channelCanWrite && this.watchTask !== undefined) {
      this.watchRecovering = true;
    }
    if (this.disposed || this.focus.activeWorkspaceTab !== 'tasks' || this.accessBlockReason().length > 0) {
      return;
    }
    void this.reloadTasks();
  }

  @Monitor('focus.lastScenarioEventSeq')
  onScenarioEvent(): void {
    this.releaseTaskWatch();
    this.loadSeq += 1;
    this.todoSeq += 1;
    this.resetAllState();
    this.refreshChannelReadiness();
    if (!this.disposed && this.focus.activeWorkspaceTab === 'tasks') {
      void this.reloadAll();
    }
  }

  @Monitor('focus.connectionHealth')
  onConnectionChanged(): void {
    this.refreshChannelReadiness();
    if (this.focus.activeWorkspaceTab !== 'tasks' || this.focus.activeHostId.length > 0) {
      return;
    }
    if (this.focus.connectionHealth === ConnectionHealthState.RECONNECTING && this.watchTask !== undefined) {
      this.watchRecovering = true;
    } else if (this.focus.connectionHealth === ConnectionHealthState.ONLINE && this.watchTask === undefined) {
      void this.reloadAll();
    }
  }

  @Monitor('signals.connectionReadySeq')
  onConnectionReady(): void {
    this.refreshChannelReadiness();
    const snapshot: RemoteSourceSnapshot | undefined = this.watchSnapshot;
    const task: TaskState | undefined = this.watchTask;
    if (snapshot !== undefined && task !== undefined && this.isActiveSource(snapshot)) {
      this.watchRecovering = false;
      void this.refreshOutput(snapshot, task, this.watchRevision);
    }
    if (!this.disposed && this.focus.activeWorkspaceTab === 'tasks' && this.accessBlockReason().length === 0) {
      void this.reloadTasks();
    }
  }

  @Monitor('signals.taskListSeq')
  onTaskListFrame(): void {
    if (this.focus.activeWorkspaceTab !== 'tasks') {
      return;
    }
    void this.reloadTasks();
  }

  @Monitor('signals.taskSeq')
  onTaskChanged(): void {
    if (this.focus.activeWorkspaceTab !== 'tasks') {
      return;
    }
    void this.reloadTasks();
  }

  @Monitor('signals.todoSeq')
  onTodoFrame(): void {
    if (this.disposed || this.focus.activeWorkspaceTab !== 'tasks' || this.accessNotice.length > 0) {
      return;
    }
    this.mergeTodos(this.signals.todoItems);
    this.todosWaiting = false;
    this.todosLoaded = true;
    this.todosFailed = false;
    this.todoError = '';
    this.syncFocusTaskSummary();
  }

  @Monitor('refreshSeq')
  onRefreshRequested(): void {
    if (this.focus.activeWorkspaceTab !== 'tasks') {
      return;
    }
    void this.reloadAll();
  }

  @Monitor('signals.taskOutputSeq')
  onTaskOutputFrame(): void {
    const snapshot: RemoteSourceSnapshot | undefined = this.watchSnapshot;
    const task: TaskState | undefined = this.watchTask;
    if (snapshot === undefined || task === undefined || this.signals.outputTaskId !== task.taskId ||
      this.signals.outputAgentId !== task.agentId) {
      return;
    }
    void this.refreshOutput(snapshot, task, this.watchRevision);
  }

  private refreshChannelReadiness(snapshot?: RemoteSourceSnapshot): void {
    const deviceId: string = snapshot !== undefined ? snapshot.deviceId : this.focus.activeDeviceId;
    const hostId: string = snapshot !== undefined ? snapshot.hostId : this.focus.activeHostId;
    if (deviceId.length === 0) {
      this.channelCanWrite = true;
      this.channelBlockReason = '';
      return;
    }
    const source = snapshot !== undefined ? snapshot.source : DataSourceProvider.getActiveDataSource();
    const readiness: RealtimeChannelReadiness = source.getRealtimeChannelReadiness(deviceId, hostId);
    this.channelCanWrite = readiness.canWrite;
    this.channelBlockReason = describeChannelReadinessReason(readiness);
    if (!this.channelCanWrite) {
      this.armedStopTaskId = '';
    }
  }

  private async refreshOutput(snapshot: RemoteSourceSnapshot, task: TaskState, revision: number): Promise<void> {
    try {
      const taskSnap: SessionTasksSnapshot = await snapshot.source.getSessionTasksSnapshot(snapshot.sessionId,
        task.agentId, snapshot.hostId);
      if (!this.isCurrentWatch(revision, snapshot, task)) {
        return;
      }
      this.taskLoadState = taskSnap.state;
      this.listenerConfirmed = taskSnap.listenerConfirmed;
      const cached: TaskState | undefined = taskSnap.tasks.find((entry: TaskState): boolean =>
        entry.taskId === task.taskId);
      if (cached !== undefined) {
        this.applyOutput(cached);
      }
    } catch (_err) {
      return;
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private accessBlockReason(): string {
    return resolveWorkspaceBlockReason(
      DataSourceProvider.getRemoteAccessState(),
      this.focus.remoteAccessState,
      this.focus.activeSessionId
    );
  }

  private async reloadAll(): Promise<void> {
    const block: string = this.accessBlockReason();
    this.accessNotice = block;
    if (block.length > 0) {
      this.releaseTaskWatch();
      this.releaseRuntimeStream();
      this.loadSeq += 1;
      this.todoSeq += 1;
      this.resetAllState();
      return;
    }
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    await this.loadTodos(snapshot);
    if (this.isActiveSource(snapshot)) {
      await this.reloadTasks(snapshot);
    }
  }

  private async loadTodos(snapshot: RemoteSourceSnapshot =
    DataSourceProvider.captureRemoteSource(this.focus.activeSessionId, this.focus.activeHostId)): Promise<void> {
    if (!this.isActiveSource(snapshot)) {
      return;
    }
    const seq: number = this.todoSeq + 1;
    this.todoSeq = seq;
    const demo: boolean = snapshot.mode === 'mock_demo';
    await this.ensureRuntimeStream(snapshot);
    if (!this.isLatestTodo(seq, snapshot)) {
      return;
    }
    try {
      const runtime: AgentRuntimeState = await snapshot.source.getAgentRuntimeSnapshot(snapshot.sessionId, 'main',
        snapshot.hostId);
      if (!this.isLatestTodo(seq, snapshot)) {
        return;
      }
      const items: TodoItemState[] = [];
      for (let i = 0; i < runtime.todos.length; i++) {
        const source: TodoItemState = runtime.todos[i];
        const copy: TodoItemState = new TodoItemState();
        copy.title = source.title;
        copy.status = source.status;
        items.push(copy);
      }
      this.mergeTodos(items);
      this.todosFailed = false;
      this.todoError = '';
      this.sleeping = false;
      if (demo || runtime.todos.length > 0 || this.taskLoadState !== 'syncing') {
        this.todosWaiting = false;
        this.todosLoaded = true;
      } else {
        this.todosWaiting = true;
        this.todosLoaded = false;
      }
      this.syncFocusTaskSummary();
    } catch (err) {
      if (!this.isLatestTodo(seq, snapshot)) {
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(err, '任务清单读取失败', '请稍后重试。');
      this.todosWaiting = false;
      this.todosLoaded = false;
      if (info.kind === 'sleeping') {
        this.sleeping = true;
        this.todosFailed = false;
        this.todoError = '';
      } else {
        this.todosFailed = true;
        this.todoError = info.description.length > 0 ? info.description : '请稍后重试。';
      }
    }
  }

  // Repeat 行按 index+title 复用，原地更新同一对象才能触发 @Trace 状态刷新。
  private mergeTodos(next: TodoItemState[]): void {
    const merged: TodoItemState[] = [];
    for (let i = 0; i < next.length; i++) {
      const incoming: TodoItemState = next[i];
      const existing: TodoItemState | undefined = i < this.todos.length ? this.todos[i] : undefined;
      if (existing !== undefined && existing.title === incoming.title) {
        existing.status = incoming.status;
        merged.push(existing);
      } else {
        merged.push(incoming);
      }
    }
    this.todos = merged;
  }

  private isActiveSource(snapshot: RemoteSourceSnapshot): boolean {
    return !this.disposed && this.focus.activeWorkspaceTab === 'tasks' &&
      DataSourceProvider.isRemoteSourceCurrent(snapshot);
  }

  private isLatestTodo(seq: number, snapshot: RemoteSourceSnapshot): boolean {
    return seq === this.todoSeq && this.isActiveSource(snapshot);
  }

  private async ensureRuntimeStream(snapshot: RemoteSourceSnapshot): Promise<void> {
    if (snapshot.mode === 'mock_demo' || this.runtimeSubscription !== undefined) {
      return;
    }
    if (this.pendingRuntimeSubscription === undefined) {
      this.pendingRuntimeSubscription = this.retainRuntimeStream(snapshot, this.streamRevision);
    }
    await this.pendingRuntimeSubscription;
  }

  private async retainRuntimeStream(snapshot: RemoteSourceSnapshot, revision: number): Promise<void> {
    try {
      const handle: RemoteSessionSubscription = await DataSourceProvider.retainSessionSubscription(snapshot, ['main']);
      if (revision !== this.streamRevision || !this.isActiveSource(snapshot)) {
        void handle.release().catch(() => undefined);
        return;
      }
      this.runtimeSubscription = handle;
    } catch (_err) {
      return;
    } finally {
      if (revision === this.streamRevision) {
        this.pendingRuntimeSubscription = undefined;
      }
    }
  }

  private releaseRuntimeStream(): void {
    this.streamRevision += 1;
    this.pendingRuntimeSubscription = undefined;
    const handle: RemoteSessionSubscription | undefined = this.runtimeSubscription;
    this.runtimeSubscription = undefined;
    if (handle !== undefined) {
      void handle.release().catch(() => undefined);
    }
  }

  private async reloadTasks(snapshot: RemoteSourceSnapshot =
    DataSourceProvider.captureRemoteSource(this.focus.activeSessionId, this.focus.activeHostId)): Promise<void> {
    if (!this.isActiveSource(snapshot)) {
      return;
    }
    const seq: number = ++this.loadSeq;
    const block: string = this.accessBlockReason();
    this.accessNotice = block;
    if (block.length > 0) {
      return;
    }
    this.loading = true;
    this.refreshChannelReadiness(snapshot);
    try {
      const taskSnap: SessionTasksSnapshot = await snapshot.source.getSessionTasksSnapshot(snapshot.sessionId,
        'main', snapshot.hostId);
      if (!this.isLatestLoad(seq, snapshot)) {
        return;
      }
      this.taskLoadState = taskSnap.state;
      this.listenerConfirmed = taskSnap.listenerConfirmed;
      if (taskSnap.state !== 'syncing' && this.todosWaiting) {
        this.todosWaiting = false;
        this.todosLoaded = true;
      }
      const list: TaskState[] = taskSnap.tasks;
      this.sleeping = false;
      this.errorTitle = '';
      this.errorText = '';
      this.errorDiag = '';

      if (taskSnap.state === 'unsupported') {
        this.releaseTaskWatch();
        this.tasks = [];
        this.nodes = [];
        this.selectedTaskId = '';
        this.clearLog();
        return;
      }

      if (taskSnap.state === 'disconnected') {
        this.releaseTaskWatch();
        this.tasks = list;
        this.nowMs = Date.now();
        this.nodes = syncTaskNodes(this.nodes, list, this.nowMs);
        if (list.length === 0) {
          this.selectedTaskId = '';
          this.clearLog();
        }
        return;
      }

      if (taskSnap.state === 'syncing') {
        if (list.length > 0) {
          this.tasks = list;
          this.nowMs = Date.now();
          this.nodes = syncTaskNodes(this.nodes, list, this.nowMs);
        } else {
          this.releaseTaskWatch();
          this.tasks = [];
          this.nodes = [];
          this.selectedTaskId = '';
          this.clearLog();
        }
        return;
      }

      this.tasks = list;
      this.nowMs = Date.now();
      // 复用已有节点并原地写入，让时长与「转后台」等状态即时反映。
      this.nodes = syncTaskNodes(this.nodes, list, this.nowMs);

      if (taskSnap.state === 'ready_empty' || list.length === 0) {
        this.releaseTaskWatch();
        this.selectedTaskId = '';
        this.clearLog();
        this.syncFocusTaskSummary();
        return;
      }

      if (this.selectedTaskId.length === 0) {
        const running: TaskNode | undefined = this.firstRunningNode();
        if (running !== undefined) {
          await this.selectTask(running.taskId);
        } else if (list.length > 0) {
          await this.selectTask(list[0].taskId);
        }
      } else if (this.taskById(this.selectedTaskId) === undefined) {
        await this.selectTask(list.length > 0 ? list[0].taskId : '');
      } else {
        const task: TaskState | undefined = this.taskById(this.selectedTaskId);
        if (task !== undefined) {
          this.applyOutput(task);
          await this.ensureTaskWatch(snapshot);
        }
      }
      if (!this.isLatestLoad(seq, snapshot)) {
        return;
      }
      this.syncFocusTaskSummary();
    } catch (err) {
      if (!this.isLatestLoad(seq, snapshot)) {
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(
        err,
        '任务列表读取失败',
        '请确认电脑在线后重试。'
      );
      if (info.kind === 'sleeping') {
        this.sleeping = true;
      } else {
        this.sleeping = false;
        this.errorTitle = info.title;
        this.errorText = info.description;
        this.errorDiag = info.diagnosticCode;
      }
    } finally {
      if (this.isLatestLoad(seq, snapshot)) {
        this.loading = false;
      }
    }
  }

  private isLatestLoad(seq: number, snapshot: RemoteSourceSnapshot): boolean {
    return seq === this.loadSeq && this.isActiveSource(snapshot);
  }

  private syncFocusTaskSummary(): void {
    const progress: TodoProgress = buildTodoProgress(this.todos);
    if (progress.total > 0) {
      // 有任务清单时以清单进度为准，外屏盯盘与顶栏进度都随之对齐。
      this.focus.activeTaskProgressPercent = progress.percent;
      this.focus.activeTaskDescription = progress.currentTitle.length > 0
        ? progress.currentTitle
        : progress.summary;
      this.focus.activeTaskId = this.selectedTaskId;
      return;
    }
    const target: TaskNode | undefined = this.nodeById(this.selectedTaskId);
    if (target === undefined) {
      return;
    }
    this.focus.activeTaskId = target.taskId;
    this.focus.activeTaskDescription = target.description;
    if (this.tasks.length > 0) {
      const running: number = runningTaskCount(this.nodes);
      const total: number = this.tasks.length;
      const done: number = total - running;
      this.focus.activeTaskProgressPercent = total === 0 ? 0 : Math.round((done / total) * 100);
    }
  }

  private nodeById(taskId: string): TaskNode | undefined {
    for (let i = 0; i < this.nodes.length; i++) {
      if (this.nodes[i].taskId === taskId) {
        return this.nodes[i];
      }
    }
    return undefined;
  }

  private taskById(taskId: string): TaskState | undefined {
    for (let i = 0; i < this.tasks.length; i++) {
      if (this.tasks[i].taskId === taskId) {
        return this.tasks[i];
      }
    }
    return undefined;
  }

  private firstRunningNode(): TaskNode | undefined {
    for (let i = 0; i < this.nodes.length; i++) {
      if (this.nodes[i].isRunning) {
        return this.nodes[i];
      }
    }
    return undefined;
  }

  private async selectTask(taskId: string): Promise<void> {
    if (this.selectedTaskId !== taskId) {
      this.releaseTaskWatch();
      this.selectedTaskId = taskId;
      this.clearLog();
    }
    const task: TaskState | undefined = this.taskById(taskId);
    if (task === undefined) {
      return;
    }
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    this.applyOutput(task);
    await this.ensureTaskWatch(snapshot);
  }

  private async ensureTaskWatch(snapshot: RemoteSourceSnapshot): Promise<void> {
    const task: TaskState | undefined = this.taskById(this.selectedTaskId);
    if (task === undefined || !this.isActiveSource(snapshot) || this.watchTask !== undefined ||
      this.taskLoadState === 'unsupported' || this.taskLoadState === 'disconnected' || !this.channelCanWrite) {
      return;
    }
    const revision: number = ++this.watchRevision;
    this.watchSnapshot = snapshot;
    this.watchTask = task;
    this.watchConnecting = true;
    this.watchError = '';
    try {
      const output: TaskState = await snapshot.source.watchTaskOutput(snapshot.sessionId, task.agentId, task.taskId,
        this.logOffset, undefined, snapshot.hostId);
      if (!this.isCurrentWatch(revision, snapshot, task)) {
        return;
      }
      this.watchedTaskId = task.taskId;
      this.applyOutput(output);
    } catch (_err) {
      if (this.isCurrentWatch(revision, snapshot, task)) {
        void snapshot.source.unwatchTaskOutput(snapshot.sessionId, task.agentId, task.taskId, snapshot.hostId)
          .catch(() => undefined);
        this.watchSnapshot = undefined;
        this.watchTask = undefined;
        this.watchRecovering = false;
        this.watchError = '暂时无法连接任务日志，可点按重试。';
      }
    } finally {
      if (revision === this.watchRevision) {
        this.watchConnecting = false;
      }
    }
  }

  private isCurrentWatch(revision: number, snapshot: RemoteSourceSnapshot, task: TaskState): boolean {
    return revision === this.watchRevision && this.selectedTaskId === task.taskId && this.isActiveSource(snapshot);
  }

  private releaseTaskWatch(): void {
    const snapshot: RemoteSourceSnapshot | undefined = this.watchSnapshot;
    const task: TaskState | undefined = this.watchTask;
    this.watchRevision += 1;
    this.watchSnapshot = undefined;
    this.watchTask = undefined;
    this.watchedTaskId = '';
    this.watchConnecting = false;
    this.watchRecovering = false;
    this.watchError = '';
    if (snapshot !== undefined && task !== undefined && DataSourceProvider.isRemoteSourceCurrent(snapshot, false)) {
      void snapshot.source.unwatchTaskOutput(snapshot.sessionId, task.agentId, task.taskId, snapshot.hostId)
        .catch(() => undefined);
    }
  }

  private clearLog(): void {
    this.logText = '';
    this.logOffset = 0;
    this.outputHasGap = false;
  }

  private applyOutput(task: TaskState): void {
    this.outputHasGap = this.outputHasGap || task.outputHasGap;
    if (task.outputOffset < this.logOffset || task.outputText.length === 0) {
      return;
    }
    this.logOffset = task.outputOffset;
    if (task.outputText !== this.logText) {
      this.logText = task.outputText;
      this.logScroller.scrollEdge(Edge.Bottom);
    }
  }

  private connectionLabel(): string {
    if (this.taskLoadState === 'unsupported') {
      return '当前版本不支持';
    }
    if (!this.channelCanWrite || this.taskLoadState === 'disconnected') {
      return '实时通道未连接';
    }
    if (this.watchRecovering) {
      return '正在重连…';
    }
    if (this.watchConnecting) {
      return '连接中…';
    }
    if (this.logConnected()) {
      return '实时流已连接';
    }
    if (this.watchedTaskId.length > 0 && !this.listenerConfirmed) {
      return '等待监听确认…';
    }
    return '实时流未连接';
  }

  private logConnected(): boolean {
    return this.watchedTaskId.length > 0 && this.listenerConfirmed && this.channelCanWrite &&
      this.taskLoadState === 'ready' && !this.watchRecovering;
  }

  private canControlTasks(): boolean {
    return this.channelCanWrite && this.taskLoadState === 'ready';
  }

  private toggleExpanded(taskId: string): void {
    const next: string[] = [];
    let removed: boolean = false;
    for (let i = 0; i < this.expandedTaskIds.length; i++) {
      if (this.expandedTaskIds[i] === taskId) {
        removed = true;
      } else {
        next.push(this.expandedTaskIds[i]);
      }
    }
    if (!removed) {
      next.push(taskId);
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.expandedTaskIds = next;
    });
  }

  private isExpanded(taskId: string): boolean {
    return this.expandedTaskIds.indexOf(taskId) >= 0;
  }

  private isTaskBusy(taskId: string, kind: 'stop' | 'background'): boolean {
    return this.actionTaskId === taskId && this.actionKind === kind;
  }

  private isTaskLocked(): boolean {
    return this.actionTaskId.length > 0;
  }

  private async stopTask(node: TaskNode): Promise<void> {
    if (!this.canControlTasks()) {
      this.actionNotice = this.channelBlockReason.length > 0
        ? this.channelBlockReason
        : '当前主机实时通道未就绪，暂不可停止任务。';
      return;
    }
    if (this.isTaskLocked()) {
      return;
    }
    // 停止不可逆：首次点击只进入待确认，第二次才真正下发，避免误触中断长任务。
    if (this.armedStopTaskId !== node.taskId) {
      this.armedStopTaskId = node.taskId;
      this.actionNotice = '点按「确认停止」将终止该任务。';
      return;
    }
    this.actionTaskId = node.taskId;
    this.actionKind = 'stop';
    this.actionNotice = '';
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    const ownerAgentId: string = node.agentId.length > 0 ? node.agentId : 'main';
    try {
      await snapshot.source.stopTask(snapshot.sessionId, ownerAgentId, node.taskId, snapshot.hostId);
      if (!this.isCurrentAction(snapshot)) {
        return;
      }
      this.actionNotice = '已请求停止，等待远端回收。';
      this.armedStopTaskId = '';
      await this.reloadTasks(snapshot);
    } catch (err) {
      if (!this.isCurrentAction(snapshot)) {
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(err, '停止失败', '请确认电脑连接后重试。');
      if (info.kind === 'sleeping') {
        this.sleeping = true;
        this.actionNotice = '';
      } else {
        this.actionNotice = `${info.title}：${info.description}`;
      }
    } finally {
      if (this.isCurrentAction(snapshot)) {
        this.actionTaskId = '';
        this.actionKind = '';
      }
    }
  }

  private async backgroundTask(node: TaskNode): Promise<void> {
    if (!this.canControlTasks()) {
      this.actionNotice = this.channelBlockReason.length > 0
        ? this.channelBlockReason
        : '当前主机实时通道未就绪，暂不可转后台。';
      return;
    }
    if (this.isTaskLocked()) {
      return;
    }
    this.actionTaskId = node.taskId;
    this.actionKind = 'background';
    this.actionNotice = '';
    this.armedStopTaskId = '';
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    const ownerAgentId: string = node.agentId.length > 0 ? node.agentId : 'main';
    try {
      await snapshot.source.backgroundTask(snapshot.sessionId, ownerAgentId, node.taskId, snapshot.hostId);
      if (!this.isCurrentAction(snapshot)) {
        return;
      }
      this.actionNotice = '任务已转为后台运行，输出仍在持续记录。';
      await this.reloadTasks(snapshot);
    } catch (err) {
      if (!this.isCurrentAction(snapshot)) {
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(err, '转后台失败', '请稍后重试。');
      if (info.kind === 'sleeping') {
        this.sleeping = true;
        this.actionNotice = '';
      } else {
        this.actionNotice = `${info.title}：${info.description}`;
      }
    } finally {
      if (this.isCurrentAction(snapshot)) {
        this.actionTaskId = '';
        this.actionKind = '';
      }
    }
  }

  private isCurrentAction(snapshot: RemoteSourceSnapshot): boolean {
    return !this.disposed && DataSourceProvider.isRemoteSourceCurrent(snapshot);
  }

  private copyLog(): void {
    if (this.logText.length === 0) {
      return;
    }
    if (!canIUse('SystemCapability.MiscServices.Pasteboard')) {
      this.actionNotice = '当前设备不支持剪贴板，可长按日志手动选择。';
      return;
    }
    try {
      const data: pasteboard.PasteData =
        pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.logText);
      pasteboard.getSystemPasteboard().setData(data)
        .then(() => {
          if (!this.disposed) {
            this.actionNotice = `已复制 ${this.logLineCount()} 行日志到剪贴板。`;
          }
        })
        .catch(() => {
          if (!this.disposed) {
            this.actionNotice = '日志复制失败，可长按日志手动选择。';
          }
        });
    } catch (_err) {
      this.actionNotice = '日志复制不可用，可长按日志手动选择。';
    }
  }

  private todoProgress(): TodoProgress {
    return buildTodoProgress(this.todos);
  }

  private taskSummary(): string {
    if (this.taskLoadState === 'unsupported') {
      return '当前版本不支持任务流';
    }
    if (this.taskLoadState === 'disconnected') {
      return '实时通道未连接';
    }
    if (this.taskLoadState === 'syncing') {
      return '正在同步任务…';
    }
    const running: number = runningTaskCount(this.nodes);
    if (this.tasks.length === 0) {
      return '暂无后台任务';
    }
    return running > 0 ? `${running} 个运行中 · 共 ${this.tasks.length} 个` : `全部结束 · 共 ${this.tasks.length} 个`;
  }

  private headerSummary(): string {
    const progress: TodoProgress = this.todoProgress();
    const todoPart: string = progress.total > 0 ? `清单 ${progress.done}/${progress.total}` : '暂无清单';
    return `${todoPart} · ${this.taskSummary()}`;
  }

  private isEmptyOverall(): boolean {
    return this.taskLoadState === 'ready_empty' && this.todos.length === 0 && this.nodes.length === 0 &&
      !this.loading && !this.todosWaiting && this.todosLoaded;
  }

  private progressLabel(node: TaskNode): string {
    if (node.isSubagent) {
      return node.statusLabel === '挂起' ? '已挂起等待' : '子代理执行中';
    }
    const task: TaskState | undefined = this.taskById(node.taskId);
    if (task === undefined) {
      return '执行中';
    }
    const lines: number = this.logLineCountOf(task.outputText);
    return lines > 0 ? `已输出 ${lines} 行` : '等待输出';
  }

  private logLineCountOf(text: string): number {
    if (text.length === 0) {
      return 0;
    }
    return text.split('\n').length;
  }

  private logViewportHeight(): number {
    // 分栏时日志独占右列，可放宽到更接近整列高度；非分栏仍保留上限，避免挤掉任务列表。
    if (this.splitMode) {
      return this.compactMode ? LOG_VIEWPORT_HEIGHT_SPLIT_COMPACT : LOG_VIEWPORT_HEIGHT_SPLIT;
    }
    return this.compactMode ? LOG_VIEWPORT_HEIGHT_COMPACT : LOG_VIEWPORT_HEIGHT;
  }

  private logLineCount(): number {
    if (this.logText.length === 0) {
      return 0;
    }
    return this.logText.split('\n').length;
  }

  @Builder
  private renderTodoSection(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Text('当前会话任务清单')
          .fontSize(scaleFontSize(13, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
        Blank()
        Text(this.todoProgress().summary)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      if (this.todos.length > 0) {
        Progress({
          value: this.todoProgress().done,
          total: this.todos.length,
          type: ProgressType.Linear
        })
          .width('100%')
          .height(4)
          .color(this.palette().progressFill)
          .backgroundColor(this.palette().progressTrack)

        Repeat(this.todos)
          .each((repeatItem: RepeatItem<TodoItemState>) => {
            TodoRowItem({ todo: repeatItem.item, isDark: this.isDark })
          })
          .key((todo: TodoItemState, index: number) => `${index}-${todo.title}`)
      } else if (this.todosFailed) {
        Column({ space: 2 }) {
          Text('任务清单读取失败。')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().dangerRed)
            .width('100%')
          Text(this.todoError.length > 0 ? `${this.todoError} 点按重试` : '点按重试')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
            .width('100%')
            .onClick(() => {
              void this.loadTodos();
            })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      } else {
        Text(this.todosLoaded
          ? '本次会话中 AI 还没有创建任务清单（TodoList）。'
          : (this.todosWaiting ? '任务清单同步中，等待远端首批数据…' : '任务清单读取中…'))
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.SM)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderTaskSection(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Text('子代理与后台任务')
          .fontSize(scaleFontSize(13, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
        Blank()
        Text(this.taskSummary())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      Column({ space: 1 }) {
        if (this.taskLoadState === 'unsupported') {
          Column({ space: KimiSpacing.XXS }) {
            Text('当前电脑端版本不支持后台任务与实时日志')
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textSecondary)
              .width('100%')
            Text('请升级电脑端 Kimi Code 后使用此功能。')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
              .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(KimiSpacing.SM)
          .borderRadius(KimiRadius.SM)
          .backgroundColor(this.palette().surfaceSubtle)
        } else if (this.taskLoadState === 'disconnected') {
          Column({ space: KimiSpacing.XS }) {
            Text('当前主机实时通道未连接')
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().warningAmber)
              .width('100%')
            Text(this.channelBlockReason.length > 0
              ? this.channelBlockReason
              : '实时通道恢复后将自动同步后台任务与日志流。')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
              .width('100%')
            Text('重新检查')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accentLink)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.palette().canvasBg)
              .onClick(() => {
                void this.reloadAll();
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(KimiSpacing.SM)
          .borderRadius(KimiRadius.SM)
          .backgroundColor(this.palette().surfaceSubtle)
        } else if (this.nodes.length === 0) {
          if (this.loading || this.taskLoadState === 'syncing') {
            WsSkeleton({ isDark: this.isDark, label: '正在同步后台任务…', dense: true })
          } else {
            Column({ space: KimiSpacing.XXS }) {
              Text('当前会话还没有产生后台 Shell 或子代理任务。')
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
                .width('100%')
              Text('让 AI 运行命令或派发子代理后，这里会显示实时状态与日志入口。')
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                .fontColor(this.palette().textTertiary)
                .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(KimiSpacing.SM)
          }
        } else {
          if (!this.channelCanWrite && this.channelBlockReason.length > 0) {
            Text(this.channelBlockReason)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().warningAmber)
              .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
              .width('100%')
              .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 5, bottom: 5 })
              .borderRadius(KimiRadius.XS)
              .backgroundColor(this.palette().warningAmberSoft)
              .margin({ bottom: KimiSpacing.XXS })
          }
          Repeat(this.nodes)
            .each((repeatItem: RepeatItem<TaskNode>) => {
              TaskNodeRowItem({
                node: repeatItem.item,
                isDark: this.isDark,
                selected: this.selectedTaskId === repeatItem.item.taskId,
                expanded: this.isExpanded(repeatItem.item.taskId),
                progressText: this.progressLabel(repeatItem.item),
                canControl: this.canControlTasks(),
                taskLocked: this.isTaskLocked(),
                stopBusy: this.isTaskBusy(repeatItem.item.taskId, 'stop'),
                bgBusy: this.isTaskBusy(repeatItem.item.taskId, 'background'),
                stopArmed: this.armedStopTaskId === repeatItem.item.taskId,
                onSelectOrToggle: (target: TaskNode) => {
                  if (this.selectedTaskId === target.taskId) {
                    this.toggleExpanded(target.taskId);
                    return;
                  }
                  void this.selectTask(target.taskId);
                },
                onOpenSubagent: (target: TaskNode) => {
                  this.getUIContext().animateTo({ curve: MotionCurves.springSheet() }, () => {
                    this.focus.openSubagentModal(target.childAgentId, target.description, target.taskId);
                  });
                },
                onStopTask: (target: TaskNode) => {
                  void this.stopTask(target);
                },
                onBackgroundTask: (target: TaskNode) => {
                  void this.backgroundTask(target);
                }
              })
            })
            .key((node: TaskNode) =>
              `${this.focus.activeDataSourceMode}::${this.focus.activeDeviceId}::${this.focus.activeHostId}::${this.focus.activeSessionId}::${node.taskId}`)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderLogPanel(): void {
    Column({ space: KimiSpacing.XXS }) {
      Row({ space: KimiSpacing.XS }) {
        Text(this.selectedTaskId.length > 0 ? '实时日志' : '任务日志')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
        Text(`${this.logLineCount()} 行`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
        Blank()
        Text(this.logText.length > 0 ? '复制' : '')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().accentLink)
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .onClick(() => {
            this.copyLog();
          })
        Text(this.connectionLabel())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.logConnected() ? this.palette().successGreen : this.palette().textTertiary)
      }
      .width('100%')

      if (this.watchError.length > 0) {
        Text(this.watchError)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().accentLink)
          .onClick(() => {
            void this.selectTask(this.selectedTaskId);
          })
      }
      if (this.outputHasGap) {
        Text('部分日志未能接续，以下保留已收到的内容。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
      }

      Scroll(this.logScroller) {
        Text(this.logText.length > 0 ? this.logText : '（该任务暂无输出）')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontFamily('HarmonyOS Sans Mono')
          .fontColor(this.palette().textPrimary)
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .copyOption(CopyOptions.LocalDevice)
          .width('100%')
          .padding(8)
      }
      .align(Alignment.TopStart)
      .scrollBar(BarState.Auto)
      .scrollable(ScrollDirection.Vertical)
      .width('100%')
      .height(this.logViewportHeight())
      .borderRadius(KimiRadius.SM)
      .backgroundColor(this.palette().surfaceSubtle)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderEmptyOverall(): void {
    Scroll() {
      StatusPlaceholderCard({
        tone: 'empty',
        title: '当前会话还没有任务清单或后台任务',
        description: 'AI 开始执行多步任务后会在此显示 TodoList 进度；运行 Shell 命令或子代理时，这里会同步实时日志。',
        isDark: this.isDark
      })
    }
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private renderAccessNotice(): void {
    Scroll() {
      WsNoticeCard({
        badgeLabel: this.accessNotice.indexOf('未登录') >= 0 ? '未登录' : '等待选择',
        badgeTone: 'neutral',
        title: this.accessNotice.indexOf('未登录') >= 0 ? '登录后查看任务进度' : '还没有可查看的会话',
        description: this.accessNotice,
        hint: '示例演示电脑无需登录即可查看任务清单与实时日志。',
        actionLabel: '前往设备大厅',
        isDark: this.isDark,
        onAction: () => {
          this.openDeviceHall();
        }
      })
    }
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .width('100%')
    .layoutWeight(1)
  }

  // 先收起工作区半模态，并在非三栏模式下展开侧栏，保证承载设备大厅弹窗的侧栏已挂载。
  private openDeviceHall(): void {
    this.focus.workspaceSheetOpen = false;
    if (!getBreakpointState().isTripleColumn) {
      this.focus.drawerOpen = true;
    }
    this.focus.openDeviceHall();
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      // 刷新入口统一由 WorkspaceWorkbenchPanel 顶栏提供，这里只保留状态摘要。
      Row({ space: KimiSpacing.XS }) {
        Text(this.headerSummary())
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .layoutWeight(1)
        if (this.loading) {
          Text('刷新中')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
        }
      }
      .width('100%')
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 6, bottom: 6 })
      .borderRadius(KimiRadius.SM)
      .backgroundColor(this.palette().surfaceSubtle)

      if (this.actionNotice.length > 0) {
        Text(this.actionNotice)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(2)
          .width('100%')
          .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 4, bottom: 4 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().surfaceSubtle)
      }

      if (this.accessNotice.length > 0) {
        this.renderAccessNotice()
      } else if (this.sleeping) {
        Scroll() {
          StatusPlaceholderCard({
            tone: 'sleeping_504',
            title: '电脑休眠，任务流暂停',
            description: '远端宿主返回 HTTP 504。已保留最近一次任务清单与日志快照，唤醒电脑后可重新订阅。',
            diagnosticCode: 'HTTP_504 / HOST_SLEEPING',
            actionLabel: '重新连接',
            isDark: this.isDark,
            onAction: () => {
              void this.reloadAll();
            }
          })
        }
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
        .layoutWeight(1)
      } else if (this.errorText.length > 0) {
        Scroll() {
          StatusPlaceholderCard({
            tone: 'error',
            title: this.errorTitle.length > 0 ? this.errorTitle : '任务列表读取失败',
            description: this.errorText,
            diagnosticCode: this.errorDiag,
            actionLabel: '重试',
            isDark: this.isDark,
            onAction: () => {
              void this.reloadAll();
            }
          })
        }
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
        .layoutWeight(1)
      } else if (this.isEmptyOverall()) {
        this.renderEmptyOverall()
      } else if (this.splitMode) {
        Row({ space: KimiSpacing.SM }) {
          Scroll() {
            Column({ space: KimiSpacing.XS }) {
              this.renderTodoSection()
              this.renderTaskSection()
            }
            .width('100%')
          }
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .width(this.selectedTaskId.length > 0 ? SPLIT_LIST_WIDTH : '100%')
          .height('100%')

          if (this.selectedTaskId.length > 0) {
            Scroll() {
              Column({ space: KimiSpacing.XS }) {
                this.renderLogPanel()
              }
              .width('100%')
            }
            .align(Alignment.TopStart)
            .scrollBar(BarState.Off)
            .layoutWeight(1)
            .height('100%')
          }
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(VerticalAlign.Top)
      } else {
        Scroll() {
          Column({ space: KimiSpacing.XS }) {
            this.renderTodoSection()
            this.renderTaskSection()
            if (this.selectedTaskId.length > 0) {
              this.renderLogPanel()
            }
          }
          .width('100%')
          .padding({ bottom: this.isSheetMode ? 0 : this.bottomReserveVp })
        }
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
