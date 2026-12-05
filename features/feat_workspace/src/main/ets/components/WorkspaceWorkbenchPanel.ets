import {
  ContainerBreakpointReader,
  ContainerMetrics,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight,
  StatusPlaceholderCard
} from '@kimi/core_design';
import {
  ConnectionHealthListener,
  ConnectionHealthState,
  DataSourceProvider,
  DEMO_DEVICE_ID,
  getWorkspaceFocusStore,
  IMockScenarioController,
  IRemoteDataSource,
  MockDebugScenario,
  ServerMeta,
  WorkspaceFocusStore,
  WorkspaceTabKey,
  WsServerFrame,
  WsTaskFrame,
  WsTaskListFrame,
  WsTaskOutputFrame,
  WsTodoFrame
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { FilesWorkbenchTab } from './FilesWorkbenchTab';
import { GitDiffWorkbenchTab } from './GitDiffWorkbenchTab';
import { TasksWorkbenchTab } from './TasksWorkbenchTab';
import {
  applyTaskListFrame,
  applyTaskOutputFrame,
  applyTodoFrame,
  matchesWsSourceHost,
  WorkspaceHealthBridge,
  WorkspaceLiveSignals,
  WorkspaceWsBridge
} from './WorkspaceModels';

interface WorkspaceTabMeta {
  key: WorkspaceTabKey;
  label: string;
}

const WORKSPACE_TABS: WorkspaceTabMeta[] = [
  { key: 'tasks', label: '任务' },
  { key: 'files', label: '文件' },
  { key: 'diff', label: '改动' }
];

function workspaceTabIndex(key: WorkspaceTabKey): number {
  for (let i = 0; i < WORKSPACE_TABS.length; i++) {
    if (WORKSPACE_TABS[i].key === key) {
      return i;
    }
  }
  return 0;
}

// 与 ContainerBreakpointReader 的 heightThresholds[1] 对齐：低于该高度视为矮屏。
const COMPACT_HEIGHT_VP: number = 720;
const SPLIT_WIDTH_VP: number = 600;

@ComponentV2
export struct WorkspaceWorkbenchPanel {
  @Param compactMode: boolean = false;
  @Param isSheetMode: boolean = false;
  @Param onRequestCloseSheet?: () => void = undefined;
  @Param onOpenRoute?: (routeName: string) => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private signals: WorkspaceLiveSignals = new WorkspaceLiveSignals();
  @Local private sleeping: boolean = false;
  @Local private reconnectBusy: boolean = false;
  @Local private reconnectNotice: string = '';
  @Local private compactViewport: boolean = false;
  @Local private healthSleepReason: string = '';
  @Local private refreshSeq: number = 0;
  @Local private activeTabIndex: number = 0;

  private bridge: WorkspaceWsBridge | undefined = undefined;
  private healthListener: ConnectionHealthListener | undefined = undefined;
  private boundDataSource: IRemoteDataSource | undefined = undefined;

  aboutToAppear(): void {
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    this.boundDataSource = ds;
    // 首帧前用窗口级断点播种，避免 ContainerMetrics 默认 heightVp=640 误判为矮屏。
    this.compactViewport = getBreakpointState().heightVp < COMPACT_HEIGHT_VP;

    const bridge: WorkspaceWsBridge = new WorkspaceWsBridge((frame: WsServerFrame, sourceHostId?: string): void => {
      if (!matchesWsSourceHost(sourceHostId, this.focus.activeHostId)) {
        return;
      }
      this.handleServerFrame(frame);
    }, (sourceHostId?: string): void => {
      if (!matchesWsSourceHost(sourceHostId, this.focus.activeHostId)) {
        return;
      }
      this.signals.connectionReadySeq += 1;
    });
    this.bridge = bridge;
    ds.addWsListener(bridge);

    const listener: WorkspaceHealthBridge = new WorkspaceHealthBridge(
      (state: ConnectionHealthState, reason: string): void => {
        if (state === ConnectionHealthState.HOST_SLEEPING && reason.length > 0) {
          this.healthSleepReason = reason;
        }
        this.applyHealth(state);
      }
    );
    this.healthListener = listener;
    ds.addConnectionHealthListener(listener);
    this.refreshSleepingState();
    this.activeTabIndex = workspaceTabIndex(this.focus.activeWorkspaceTab);
  }

  aboutToDisappear(): void {
    const ds: IRemoteDataSource = this.boundDataSource !== undefined
      ? this.boundDataSource
      : DataSourceProvider.getActiveDataSource();
    if (this.bridge !== undefined) {
      ds.removeWsListener(this.bridge);
      this.bridge = undefined;
    }
    if (this.healthListener !== undefined) {
      ds.removeConnectionHealthListener(this.healthListener);
      this.healthListener = undefined;
    }
    this.boundDataSource = undefined;
  }

  @Monitor('focus.connectionHealth', 'focus.activeSessionId', 'focus.activeWorkspaceTab', 'focus.lastScenarioEventSeq')
  onWorkbenchStateChanged(monitor: IMonitor): void {
    if (monitor.dirty.includes('focus.connectionHealth')) {
      this.applyHealth(this.focus.connectionHealth);
      this.backfillSleepReason();
    }
    if (monitor.dirty.includes('focus.activeWorkspaceTab')) {
      const index: number = workspaceTabIndex(this.focus.activeWorkspaceTab);
      if (this.activeTabIndex !== index) {
        this.activeTabIndex = index;
      }
    }
    if (monitor.dirty.includes('focus.activeSessionId') ||
      monitor.dirty.includes('focus.activeWorkspaceTab') ||
      monitor.dirty.includes('focus.lastScenarioEventSeq')) {
      this.refreshSleepingState();
    }
  }

  private backfillSleepReason(): void {
    if (this.sleeping && this.healthSleepReason.length === 0) {
      const reason: string = this.focus.connectionHealthReason;
      if (reason.length > 0) {
        this.healthSleepReason = reason;
      }
    }
  }

  private applyHealth(state: ConnectionHealthState): void {
    const sleeping: boolean = state === ConnectionHealthState.HOST_SLEEPING;
    if (sleeping !== this.sleeping) {
      this.sleeping = sleeping;
    }
    if (!sleeping) {
      this.reconnectNotice = '';
      this.healthSleepReason = '';
    }
  }

  private matchesMainAgent(sessionId: string, agentId: string): boolean {
    return sessionId === this.focus.activeSessionId && (agentId === 'main' || agentId.length === 0);
  }

  private handleServerFrame(frame: WsServerFrame): void {
    if (frame.type === 'session') {
      if (this.focus.activeSessionId.length > 0 && frame.session.id === this.focus.activeSessionId &&
        frame.updateKind === 'work') {
        this.refreshSeq += 1;
      }
      return;
    }
    if (frame.type === 'workspace') {
      if (this.focus.activeWorkspaceId.length > 0 && frame.workspace.id === this.focus.activeWorkspaceId &&
        frame.workspace.hostId === this.focus.activeHostId) {
        this.refreshSeq += 1;
      }
      return;
    }
    if (frame.type === 'task.output') {
      const outputFrame: WsTaskOutputFrame = frame;
      if (outputFrame.sessionId === this.focus.activeSessionId) {
        applyTaskOutputFrame(this.signals, outputFrame);
      }
      return;
    }
    if (frame.type === 'task.list') {
      const listFrame: WsTaskListFrame = frame;
      if (this.matchesMainAgent(listFrame.sessionId, listFrame.agentId)) {
        applyTaskListFrame(this.signals, listFrame);
      }
      return;
    }
    if (frame.type === 'task') {
      const taskFrame: WsTaskFrame = frame;
      if (this.matchesMainAgent(taskFrame.sessionId, taskFrame.agentId)) {
        this.signals.changedTaskId = taskFrame.task.taskId;
        this.signals.changedTaskStatus = taskFrame.task.status;
        this.signals.taskSeq += 1;
      }
      return;
    }
    if (frame.type === 'todo') {
      const todoFrame: WsTodoFrame = frame;
      if (this.matchesMainAgent(todoFrame.sessionId, todoFrame.agentId)) {
        applyTodoFrame(this.signals, todoFrame);
      }
    }
  }

  private refreshSleepingState(): void {
    const ds: IRemoteDataSource = this.boundDataSource !== undefined
      ? this.boundDataSource
      : DataSourceProvider.getActiveDataSource();
    this.applyHealth(ds.getConnectionHealth());
    this.backfillSleepReason();
  }

  private async probeAndRecover(): Promise<void> {
    if (this.reconnectBusy) {
      return;
    }
    this.reconnectBusy = true;
    this.reconnectNotice = '';
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    try {
      const healthy: boolean = await ds.checkHealth();
      if (healthy) {
        this.applyHealth(ConnectionHealthState.ONLINE);
        return;
      }
      // checkHealth 失败后再用 meta 探测一次，区分「仍在休眠」与「已恢复但健康位滞后」。
      try {
        const meta: ServerMeta = await ds.refreshMeta();
        const online: boolean = meta.serverVersion.length > 0;
        this.applyHealth(online ? ConnectionHealthState.ONLINE : ConnectionHealthState.HOST_SLEEPING);
        if (!online) {
          this.reconnectNotice = '目标电脑仍未响应（HTTP 504）。请唤醒宿主机，或切换到示例演示电脑继续体验。';
        }
      } catch (_err) {
        this.applyHealth(ConnectionHealthState.HOST_SLEEPING);
        this.reconnectNotice = '目标电脑仍未响应（HTTP 504）。请唤醒宿主机，或切换到示例演示电脑继续体验。';
      }
    } catch (_err) {
      this.applyHealth(ds.getConnectionHealth());
      this.reconnectNotice = '重新探活失败：无法联系远端电脑，请检查网络后重试。';
    } finally {
      this.reconnectBusy = false;
    }
  }

  private async switchToDemoDevice(): Promise<void> {
    if (this.reconnectBusy) {
      return;
    }
    this.reconnectBusy = true;
    this.reconnectNotice = '';
    const ds: IRemoteDataSource = DataSourceProvider.getActiveDataSource();
    try {
      await ds.selectTarget(DEMO_DEVICE_ID);
      const controller: IMockScenarioController | undefined = ds.getMockScenarioController();
      if (controller !== undefined) {
        await controller.applyScenario(MockDebugScenario.NORMAL_STREAMING);
      }
      this.focus.selectTarget(DEMO_DEVICE_ID, '示例演示电脑 (Demo MacBook Pro)');
      this.focus.bumpScenarioEvent();
      const healthy: boolean = await ds.checkHealth();
      this.applyHealth(healthy ? ConnectionHealthState.ONLINE : ds.getConnectionHealth());
      if (!healthy) {
        this.reconnectNotice = '示例电脑连接未就绪，请稍后重试。';
      }
    } catch (_err) {
      this.applyHealth(ds.getConnectionHealth());
      this.reconnectNotice = '切换示例电脑失败，请确认当前为演示模式。';
    } finally {
      this.reconnectBusy = false;
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private applyMetrics(metrics: ContainerMetrics): void {
    if (metrics.heightVp <= 0) {
      return;
    }
    const compact: boolean = this.compactMode || metrics.heightVp < COMPACT_HEIGHT_VP;
    if (compact !== this.compactViewport) {
      this.compactViewport = compact;
    }
  }

  private isSplitLayout(metrics: ContainerMetrics): boolean {
    if (this.compactMode) {
      // 半模态与窄栏内不做左右分栏，避免文件/任务列表挤压预览。
      return false;
    }
    return metrics.widthVp >= SPLIT_WIDTH_VP || metrics.isSplitCapablePanel;
  }

  private selectTab(key: WorkspaceTabKey): void {
    const targetIndex: number = workspaceTabIndex(key);
    if (this.activeTabIndex !== targetIndex) {
      this.activeTabIndex = targetIndex;
    }
    if (this.focus.activeWorkspaceTab === key) {
      return;
    }
    this.focus.setActiveWorkspaceTab(key);
  }

  // Tabs 默认懒加载：首帧只构建当前页签，已访问页签由框架缓存以保留滚动位置与已加载数据。
  private onTabsChanged(index: number): void {
    if (index < 0 || index >= WORKSPACE_TABS.length || this.activeTabIndex === index) {
      return;
    }
    this.activeTabIndex = index;
    const key: WorkspaceTabKey = WORKSPACE_TABS[index].key;
    if (this.focus.activeWorkspaceTab !== key) {
      this.focus.setActiveWorkspaceTab(key);
    }
  }

  private reconnect(): void {
    void this.probeAndRecover();
  }

  private closeSheet(): void {
    const onRequestCloseSheet: (() => void) | undefined = this.onRequestCloseSheet;
    if (onRequestCloseSheet !== undefined) {
      onRequestCloseSheet();
    }
  }

  private tabPressFeedback(key: WorkspaceTabKey): RowPressFeedback {
    if (this.focus.activeWorkspaceTab === key) {
      return new RowPressFeedback(this.focus.isDarkTheme(), this.palette().canvasBg);
    }
    return new RowPressFeedback(this.focus.isDarkTheme());
  }

  private tabLabel(tab: WorkspaceTabMeta): string {
    if (tab.key === 'diff' && this.focus.activeGitChangedCount > 0) {
      return `${tab.label} ${this.focus.activeGitChangedCount}`;
    }
    return tab.label;
  }

  @Builder
  private renderHeader(): void {
    Row({ space: KimiSpacing.XS }) {
      Row() {
        ForEach(WORKSPACE_TABS, (tab: WorkspaceTabMeta) => {
          Row() {
            Text(this.tabLabel(tab))
              .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontWeight(this.focus.activeWorkspaceTab === tab.key ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.focus.activeWorkspaceTab === tab.key
                ? this.palette().textStrong
                : this.palette().textSecondary)
              .textAlign(TextAlign.Center)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ left: 6, right: 6, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.PILL)
          .attributeModifier(this.tabPressFeedback(tab.key))
          .onClick(() => {
            this.selectTab(tab.key);
          })
        }, (tab: WorkspaceTabMeta) => tab.key)
      }
      .padding(2)
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.palette().surfaceSubtle)
      .layoutWeight(1)

      Row() {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(16)
          .fontColor([this.palette().textSecondary])
      }
      .width(36)
      .height(36)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(KimiRadiusScale.PILL)
      .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme(), '#00000000'))
      .accessibilityText('刷新当前工作区页签')
      .onClick(() => {
        this.refreshSeq += 1;
      })

      if (this.isSheetMode) {
        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.palette().textSecondary])
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(KimiRadiusScale.PILL)
        .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme(), this.palette().surfaceSubtle))
        .accessibilityText('关闭工作区')
        .onClick(() => {
          this.closeSheet();
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderActiveTab(splitMode: boolean): void {
    Tabs({ barPosition: BarPosition.Start, index: this.activeTabIndex }) {
      TabContent() {
        Column() {
          TasksWorkbenchTab({
            isDark: this.focus.isDarkTheme(),
            splitMode: splitMode,
            compactMode: this.compactViewport,
            isSheetMode: this.isSheetMode,
            bottomReserveVp: 0,
            refreshSeq: this.refreshSeq,
            signals: this.signals
          })
        }
        .width('100%')
        .height('100%')
      }
      .tabBar('任务')

      TabContent() {
        Column() {
          FilesWorkbenchTab({
            isDark: this.focus.isDarkTheme(),
            splitMode: splitMode,
            compactMode: this.compactViewport,
            isSheetMode: this.isSheetMode,
            bottomReserveVp: 0,
            refreshSeq: this.refreshSeq,
            onOpenRoute: this.onOpenRoute,
            onQuoteDone: () => {
              if (this.isSheetMode) {
                this.closeSheet();
              }
            }
          })
        }
        .width('100%')
        .height('100%')
      }
      .tabBar('文件')

      TabContent() {
        Column() {
          GitDiffWorkbenchTab({
            isDark: this.focus.isDarkTheme(),
            splitMode: splitMode,
            compactMode: this.compactViewport,
            isSheetMode: this.isSheetMode,
            bottomReserveVp: 0,
            refreshSeq: this.refreshSeq
          })
        }
        .width('100%')
        .height('100%')
      }
      .tabBar('改动')
    }
    .barHeight(0, true)
    .scrollable(false)
    .animationDuration(0)
    .backgroundColor(Color.Transparent)
    .width('100%')
    .height('100%')
    .onChange((index: number) => {
      this.onTabsChanged(index);
    })
  }

  @Builder
  private renderSleepingState(): void {
    // 外层 body 已提供左右内边距，这里不再重复叠加。
    Scroll() {
      Column({ space: KimiSpacing.XS }) {
        StatusPlaceholderCard({
          tone: 'sleeping_504',
          title: '电脑休眠中（HTTP 504）',
          description: this.healthSleepReason.length > 0
            ? this.healthSleepReason
            : '公网中转检测到目标电脑已休眠或合盖。已保留上次的工作区快照，唤醒电脑后点击重新连接即可恢复全部页签。',
          diagnosticCode: 'HTTP_504 / HOST_SLEEPING',
          actionLabel: this.reconnectBusy ? '正在重新探活…' : '重新连接',
          secondaryActionLabel: '切到示例电脑',
          isDark: this.focus.isDarkTheme(),
          fontScale: this.prefs.appFontScale,
          onAction: () => {
            this.reconnect();
          },
          onSecondaryAction: () => {
            void this.switchToDemoDevice();
          }
        })

        if (this.reconnectNotice.length > 0) {
          Text(this.reconnectNotice)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
            .fontColor(this.palette().warningAmber)
            .textAlign(TextAlign.Center)
            .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.XS, bottom: KimiSpacing.XS })
            .borderRadius(KimiRadius.XS)
            .backgroundColor(this.palette().warningAmberSoft)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ top: KimiSpacing.LG, bottom: KimiSpacing.LG })
    }
    .scrollBar(BarState.Off)
    .scrollable(ScrollDirection.Vertical)
    .width('100%')
    .layoutWeight(1)
    .align(Alignment.Top)
  }

  @Builder
  private renderWorkspaceBody(metrics: ContainerMetrics): void {
    Column({ space: KimiSpacing.XS }) {
      if (this.sleeping) {
        this.renderSleepingState()
      } else {
        this.renderHeader()
        Column() {
          this.renderActiveTab(this.isSplitLayout(metrics))
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      left: KimiSpacing.MD,
      right: KimiSpacing.MD,
      top: this.isSheetMode ? KimiSpacing.XS : KimiSpacing.SM,
      bottom: this.isSheetMode ? KimiSpacing.SM : 0
    })
    .backgroundColor(this.palette().canvasBg)
  }

  build() {
    ContainerBreakpointReader({
      widthThresholds: [420, 600, 900],
      onMetricsChange: (metrics: ContainerMetrics): void => {
        this.applyMetrics(metrics);
      },
      content: (metrics: ContainerMetrics): void => {
        this.renderWorkspaceBody(metrics);
      }
    })
  }
}
